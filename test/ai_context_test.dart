import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/app/app_page.dart';
import 'package:vector/app/working_tabs.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/ai_context.dart';
import 'package:vector/features/ai/ai_page.dart';
import 'package:vector/features/ai/local_model.dart';

class _Local implements LocalModel {
  final response = Completer<String>();
  DemoRequest? sent;
  @override
  Future<List<String>> models() async => ['TestModel'];
  @override
  Future<String> ask(String model, DemoRequest Function() review) {
    sent = review();
    return response.future;
  }

  @override
  void close() {}
}

VectorDocument fixture() => VectorDocument.decode(
  jsonEncode({
    'activeWs': 'one',
    'workspaces': [
      {'id': 'one'},
      {
        'id': 'two',
        'data': {
          'projects': [
            {'id': 'q', 'title': 'HIDDEN'},
          ],
        },
      },
    ],
    'members': [
      {'id': 'me', 'name': 'Я'},
    ],
    'projects': [
      {
        'id': 'p',
        'title': 'Макет',
        'members': ['me'],
        'desc': 'HIDDEN',
        'labFolders': [
          {'id': 'a', 'parentId': 'b'},
          {'id': 'b', 'hidden': true},
        ],
        'notes': [
          {'id': 'same', 'title': 'Поля', 'body': 'HIDDEN'},
          {'id': 'n2', 'folderId': 'a', 'title': 'HIDDEN'},
          {'id': 'n3', 'medical': true, 'title': 'HIDDEN'},
          {'id': 'n4', 'workspaceId': 'two', 'title': 'HIDDEN'},
        ],
        'stages': [
          {'id': 's', 'closed': true},
        ],
        'attachments': [
          {'id': 'file', 'title': 'HIDDEN'},
        ],
      },
      {
        'id': 'closed',
        'title': 'HIDDEN',
        'closed': true,
        'members': ['me'],
      },
      {
        'id': 'child',
        'title': 'HIDDEN',
        'parentId': 'closed',
        'members': ['me'],
      },
      {
        'id': 'foreign',
        'title': 'HIDDEN',
        'members': ['someone'],
      },
      {
        'id': 'q',
        'title': 'HIDDEN',
        'workspaceId': 'two',
        'members': ['me'],
      },
      {
        'id': 'other',
        'title': 'HIDDEN',
        'members': ['me'],
        'type': 'health',
      },
    ],
    'tasks': [
      {
        'id': 'same',
        'title': 'Верстка',
        'projectId': 'p',
        'status': 'doing',
        'note': 'HIDDEN',
      },
      for (final project in ['foreign', 'other', 'q', 'child', 'closed'])
        {
          'id': project,
          'title': 'HIDDEN',
          'projectId': project,
          'status': 'todo',
        },
      for (final extra in [
        {'id': 'x', 'private': true},
        {'id': 'from'},
        {'id': 'y', 'stageId': 's'},
        {'id': 'z', 'ownerId': 'other'},
        {'id': 'dup'},
        {'id': 'dup', 'hidden': true},
      ])
        {...extra, 'projectId': 'p', 'status': 'todo', 'title': 'HIDDEN'},
    ],
    'ideaTaskIds': ['from'],
    'diaryNotes': [
      {'title': 'HIDDEN', 'body': 'HIDDEN'},
    ],
    'chat': [
      {'title': 'HIDDEN'},
    ],
  }),
);

class _Store extends Fake implements WorkspaceStore {
  @override
  VectorDocument document = fixture();
  final updates = StreamController<void>.broadcast();
  @override
  Stream<void> get changes => updates.stream;
}

void main() {
  testWidgets('Compact review keeps a long plan and submit in reach', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(460, 410);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final store = _Store();
    addTearDown(store.updates.close);
    for (var i = 1; i < 10; i++) {
      store.document.data['tasks'].add(<String, dynamic>{
        'id': 'new$i',
        'projectId': 'p',
        'title': 'Задача $i',
        'status': 'todo',
      });
    }
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AiPage(store: store, projectId: 'p'),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ai-request')));
    await t.pumpAndSettle();
    await t.tap(find.text('Собрать план проекта'));
    await t.pumpAndSettle();
    expect(find.text('Проверить локально').hitTestable(), findsOneWidget);
    await t.tap(find.text('Проверить материалы · 10'));
    await t.pumpAndSettle();
    expect(find.text('Задача 9'), findsOneWidget);
    await t.tap(find.text('Свернуть список'));
    await t.pumpAndSettle();
    expect(find.text('Проверить локально').hitTestable(), findsOneWidget);
  });
  test('AI sidebar and existing tabs suppress revoked captions', () {
    final data = fixture().data;
    expect(contextProjects(data).keys, ['p']);
    final safe = contextCaptions(data);
    expect(jsonEncode(safe), isNot(contains('HIDDEN')));
    final index = RouteIndex({'projects': safe, 'customTabs': []});
    expect(index.title(noteRoute('p', 'same')), 'Поля');
    expect(index.title(noteRoute('p', 'n2')), 'Заметка');
    expect(index.title((page: AppPage.project, id: 'foreign')), 'Проект');
    data['projects'][0]['members'] = [];
    expect(contextCaptions(data), isEmpty);
  });
  test(
    'Only explicit project titles and task status, no linked or private data',
    () {
      final doc = fixture(), before = doc.encode();
      final choices = contextChoices(doc.data);
      expect(choices.values.map((e) => e.title), ['Макет', 'Верстка', 'Поля']);
      choices.removeWhere((k, v) => k.kind == ContextKind.project);
      final result = checkContext(
        doc.data,
        'one',
        choices,
        'Тест',
        adapter: (request) {
          expect(request.context, [
            (kind: ContextKind.task, title: 'Верстка', status: 'В работе'),
            (kind: ContextKind.note, title: 'Поля', status: null),
          ]);
          expect(request.toString(), isNot(contains('HIDDEN')));
          expect(() => request.context.clear(), throwsUnsupportedError);
          return localCheck(request);
        },
      );
      expect(result, (items: 2, characters: 4));
      expect(doc.encode(), before);
    },
  );
  test(
    'Revocation or version change rejects the entire selection before adapter',
    () {
      for (final mutate in <void Function(JsonObject)>[
        (d) => d['projects'][0]['members'] = [],
        (d) => d['projects'][0]['hidden'] = true,
        (d) => d['projects'][0]['notes'][0]['title'] = 'Переименовано',
        (d) => d['tasks'][0]['status'] = 'done',
        (d) => d['activeWs'] = 'two',
        (d) => d['workspaces'][0]['archived'] = true,
        (d) => d['projects'].add({
          'id': 'p',
          'members': ['other'],
        }),
        (d) => d['tasks'].removeAt(0),
        (d) => d['members'].clear(),
      ]) {
        final data = fixture().data;
        final chosen = contextChoices(data);
        mutate(data);
        expect(
          () => checkContext(
            data,
            'one',
            chosen,
            '? ',
            adapter: (_) => fail('called'),
          ),
          throwsStateError,
        );
      }
    },
  );
  testWidgets(
    'Project assistant limits materials and prepares a plan without sending',
    (t) async {
      final store = _Store();
      addTearDown(store.updates.close);
      final api = _Local();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AiPage(store: store, projectId: 'p', create: () => api),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Собрать план проекта'));
      await t.pumpAndSettle();
      expect(find.text('Верстка'), findsNWidgets(2));
      expect(find.textContaining('Составь короткий план'), findsOneWidget);
      expect(api.sent, isNull);
      store.document.data['projects'][0]['members'] = [];
      store.updates.add(null);
      await t.pumpAndSettle();
      expect(find.text('Материалы проекта недоступны'), findsOneWidget);
    },
  );
  test('AI is a separate reusable tab and only its route is saved', () {
    final tabs = WorkingTabs();
    final initial = tabs.tabs.length;
    for (var i = 0; i < 2; i++) {
      tabs.visit((page: AppPage.ai, id: null));
    }
    expect(tabs.tabs.length, initial + 1);
    final copy = WorkingTabs(
      saved: tabs.encode(),
      index: RouteIndex(fixture().data),
    );
    expect(copy.active.route.page, AppPage.ai);
  });
  Future<_Store> open(
    WidgetTester t, {
    LocalModel Function() create = Ollama.new,
    DemoAdapter adapter = localCheck,
  }) async {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final store = _Store();
    addTearDown(store.updates.close);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AiPage(store: store, adapter: adapter, create: create),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('HIDDEN'), findsNothing);
    await t.tap(find.text('Поля'));
    await t.enterText(find.byType(TextField).last, 'Что дальше?');
    await t.pumpAndSettle();
    return store;
  }

  for (final revoked in [true, false]) {
    testWidgets(
      'Ollama explicit send, project plan and access revoked=$revoked',
      (t) async {
        final api = _Local();
        final store = await open(t, create: () => api);
        final initial = store.document.encode();
        await t.tap(find.byTooltip('Добавить открытые задачи проекта'));
        await t.pumpAndSettle();
        expect(find.text('В запросе · 2'), findsOneWidget);
        await t.tap(find.text('Подключить ИИ'));
        await t.pumpAndSettle();
        await t.tap(find.text('TestModel'));
        await t.pumpAndSettle();
        expect(api.sent, isNull);
        await t.tap(find.text('Отправить'));
        await t.pump();
        expect(api.sent!.prompt, 'Что дальше?');
        expect(api.sent!.context.map((e) => e.title), ['Поля', 'Верстка']);
        expect(api.sent.toString(), isNot(contains('HIDDEN')));
        if (revoked) {
          store.document.data['projects'][0]['members'] = [];
          store.updates.add(null);
          await t.pump();
        }
        api.response.complete('Новый план');
        await t.pumpAndSettle();
        expect(
          find.text('Новый план'),
          revoked ? findsNothing : findsOneWidget,
        );
        if (!revoked) expect(store.document.encode(), initial);
      },
    );
  }
  testWidgets('Cancel local inference and ignore late response', (t) async {
    final api = _Local();
    await open(t, create: () => api);
    await t.tap(find.text('Подключить ИИ'));
    await t.pumpAndSettle();
    await t.tap(find.text('TestModel'));
    await t.pumpAndSettle();
    await t.tap(find.text('Отправить'));
    await t.pump();
    await t.tap(find.text('Остановить'));
    await t.pumpAndSettle();
    api.response.complete('Поздний ответ');
    await t.pumpAndSettle();
    expect(find.text('Поздний ответ'), findsNothing);
    expect(find.text('Что дальше?'), findsOneWidget);
  });

  testWidgets('Narrow source search preserves the selection and prompt', (
    t,
  ) async {
    final store = await open(t);
    final before = store.document.encode();
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(510, 450);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpAndSettle();
    final request = find.byKey(const ValueKey('ai-request'));
    await t.tap(request);
    await t.pumpAndSettle();
    expect(find.text('Что дальше?'), findsOneWidget);
    await t.tap(find.byType(TextField));
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyF);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    final field = find.byType(TextField);
    expect(t.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    await t.enterText(field, 'нет совпадений');
    await t.pumpAndSettle();
    expect(find.text('Поля'), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('Поля'), findsOneWidget);
    await t.tap(request);
    await t.pumpAndSettle();
    expect(find.text('Запрос · 1'), findsOneWidget);
    expect(find.text('Что дальше?'), findsOneWidget);
    expect(store.document.encode(), before);
  });
  testWidgets('Keyboard review, remove and clear without persistence', (
    t,
  ) async {
    final store = await open(t);
    final before = store.document.encode();
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(find.textContaining('Проверено локально'), findsOneWidget);
    await t.tap(find.text('Поля').last);
    await t.pumpAndSettle();
    expect(find.text('В запросе · 0'), findsOneWidget);
    await t.tap(find.text('Очистить'));
    await t.pumpAndSettle();
    expect(find.text('Что дальше?'), findsNothing);
    expect(store.document.encode(), before);
  });
  testWidgets('Revoked source disappears and workspace switch destroys draft', (
    t,
  ) async {
    final store = await open(t);
    store.document.data['projects'][0]['members'] = [];
    await t.tap(find.text('Проверить локально'));
    await t.pumpAndSettle();
    expect(find.text('Поля'), findsNothing);
    expect(find.text('Макет'), findsNothing);
    expect(find.textContaining('Состав изменился'), findsOneWidget);
    store.document = fixture()..data['activeWs'] = 'two';
    store.updates.add(null);
    await t.pumpAndSettle();
    expect(find.text('Что дальше?'), findsNothing);
    expect(find.text('В запросе · 0'), findsOneWidget);
  });
  testWidgets(
    'Adapter failure retains draft but never renders exception or a reply',
    (t) async {
      final store = await open(t, adapter: (_) => throw StateError('HIDDEN'));
      await t.tap(find.text('Проверить локально'));
      await t.pumpAndSettle();
      expect(find.textContaining('Не удалось'), findsOneWidget);
      expect(find.textContaining('HIDDEN'), findsNothing);
      expect(find.text('Что дальше?'), findsOneWidget);
      store.document.data['projects'][0]['archived'] = true;
      store.updates.add(null);
      await t.pumpAndSettle();
      expect(find.text('Поля'), findsNothing);
    },
  );
}
