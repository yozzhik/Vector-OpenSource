import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector/core/updates/update_feed.dart';

String manifest(String channel, int build, {String? hash}) => jsonEncode({
  'schema': 1,
  'repository': officialUpdateRepository,
  'channel': channel,
  'build': build,
  'sha256': hash ?? List.filled(64, 'a').join(),
  'body': 'Notes',
});

String hint(String message, {String topic = updatePushTopic}) =>
    jsonEncode({'event': 'message', 'topic': topic, 'message': message});

// Widget test bindings replace HttpClient. Use real loopback sockets for
// this isolated network integration test, never a public endpoint.
class _RealHttpOverrides extends HttpOverrides {}

void main() {
  test('official manifest rejects wrong or missing repository identity', () {
    final hash = 'a' * 64;
    final good = {
      'schema': 1,
      'repository': 'yozzhik/Vector-OpenSource',
      'channel': 'preview',
      'build': 8,
      'sha256': hash,
      'body': 'Notes',
    };
    expect(UpdateManifest.parse(jsonEncode(good), 'preview').build, 8);
    expect(
      () => UpdateManifest.parse(
        jsonEncode({...good, 'repository': 'other/project'}),
        'preview',
      ),
      throwsFormatException,
    );
    final missing = Map<String, Object>.from(good)..remove('repository');
    expect(
      () => UpdateManifest.parse(jsonEncode(missing), 'preview'),
      throwsFormatException,
    );
    expect(
      () => UpdateManifest.parse(jsonEncode({...good, 'schema': 2}), 'preview'),
      throwsFormatException,
    );
    expect(
      () => UpdateManifest.parse(
        jsonEncode({...good, 'build': 1000000000}),
        'preview',
      ),
      throwsFormatException,
    );
  });
  test('missing stable is not retried; preview is offered', () async {
    final called = <String>[];
    final result = await checkUpdateFeed(
      preview: true,
      installedBuild: 21,
      read: (channel) async {
        called.add(channel);
        return channel == 'stable' ? null : manifest(channel, 22);
      },
    );
    expect(called, ['stable', 'preview']);
    expect(result.latest?.build, 22);
    expect(result.missing, 1);
    expect(result.failed, 0);
  });

  test('preview can appear before slow stable finishes', () async {
    final stable = Completer<String?>();
    final offered = Completer<UpdateManifest>();
    final check = checkUpdateFeed(
      preview: true,
      installedBuild: 21,
      read: (channel) => channel == 'stable'
          ? stable.future
          : Future.value(manifest('preview', 23)),
      onAvailable: (value) => offered.complete(value),
    );
    expect(
      (await offered.future.timeout(const Duration(seconds: 2))).build,
      23,
    );
    stable.complete(manifest('stable', 22));
    expect((await check).latest?.build, 23);
  });

  test(
    'stable-only ignores preview and never offers installed builds',
    () async {
      final called = <String>[];
      final result = await checkUpdateFeed(
        preview: false,
        installedBuild: 22,
        read: (channel) async {
          called.add(channel);
          return manifest(channel, 22);
        },
      );
      expect(called, ['stable']);
      expect(result.latest, isNull);
      expect(result.valid, 1);
    },
  );

  test(
    'malformed manifest and unavailable channel are distinguished',
    () async {
      final errors = <Object>[];
      final result = await checkUpdateFeed(
        preview: true,
        installedBuild: 21,
        read: (channel) async {
          if (channel == 'stable') throw const SocketException('offline');
          return manifest('preview', 30, hash: 'invalid');
        },
        log: (error) async {
          errors.add(error);
        },
      );
      expect(result.latest, isNull);
      expect(result.failed, 2);
      expect(errors.length, 2);
      expect(
        () => UpdateManifest.parse(manifest('preview', 30), 'stable'),
        throwsFormatException,
      );
    },
  );

  test('highest eligible version wins even with a partial failure', () async {
    final result = await checkUpdateFeed(
      preview: true,
      installedBuild: 21,
      read: (channel) async {
        if (channel == 'preview') throw const SocketException('offline');
        return manifest('stable', 25);
      },
    );
    expect(result.latest?.build, 25);
    expect(result.failed, 1);
  });

  test('push accepts only an exact channel/build hint, never a URL', () {
    final parsed = UpdateHint.parse(hint('vector-release-ready:preview:23'));
    expect(parsed?.build, 23);
    expect(parsed?.channel, 'preview');
    expect(UpdateHint.parse(hint('https://example.com/installer.exe')), isNull);
    expect(UpdateHint.parse(hint('vector-release-ready:preview:0')), isNull);
    expect(
      UpdateHint.parse(hint('vector-release-ready:stable:23', topic: 'other')),
      isNull,
    );
    expect(UpdateHint.parse('{"event":"keepalive"}'), isNull);
    expect(UpdateHint.parse('malformed'), isNull);
  });

  testWidgets('polling continues without push and stops on dispose', (
    tester,
  ) async {
    var checks = 0;
    final watcher = UpdateWatcher(
      onCheck: () => checks++,
      acceptHint: (_) => true,
      pushUrl: '',
      pollInterval: const Duration(seconds: 20),
      minimumCheckInterval: Duration.zero,
    );
    watcher.start();
    expect(checks, 1);
    await tester.pump(const Duration(seconds: 20));
    expect(checks, 2);
    watcher.dispose();
    await tester.pump(const Duration(minutes: 2));
    expect(checks, 2);
  });

  test(
    'live HTTP push wakes the watcher and ignores unrelated events',
    () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final connected = Completer<HttpResponse>();
        final triggered = Completer<void>();
        var checks = 0;
        server.listen((request) async {
          final response = request.response;
          response.bufferOutput = false;
          response.headers.contentType = ContentType('application', 'x-ndjson');
          response.writeln('{"event":"open"}');
          await response.flush();
          connected.complete(response);
        });
        final watcher = UpdateWatcher(
          onCheck: () {
            checks++;
            if (checks == 3 && !triggered.isCompleted) triggered.complete();
          },
          acceptHint: (value) => value.build == 42,
          pushUrl: 'http://127.0.0.1:${server.port}/json',
          minimumCheckInterval: Duration.zero,
          hintRetryInterval: const Duration(minutes: 1),
        );
        try {
          watcher.start();
          final response = await connected.future.timeout(
            const Duration(seconds: 5),
          );
          response.writeln(hint('vector-release-ready:preview:41'));
          response.writeln(hint('vector-release-ready:preview:42'));
          await response.flush();
          await triggered.future.timeout(const Duration(seconds: 5));
          expect(checks, 3); // startup, reconnect catch-up, valid hint only
        } finally {
          watcher.dispose();
          await server.close(force: true);
        }
      }, _RealHttpOverrides());
    },
  );
}
