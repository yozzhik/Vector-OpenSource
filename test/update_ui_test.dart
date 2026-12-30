import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:vector/shared/vector_palette.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/core/updates/update_feed.dart';
import 'package:vector/core/updates/updates.dart';

void main() {
  test(
    'rollback result is shown with retry, success result without retry',
    () async {
      final rollback = VectorUpdates(readOutcome: () async => 'rollback');
      final success = VectorUpdates(readOutcome: () async => 'success');
      try {
        expect(await rollback.restoreOutcome(), isTrue);
        expect(rollback.message, contains('Предыдущая версия восстановлена'));
        expect(rollback.lookupFailed, isTrue);
        expect(await success.restoreOutcome(), isTrue);
        expect(success.message, contains('Обновление установлено'));
        expect(success.lookupFailed, isFalse);
      } finally {
        rollback.dispose();
        success.dispose();
      }
    },
  );

  testWidgets(
    'portable update offers a release link, not an installer action',
    (t) async {
      final updates = VectorUpdates(
        installedBuild: 6,
        canInstall: () => false,
        readPreview: () async => true,
        lookup: (_, _) async => UpdateFeedResult(
          latest: UpdateManifest(
            build: 8,
            channel: 'preview',
            sha256: 'a' * 64,
            notes: 'Synthetic',
          ),
          valid: 1,
        ),
      );
      try {
        await updates.check();
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              bottomNavigationBar: VectorUpdateBanner(updates: updates),
            ),
          ),
        );
        await t.tap(find.text('Обновить'));
        await t.pumpAndSettle();
        expect(
          find.textContaining('Портативная или нестандартная установка'),
          findsOneWidget,
        );
        expect(find.text('Скопировать ссылку'), findsOneWidget);
        expect(find.text('Установить'), findsNothing);
        await t.tap(find.text('Позже'));
        await t.pumpAndSettle();
      } finally {
        updates.dispose();
      }
    },
  );
  test(
    'withdrawn manifest clears a stale update after successful recheck',
    () async {
      UpdateManifest? available = UpdateManifest(
        build: 8,
        channel: 'preview',
        sha256: 'a' * 64,
        notes: 'Test',
      );
      final updates = VectorUpdates(
        installedBuild: 6,
        readPreview: () async => true,
        lookup: (_, _) async => UpdateFeedResult(latest: available, valid: 1),
      );
      try {
        await updates.check();
        expect(updates.visibleUpdate?.build, 8);
        available = null;
        await updates.check(manual: true);
        expect(updates.visibleUpdate, isNull);
      } finally {
        updates.dispose();
      }
    },
  );
  test('dismissed build stays hidden until a newer build arrives', () async {
    var build = 25;
    final updates = VectorUpdates(
      installedBuild: 24,
      readPreview: () async => true,
      lookup: (_, _) async => UpdateFeedResult(
        latest: UpdateManifest(
          build: build,
          channel: 'preview',
          sha256: List.filled(64, 'a').join(),
          notes: 'Test',
        ),
        valid: 1,
      ),
    );
    try {
      await updates.check();
      expect(updates.visibleUpdate?.build, 25);
      updates.dismiss();
      expect(updates.visibleUpdate, isNull);
      expect(updates.acceptsHint(const UpdateHint('preview', 25)), isFalse);
      await updates.check();
      expect(updates.visibleUpdate, isNull);
      build = 26;
      expect(updates.acceptsHint(const UpdateHint('preview', 26)), isTrue);
      await updates.check();
      expect(updates.visibleUpdate?.build, 26);
    } finally {
      updates.dispose();
    }
  });

  testWidgets('manual check immediately responds and keeps update visible', (
    tester,
  ) async {
    final result = Completer<UpdateFeedResult>();
    var calls = 0;
    final updates = VectorUpdates(
      installedBuild: 21,
      readPreview: () async => true,
      lookup: (_, _) {
        calls++;
        return result.future;
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          appBar: AppBar(actions: [VectorUpdateActions(updates: updates)]),
          bottomNavigationBar: VectorUpdateBanner(updates: updates),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Проверить обновления'));
    await tester.pump();
    expect(find.text('Проверяем обновления…'), findsOneWidget);
    expect(calls, 1);
    unawaited(updates.check());
    expect(calls, 1);
    final manifest = UpdateManifest(
      build: 22,
      channel: 'preview',
      sha256: List.filled(64, 'a').join(),
      notes: 'Test',
    );
    result.complete(UpdateFeedResult(latest: manifest, valid: 1));
    await tester.pump();
    expect(
      find.text('Vector  #22   Preview', findRichText: true),
      findsOneWidget,
    );
    await tester.pump(const Duration(minutes: 6));
    expect(
      find.text('Vector  #22   Preview', findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.text('Обновить'));
    await tester.pumpAndSettle();
    expect(find.text('#22'), findsOneWidget);
    expect(find.text('Доступно обновление'), findsNothing);
    await tester.tap(find.text('Позже'));
    await tester.pumpAndSettle();
    expect(
      find.text('Vector  #22   Preview', findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Закрыть уведомление'));
    await tester.pump();
    expect(
      find.text('Vector  #22   Preview', findRichText: true),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    updates.dispose();
  });

  testWidgets(
    'automatic check stays quiet on network failure; manual reports it',
    (tester) async {
      final updates = VectorUpdates(
        installedBuild: 21,
        readPreview: () async => true,
        lookup: (_, _) async => const UpdateFeedResult(failed: 2),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            bottomNavigationBar: VectorUpdateBanner(updates: updates),
          ),
        ),
      );
      await updates.check();
      await tester.pump();
      expect(find.textContaining('Не удалось'), findsNothing);
      await updates.check(manual: true);
      await tester.pump();
      expect(find.textContaining('Не удалось'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      expect(find.textContaining('Не удалось'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      updates.dispose();
    },
  );

  final manifest = UpdateManifest(
    build: 58,
    channel: 'preview',
    sha256: 'a' * 64,
    notes: '# Обновления\n\n- Описание',
  );
  test(
    'only the exact build filename and manifest digest pass the sidecar check',
    () {
      final expected = manifest.sha256;
      final name = manifest.installerName;
      expect(name, 'Vector-Setup-x64-58.exe');
      expect(
        manifest.verifyChecksum('${expected.toUpperCase()}  $name\r\n'),
        expected,
      );
      for (final invalid in [
        '${"b" * 64}  $name',
        '$expected  Vector-Setup-x64-57.exe',
        '$expected  ../$name',
        'a  $name',
        '$expected  $name\n$expected  $name',
      ]) {
        expect(() => manifest.verifyChecksum(invalid), throwsFormatException);
      }
    },
  );

  test(
    'stable selection ignores preview and unrecognized notifications',
    () async {
      final updates = VectorUpdates(
        installedBuild: 57,
        readPreview: () async => false,
        lookup: (preview, offer) async {
          expect(preview, isFalse);
          offer(manifest);
          offer(
            UpdateManifest(
              build: 59,
              channel: 'unknown',
              sha256: manifest.sha256,
              notes: '',
            ),
          );
          return const UpdateFeedResult();
        },
      );
      await updates.check();
      expect(updates.visibleUpdate, isNull);
      updates.dispose();
    },
  );

  testWidgets(
    'one modal, keyboard, reduced motion and cancellation before transfer',
    (t) async {
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final updates = VectorUpdates(
        installedBuild: 57,
        readPreview: () async => true,
        canInstall: () => true,
        lookup: (_, offer) async {
          offer(manifest);
          offer(manifest);
          return UpdateFeedResult(latest: manifest, valid: 1);
        },
      );
      final client = _PendingClient();
      await HttpOverrides.runZoned(() async {
        await updates.check();
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Stack(children: [VectorUpdateBanner(updates: updates)]),
            ),
          ),
        );
        expect(find.text('Обновить'), findsOneWidget);
        final open = t
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Обновить'))
            .onPressed!;
        open();
        open();
        await t.pumpAndSettle();
        expect(find.byType(Dialog), findsOneWidget);
        expect(find.text('#58'), findsOneWidget);
        expect(find.text('Обновить'), findsNothing);
        expect(find.textContaining('# Обновления'), findsNothing);
        expect(find.textContaining('• Описание'), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pumpAndSettle();
        expect(Focus.of(t.element(find.text('Установить'))).hasFocus, isTrue);
        final install = t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Установить'),
            )
            .onPressed!;
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        install();
        await t.pumpAndSettle();
        expect(find.text('Получение контрольной суммы'), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(find.textContaining('%'), findsNothing);
        expect(client.requests, 1);
        expect(updates.installing, isTrue);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(updates.installing, isFalse);
        expect(client.closed, isTrue);
        client.pending.completeError(const HttpException('cancelled'));
        await t.pump(const Duration(seconds: 8));
        expect(client.requests, 1);
        expect(find.text('Обновить'), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      }, createHttpClient: (_) => client);
      updates.dispose();
    },
  );

  testWidgets('manual retry, narrow width, oversized release notes and later', (
    t,
  ) async {
    t.view.physicalSize = const Size(540, 600);
    t.view.devicePixelRatio = 1.5;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    var calls = 0;
    final updates = VectorUpdates(
      installedBuild: 57,
      readPreview: () async => true,
      lookup: (_, _) async => ++calls == 1
          ? const UpdateFeedResult(failed: 1)
          : UpdateFeedResult(
              latest: UpdateManifest(
                build: 58,
                channel: 'stable',
                sha256: manifest.sha256,
                notes: 'длинное описание\n' * 200,
              ),
              valid: 1,
            ),
    );
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: VectorUpdateBanner(updates: updates),
        ),
      ),
    );
    unawaited(updates.check(manual: true));
    await t.pumpAndSettle();
    await t.tap(find.text('Повторить'));
    await t.pumpAndSettle();
    expect(calls, 2);
    await t.tap(find.text('Обновить'));
    await t.pumpAndSettle();
    expect(find.text('Stable'), findsOneWidget);
    expect(find.text('Позже').hitTestable(), findsOneWidget);
    await t.tap(find.text('Позже'));
    await t.pumpAndSettle();
    expect(find.text('Обновить'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    updates.dispose();
  });

  test('contrast of action, caption, status and error on graphite', () {
    final color = VectorTheme.dark.color;
    double ratio(VectorColor light, VectorColor dark) =>
        (color(light).computeLuminance() + .05) /
        (color(dark).computeLuminance() + .05);
    for (final role in [
      VectorColor.text1,
      VectorColor.text2,
      VectorColor.text3,
      VectorColor.accent,
      VectorColor.danger,
    ]) {
      expect(ratio(role, VectorColor.bg3), greaterThan(4.5));
    }
    expect(ratio(VectorColor.accent, VectorColor.onAccent), greaterThan(4.5));
  });
}

class _PendingClient extends Fake implements HttpClient {
  int requests = 0;
  bool closed = false;
  final pending = Completer<HttpClientRequest>();
  @override
  set connectionTimeout(Duration? value) {}
  @override
  Future<HttpClientRequest> getUrl(Uri url) {
    expect(url.toString(), updateInstallerUri(58, checksum: true).toString());
    requests++;
    return pending.future;
  }

  @override
  void close({bool force = false}) {
    closed = force;
  }
}
