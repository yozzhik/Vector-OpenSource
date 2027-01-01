import 'dart:convert';
import 'dart:io';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/core/updates/updates.dart' show vectorSaveBeforeUpdate;
import 'package:vector/data/note_history.dart';
import 'package:vector/domain/attachments.dart';
import 'package:vector/domain/note_links.dart';
import 'package:vector/features/notes/lab_files.dart';
import 'package:vector/features/notes/project_notes.dart';
import 'package:vector/features/notes/note_preview.dart';
import 'package:vector/features/projects/projects.dart' show createProject;

import 'support/workspace_probe.dart';

// Only replace the system chooser. The app reads real, isolated local files.
class _Chooser extends FileSelectorPlatform {
  _Chooser(this.inputs);
  final List<XFile> inputs;
  String? destination;
  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async => destination == null ? null : FileSaveLocation(destination!);
  @override
  Future<List<XFile>> openFiles({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => inputs;
}

void main() => windowsFocusTests('Studio attachment history', (p) async {
  final t = p.t, mode = p.mode, store = p.store, data = store.document.data;
  final dir = store.directory;
  const name = 'Партия.txt', plan = '[[note:studio:plan|план репетиции]]';
  const firstText =
      'Запись концерта\nСверить $plan.\nДо правки нужны обе партии.';
  const editText =
      'Запись концерта\nСверить $plan.\nПосле правки оставить только скрипку.';
  final source = <String, dynamic>{
    'id': 'doc',
    'title': 'Партитура концерта',
    'body': 'Запись концерта',
    'updated': 100,
  };
  final target = <String, dynamic>{
    'id': 'plan',
    'title': 'План репетиции',
    'body': 'Сцена 2',
    'updated': 90,
  };
  final project =
      createProject(title: 'Студия', color: '#f2a66c', stages: false)
        ..['id'] = 'studio'
        ..['notes'] = [source, target]
        ..['attachments'] = <Map<String, dynamic>>[];
  data['projects'] = [project];
  store.localTabs[data['activeWs']] = <String, dynamic>{
    'active': 0,
    'tabs': [
      {
        'position': 0,
        'history': [
          {'page': 'note', 'id': 'studio/doc'},
        ],
      },
    ],
    'appearance': {'scale': p.narrow ? 150 : 100},
  };
  final files = project['attachments'] as List;
  final originals = <File>[];
  for (int i = 1; i <= 2; i++) {
    final f = File.fromUri(dir.uri.resolve('input$i/$name'));
    await f.parent.create(recursive: true);
    await f.writeAsBytes(List.filled(i * 262144, 64 + i));
    originals.add(f);
  }
  final system = FileSelectorPlatform.instance;
  final chooser = _Chooser([for (final f in originals) XFile(f.path)]);
  FileSelectorPlatform.instance = chooser;
  addTearDown(() => FileSelectorPlatform.instance = system);
  final body = p.key('note-body-input');
  final lab = find.byType(ProjectNotes);
  bool present(Finder f) => f.evaluate().isNotEmpty;
  Future<void> wait(bool Function() check, String title) async {
    for (int i = 0; i < 320 && !check(); i++) {
      await t.pump(const Duration(milliseconds: 8));
    }
    expect(check(), isTrue, reason: title);
  }

  Future<void> history() async {
    await t.sendKeyDownEvent(
      LogicalKeyboardKey.controlLeft,
      physicalKey: PhysicalKeyboardKey.controlLeft,
    );
    await t.sendKeyDownEvent(
      LogicalKeyboardKey.shiftLeft,
      physicalKey: PhysicalKeyboardKey.shiftLeft,
    );
    await t.sendKeyEvent(
      LogicalKeyboardKey.keyH,
      physicalKey: PhysicalKeyboardKey.keyH,
    );
    await t.sendKeyUpEvent(
      LogicalKeyboardKey.shiftLeft,
      physicalKey: PhysicalKeyboardKey.shiftLeft,
    );
    await t.sendKeyUpEvent(
      LogicalKeyboardKey.controlLeft,
      physicalKey: PhysicalKeyboardKey.controlLeft,
    );
    await t.pumpAndSettle();
  }

  Future<void> done() async {
    await p.combo(LogicalKeyboardKey.keyE);
    await wait(() => !present(body), 'finished');
    await t.pumpAndSettle();
  }

  await p.start();
  expect(lab, findsOneWidget);
  expect(t.widget<ProjectNotes>(lab).current, same(source));
  await p.shot('start');
  final disk = File.fromUri(dir.uri.resolve('workspace.json'));
  final initial = await disk.length();
  await p.combo(LogicalKeyboardKey.keyE);
  await wait(() => present(body), 'editor');
  await t.enterText(body, firstText);
  await t.pumpAndSettle();
  await p.shot('choose');
  if (p.narrow) {
    await p.tap(find.byTooltip('Прикрепить к заметке · Ctrl+Shift+U'));
  } else {
    await t.sendKeyDownEvent(
      LogicalKeyboardKey.controlLeft,
      physicalKey: PhysicalKeyboardKey.controlLeft,
    );
    await t.sendKeyDownEvent(
      LogicalKeyboardKey.shiftLeft,
      physicalKey: PhysicalKeyboardKey.shiftLeft,
    );
    await t.sendKeyEvent(
      LogicalKeyboardKey.keyU,
      physicalKey: PhysicalKeyboardKey.keyU,
    );
    await t.sendKeyUpEvent(
      LogicalKeyboardKey.shiftLeft,
      physicalKey: PhysicalKeyboardKey.shiftLeft,
    );
    await t.sendKeyUpEvent(
      LogicalKeyboardKey.controlLeft,
      physicalKey: PhysicalKeyboardKey.controlLeft,
    );
  }
  await wait(
    () => files.length == 2 && present(find.text('Сохранено')),
    'attachment write',
  );
  await t.pumpAndSettle();
  expect(files.map((f) => f['name']), [name, 'Партия (2).txt']);
  expect(p.focused(body), isTrue);
  final original = p.field(body).controller!.text;
  expect(original, contains(files.first['id']));
  expect(original, contains(files.last['id']));
  await p.shot('attached');
  await done();
  expect(source['body'], original);
  await p.shot('read');
  await p.tap(find.text('Файлы').first);
  await p.shot('files');
  await p.tap(find.text('Материалы').first);
  final attached = await disk.length();
  final copy = File.fromUri(dir.uri.resolve('copy.txt'));
  await saveAttachmentToDisk(files.first, pickPath: (_) async => copy.path);
  try {
    await saveAttachmentToDisk(files.last, pickPath: (_) async => copy.path);
  } on FormatException {
    debugPrint('COPY blocked');
  }
  expect((await copy.readAsBytes()).first, 65);
  debugPrint(
    'COPY $mode firstPreserved=${(await copy.readAsBytes()).first == 65}',
  );
  await p.combo(LogicalKeyboardKey.keyE);
  await wait(() => present(body), 'editor');
  final changed =
      '$editText\n${original.split('\n').firstWhere((s) => s.contains(files.first['id']))}';
  await t.enterText(body, changed);
  await done();
  expect(source['body'], changed);
  final edited = await disk.length();
  await p.shot('changed');
  await history();
  expect(find.text('История версий'), findsOneWidget);
  expect(find.text('Вернётся ссылка'), findsOneWidget);
  expect(find.textContaining('Партия (2).txt · 512'), findsOneWidget);
  await p.shot('history');
  final watch = Stopwatch()..start();
  await t.tap(find.text('Восстановить'));
  await wait(
    () => source['body'] == original && !present(find.text('История версий')),
    'restore',
  );
  await wait(() => present(body) && p.focused(body), 'resume');
  final ready = watch.elapsedMicroseconds;
  await t.pumpAndSettle();
  debugPrint('EDITOR $mode ready=$ready settled=${watch.elapsedMicroseconds}');
  expect(p.field(body).controller!.text, original);
  expect(
    p.field(body).controller!.selection.extentOffset,
    original.indexOf('До правки'),
  );
  expect(NoteHistory.entries(source).first.body, changed);
  await p.shot('restored');
  await p.shot('undo');
  if (p.narrow) {
    await p.tap(find.text('Отменить · Ctrl+Z'));
  } else {
    await t.sendKeyDownEvent(
      LogicalKeyboardKey.controlLeft,
      physicalKey: PhysicalKeyboardKey.controlLeft,
    );
    await t.sendKeyEvent(
      LogicalKeyboardKey.keyZ,
      physicalKey: PhysicalKeyboardKey.keyZ,
    );
    await t.sendKeyUpEvent(
      LogicalKeyboardKey.controlLeft,
      physicalKey: PhysicalKeyboardKey.controlLeft,
    );
  }
  await wait(() => source['body'] == changed, 'undo');
  await t.pumpAndSettle();
  await wait(() => !present(find.text('Отменить · Ctrl+Z')), 'undo saved');
  expect(p.field(body).controller!.text, changed);
  await done();
  await p.shot('current');
  await vectorSaveBeforeUpdate!();
  final undo = await disk.length();
  final raw = jsonEncode(source[NoteHistory.field]);
  expect(raw, isNot(contains('base64,')));
  debugPrint(
    'SIZE $mode initial=$initial attached=$attached edited=$edited undo=$undo history=${utf8.encode(raw).length} entries=${NoteHistory.entries(source).length}',
  );
  await p.restart(diaryClock: DateTime.now);
  final project2 =
      p.store.document.data['projects'].first as Map<String, dynamic>;
  final doc = project2['notes'].first;
  expect(doc['body'], changed);
  expect(project2['attachments'], hasLength(2));
  expect(
    NoteLinks([project2]).resolve(project2, 'note:studio:plan')?.note['title'],
    'План репетиции',
  );
  for (int i = 0; i < 2; i++) {
    final bytes = attachmentBytes(project2['attachments'][i]);
    expect(bytes.length, 262144 * (i + 1));
    expect(bytes.every((v) => v == 65 + i), isTrue);
    expect(
      (await originals[i].readAsBytes()).every((v) => v == 65 + i),
      isTrue,
    );
    expect(await originals[i].length(), bytes.length);
  }
  await p.shot('restart');
  // Reopen via the real context menu. Never use a saved external path.
  if (p.narrow) await p.tap(find.byTooltip('Показать дерево'));
  final row = find.byKey(const ValueKey('note:doc'));
  await t.tap(row, buttons: 2, kind: PointerDeviceKind.mouse);
  await t.pumpAndSettle();
  await p.shot('menu');
  await p.tap(find.text('История версий'));
  expect(find.text('Восстановить'), findsOneWidget);
  await t.sendKeyEvent(
    LogicalKeyboardKey.arrowDown,
    physicalKey: PhysicalKeyboardKey.arrowDown,
  );
  await t.pumpAndSettle();
  expect(find.textContaining('Уйдёт ссылка'), findsWidgets);
  await t.sendKeyEvent(
    LogicalKeyboardKey.arrowUp,
    physicalKey: PhysicalKeyboardKey.arrowUp,
  );
  await t.pumpAndSettle();
  await p.tap(find.text('Весь текст'));
  expect(find.byType(SelectableText), findsWidgets);
  await p.esc();
  if (p.narrow) await p.esc();
  expect(doc['body'], changed);
  final previous = jsonEncode(doc[NoteHistory.field]);
  final blocked = Directory.fromUri(dir.uri.resolve('workspace.json.tmp'));
  Future<void> denyWrite(Future<void> Function() action, String message) async {
    await blocked.create();
    try {
      await action();
      await wait(() => present(find.textContaining(message)), message);
      await t.pumpAndSettle();
    } finally {
      await blocked.delete();
    }
  }

  await history();
  await denyWrite(() async {
    await t.tap(find.text('Восстановить'));
  }, 'Не удалось восстановить');
  expect(doc['body'], changed);
  expect(jsonEncode(doc[NoteHistory.field]), previous);
  await p.shot('failure');
  for (int i = 0; i < 5; i++) {
    await history();
    final timer = Stopwatch()..start();
    await p.chord(LogicalKeyboardKey.enter);
    await wait(
      () =>
          present(body) &&
          p.focused(body) &&
          !present(find.text('История версий')),
      'keyboard restore',
    );
    final active = timer.elapsedMicroseconds;
    await t.pumpAndSettle();
    debugPrint(
      'RETURN $mode i=$i ready=$active settled=${timer.elapsedMicroseconds}',
    );
    expect(doc['body'], original);
    expect(p.field(body).controller!.text, original);
    if (i == 0) {
      await denyWrite(() async {
        await t.tap(find.text('Отменить · Ctrl+Z'));
      }, 'Ошибка отмены');
      expect(doc['body'], original);
      expect(p.field(body).controller!.text, original);
      expect(NoteHistory.entries(doc).first.body, changed);
    }
    await p.tap(find.text('Отменить · Ctrl+Z'));
    await wait(() => !present(find.text('Отменить · Ctrl+Z')), 'undo retry');
    expect(doc['body'], changed);
    expect(jsonEncode(doc[NoteHistory.field]), previous);
    await done();
  }
  await p.combo(LogicalKeyboardKey.keyE);
  await wait(() => present(body), 'source for failure');
  await denyWrite(() async {
    await t.tap(find.byTooltip('Прикрепить к заметке · Ctrl+Shift+U'));
  }, 'Ошибка сохранения');
  expect(find.byType(SnackBar), findsNothing);
  expect(doc['body'], changed);
  expect(p.field(body).controller!.text, changed);
  expect(project2['attachments'], hasLength(2));
  expect(jsonEncode(doc[NoteHistory.field]), previous);
  await done();
  debugPrint(
    'CHECK $mode menu=true restoreRollback=true undoRollback=true attachRollback=true',
  );
  // Read links through the normal reader. The save destination is isolated.
  await history();
  await p.tap(find.text('Восстановить'));
  await wait(() => present(body) && p.focused(body), 'verify restored links');
  await done();
  final copies = await Directory.systemTemp.createTemp('vector-file-outputs-');
  addTearDown(() => copies.delete(recursive: true));
  for (final (i, label) in [name, 'Партия (2).txt'].indexed) {
    final copy = File.fromUri(copies.uri.resolve('copy$i.txt'));
    chooser.destination = copy.path;
    await p.tap(
      find.descendant(of: find.byType(NotePreview), matching: find.text(label)),
    );
    await wait(copy.existsSync, 'saved attachment');
    final bytes = await copy.readAsBytes();
    expect(bytes.length, 262144 * (i + 1));
    expect(bytes.every((v) => v == i + 65), isTrue);
  }
  await p.tap(
    find.descendant(
      of: find.byType(NotePreview),
      matching: find.text('план репетиции'),
    ),
  );
  await wait(
    () => t.widget<ProjectNotes>(lab).current?['id'] == 'plan',
    'restored note link',
  );
  await p.combo(LogicalKeyboardKey.keyB, shift: true);
  await t.sendKeyEvent(
    LogicalKeyboardKey.enter,
    physicalKey: PhysicalKeyboardKey.enter,
  );
  await t.pumpAndSettle();
  await wait(
    () => t.widget<ProjectNotes>(lab).current?['id'] == 'doc',
    'backlink',
  );
  await history();
  await p.tap(find.text('Восстановить'));
  await wait(() => present(body) && p.focused(body), 'back to changed');
  await done();
  debugPrint('CHECK $mode copies=2 noteLink=true backlink=true');
  // Simulate a missing attachment in the isolated reloaded catalog.
  project2['attachments'].removeLast();
  await p.store.save();
  await p.restart(diaryClock: DateTime.now);
  await history();
  await wait(
    () => present(find.text('Файл недоступен')),
    'missing link warning',
  );
  await p.shot('missing');
  await p.tap(find.text('Восстановить'));
  await wait(() => present(body) && p.focused(body), 'restore as text only');
  await done();
  expect(find.textContaining('файл недоступен'), findsOneWidget);
  await p.shot('noFile');
  expect(p.store.document.data['projects'].first['attachments'], hasLength(1));
});
