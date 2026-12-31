import '../../domain/ideas.dart';
import '../../shared/calendar_date.dart';
import '../../domain/task_source.dart';
import '../../domain/note_links.dart';
import '../app_page.dart';
import '../navigation_history.dart';
import '../working_tabs.dart';
import '../../data/vector_document.dart';

/// What a line of the global search leads to.
enum SearchKind { openTab, page, project, stage, note, idea, task, newTask }

/// One line of the global search: its [group] heading, the [title] to show,
/// a [hint] that also matches (the body of a note) and the [source] shown on
/// the right (the project of a note). [query] is the text of a new task.
class SearchEntry {
  SearchEntry({
    required this.kind,
    required this.group,
    required this.title,
    this.idea,
    this.record,
    this.links = const [],
    this.hint = '',
    this.source = '',
    this.openRoute,
    this.page,
    this.projectId,
    this.noteId,
    this.stageId,
    this.task,
    this.taskPath = '',
    this.query = '',
  });

  final IdeaSource? idea;
  final JsonObject? record;
  final List<String> links;
  // Cached only for this invocation of Ctrl+K. Never stored in the workspace.
  late final normalizedTitle = _norm(title);
  late final normalizedBody = _norm(hint);

  bool expanded(String query) =>
      query.isNotEmpty &&
      (taskPath.isNotEmpty ||
          record != null ||
          idea != null &&
              (title != hint ||
                  links.isNotEmpty ||
                  normalizedTitle.indexOf(_norm(query)) > 32));
  String detail(String query) {
    if (query.isEmpty) return '';
    if (taskPath.isNotEmpty) {
      final due = task?['due'];
      final date = due is String && due.isNotEmpty
          ? shortCalendarDate(due, '')
          : 'Без срока';
      return '$date · $taskPath';
    }
    final needle = _norm(query);
    if (!normalizedTitle.contains(needle) ||
        idea != null && normalizedTitle.indexOf(needle) > 32) {
      final at = normalizedBody.indexOf(needle);
      if (at >= 0) {
        final start = (at - 30).clamp(0, hint.length);
        final end = (at + 90).clamp(start, hint.length);
        return '${start > 0 ? '…' : ''}${hint.substring(start, end).replaceAll(RegExp(r'\s+'), ' ')}${end < hint.length ? '…' : ''}';
      }
      for (final label in links) {
        if (_norm(label).contains(needle)) return label;
      }
    }
    if (links.isNotEmpty) return links.first;
    final start = idea != null && hint.startsWith(title) ? title.length : 0;
    final sample = hint
        .substring(start, (start + 120).clamp(start, hint.length))
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ');
    return sample.isEmpty ? 'Заметка без текста' : sample;
  }

  final SearchKind kind;
  final String group;
  final String title;
  final String hint;
  final String source;
  final AppRoute? openRoute;
  final AppPage? page;
  final String? projectId;
  final String? noteId;
  final String? stageId;
  final JsonObject? task;
  // Display only. The location must not change search ranking or matches.
  final String taskPath;
  final String query;

  // Tasks and creation are actions within a page, not an open page itself.
  AppRoute? get destination => switch (kind) {
    SearchKind.openTab => openRoute,
    SearchKind.page => (page: page!, id: null),
    SearchKind.project => (page: AppPage.project, id: projectId),
    SearchKind.stage => stageRoute(projectId!, stageId!),
    SearchKind.note => noteRoute(projectId!, noteId!),
    SearchKind.idea || SearchKind.task || SearchKind.newTask => null,
  };
}

const openGroup = 'Открытые вкладки';

const searchGroups = [
  openGroup,
  'Перейти',
  'Проекты',
  'Этапы',
  'Заметки',
  'Мысли',
  'Дела',
  'Действие',
];

bool _visible(JsonObject row) =>
    row['hidden'] != true && row['archived'] != true;

Iterable<String> _taskIds(Object? slot) sync* {
  if (slot is String) yield slot;
  if (slot is Map && slot['items'] is List) {
    for (final item in (slot['items'] as List).whereType<Map>()) {
      if (item['taskId'] case final String id) yield id;
    }
  }
}

Set<String> _duplicates(Iterable<JsonObject> rows) {
  final seen = <String>{};
  return {
    for (final row in rows)
      if (row['id'] is String && !seen.add(row['id'])) row['id'] as String,
  };
}

/// Every destination the search offers in the given document.
List<SearchEntry> searchEntries(
  JsonObject data, {
  Iterable<AppRoute> openTabs = const [],
}) {
  final showProjects = data['settings']['showProjects'] != false;
  final spaces = data['workspaces'];
  if (spaces is List) {
    final active = spaces
        .whereType<JsonObject>()
        .where((s) => s['id'] == data['activeWs'])
        .singleOrNull;
    if (active == null || !_visible(active) || active['closed'] == true) {
      return [];
    }
  }
  final all = (data['projects'] as List).whereType<JsonObject>();
  final duplicates = _duplicates(all);
  // Resolve only the IDs in the active, accessible set. Do not copy workspace
  // snapshots, archived file contents or stored task quotes into the results.
  final projects = all
      .where(
        (p) =>
            p['id'] is String &&
            p['id'] != '' &&
            !duplicates.contains(p['id']) &&
            _visible(p) &&
            p['members'] is List &&
            (p['members'] as List).contains('me'),
      )
      .toList();
  final projectNames = {
    for (final p in projects) p['id']: p['title']?.toString() ?? '',
  };
  final stageNames = {
    for (final p in projects)
      if (p['stagesOn'] == true)
        for (final s
            in (p['stages'] as List? ?? const []).whereType<JsonObject>())
          if (s['id'] is String && _visible(s))
            (p['id'], s['id']): s['title']?.toString() ?? '',
  };
  String taskPath(JsonObject row) {
    final id = row['projectId'];
    final project = projectNames[id];
    if (project == null) {
      return row['list'] == 'home'
          ? AppPage.home.title
          : AppPage.personal.title;
    }
    final stage = stageNames[(id, row['stageId'])];
    return stage == null || stage.isEmpty ? project : '$project › $stage';
  }

  bool permitted(JsonObject row) =>
      _visible(row) &&
      (row['projectId'] == null ||
          row['projectId'] == '' ||
          projectNames.containsKey(row['projectId']));
  final allTasks = (data['tasks'] as List).whereType<JsonObject>();
  final repeatedTasks = _duplicates(allTasks);
  final tasks = allTasks.where(permitted).toList();
  final titles = <String, String>{
    for (final t in tasks)
      if (t['id'] is String &&
          t['id'] != '' &&
          !repeatedTasks.contains(t['id']) &&
          t['title'] is String)
        t['id']: t['title'],
  };
  final inbox = IdeaInbox(data);
  final links = <Object, List<String>>{};
  final sources = <String, Object?>{};
  void register(Object source, Object? slot) {
    for (final id in _taskIds(slot)) {
      if (titles.containsKey(id)) {
        sources[id] = sources.containsKey(id) ? null : source;
      }
    }
  }

  final ideas = <int, IdeaSource>{};
  if (spaces is List && inbox.proposals.readable(data)) {
    for (var i = 0; i < inbox.entries.length; i++) {
      final t = inbox.entries[i];
      if (t is! String || t.trim().isEmpty) continue;
      ideas[i] = IdeaSource(inbox, i);
      register(i, inbox.slotAt(i));
    }
  }
  final notes = <(String, String), JsonObject>{};
  final addresses = <String, String>{};
  for (final p in projects) {
    final list = (p['notes'] as List? ?? const []).whereType<JsonObject>();
    final repeated = _duplicates(list);
    for (final n in list) {
      final id = n['id'];
      if (id is! String ||
          id.isEmpty ||
          repeated.contains(id) ||
          !_visible(n)) {
        continue;
      }
      notes[(p['id'], id)] = n;
      addresses['note:${Uri.encodeComponent(p['id'])}:${Uri.encodeComponent(id)}'] =
          n['title']?.toString() ?? '';
    }
  }
  final quotes = data['noteTaskLinks'];
  if (quotes is List) {
    for (final row in quotes.whereType<Map>()) {
      final quote = NoteQuote.read(row);
      if (quote == null) continue;
      final n = notes[(quote.projectId, quote.noteId)];
      if (n != null) register(n, row['review']);
    }
  }
  for (final pair in sources.entries) {
    if (pair.value != null) {
      (links[pair.value!] ??= []).add('Задача · ${titles[pair.key]}');
    }
  }

  final entries = <SearchEntry>[
    for (final page in AppPage.values)
      if (!AppPage.nested.contains(page))
        SearchEntry(
          kind: SearchKind.page,
          group: 'Перейти',
          title: page.title,
          page: page,
        ),
    if (showProjects)
      for (final project in projects)
        SearchEntry(
          kind: SearchKind.project,
          group: 'Проекты',
          title: project['title']?.toString() ?? '',
          projectId: project['id']?.toString(),
        ),
    if (showProjects)
      for (final project in projects)
        if (project['stagesOn'] == true)
          for (final stage
              in (project['stages'] as List? ?? const [])
                  .whereType<JsonObject>())
            if (stage['id'] is String && _visible(stage))
              SearchEntry(
                kind: SearchKind.stage,
                group: 'Этапы',
                title: stage['title']?.toString() ?? '',
                source: project['title']?.toString() ?? '',
                projectId: project['id'],
                stageId: stage['id'],
              ),
    for (final project in projects)
      for (final note
          in (project['notes'] as List? ?? const []).whereType<JsonObject>())
        if (identical(notes[(project['id'], note['id'])], note))
          SearchEntry(
            kind: SearchKind.note,
            record: note,
            links: [
              ...?links[note],
              for (final target in labReferenceTargets(project, note).toSet())
                if (addresses.containsKey(target))
                  'Заметка · ${addresses[target]}',
            ],
            group: 'Заметки',
            title: note['title']?.toString() ?? '',
            hint: note['body']?.toString() ?? '',
            source: project['title']?.toString() ?? '',
            projectId: project['id']?.toString(),
            noteId: note['id']?.toString(),
          ),
    for (final pair in ideas.entries)
      SearchEntry(
        kind: SearchKind.idea,
        group: 'Мысли',
        idea: pair.value,
        title: pair.value.text.trim().split('\n').first.trimRight(),
        hint: pair.value.text,
        links: links[pair.key] ?? const [],
        source: 'Обзор · №${pair.key + 1}',
      ),
    for (final task in tasks)
      if (task['status'] != 'done')
        SearchEntry(
          kind: SearchKind.task,
          group: 'Дела',
          title: task['title']?.toString() ?? '',
          task: task,
          taskPath: taskPath(task),
        ),
  ];
  if (openTabs.isEmpty) return entries;

  final index = RouteIndex({
    ...data,
    'projects': projects,
    'customTabs': (data['customTabs'] as List? ?? const [])
        .whereType<JsonObject>()
        .where(permitted)
        .toList(),
  });
  final byNote = {
    for (final e in entries)
      if (e.kind == SearchKind.note) (e.projectId, e.noteId): e,
  };
  final opened = <AppRoute, SearchEntry>{};
  // An open note shares the regular result’s links and identity.
  final children = <(AppPage, String?, String?)>{};
  for (final route in openTabs) {
    if (!index.exists(route)) continue;
    final project = index.projects[projectOf(route)];
    if (project != null && (!showProjects || project['archived'] == true)) {
      continue;
    }
    SearchEntry? note;
    if (route.page == AppPage.note || route.page == AppPage.stage) {
      final parts = Uri.parse(route.id!).pathSegments;
      if (route.page == AppPage.note) {
        note = byNote[(parts.first, parts.last)];
        if (note == null) continue;
      } else if (!entries.any(
        (e) =>
            e.kind == SearchKind.stage &&
            e.projectId == parts.first &&
            e.stageId == parts.last,
      )) {
        continue;
      }
      children.add((route.page, parts.first, parts.last));
    }
    opened[route] = SearchEntry(
      kind: SearchKind.openTab,
      links: note?.links ?? const [],
      record: note?.record,
      openRoute: route,
      group: openGroup,
      title: index.title(route, full: false),
      source: route.page == AppPage.project
          ? ''
          : project?['title']?.toString() ?? '',
      hint: route.page == AppPage.note
          ? (index.note(route)?['body']?.toString() ?? '')
          : '',
    );
  }
  if (opened.isEmpty) return entries;
  bool isOpen(SearchEntry e) => switch (e.kind) {
    SearchKind.note => children.contains((AppPage.note, e.projectId, e.noteId)),
    SearchKind.stage => children.contains((
      AppPage.stage,
      e.projectId,
      e.stageId,
    )),
    _ => opened.containsKey(e.destination),
  };
  return [
    ...opened.values,
    for (final e in entries)
      if (!isOpen(e)) e,
  ];
}

/// Lines for [query], in the order of the groups, best matches first inside
/// a group. An empty query hides stages and tasks; a non-empty one offers a new task.
List<SearchEntry> filterSearchEntries(List<SearchEntry> entries, String query) {
  final needle = _norm(query);
  final found = <SearchEntry>[];
  bool matchesQuery(SearchEntry entry) {
    final title = entry.normalizedTitle;
    if (title.contains(needle)) return true;
    if (entry.hint.isNotEmpty && entry.normalizedBody.contains(needle)) {
      return true;
    }
    if (entry.links.any(
      (label) =>
          _norm(label.substring(label.indexOf('·') + 1).trim())
              .contains(needle),
    )) {
      return true;
    }
    // A project name alone must not promote all its open notes over the project.
    if (entry.source.isEmpty || !needle.contains(' ')) return false;
    final prefix = '${_norm(entry.source)} ';
    return needle.startsWith(prefix) &&
        needle.length > prefix.length &&
        title.contains(needle.substring(prefix.length));
  }

  for (final group in searchGroups) {
    if (needle.isEmpty &&
        (group == 'Дела' || group == 'Этапы' || group == 'Мысли')) {
      continue;
    }
    if (group == 'Действие') continue;
    final matches = entries
        .where((e) => e.group == group && matchesQuery(e))
        .toList();
    final starts = matches.where((e) => e.normalizedTitle.startsWith(needle));
    found.addAll(
      starts.followedBy(
        matches.where((e) => !e.normalizedTitle.startsWith(needle)),
      ),
    );
  }
  if (needle.isNotEmpty) {
    found.add(
      SearchEntry(
        kind: SearchKind.newTask,
        group: 'Действие',
        title: 'Добавить дело «$query»',
        query: query,
      ),
    );
  }
  return found;
}

/// Page only the task group. Other matches and the creation command stay in
/// their original order. Expanding splices references into the current view
/// without running the search again or building offscreen result widgets.
class SearchPage {
  SearchPage(this._all, {int limit = batch}) {
    final first = _all.indexWhere((e) => e.kind == SearchKind.task);
    start = first < 0 ? 0 : first;
    total = first < 0
        ? 0
        : _all.lastIndexWhere((e) => e.kind == SearchKind.task) - start + 1;
    shown = limit.clamp(0, total);
    rows = shown == total
        ? _all
        : [..._all.take(start + shown), ..._all.skip(start + total)];
  }

  static const batch = 12;
  final List<SearchEntry> _all;
  late final int start, total;
  late int shown;
  late final List<SearchEntry> rows;
  int get next => (total - shown).clamp(0, batch);
  int get moreAfter => next == 0 ? -1 : start + shown - 1;

  void expand() {
    final count = next;
    if (count == 0) return;
    final at = start + shown;
    rows.insertAll(at, _all.getRange(at, at + count));
    shown += count;
  }
}

/// A row of the list starts a group heading.
bool searchHeading(List<SearchEntry> found, int index) =>
    index == 0 || found[index].group != found[index - 1].group;

/// Vertical offset of the row [index]: rows are 36 or 52 high, headings 21.
double searchRowOffset(
  List<SearchEntry> found,
  int index, [
  String query = '',
]) {
  var result = 0.0;
  for (var i = 0; i < index; i++) {
    if (searchHeading(found, i)) result += 21;
    result += found[i].expanded(query) ? 52 : 36;
  }
  return result;
}

String _norm(String text) => text.toLowerCase().replaceAll('ё', 'е');
