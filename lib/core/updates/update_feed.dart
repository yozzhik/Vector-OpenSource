import 'dart:async';
import 'dart:convert';
import 'dart:io';

const vectorBuild = int.fromEnvironment('VECTOR_BUILD');
// Source builds do not subscribe to or query any distribution by default.
// A distributor must explicitly supply its own HTTPS release feed, build number,
// and optional notification topic. No credential is embedded in the application.
const officialUpdateRepository = 'yozzhik/Vector-OpenSource';
const officialUpdateRepo = 'https://github.com/$officialUpdateRepository';
const officialManifestBase =
    'https://raw.githubusercontent.com/$officialUpdateRepository/updates';
const updateRepo = String.fromEnvironment('VECTOR_UPDATE_REPO');
const updatePushTopic = String.fromEnvironment('VECTOR_UPDATE_PUSH_TOPIC');
const updatePushUrl = updatePushTopic == ''
    ? ''
    : 'https://ntfy.sh/$updatePushTopic/json';
const vectorUpdatesEnabled =
    bool.fromEnvironment('VECTOR_ENABLE_UPDATES') &&
    vectorBuild > 4 &&
    updateRepo == officialUpdateRepo;

Uri updateManifestUri(String channel) {
  if (channel != 'stable' && channel != 'preview') {
    throw ArgumentError.value(channel, 'channel');
  }
  return Uri.parse('$officialManifestBase/$channel.json');
}

Uri updateInstallerUri(int build, {bool checksum = false}) {
  if (build <= 0 || build > 999999999) {
    throw ArgumentError.value(build, 'build');
  }
  final name = 'Vector-Setup-x64-$build.exe';
  return Uri.parse(
    '$officialUpdateRepo/releases/download/vector-windows-build-$build/$name${checksum ? '.sha256' : ''}',
  );
}

Uri updateReleaseUri(int build) {
  if (build <= 0 || build > 999999999) {
    throw ArgumentError.value(build, 'build');
  }
  return Uri.parse(
    '$officialUpdateRepo/releases/tag/vector-windows-build-$build',
  );
}

typedef ManifestReader = Future<String?> Function(String channel);

class UpdateManifest {
  const UpdateManifest({
    required this.build,
    required this.channel,
    required this.sha256,
    required this.notes,
  });

  final int build;
  final String channel;
  final String sha256;
  final String notes;

  factory UpdateManifest.parse(String source, String expectedChannel) {
    final data = jsonDecode(source);
    if (data is! Map<String, dynamic> ||
        data['schema'] != 1 ||
        data['repository'] != officialUpdateRepository ||
        data['channel'] != expectedChannel ||
        data['build'] is! int ||
        (data['build'] as int) <= 0 ||
        (data['build'] as int) > 999999999 ||
        data['sha256'] is! String ||
        !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(data['sha256'] as String) ||
        (data['body'] != null && data['body'] is! String)) {
      throw const FormatException('Invalid update manifest');
    }
    return UpdateManifest(
      build: data['build'] as int,
      channel: expectedChannel,
      sha256: (data['sha256'] as String).toLowerCase(),
      notes: data['body'] as String? ?? '',
    );
  }
}

class UpdateFeedResult {
  const UpdateFeedResult({
    this.latest,
    this.valid = 0,
    this.missing = 0,
    this.failed = 0,
  });

  final UpdateManifest? latest;
  final int valid;
  final int missing;
  final int failed;
}

// A missing channel is normal before its first release. Fetch independently:
// an absent or slow stable manifest must not serially delay preview.
Future<UpdateFeedResult> checkUpdateFeed({
  required bool preview,
  required int installedBuild,
  ManifestReader read = readUpdateManifest,
  Future<void> Function(Object error)? log,
  void Function(UpdateManifest manifest)? onAvailable,
}) async {
  UpdateManifest? latest;
  var valid = 0;
  var missing = 0;
  var failed = 0;

  await Future.wait([
    for (final channel in ['stable', if (preview) 'preview'])
      () async {
        try {
          final source = await read(channel);
          if (source == null) {
            missing++;
            return;
          }
          final manifest = UpdateManifest.parse(source, channel);
          valid++;
          if (manifest.build > installedBuild &&
              (latest == null || manifest.build > latest!.build)) {
            latest = manifest;
            onAvailable?.call(manifest);
          }
        } catch (error) {
          failed++;
          await log?.call('Manifest $channel: $error');
        }
      }(),
  ]);
  return UpdateFeedResult(
    latest: latest,
    valid: valid,
    missing: missing,
    failed: failed,
  );
}

// No REST API or client token. Restrict size and total time; no immediate retry
// on 404 or offline startup. The watcher will retry later.
Future<String?> readUpdateManifest(String channel) async {
  if (channel != 'stable' && channel != 'preview') {
    throw ArgumentError.value(channel, 'channel');
  }
  if (!vectorUpdatesEnabled) return null;
  final uri = updateManifestUri(channel);
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    return await (() async {
      final request = await client.getUrl(uri);
      request.headers.set('User-Agent', 'Vector-Updater');
      request.headers.set('Cache-Control', 'no-cache');
      final response = await request.close();
      if (response.statusCode == 404) return null;
      if (response.statusCode != 200) {
        throw HttpException('HTTP ${response.statusCode}', uri: uri);
      }
      const maxBytes = 64 * 1024;
      if (response.contentLength > maxBytes) {
        throw const FormatException('Manifest too large');
      }
      final bytes = <int>[];
      await for (final chunk in response) {
        if (bytes.length + chunk.length > maxBytes) {
          throw const FormatException('Manifest too large');
        }
        bytes.addAll(chunk);
      }
      return utf8.decode(bytes);
    })().timeout(const Duration(seconds: 10));
  } finally {
    client.close(force: true);
  }
}

class UpdateHint {
  const UpdateHint(this.channel, this.build);

  final String channel;
  final int build;

  static UpdateHint? parse(String line) {
    if (line.length > 4096) return null;
    try {
      final data = jsonDecode(line);
      if (data is! Map<String, dynamic> ||
          data['event'] != 'message' ||
          data['topic'] != updatePushTopic ||
          data['message'] is! String) {
        return null;
      }
      final match = RegExp(
        r'^vector-release-ready:(stable|preview):([1-9][0-9]{0,9})$',
      ).firstMatch(data['message'] as String);
      if (match == null) return null;
      return UpdateHint(match.group(1)!, int.parse(match.group(2)!));
    } on FormatException {
      return null;
    }
  }
}

// A long-lived HTTPS subscription, plus independent polling. Push is only a
// wake-up signal; no link, checksum or installer data is accepted from ntfy.
class UpdateWatcher {
  UpdateWatcher({
    required this.onCheck,
    required this.acceptHint,
    this.pushUrl = updatePushUrl,
    this.pollInterval = const Duration(minutes: 1),
    this.connectedPollInterval = const Duration(minutes: 5),
    this.minimumCheckInterval = const Duration(seconds: 10),
    this.hintRetryInterval = const Duration(seconds: 25),
  });

  final void Function() onCheck;
  final bool Function(UpdateHint hint) acceptHint;
  final String pushUrl;
  final Duration pollInterval;
  final Duration connectedPollInterval;
  final Duration minimumCheckInterval;
  final Duration hintRetryInterval;
  Timer? _poll;
  Timer? _deferred;
  Timer? _retry;
  Timer? _reconnect;
  HttpClient? _client;
  DateTime? _lastCheck;
  bool _connected = false;
  bool _started = false;
  bool _disposed = false;
  int _backoffSeconds = 5;

  void start() {
    if (_started || _disposed) return;
    _started = true;
    requestCheck();
    _poll = Timer.periodic(pollInterval, (_) {
      if (!_connected ||
          DateTime.now().difference(_lastCheck!) >= connectedPollInterval) {
        requestCheck();
      }
    });
    if (pushUrl.isNotEmpty) unawaited(_connect());
  }

  // Also called when the app returns to foreground. Repeated external hints
  // are coalesced and cannot force a flood of GitHub checks.
  void requestCheck() {
    if (_disposed) return;
    final last = _lastCheck;
    final elapsed = last == null
        ? minimumCheckInterval
        : DateTime.now().difference(last);
    if (elapsed < minimumCheckInterval) {
      _deferred ??= Timer(minimumCheckInterval - elapsed, () {
        _deferred = null;
        requestCheck();
      });
      return;
    }
    _deferred?.cancel();
    _deferred = null;
    _lastCheck = DateTime.now();
    onCheck();
  }

  Future<void> _connect() async {
    if (_disposed) return;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    _client = client;
    final clock = Stopwatch()..start();
    try {
      final request = await client.getUrl(Uri.parse(pushUrl));
      request.headers.set('User-Agent', 'Vector-Update-Notifier');
      final response = await request.close().timeout(
        const Duration(seconds: 10),
      );
      if (_disposed) return;
      if (response.statusCode != 200) {
        throw const HttpException('Push unavailable');
      }
      _connected = true;
      // Catch up after a disconnection, without doubling the startup request.
      if (_lastCheck == null ||
          DateTime.now().difference(_lastCheck!) >= minimumCheckInterval) {
        requestCheck();
      }
      await for (final line
          in response
              .timeout(const Duration(seconds: 90))
              .transform(utf8.decoder)
              .transform(const LineSplitter())) {
        if (_disposed) break;
        final hint = UpdateHint.parse(line);
        if (hint == null || !acceptHint(hint)) continue;
        requestCheck();
        // Release asset CDN propagation can lag behind the publish signal.
        _retry ??= Timer(hintRetryInterval, () {
          _retry = null;
          if (!_disposed && acceptHint(hint)) requestCheck();
        });
      }
    } catch (_) {
      // Push failure must never prevent GitHub polling or app startup.
    } finally {
      client.close(force: true);
      _client = null;
      _connected = false;
      if (!_disposed) {
        if (clock.elapsed >= const Duration(seconds: 60)) _backoffSeconds = 5;
        final delay = _backoffSeconds;
        _backoffSeconds = (_backoffSeconds * 2).clamp(5, 120).toInt();
        _reconnect = Timer(Duration(seconds: delay), () {
          unawaited(_connect());
        });
      }
    }
  }

  void dispose() {
    _disposed = true;
    _poll?.cancel();
    _deferred?.cancel();
    _retry?.cancel();
    _reconnect?.cancel();
    _client?.close(force: true);
  }
}
