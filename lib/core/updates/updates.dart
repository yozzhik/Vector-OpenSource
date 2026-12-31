import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:vector/shared/vector_motion.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/profile_paths.dart';
import '../../shared/vector_icon.dart';
import '../../shared/vector_palette.dart';

import 'update_feed.dart';
import 'update_integrity.dart';
export 'update_feed.dart' show vectorBuild, vectorUpdatesEnabled;

part 'update_views.dart';

// Register a durable save/flush callback before adding persistent workspace data.
Future<void> Function()? vectorSaveBeforeUpdate;

Directory _updateSettings() => vectorUpdateDirectory(
  Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path,
);

Future<void> _logUpdate(Object error) async {
  try {
    final dir = await _updateSettings().create(recursive: true);
    await File('${dir.path}${Platform.pathSeparator}update.log').writeAsString(
      '${DateTime.now().toIso8601String()} $error\n',
      mode: FileMode.append,
      flush: true,
    );
  } catch (_) {}
}

extension WindowsRelease on UpdateManifest {
  String get installerName => 'Vector-Setup-x64-$build.exe';

  /// The sidecar must match both the canonical filename and the manifest.
  String verifyChecksum(String source) {
    final match = RegExp(r'^([a-fA-F0-9]{64})\s+(.+)$')
        .firstMatch(source.trim());
    if (match == null ||
        match.group(2) != installerName ||
        match.group(1)!.toLowerCase() != sha256.toLowerCase()) {
      throw const FormatException('Invalid checksum');
    }
    return match.group(1)!.toLowerCase();
  }
}

Future<bool> _readPreview() async {
  final settings = File(
    '${_updateSettings().path}${Platform.pathSeparator}channel.txt',
  );
  if (await settings.exists()) {
    return (await settings.readAsString()).trim() == 'preview';
  }
  return const String.fromEnvironment('VECTOR_CHANNEL') != 'main';
}

Future<void> _writePreview(bool preview) async {
  final dir = await _updateSettings().create(recursive: true);
  await File('${dir.path}${Platform.pathSeparator}channel.txt')
      .writeAsString(preview ? 'preview' : 'stable', flush: true);
}

Future<String?> _takeUpdateOutcome() async {
  final file = File.fromUri(_updateSettings().uri.resolve('result.txt'));
  if (!await file.exists()) return null;
  if (await file.length() > 64) return null;
  final value = (await file.readAsString()).trim();
  await file.delete();
  return value;
}

typedef UpdateLookup = Future<UpdateFeedResult> Function(
  bool preview,
  void Function(UpdateManifest manifest) onAvailable,
);

class VectorUpdates extends ChangeNotifier {
  VectorUpdates({
    this.installedBuild = vectorBuild,
    Future<bool> Function()? readPreview,
    Future<void> Function(bool)? writePreview,
    UpdateLookup? lookup,
    bool Function()? canInstall,
    Future<String?> Function()? readOutcome,
  }) : _readOutcome = readOutcome ?? _takeUpdateOutcome,
       _canInstall = canInstall ?? canInstallOssUpdate,
       _feedConfigured = lookup != null || vectorUpdatesEnabled,
       _readChannel = readPreview ?? _readPreview,
       _writeChannel = writePreview ?? _writePreview,
       _lookup =
           lookup ??
           ((preview, onAvailable) => checkUpdateFeed(
             preview: preview,
             installedBuild: installedBuild,
             log: _logUpdate,
             onAvailable: onAvailable,
           ));

  final int installedBuild;
  final bool _feedConfigured;
  final bool Function() _canInstall;
  final Future<String?> Function() _readOutcome;
  final Future<bool> Function() _readChannel;
  final Future<void> Function(bool) _writeChannel;
  final UpdateLookup _lookup;
  bool preview = const String.fromEnvironment('VECTOR_CHANNEL') != 'main';
  bool checking = false;
  bool manualChecking = false;
  bool installing = false;
  bool changingChannel = false;
  bool _disposed = false;
  bool _loaded = false;
  Future<void>? _running;
  UpdateManifest? _available;
  int? _dismissed;
  String? message;
  bool lookupFailed = false;
  Timer? _messageTimer;

  UpdateManifest? get visibleUpdate =>
      _available?.build == _dismissed ? null : _available;

  bool acceptsHint(UpdateHint hint) =>
      hint.build > installedBuild &&
      hint.build > (_available?.build ?? installedBuild) &&
      (hint.channel == 'stable' || preview);

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void dismiss() {
    _dismissed = _available?.build;
    message = null;
    _notify();
  }

  void _feedback(String text, {bool retry = false}) {
    lookupFailed = retry;
    if (_disposed) return;
    _messageTimer?.cancel();
    message = text;
    _messageTimer = Timer(const Duration(seconds: 5), () {
      message = null;
      _notify();
    });
  }

  Future<bool> restoreOutcome() async {
    try {
      final status = await _readOutcome();
      if (_disposed) return false;
      switch (status) {
        case 'success':
          _feedback('Обновление установлено. Рабочие данные сохранены.');
          return true;
        case 'rollback':
          _feedback(
            'Не удалось установить обновление. Предыдущая версия восстановлена.',
            retry: true,
          );
          return true;
        case 'failed':
          _feedback(
            'Обновление не завершено. Проверьте журнал обновления; рабочий профиль не заменялся.',
            retry: true,
          );
          return true;
        case 'rejected':
          _feedback(
            'Обновление не началось: проверка установки или файла не пройдена.',
            retry: true,
          );
          return true;
      }
    } catch (error) {
      await _logUpdate(error);
    }
    return false;
  }

  Future<void> check({bool manual = false}) {
    if (_disposed || installing || changingChannel) return Future<void>.value();
    if (!_feedConfigured) {
      if (manual) _feedback('Обновления для этой сборки отключены');
      return Future<void>.value();
    }
    if (manual) {
      manualChecking = true;
      _dismissed = null;
      message = null;
    }
    final running = _running;
    if (running != null) {
      _notify();
      return running;
    }
    checking = true;
    _notify();
    final work = _check();
    _running = work;
    return work;
  }

  Future<void> _check() async {
    try {
      if (!_loaded) {
        preview = await _readChannel();
        _loaded = true;
      }
      if (_disposed) return;
      final result = await _lookup(preview, _offer);
      if (_disposed) return;
      if (result.latest != null) {
        _offer(result.latest!);
      } else if (result.failed == 0) {
        // A successful recheck may withdraw a previously advertised build.
        _available = null;
        _dismissed = null;
      }
      if (manualChecking && visibleUpdate == null) {
        if (result.failed > 0) {
          _feedback('Не удалось проверить все каналы', retry: true);
        } else if (result.valid == 0) {
          _feedback('На выбранном канале пока нет релизов');
        } else {
          _feedback('Установлена последняя версия');
        }
      }
    } catch (error) {
      await _logUpdate(error);
      if (!_disposed && manualChecking) {
        _feedback('Не удалось проверить обновления', retry: true);
      }
    } finally {
      _running = null;
      checking = false;
      manualChecking = false;
      _notify();
    }
  }

  void _offer(UpdateManifest manifest) {
    if (_disposed ||
        manifest.build <= installedBuild ||
        manifest.build <= (_available?.build ?? installedBuild) ||
        (manifest.channel != 'stable' &&
            !(manifest.channel == 'preview' && preview))) {
      return;
    }
    _available = manifest;
    message = null;
    _notify();
  }

  Future<void> changeChannel(bool value) async {
    if (_disposed || checking || installing || changingChannel) return;
    if (!_feedConfigured) {
      _feedback('Обновления для этой сборки отключены');
      return;
    }
    changingChannel = true;
    _notify();
    try {
      await _writeChannel(value);
      if (_disposed) return;
      preview = value;
      _loaded = true;
      _available = null;
      _dismissed = null;
    } catch (error) {
      await _logUpdate(error);
      if (!_disposed) _feedback('Не удалось сохранить канал обновлений');
      return;
    } finally {
      changingChannel = false;
      _notify();
    }
    await check(manual: true);
  }

  Future<void> openUpdate(BuildContext context) async {
    final manifest = visibleUpdate;
    if (_disposed || installing || changingChannel || manifest == null) return;
    installing = true;
    _notify();
    try {
      final reduce = MediaQuery.disableAnimationsOf(context);
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        barrierColor: Colors.black54,
        animationStyle: reduce
            ? AnimationStyle.noAnimation
            : const AnimationStyle(
                duration: Duration(milliseconds: 125),
                reverseDuration: Duration(milliseconds: 95),
              ),
        builder: (_) => _DownloadDialog(
          manifest: manifest,
          installed: installedBuild,
          canInstall: _canInstall(),
        ),
      );
    } finally {
      installing = false;
      _notify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _messageTimer?.cancel();
    super.dispose();
  }
}

class _DownloadDialog extends StatefulWidget {
  const _DownloadDialog({
    required this.manifest,
    required this.installed,
    required this.canInstall,
  });
  final UpdateManifest manifest;
  final int installed;
  final bool canInstall;
  @override
  State<_DownloadDialog> createState() => _DownloadDialogState();
}

class _DownloadDialogState extends State<_DownloadDialog> {
  _Step step = _Step.notes;
  int received = 0, total = -1;
  bool _closing = false;
  bool _helperStarted = false;
  HttpClient? _transfer, _checksumClient;
  String? problem;
  bool linkCopied = false;

  bool get busy => step != _Step.notes && problem == null;
  bool get canClose => !busy || step.index < _Step.saving.index;

  void _ensureActive() {
    if (_closing || !mounted) throw const _Stopped();
  }

  void _stage(_Step next) {
    _ensureActive();
    setState(() => step = next);
  }

  void _stop() {
    if (_closing) return;
    _closing = true;
    _checksumClient?.close(force: true);
    _transfer?.close(force: true);
  }

  Future<void> copyReleaseLink() async {
    await Clipboard.setData(
      ClipboardData(text: updateReleaseUri(widget.manifest.build).toString()),
    );
    if (mounted) setState(() => linkCopied = true);
  }

  void close() {
    if (!canClose || _closing) return;
    _stop();
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  Future<String> _get(Uri uri) async {
    for (var attempt = 0; ; attempt++) {
      _ensureActive();
      try {
        return await _getOnce(uri);
      } catch (_) {
        if (_closing || attempt >= 2) rethrow;
        await Future<void>.delayed(Duration(seconds: 2 * (attempt + 1)));
      }
    }
  }

  Future<String> _getOnce(Uri uri) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    _checksumClient = client;
    try {
      final request = await client.getUrl(uri);
      request.headers.set('User-Agent', 'Vector-Updater');
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      if (response.statusCode != 200) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      if (response.contentLength > 4096) {
        throw const FormatException('Checksum response too large');
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 20))) {
        if (bytes.length + chunk.length > 4096) {
          throw const FormatException('Checksum response too large');
        }
        bytes.addAll(chunk);
      }
      return utf8.decode(bytes);
    } finally {
      client.close(force: true);
      _checksumClient = null;
    }
  }

  Future<void> start() async {
    if (busy || _closing || _helperStarted || !widget.canInstall) return;
    setState(() {
      problem = null;
      received = 0;
      total = -1;
      step = _Step.checksum;
    });
    final client = _transfer = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    Directory? dir;
    File? cancel;
    bool helperLaunched = false;
    try {
      final n = widget.manifest.build;
      final name = widget.manifest.installerName;
      final uri = updateInstallerUri(n);
      final checksum = await _get(updateInstallerUri(n, checksum: true));
      _ensureActive();
      final digest = widget.manifest.verifyChecksum(checksum);
      _stage(_Step.download);
      dir = await Directory.systemTemp.createTemp('vector-update-');
      _ensureActive();
      final partial = File('${dir.path}${Platform.pathSeparator}$name.part');
      final request = await client.getUrl(uri);
      request.headers.set('User-Agent', 'Vector-Updater');
      final response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      const limit = 512 * 1024 * 1024;
      if (response.statusCode != 200 || response.contentLength > limit) {
        throw const HttpException('Invalid download');
      }
      _ensureActive();
      setState(() => total = response.contentLength);
      final sink = partial.openWrite();
      var bytes = 0;
      final clock = Stopwatch()..start();
      try {
        await for (final chunk in response.timeout(
          const Duration(seconds: 30),
        )) {
          _ensureActive();
          bytes += chunk.length;
          if (bytes > limit || total >= 0 && bytes > total) {
            throw const HttpException('Invalid download size');
          }
          sink.add(chunk);
          if (clock.elapsedMilliseconds >= 100) {
            clock.reset();
            setState(() => received = bytes);
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (bytes == 0 || (total >= 0 && bytes != total)) {
        throw const HttpException('Incomplete download');
      }
      _stage(_Step.verify);
      await verifyInstallerFile(partial, digest);
      _ensureActive();
      final verified = await partial.rename(
        dir.path + Platform.pathSeparator + name,
      );
      _stage(_Step.saving);
      final save = vectorSaveBeforeUpdate;
      if (save == null) {
        throw const FileSystemException('Workspace save unavailable');
      }
      await save();
      _stage(_Step.restart);
      final app = File(Platform.resolvedExecutable);
      final native = File(
        '${app.parent.path}${Platform.pathSeparator}VectorUpdater.exe',
      );
      final helper = await native.copy(
        '${dir.path}${Platform.pathSeparator}VectorUpdater.exe',
      );
      final ready = File('${dir.path}${Platform.pathSeparator}ready');
      cancel = File('${ready.path}.cancel');
      final log =
          '${_updateSettings().path}${Platform.pathSeparator}native-update.log';
      await _updateSettings().create(recursive: true);
      await _logUpdate('Starting native updater');
      await Process.start(helper.path, [
        '$pid',
        verified.path,
        ready.path,
        app.path,
        log,
        digest,
      ], mode: ProcessStartMode.detached);
      helperLaunched = true;
      _helperStarted = true;
      final deadline = DateTime.now().add(const Duration(seconds: 20));
      while (!await ready.exists()) {
        if (DateTime.now().isAfter(deadline)) {
          throw const FileSystemException(
            'Installer helper did not acknowledge startup',
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      await _logUpdate('Helper ready; closing application');
      exit(0);
    } catch (error) {
      if (!_closing && error is! _Stopped) await _logUpdate(error);
      if (helperLaunched) {
        try {
          await cancel?.writeAsString('cancel', flush: true);
        } catch (_) {}
        _helperStarted = false;
      }
      if (dir != null && !helperLaunched) {
        try {
          await dir.delete(recursive: true);
        } catch (_) {}
      }
      if (mounted && !_closing) {
        setState(() {
          problem = switch (step) {
            _Step.checksum when error is FormatException => 'Контрольная сумма или имя файла не совпадают с данными выпуска. Файл не загружен.',
            _Step.checksum => 'Не удалось получить контрольную сумму. Проверьте подключение и повторите попытку.',
            _Step.download => 'Не удалось полностью скачать файл. Проверьте подключение и свободное место.',
            _Step.verify when error is FormatException => 'SHA-256 файла не совпадает с контрольной суммой. Установщик не запущен.',
            _Step.verify =>
              'Не удалось подтвердить SHA-256 файла. Установщик не запущен.',
            _Step.saving => 'Не удалось сохранить рабочее пространство. Проверьте данные перед повтором.',
            _Step.restart when _helperStarted => 'Помощник не подтвердил запуск. Оставьте Вектор открытым и проверьте журнал обновления.',
            _ =>
              'Не удалось запустить установщик. Проверьте журнал обновления.',
          };
        });
      }
    } finally {
      client.close(force: true);
      _transfer = null;
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): close},
      child: _panel(context),
    ),
  );
}

class _Stopped implements Exception {
  const _Stopped();
}
