import '../data/vector_document.dart' show JsonObject;
import '../features/tasks/task_view_state.dart';
import '../features/calendar/calendar_day_view.dart';
import '../features/notes/lab_layout.dart';
import '../features/tasks/daily_view_state.dart';
import '../shared/calendar_date.dart';
import 'app_page.dart';
import 'navigation_history.dart';

// Resolve once when visiting. Restored tabs keep their calendar day.
AppRoute diaryRoute(DateTime local) =>
    (page: AppPage.diary, id: local.toIso8601String().substring(0, 10));

const overview = (page: AppPage.overview, id: null);

JsonObject _encode(AppRoute route) => {
  'page': route.page.name,
  if (route.id != null) 'id': route.id,
};

AppRoute noteRoute(String projectId, String noteId) =>
    (page: AppPage.note, id: Uri(pathSegments: [projectId, noteId]).toString());

AppRoute stageRoute(String projectId, String stageId) => (
  page: AppPage.stage,
  id: Uri(pathSegments: [projectId, stageId]).toString(),
);

({String project, String stage})? stageOf(AppRoute route) {
  if (route.page != AppPage.stage || route.id == null) return null;
  try {
    final path = Uri.tryParse(route.id!);
    if (path == null ||
        path.hasScheme ||
        path.hasAuthority ||
        path.hasFragment ||
        path.hasQuery ||
        path.hasAbsolutePath) {
      return null;
    }
    final parts = path.pathSegments;
    if (parts.length != 2 || parts.any((s) => s.isEmpty)) return null;
    return (project: parts.first, stage: parts.last);
  } on FormatException {
    return null;
  }
}

String? projectOf(AppRoute route) {
  if (route.page == AppPage.stage) return stageOf(route)?.project;
  if (route.page == AppPage.note) {
    try {
      return Uri.tryParse(route.id ?? '')?.pathSegments.firstOrNull;
    } on FormatException {
      return null;
    }
  }
  return AppPage.nested.contains(route.page) && route.page != AppPage.tab
      ? route.id
      : null;
}

/// Only identifiers go to disk. Resolve names against the live document.
class RouteIndex {
  RouteIndex(JsonObject data)
    : projects = {for (final p in data['projects'] as List) p['id']: p},
      custom = {for (final t in data['customTabs'] as List) t['id']: t};
  final Map<String, JsonObject> projects, custom;

  JsonObject? note(AppRoute route) {
    try {
      final path = Uri.tryParse(route.id ?? '')?.pathSegments;
      if (path == null || path.length != 2) return null;
      final notes = projects[path.first]?['notes'];
      return notes is List
          ? notes
                .whereType<JsonObject>()
                .where((n) => n['id'] == path.last)
                .firstOrNull
          : null;
    } on FormatException {
      return null;
    }
  }

  String? _stageTitle(AppRoute route) {
    final target = stageOf(route);
    if (target == null) return null;
    final project = projects[target.project];
    if (project?['stagesOn'] != true) return null;
    if (target.stage == 'none') return 'Общие';
    final stages = project?['stages'];
    if (stages is! List) return null;
    for (final item in stages.whereType<JsonObject>()) {
      if (item['id'] == target.stage) {
        return item['title']?.toString() ?? 'Этап';
      }
    }
    return null;
  }

  bool exists(AppRoute route) => switch (route.page) {
    AppPage.diary =>
      route.id != null && shortCalendarDate(route.id!, '') != route.id,
    AppPage.stage => _stageTitle(route) != null,
    AppPage.tab => custom.containsKey(route.id),
    AppPage.note =>
      note(route) != null ||
          (projects.containsKey(projectOf(route)) && route.id!.endsWith('/')),
    _ => !AppPage.nested.contains(route.page) || projects.containsKey(route.id),
  };

  AppRoute? decode(dynamic value) {
    if (value is! JsonObject) return null;
    final page = AppPage.values
        .where((p) => p.name == value['page'])
        .firstOrNull;
    final id = value['id'];
    if (page == null || (id != null && id is! String)) return null;
    final route = (page: page, id: id as String?);
    return exists(route) ? route : null;
  }

  /// Resolve paths only for the open chooser. Never persist search terms or titles.
  String? trail(AppRoute route) {
    final pid = projectOf(route);
    if (pid == null) return '';
    var p = projects[pid];
    bool readable(JsonObject? row) =>
        row != null &&
        row['hidden'] != true &&
        row['archived'] != true &&
        row['members'] is List &&
        (row['members'] as List).contains('me');
    if (!readable(p)) return null;
    final parts = <String>[];
    if (route.page == AppPage.note) {
      final n = note(route);
      if (n?['hidden'] == true || n?['archived'] == true) return null;
      final rows = p?['labFolders'];
      final seen = <String>{};
      Object? id = n?['folderId'];
      while (rows is List && id is String && seen.add(id)) {
        final row = rows
            .whereType<JsonObject>()
            .where((f) => f['id'] == id)
            .singleOrNull;
        if (row == null || row['hidden'] == true || row['archived'] == true) {
          break;
        }
        parts.add(row['name']?.toString() ?? 'Папка');
        id = row['parentId'];
      }
    }
    final seen = <Object?>{};
    while (p != null && readable(p) && seen.add(p['id'])) {
      if (route.page != AppPage.project || p['id'] != pid) {
        parts.add(p['title']?.toString() ?? 'Проект');
      }
      p = projects[p['parentId']];
    }
    return parts.reversed.join(' / ');
  }

  String title(AppRoute route, {bool full = false}) {
    final project = projects[projectOf(route)]?['title']?.toString();
    final page = route.page;
    final short =
        switch (page) {
          AppPage.diary when route.id != null =>
            full
                ? 'Дневник · ${shortCalendarDate(route.id!, '')}'
                : shortCalendarDate(route.id!, route.id!),
          AppPage.project => project,
          AppPage.stage => _stageTitle(route) ?? 'Все задачи',
          AppPage.note => note(route)?['title']?.toString(),
          AppPage.tab => custom[route.id]?['title']?.toString(),
          AppPage.projectCalendar => 'Календарь',
          AppPage.projectChat => 'Чат',
          AppPage.planning when !full => 'Планирование',
          AppPage.personal when !full => 'Личные',
          _ => page.title,
        } ??
        page.title;
    if (full && project != null && page != AppPage.project) {
      return '$project · $short';
    }
    return short;
  }
}

class WorkingTab {
  WorkingTab(AppRoute start) : history = NavigationHistory(start: start);
  WorkingTab._(this.history, this.pinned, this._taskView);
  LabLayout? _lab;
  LabLayout get lab => _lab ??= LabLayout();
  TaskViewState? _taskView;
  TaskViewState get taskView => _taskView ??= TaskViewState();
  // Keep the most recent embedded calendar separate from the global one.
  // Never apply one project's date when the history moves to another.
  ({AppRoute owner, String day, String? origin})? embeddedCalendar;
  String? get embeddedDay =>
      embeddedCalendar?.owner == route ? embeddedCalendar?.day : null;
  String? get embeddedReturn =>
      embeddedCalendar?.owner == route ? embeddedCalendar?.origin : null;
  String? calendarDay, calendarReturn;
  final dayView = CalendarDayView();
  bool agenda = false;
  final _daily = <String, DailyViewState>{};
  DailyViewState daily(String list) =>
      _daily.putIfAbsent(list, DailyViewState.new);
  final NavigationHistory history;
  bool pinned = false;
  AppRoute get route => history.current;
  JsonObject encode() => {
    'history': history.routes.map(_encode).toList(),
    'position': history.position,
    'pinned': pinned,
    if (embeddedCalendar case final cal?
        when history.routes.contains(cal.owner))
      'embeddedCalendar': <String, dynamic>{
        'route': _encode(cal.owner),
        'day': cal.day,
        'origin': ?cal.origin,
      },
    'calendarDay': ?calendarDay,
    if (calendarDay != null && dayView.expanded) 'dayFilter': dayView.filter,
    'calendarReturn': ?calendarReturn,
    if (agenda) 'agenda': true,
    if (_lab?.encode() case final JsonObject prefs when prefs.isNotEmpty)
      'lab': prefs,
    for (final entry in _daily.entries)
      if (entry.value.encode() case final JsonObject prefs
          when prefs.isNotEmpty)
        entry.key: prefs,
    if (_taskView?.encode() case final JsonObject prefs when prefs.isNotEmpty)
      'taskView': prefs,
  };
  static WorkingTab? read(dynamic value, RouteIndex index) {
    if (value is! JsonObject || value['history'] is! List) return null;
    final raw = value['history'] as List;
    final pos = value['position'] is int ? value['position'] as int : 0;
    final routes = <AppRoute>[];
    var cursor = 0;
    for (var i = 0; i < raw.length && i < NavigationHistory.limit; i++) {
      final route = index.decode(raw[i]);
      if (route == null) continue;
      if (i <= pos) cursor = routes.length;
      routes.add(route);
    }
    if (routes.isEmpty) return null;
    final tab = WorkingTab._(
      NavigationHistory.restore(routes, cursor),
      value['pinned'] == true,
      value['taskView'] is JsonObject
          ? TaskViewState.read(value['taskView'])
          : null,
    );
    if (value['calendarDay'] case final String day
        when shortCalendarDate(day, '') != day) {
      tab.calendarDay = day;
      if (value['dayFilter'] case final int index
          when index >= 0 && index < 4) {
        tab.dayView
          ..expanded = true
          ..filter = index;
      }
      if (value['calendarReturn'] case final String origin
          when shortCalendarDate(origin, '') != origin) {
        tab.calendarReturn = origin;
      }
    }
    if (value['embeddedCalendar']
        case {'route': final Object rawRoute, 'day': final String day}
        when shortCalendarDate(day, '') != day) {
      final owner = index.decode(rawRoute);
      final origin = value['embeddedCalendar']['origin'];
      if (owner != null &&
          routes.contains(owner) &&
          (owner.page == AppPage.projectCalendar ||
              owner.page == AppPage.tab) &&
          index.trail(owner) != null) {
        tab.embeddedCalendar = (
          owner: owner,
          day: day,
          origin: origin is String && shortCalendarDate(origin, '') != origin
              ? origin
              : null,
        );
      }
    }
    tab.agenda = value['agenda'] == true;
    if (value['lab'] case final JsonObject prefs) {
      tab._lab = LabLayout.read(prefs);
    }
    for (final list in ['home', 'personal']) {
      if (value[list] case final JsonObject prefs) {
        tab._daily[list] = DailyViewState.read(prefs, home: list == 'home');
      }
    }
    return tab;
  }
}

class QuickLink {
  QuickLink(this.route, [this.name]);
  final AppRoute route;
  String? name;
}

// A cross-tab jump is anchored to a location inside the destination tab.
// Pointers to live tabs never go to local-tabs.json.
typedef _Jump = ({
  WorkingTab at,
  int position,
  AppRoute route,
  WorkingTab target,
});

/// A window session for one workspace. Order and selection use object
/// identity so that two views of the same route can be moved independently.
class WorkingTabs {
  WorkingTabs({dynamic saved, RouteIndex? index}) {
    WorkingTab? selected;
    if (saved is JsonObject && index != null) {
      if (saved['tabs'] is List) {
        var i = 0;
        for (final raw in (saved['tabs'] as List).take(limit)) {
          final tab = WorkingTab.read(raw, index);
          if (i++ == saved['active']) selected = tab;
          if (tab != null) {
            tabs.insert(tab.pinned ? pinnedCount : tabs.length, tab);
          }
        }
      }
      if (saved['closed'] is List) {
        for (final raw in (saved['closed'] as List).take(20)) {
          final tab = WorkingTab.read(raw, index);
          if (tab != null && !tab.pinned) closed.add(tab);
        }
      }
      if (saved['links'] is List) {
        for (final raw in (saved['links'] as List).whereType<JsonObject>()) {
          final target = index.decode(raw);
          if (target != null && link(target) == null) {
            links.add(
              QuickLink(target, raw['name'] is String ? raw['name'] : null),
            );
          }
        }
      }
      if (saved['folded'] is List) {
        folded.addAll((saved['folded'] as List).whereType<String>());
      }
      if (saved['recentNotes'] is List) {
        recentNotes.addAll(
          (saved['recentNotes'] as List).whereType<String>().take(10),
        );
      }
      compact = saved['compact'] == true;
    }
    if (tabs.isEmpty) tabs.add(WorkingTab(overview));
    if (saved is JsonObject && saved['recentTabs'] is List) {
      for (final i in (saved['recentTabs'] as List).whereType<int>().take(
        limit,
      )) {
        if (i >= 0 && i < tabs.length && !_recent.contains(tabs[i])) {
          _recent.add(tabs[i]);
        }
      }
    }
    active = selected ?? tabs.first;
  }
  static const limit = 80;
  final tabs = <WorkingTab>[], closed = <WorkingTab>[];

  void discardDailyDrafts() {
    for (final tab in tabs.followedBy(closed)) {
      tab._daily.updateAll(
        (key, view) => DailyViewState.read(view.encode(), home: key == 'home'),
      );
    }
  }

  final links = <QuickLink>[];
  final recentNotes = <String>[];
  void recordNote(String? path) {
    if (path == null || path.endsWith('/')) return;
    recentNotes.remove(path);
    recentNotes.insert(0, path);
    if (recentNotes.length > 10) recentNotes.removeLast();
  }

  final folded = <String>{};
  bool compact = false;
  final _recent = <WorkingTab>[];
  Iterable<WorkingTab> get recent => _recent.where(tabs.contains);

  void _remember(WorkingTab tab) {
    _recent.removeWhere((t) => t == tab || !tabs.contains(t));
    _recent.insert(0, tab);
    _active = tab;
  }

  late WorkingTab _active;
  WorkingTab get active => _active;

  // Selecting a tab manually resumes its independent history.
  set active(WorkingTab tab) {
    if (!tabs.contains(tab)) return;
    _back.clear();
    _forward.clear();
    _remember(tab);
  }

  final _back = <_Jump>[], _forward = <_Jump>[];

  WorkingTab? findOpen(AppRoute target) => active.route == target
      ? active
      : tabs.where((tab) => tab.route == target).firstOrNull;

  /// Resume a project's last list in this tab without reviving a deleted
  /// stage, an abandoned Forward route or a stage from another workspace.
  AppRoute projectEntry(String id, RouteIndex index) {
    final root = (page: AppPage.project, id: id);
    final history = active.history;
    final routes = history.routes;
    for (var i = history.position; i >= 0; i--) {
      final route = routes[i];
      if (route == root) return root;
      if (stageOf(route)?.project == id) {
        return index.exists(route) ? route : root;
      }
    }
    return root;
  }

  bool _atJump(List<_Jump> jumps) =>
      jumps.isNotEmpty &&
      jumps.last.at == active &&
      jumps.last.position == active.history.position &&
      jumps.last.route == active.route;
  bool get canBack => _atJump(_back) || active.history.canBack;
  bool get canForward => _atJump(_forward) || active.history.canForward;

  void _switchTo(WorkingTab destination, List<_Jump> returnPath) {
    returnPath.add((
      at: destination,
      position: destination.history.position,
      route: destination.route,
      target: active,
    ));
    if (returnPath.length > NavigationHistory.limit) returnPath.removeAt(0);
    _remember(destination);
  }

  void traverse(RouteIndex index, {required bool forward}) {
    final jumps = forward ? _forward : _back;
    final reverse = forward ? _back : _forward;
    if (_atJump(jumps)) {
      final tab = jumps.removeLast().target;
      if (index.exists(tab.route)) {
        _switchTo(tab, reverse);
        return;
      }
    }
    final history = active.history;
    final routes = history.routes;
    final step = forward ? 1 : -1;
    for (
      var i = history.position + step;
      i >= 0 && i < routes.length;
      i += step
    ) {
      final target = routes[i];
      if (!index.exists(target)) continue;
      final other = findOpen(target);
      if (other != null && other != active) {
        _switchTo(other, reverse);
        return;
      }
      while (history.position != i) {
        forward ? history.forward() : history.back();
      }
      return;
    }
  }

  int get pinnedCount => tabs.where((tab) => tab.pinned).length;
  QuickLink? link(AppRoute route) =>
      links.where((l) => l.route == route).firstOrNull;
  void bookmark() {
    final saved = link(active.route);
    if (saved == null) {
      links.add(QuickLink(active.route));
    } else {
      links.remove(saved);
    }
  }

  bool visit(
    AppRoute target, {
    bool separate = false,
    bool background = false,
    bool reuse = false,
    bool withinDiary = false,
  }) {
    if (target.page == AppPage.ai) {
      separate = true;
      reuse = true;
    }
    if (target.page == AppPage.diary) {
      if (target.id == null) target = diaryRoute(DateTime.now());
      // Browse dates in place. Sidebar entry still opens a dedicated tab.
      reuse = true;
      separate = separate || !withinDiary || active.route.page != AppPage.diary;
    }
    final project = projectOf(target);
    final protect =
        active.pinned &&
        active.route != target &&
        (project == null || project != projectOf(active.route));
    if (reuse || protect && !separate) {
      final existing = findOpen(target);
      if (existing != null) {
        if (!background && existing != active) {
          _forward.clear();
          _switchTo(existing, _back);
        }
        return true;
      }
    }
    if (separate || protect || background) {
      if (tabs.length >= limit) return false;
      final tab = WorkingTab(target);
      tabs.add(tab);
      if (!background) active = tab;
    } else if (active.history.go(target)) {
      _forward.clear();
    }
    return true;
  }

  void pin(WorkingTab tab) {
    if (!tabs.remove(tab)) return;
    tab.pinned = !tab.pinned;
    tabs.insert(pinnedCount, tab);
  }

  void move(WorkingTab tab, WorkingTab target, bool before) {
    if (tab == target ||
        tab.pinned != target.pinned ||
        !tabs.contains(target) ||
        !tabs.remove(tab)) {
      return;
    }
    tabs.insert(tabs.indexOf(target) + (before ? 0 : 1), tab);
  }

  void close(WorkingTab tab) {
    final i = tabs.indexOf(tab);
    if (i < 0 || tab.pinned) return;
    for (final jumps in [_back, _forward]) {
      jumps.removeWhere((j) => j.at == tab || j.target == tab);
    }
    tabs.removeAt(i);
    closed.add(tab);
    if (closed.length > 20) closed.removeAt(0);
    if (tabs.isEmpty) tabs.add(WorkingTab(overview));
    if (active == tab) active = tabs[i.clamp(0, tabs.length - 1)];
  }

  void reopen({RouteIndex? index}) {
    while (closed.isNotEmpty && tabs.length < limit) {
      final tab = closed.removeLast();
      if (index != null && !index.exists(tab.route)) continue;
      if ((tab.route.page == AppPage.diary ? findOpen(tab.route) : null)
          case final WorkingTab existing) {
        active = existing;
        return;
      }
      tabs.add(tab);
      active = tab;
      return;
    }
  }

  JsonObject encode() => {
    'tabs': tabs.map((t) => t.encode()).toList(),
    'active': tabs.indexOf(active),
    'closed': closed.map((t) => t.encode()).toList(),
    'links': [
      for (final l in links)
        {..._encode(l.route), if (l.name != null) 'name': l.name},
    ],
    'recentNotes': recentNotes.toList(),
    'recentTabs': recent.map(tabs.indexOf).toList(),
    'folded': folded.toList(),
    'compact': compact,
  };
}
