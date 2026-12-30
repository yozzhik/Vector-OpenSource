import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/app/working_tabs.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/stage_dependencies.dart';
import 'package:vector/features/projects/projects.dart' show createProject;
import 'package:vector/main.dart';

const a = (projectId: 'p', stageId: 'a');
const b = (projectId: 'p', stageId: 'b');
const c = (projectId: 'p', stageId: 'c');
const other = (projectId: 'q', stageId: 'a');

void seed(JsonObject data) {
  data['projects'] = <JsonObject>[
    for (final id in ['p', 'q'])
      createProject(title: 'Студия', color: '#f2a66c', stages: true)..addAll({
        'id': id,
        'stages': <JsonObject>[
          {'id': 'a', 'title': 'Подготовка'},
          {'id': 'b', 'title': 'Запись', 'custom': 17},
          {'id': 'c', 'title': 'Монтаж'},
        ],
      }),
  ];
  data['tasks'] = <JsonObject>[
    for (final id in ['p', 'q'])
      for (final stage in ['a', 'b', 'c'])
        {
          'id': '$id$stage',
          'title': 'Задача $id$stage',
          'projectId': id,
          'stageId': stage,
          'order': 1,
          'status': 'todo',
          'assignee': id == 'p' ? 'me' : 'other',
        },
  ];
}

class _Store extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  @override
  final JsonObject localTabs = {};
  @override
  Stream<void> get changes => const Stream.empty();
  @override
  Future<void> saveTabs() async {}
  bool fail = false;
  @override
  Future<void> save() async {
    if (fail) throw StateError('disk');
  }

  String get space => document.data['activeWs'] as String;
  WorkingTabs get session =>
      WorkingTabs(saved: localTabs[space], index: RouteIndex(document.data));
}

void Function() link(
  JsonObject data,
  StageRef from,
  StageRef? previous, {
  int? index,
}) => editStageDependency(
  data,
  spaceId: data['activeWs'] as String,
  snapshot: StageDependencies(data, from),
  target: previous,
  index: index,
);

void main() {
  late _Store store;
  late JsonObject data, stage;
  StageDependencies graph(StageRef ref) => StageDependencies(data, ref);
  setUp(() {
    store = _Store();
    data = store.document.data;
    seed(data);
    stage = data['projects'][0]['stages'][1] as JsonObject;
  });

  test('A → B → C rejects self, duplicate, direct and indirect cycles even across projects', () {
    link(data, b, a);
    link(data, c, b);
    for (final (from, to, reason) in [
      (a, a, 'Нельзя выбрать сам этап'),
      (b, a, 'Уже добавлен'),
      (a, b, 'Возникнет цикл'),
      (a, c, 'Возникнет цикл'),
    ]) {
      expect(graph(from).rejection(to), reason);
      expect(() => link(data, from, to), throwsStateError);
    }
    link(data, other, c);
    expect(() => link(data, a, other), throwsStateError);
    expect(() => link(data, b, other, index: 0), throwsStateError);
    expect(graph(b).waits.single.target, a);
    expect(stage.containsKey('parentId'), false);
    expect(stage['custom'], 17);
  });
  test('all predecessors must be ready, reopening propagates and never edits a task', () {
    link(data, b, a);
    link(data, b, other);
    link(data, c, b);
    final tasks = data['tasks'] as List;
    tasks[1]['status'] = 'done';
    tasks[0]['status'] = 'done';
    expect(graph(b).waits.map((w) => w.ready), [true, false]);
    expect(graph(c).waits.single.detail, 'Ждёт свои этапы');
    tasks[3]['status'] = 'done';
    expect(graph(c).waits.single.ready, true);
    tasks[0]['status'] = 'todo';
    expect(graph(c).waits.single.ready, false);
    tasks.removeAt(0);
    expect(graph(b).waits.first.detail, 'Нет задач');
    link(data, b, null, index: 0);
    expect(graph(c).waits.single.ready, true);
    expect(tasks[0]['status'], 'done');
    expect(tasks[1]['status'], 'todo');
  });
  test(
    'malformed, missing, duplicate and cyclic imports need explicit repair',
    () {
      final record = <String, dynamic>{'projectId': 'p', 'stageId': 'a'};
      final missing = <String, dynamic>{
        'projectId': 'gone',
        'stageId': 'a',
        'raw': 17,
      };
      stage['predecessors'] = <dynamic>[record, record, missing, 123];
      expect(graph(b).waits.map((w) => w.detail), [
        'Выполнено 0 из 1',
        'Повторная связь',
        'Этап удалён или недоступен',
        'Повреждённая ссылка',
      ]);
      link(data, b, other, index: 1);
      expect(stage['predecessors'][2], same(missing));
      expect(stage['predecessors'][3], 123);
      data['projects'][0]['stages'][0]['predecessors'] = [
        <String, dynamic>{'projectId': 'p', 'stageId': 'b'},
      ];
      expect(graph(b).waits.first.detail, 'Циклическая связь');
      data['projects'][0]['stages'][0].remove('predecessors');
      stage['predecessors'] = record;
      data['tasks'][0]['status'] = 'done';
      data['tasks'][1]['status'] = 'done';
      link(data, c, b);
      expect(graph(c).waits.single.ready, false);
      expect(() => link(data, b, other), throwsStateError);
      final undo = link(data, b, a, index: 0);
      expect(graph(c).waits.single.ready, true);
      undo();
      expect(stage['predecessors'], same(record));
      expect(graph(b).waits.single.target, isNull);
    },
  );
  test('revalidate space, live graph, stale indices and ambiguous IDs before committing', () {
    final original = graph(b);
    expect(
      () => editStageDependency(
        data,
        spaceId: 'elsewhere',
        snapshot: original,
        target: a,
      ),
      throwsStateError,
    );
    final undo = link(data, b, a);
    expect(
      () => editStageDependency(
        data,
        spaceId: store.space,
        snapshot: original,
        target: c,
      ),
      throwsStateError,
    );
    final before = graph(b);
    stage['predecessors'][0]['projectId'] = 'q';
    expect(
      () => editStageDependency(
        data,
        spaceId: store.space,
        snapshot: before,
        index: 0,
      ),
      throwsStateError,
    );
    link(data, b, null, index: 0);
    undo();
    expect(stage['predecessors'], isEmpty);
    final outdated = graph(b);
    link(data, a, b);
    expect(
      () => editStageDependency(
        data,
        spaceId: store.space,
        snapshot: outdated,
        target: a,
      ),
      throwsStateError,
    );
    data['projects'][1]['stages'].add(<String, dynamic>{
      'id': 'a',
      'title': 'Дубль',
    });
    expect(() => link(data, b, other), throwsStateError);
  });

  test('legacy workspace, restart, switch and two imports keep exact refs and orphan data', () async {
    final folder = await Directory.systemTemp.createTemp('vector-links-');
    final external = await Directory.systemTemp.createTemp('vector-export-');
    addTearDown(() => external.delete(recursive: true));
    final backup = File.fromUri(external.uri.resolve('deps.json'));
    var disk = await WorkspaceStore.open(folder);
    try {
      seed(disk.document.data);
      final space = disk.document.data['activeWs'] as String;
      final d = disk.document.data;
      expect(StageDependencies(d, b).waits, isEmpty);
      link(d, b, a);
      link(d, b, other);
      d['projects'][0]['stages'].removeAt(0);
      await disk.save();
      await disk.selectSpace('second', createName: 'Второе');
      expect(StageDependencies(disk.document.data, b).available(b), false);
      await disk.selectSpace(space);
      await disk.exportFile(backup);
      await disk.close();
      disk = await WorkspaceStore.open(folder);
      void check() {
        final current = disk.document.data;
        final waits = StageDependencies(current, b).waits;
        expect(waits.first.target, isNull);
        expect(waits.first.title, 'p / a');
        expect(waits.last.target, other);
        expect(current['projects'][0]['stages'][0]['custom'], 17);
        expect(
          current['projects'][0]['stages'][1].containsKey('predecessors'),
          false,
        );
      }

      check();
      await disk.importFile(backup);
      await disk.importFile(backup);
      check();
    } finally {
      await disk.close();
      await folder.delete(recursive: true);
    }
  });

  Future<void> mount(
    WidgetTester t, {
    bool narrow = false,
    bool reuse = false,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = narrow ? const Size(800, 650) : const Size(1440, 900);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final tabs = WorkingTabs()..visit(stageRoute('p', 'b'));
    if (reuse) tabs.visit(stageRoute('p', 'a'), background: true);
    store.localTabs[store.space] = tabs.encode();
    await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f);
    await t.pumpAndSettle();
  }

  final button = find.byKey(const ValueKey('stage-dependencies'));
  final blocked = find.textContaining('Заблокирован');
  Finder choice(StageRef r) => find.byKey(ValueKey(r));
  testWidgets(
    'stage → blocker in existing tab → complete → back → reopen updates readiness',
    (t) async {
      link(data, c, b);
      await mount(t, reuse: true);
      await tap(t, button);
      expect(find.text('Нельзя выбрать сам этап'), findsOneWidget);
      expect(find.text('Возникнет цикл'), findsOneWidget);
      await tap(t, choice(c));
      expect(graph(b).waits, isEmpty);
      await tap(t, choice(a));
      expect(blocked, findsOneWidget);
      await tap(t, blocked);
      expect(store.session.active.route, stageRoute('p', 'a'));
      expect(store.session.tabs, hasLength(2));
      await tap(t, find.byTooltip('Завершить задачу'));
      await tap(t, find.byTooltip('Назад'));
      expect(find.text('Все предшественники выполнены'), findsOneWidget);
      await tap(t, find.byTooltip('Вперёд'));
      await tap(t, find.text('Выполнено  1'));
      await tap(t, find.byTooltip('Вернуть в работу'));
      await tap(t, find.byTooltip('Назад'));
      expect(blocked, findsOneWidget);
      expect(data['tasks'][1]['status'], 'todo');
    },
  );
  testWidgets(
    '800px picker disambiguates names, navigates across projects, replaces and removes',
    (t) async {
      await mount(t, narrow: true);
      await tap(t, button);
      final input = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextField),
      );
      await t.enterText(input, 'Подготовка');
      await t.pumpAndSettle();
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(graph(b).waits, isEmpty);
      expect(find.text('Студия · p'), findsOneWidget);
      expect(find.text('Студия · q'), findsOneWidget);
      await tap(t, choice(a));
      await tap(t, button);
      await tap(t, choice(other));
      await tap(t, button);
      await tap(t, find.byKey(const ValueKey('predecessor-1')));
      expect(store.session.active.route, stageRoute('q', 'a'));
      await tap(t, find.byTooltip('Назад'));
      await tap(t, button);
      await tap(t, find.byTooltip('Заменить связь').first);
      await tap(t, choice(c));
      expect(graph(b).waits.map((w) => w.target), [c, other]);
      await tap(t, button);
      await tap(t, find.byTooltip('Снять связь').first);
      expect(graph(b).waits.single.target, other);
      expect(data['tasks'][3]['status'], 'todo');
      await tap(t, button);
      await tap(t, find.byTooltip('Снять связь'));
      expect(blocked, findsNothing);
    },
  );
  testWidgets('unresolved links open repair UI, failed save rolls back', (
    t,
  ) async {
    stage['predecessors'] = ['broken'];
    store.fail = true;
    await mount(t, narrow: true);
    await tap(t, blocked);
    await tap(t, find.byTooltip('Заменить связь'));
    await tap(t, choice(a));
    expect(stage['predecessors'], ['broken']);
    expect(find.textContaining('Не удалось сохранить проект'), findsOneWidget);
    expect(blocked, findsOneWidget);
  });
}
