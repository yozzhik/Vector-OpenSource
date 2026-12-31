import 'dart:async';
import 'dart:math' show Random;

import 'package:vector/shared/vector_motion.dart';
import 'package:vector/shared/context_actions.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/workspace_ui.dart';

import '../../data/attachment_history.dart' show FileVersion;
import '../../data/diary_file.dart';
import '../../data/vector_document.dart';
import '../../data/workspace_store.dart';
import '../../data/draft_book.dart';
import '../../shared/recovery_strip.dart';
import '../../shared/vector_palette.dart';
import '../../shared/calendar_date.dart';
import '../../shared/vector_dialog.dart';
import '../../shared/vector_icon.dart';

part 'diary_browser.dart';
part 'diary_files.dart';
part 'diary_history.dart';
part 'diary_notes.dart';
part 'diary_recovery.dart';

/// Same lifetime as a shell workspace. Closing the tab must not lose a
/// failed save or detach a pending edit from its original calendar day.
class DiaryDraft extends ChangeNotifier {
  DiaryDraft(this.store, this.day)
    : _document = store.document,
      _space = store.document.data['activeWs'] {
    final row = _lookup();
    _note = row;
    final prefs = _view;
    if (prefs['day'] == day && row != null && prefs['parent'] == row['id']) {
      _selected = _children(row)
          ?.where((n) => _visible(n) && n['id'] == prefs['child'])
          .firstOrNull;
    }
    _main = TextEditingController(
      text: available && row != null ? row['body'] as String : null,
    );
    if (row != null &&
        prefs['day'] == day &&
        prefs['parent'] == row['id'] &&
        prefs['child'] == _selected?['id'] &&
        prefs['base'] is int &&
        prefs['extent'] is int &&
        available) {
      final range = TextSelection(
        baseOffset: prefs['base'] as int,
        extentOffset: prefs['extent'] as int,
      );
      if (range.isValid && range.end <= controller.text.length) {
        controller.selection = range;
      }
    }
  }

  // Only UI state belongs to this machine. Never persist search text or bodies.
  JsonObject get _view {
    final session = store.localTabs[_space];
    if (session is JsonObject && session['diaryView'] is JsonObject) {
      return session['diaryView'] as JsonObject;
    }
    return const {};
  }

  void _remember({bool? rail, bool? root, bool? ascending, double? width}) {
    if (!available) return;
    final prefs = _view;
    final previous = store.localTabs[_space];
    final selected = _composingNew ? _beforePending : _selected;
    final caret = (selected == null ? _main : _bodies[selected])?.selection;
    store.localTabs[_space as String] = <String, dynamic>{
      if (previous is JsonObject) ...previous,
      'diaryView': <String, dynamic>{
        'rail': rail ?? prefs['rail'] != false,
        if (width != null || prefs['width'] is num)
          'width': width ?? prefs['width'],
        'root': root ?? false,
        'ascending': ascending ?? prefs['ascending'] == true,
        'day': day,
        'parent': _note?['id'],
        'child': selected?['id'],
        if (caret != null && caret.isValid) ...{
          'base': caret.baseOffset,
          'extent': caret.extentOffset,
        },
      },
    };
    unawaited(store.saveTabs());
  }

  /// Only the active diary tab may update the local resume position.
  void rememberPosition() {
    _remember(root: _view['day'] == day && _view['root'] == true);
  }

  final WorkspaceStore store;
  final String day;
  final VectorDocument _document;
  final Object? _space;
  late final TextEditingController _main;
  final _bodies = <JsonObject, TextEditingController>{};
  final _titles = <JsonObject, TextEditingController>{};
  JsonObject? _selected, _pending, _beforePending;
  bool get _composingNew => _pending != null && identical(_pending, _selected);
  TextEditingController get controller => _selected == null
      ? _main
      : _bodies.putIfAbsent(
          _selected!,
          () => TextEditingController(text: _selected!['body']),
        );
  TextEditingController get title => _titles.putIfAbsent(
    _selected!,
    () => TextEditingController(text: _selected!['title']),
  );
  JsonObject? _note;
  Timer? _timer;
  bool _closed = false, _invalid = false;
  bool dirty = false, failed = false;
  bool _fileBusy = false;
  void _refreshFiles() {
    if (!_closed) notifyListeners();
  }

  int _revision = 0;
  final _modified = <JsonObject>{};

  JsonObject? _lookup() {
    final rows = _document.data['diaryNotes'];
    if (rows == null) return null;
    if (rows is List) {
      JsonObject? found;
      for (final row in rows.whereType<JsonObject>()) {
        if (row['date'] != day || row['ownerId'] != 'me') continue;
        if (found != null || !_visible(row)) {
          _invalid = true;
          return null;
        }
        found = row;
      }
      return found;
    }
    _invalid = true;
    return null;
  }

  bool get _inSpace =>
      !_closed &&
      !_invalid &&
      identical(store.document, _document) &&
      _document.data['activeWs'] == _space &&
      _space is String &&
      _space.isNotEmpty;

  bool get available => _inSpace && identical(_lookup(), _note) && !_invalid;

  bool get readOnly => _locked(_selected) || _dayLocked;
  bool get _dayLocked {
    final data = _document.data;
    return data['archived'] == true ||
        _locked(data) ||
        _locked(_note) ||
        (data['workspaces'] as List).whereType<Map>().any(
          (w) => w['id'] == _space && (_locked(w) || w['archived'] == true),
        );
  }

  /// Index dates on demand, never create a draft while browsing. Reject both
  /// records for an ambiguous day, exactly as the editor does on open.
  List<JsonObject> entries(String today) {
    final rows = _document.data['diaryNotes'];
    if (!_inSpace || rows is! List) return [];
    final dates = <String, JsonObject?>{};
    for (final row in rows.whereType<JsonObject>()) {
      final date = row['date'];
      if (row['ownerId'] != 'me' ||
          date is! String ||
          date.compareTo(today) > 0 ||
          shortCalendarDate(date, '') == date) {
        continue;
      }
      dates[date] = dates.containsKey(date) || !_visible(row) ? null : row;
    }
    return dates.values.whereType<JsonObject>().toList()
      ..sort((a, b) => (b['date'] as String).compareTo(a['date'] as String));
  }

  static bool _visible(JsonObject row) =>
      row['body'] is String && row['hidden'] != true && row['archived'] != true;

  static bool _locked(Map? row) =>
      row?['readOnly'] == true || row?['readonly'] == true;

  // Extra notes inherit the date and workspace from the single day record.
  // Leave unknown data intact rather than repairing it during an edit.
  static List<JsonObject>? _children(JsonObject? row) {
    final raw = row?['extraNotes'];
    if (raw == null) return const [];
    if (raw is! List) return null;
    final ids = <String>{};
    final result = <JsonObject>[];
    for (final n in raw) {
      if (n is! JsonObject ||
          n['id'] is! String ||
          (n['id'] as String).isEmpty ||
          !ids.add(n['id']) ||
          n['title'] is! String ||
          n['body'] is! String) {
        return null;
      }
      if (n['ownerId'] == 'me' && n['hidden'] != true) result.add(n);
    }
    return result;
  }

  bool get empty =>
      _note == null || _pending != null && identical(_pending, _selected);
  bool get canAdd => available && !_dayLocked && _children(_note) != null;
  bool get _activeNote =>
      _selected == null ||
      identical(_selected, _pending) ||
      (_children(_note)?.contains(_selected) == true && _visible(_selected!));

  void addNote() {
    if (!canAdd || _composingNew) return;
    _pending ??= {
      'id':
          'note:${DateTime.now().microsecondsSinceEpoch}:${Random.secure().nextInt(1 << 30)}',
      'ownerId': 'me',
      'title': '',
      'body': '',
    };
    selectNote(_pending);
  }

  void _cancelNew() {
    if (!_composingNew || !available) return;
    final previous = _beforePending;
    // Whitespace alone never materializes a note. Reuse its empty controllers.
    controller.clear();
    title.clear();
    selectNote(
      previous != null &&
              _visible(previous) &&
              _children(_note)?.contains(previous) == true
          ? previous
          : null,
    );
  }

  void selectNote(JsonObject? note) {
    if (!available) return;
    if (note != null &&
        !identical(note, _pending) &&
        (_children(_note)?.contains(note) != true || !_visible(note))) {
      return;
    }
    if (note != null && identical(note, _pending) && !_composingNew) {
      _beforePending = _selected;
    }
    _selected = note;
    _remember();
    notifyListeners();
  }

  void setArchived(JsonObject note, bool value) {
    if (!canAdd ||
        _locked(note) ||
        _children(_note)?.contains(note) != true ||
        (note['archived'] == true) == value) {
      return;
    }
    if (value) store.recovery?.finish(note);
    _modified.add(note);
    note['archived'] = value;
    if (value && identical(note, _selected)) _selected = null;
    if (!value) _selected = note;
    _remember();
    _changed(DateTime.now().millisecondsSinceEpoch, refresh: true);
  }

  void rename(String value) {
    if (_selected != null) _write('title', value);
  }

  void edit(String text) => _write('body', text);

  void _write(String field, String text) {
    if (!_inSpace ||
        readOnly ||
        !_activeNote ||
        (_pending != null && identical(_pending, _selected) && !canAdd) ||
        (empty && text.trim().isEmpty)) {
      return;
    }
    if (_note == null) {
      if (text.trim().isEmpty || !available) return;
    } else if (!_visible(_note!) ||
        _note!['date'] != day ||
        _note!['ownerId'] != 'me') {
      return;
    }
    final child = _selected;
    if (child != null) {
      store.recovery?.stage(
        child,
        draftTarget(DraftKind.diary, id: day, child: child['id']),
        field == 'body' ? text : child['body'],
        title: field == 'title' ? text : child['title'],
        offset: controller.selection.extentOffset,
      );
    } else if (field == 'body') {
      store.recovery?.stage(
        this,
        draftTarget(DraftKind.diary, id: day),
        text,
        offset: controller.selection.extentOffset,
      );
    }
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final rows = (_document.data['diaryNotes'] ??= <dynamic>[]) as List;
    if (_note == null) {
      final created = store.recovery?.creatingDay(day);
      _note = {
        'id': 'day:me:$day',
        'body': '',
        'date': day,
        'ownerId': 'me',
        'created': stamp,
      };
      rows.add(_note);
      created?.call();
    }
    final adding = child != null && identical(child, _pending);
    if (adding) {
      final notes = (_note!['extraNotes'] ??= <dynamic>[]) as List;
      child['created'] = stamp;
      notes.add(child);
      _pending = null;
      _beforePending = null;
      _remember();
    }
    (child ?? _note!)[field] = text;
    if (child != null) {
      _modified.add(child);
      child['updated'] = stamp;
    }
    _changed(stamp, refresh: adding || field == 'title');
  }

  void _changed(int stamp, {required bool refresh}) {
    _note!['updated'] = stamp;
    _revision++;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 650), save);
    if (!dirty || refresh) {
      dirty = true;
      notifyListeners();
    }
  }

  Future<void> save() async {
    try {
      await flush();
    } catch (_) {
      // The visible retry action keeps the draft. Exit and update use
      // flush directly so a failed write cancels the transition.
    }
  }

  Future<void> flush() async {
    if (!dirty) return;
    _timer?.cancel();
    final rev = _revision;
    try {
      if (!available ||
          _dayLocked ||
          _modified.any(
            (n) => _locked(n) || _children(_note)?.contains(n) != true,
          )) {
        throw StateError('Запись недоступна');
      }
      await store.save();
      if (rev == _revision) {
        store.recovery?.finish(this);
        for (final child in _modified) {
          store.recovery?.finish(child);
        }
        _modified.clear();
        dirty = false;
        failed = false;
      }
    } catch (_) {
      if (rev == _revision) failed = true;
      rethrow;
    } finally {
      if (!_closed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    _main.dispose();
    for (final c in [..._bodies.values, ..._titles.values]) {
      c.dispose();
    }
    super.dispose();
  }
}

class DiaryPage extends StatefulWidget {
  const DiaryPage({
    super.key,
    required this.draft,
    required this.onToday,
    this.onDay,
    this.onCalendar,
    this.dayRequest = 0,
    this.history,
    this.draftFor,
    this.resolveDay,
    this.clock = DateTime.now,
  });
  final DiaryDraft draft;
  final VoidCallback onToday;
  final ValueChanged<String>? onDay, onCalendar;
  final int dayRequest;
  final DiarySearchHistory? history;
  final DiaryDraft? Function(String)? draftFor;
  final DiaryDraft Function(String)? resolveDay;
  final DateTime Function() clock;
  @override
  State<DiaryPage> createState() => _DiaryPageState();
}

class _DiaryPageState extends State<DiaryPage> with WidgetsBindingObserver {
  static const months = [
    'января',
    'февраля',
    'марта',
    'апреля',
    'мая',
    'июня',
    'июля',
    'августа',
    'сентября',
    'октября',
    'ноября',
    'декабря',
  ];
  static const weekdays = [
    'Понедельник',
    'Вторник',
    'Среда',
    'Четверг',
    'Пятница',
    'Суббота',
    'Воскресенье',
  ];
  Timer? _timer;
  late String today;
  final _focus = FocusNode();
  final _files = GlobalKey<_DiaryFileBarState>();
  bool _active = false;
  bool _searchVisible = false;
  final _search = FocusNode();
  // The docked field is unmounted when the full history opens. Each editor
  // needs its own focus attachment and a fresh native input connection.
  final _historyFocus = FocusNode();
  late final _trail = widget.history ?? DiarySearchHistory();
  final _query = TextEditingController();
  late bool _rail = widget.draft._view['rail'] != false;
  late double? _width = widget.draft._view['width'] is num
      ? (widget.draft._view['width'] as num).toDouble()
      : null;
  bool _dayOnly = false;
  late bool _root =
      widget.dayRequest == 0 &&
      widget.draft._view['root'] == true &&
      widget.draft._view['day'] == widget.draft.day;
  late bool _ascending = widget.draft._view['ascending'] == true;

  @override
  void didUpdateWidget(DiaryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.dayRequest != oldWidget.dayRequest) {
      _query.clear();
      _root = false;
      _dayOnly = false;
      _focus.requestFocus();
    }
  }

  void _view({
    bool? rail,
    bool? root,
    bool? ascending,
    bool search = false,
    bool? dayOnly,
  }) {
    if (root == true && !_root && dayOnly != true && _query.text.isEmpty) {
      _query.value = _trail._query;
    } else if (root == true &&
        dayOnly != true &&
        _query.text != _trail._query.text) {
      _trail._clear();
    }
    setState(() {
      _rail = rail ?? _rail;
      _root = root ?? _root;
      _dayOnly = dayOnly ?? (root != null ? false : _dayOnly);
      _ascending = ascending ?? _ascending;
    });
    widget.draft._remember(
      rail: _rail,
      root: _root && !_dayOnly,
      ascending: _ascending,
    );
    (_root
            ? _historyFocus
            : search
            ? _search
            : _focus)
        .requestFocus();
  }

  void _today() {
    if (today == widget.draft.day) {
      _query.clear();
      _view(root: false);
    } else {
      widget.onToday();
    }
  }

  void _cancelNew() {
    if (widget.draft._composingNew) {
      _changeEditor(_focus, widget.draft._cancelNew);
    }
  }

  void _choose(_Entry entry) {
    final day = entry.day?['date'] as String? ?? widget.draft.day;
    final current = widget.draft;
    if (!current.available) return;
    final target = day == current.day
        ? current
        : widget.resolveDay?.call(day) ?? widget.draftFor?.call(day);
    final child = entry.child;
    if (target == null ||
        !target.available ||
        !identical(target._note, entry.day) ||
        (child != null &&
            !identical(target._pending, child) &&
            (DiaryDraft._children(entry.day)?.contains(child) != true ||
                !DiaryDraft._visible(child)))) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Запись больше недоступна')));
      setState(() {});
      return;
    }
    if (_root) {
      if (!_dayOnly) _trail._query = _query.value;
      _query.clear();
    }
    setState(() => _root = false);
    if (day == current.day) {
      _changeEditor(_focus, () => target.selectNote(child));
    } else {
      target.selectNote(child);
      _open(day);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = TickerMode.valuesOf(context).enabled;
    if (active && !_active) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _active &&
            widget.draft.available &&
            ModalRoute.of(context)?.isCurrent != false) {
          widget.draft._remember(root: _root && !_dayOnly);
          (_root ? _historyFocus : _focus).requestFocus();
        }
      });
    }
    _active = active;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    final now = widget.clock();
    today = now.toIso8601String().substring(0, 10);
    final next = DateTime(now.year, now.month, now.day + 1);
    _timer = Timer(next.difference(now), () => setState(_schedule));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) setState(_schedule);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _search.dispose();
    _historyFocus.dispose();
    _query.dispose();
    _focus.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _open(String day) {
    if (day == widget.draft.day) {
      _focus.requestFocus();
    } else if (day == widget.clock().toIso8601String().substring(0, 10)) {
      widget.onToday();
    } else if (widget.draft.entries(today).any((row) => row['date'] == day)) {
      widget.onDay?.call(day);
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Запись больше недоступна')));
    }
  }

  Future<void> _history() async {
    final draft = widget.draft;
    final selected = await showVectorDialog<String>(
      context: context,
      builder: (_) =>
          _DiaryHistory(draft: draft, today: today, draftFor: widget.draftFor),
    );
    if (!mounted || !_active || !draft.available) return;
    if (selected != null) {
      _open(selected);
    } else {
      _focus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    final date = DateTime.parse('${draft.day}T00:00:00Z');
    final current = today == draft.day;
    final c = context.appearance.color;
    if (!draft.available) {
      return const Center(
        child: Text('Запись недоступна. Проверьте данные пространства.'),
      );
    }
    final days = _root
        ? const <String>[]
        : draft.entries(today).map((e) => e['date'] as String);
    final older = days.where((day) => day.compareTo(draft.day) < 0).firstOrNull;
    final newer = days.where((day) => day.compareTo(draft.day) > 0).lastOrNull;
    final now = DateTime.parse('${today}T00:00:00Z');
    final label = current
        ? 'Сегодня'
        : now.difference(date).inDays == 1
        ? 'Вчера'
        : 'Открытая дата';
    return LayoutBuilder(
      builder: (_, box) {
        final fits = box.maxWidth >= 680;
        final short = box.maxHeight < 460;
        final rail = _rail && fits;
        if (_searchVisible && !rail && !_root && _search.hasFocus) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted &&
                _active &&
                !_searchVisible &&
                _focus.canRequestFocus &&
                ModalRoute.isCurrentOf(context) == true) {
              _focus.requestFocus();
            }
          });
        }
        _searchVisible = rail || _root;
        final defaultWidth = box.maxWidth >= 960 ? 258.0 : 210.0;
        final maxWidth = (box.maxWidth - 466).clamp(204.0, 390.0);
        final railWidth = (_width ?? defaultWidth).clamp(204.0, maxWidth);
        void resize(double n, {bool save = true}) {
          setState(() => _width = n.clamp(204.0, maxWidth));
          if (save) draft._remember(rail: true, width: _width);
        }

        final compact = box.maxWidth - (rail ? railWidth : 0) < 610;
        final calendar = widget.onCalendar == null
            ? const SizedBox.shrink()
            : compact && (rail || short)
            ? IconButton(
                key: const ValueKey('diary-calendar'),
                tooltip: 'Календарь',
                onPressed: () => widget.onCalendar!(draft.day),
                constraints: const BoxConstraints.tightFor(
                  width: 30,
                  height: 30,
                ),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                icon: const VectorIcon(Icons.calendar_month_outlined, size: 17),
              )
            : Tooltip(
                message: 'К событиям и задачам этой даты',
                child: TextButton.icon(
                  key: const ValueKey('diary-calendar'),
                  style: vectorActionStyle(appearance: context.appearance),
                  onPressed: () => widget.onCalendar!(draft.day),
                  icon: VectorIcon(
                    Icons.calendar_month_outlined,
                    size: 16,
                    color: c(VectorColor.accent),
                  ),
                  label: const Text('Календарь'),
                ),
              );
        final panelSwitch = IconButton(
          constraints: const BoxConstraints.tightFor(width: 30, height: 30),
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          tooltip: rail ? 'Скрыть заметки дня' : 'Показать заметки дня',
          onPressed: () =>
              fits ? _view(rail: !rail) : _view(root: true, dayOnly: true),
          icon: const VectorIcon(Icons.view_sidebar_outlined, size: 18),
        );
        final all = TextButton.icon(
          style: vectorActionStyle(appearance: context.appearance),
          onPressed: () => _view(root: true),
          icon: VectorIcon(
            Icons.menu_book_outlined,
            size: 17,
            color: c(VectorColor.accent),
          ),
          label: const Text(
            'Все записи',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        );
        Widget browser(bool root) => _DiaryBrowser(
          key: ValueKey(root),
          draft: draft,
          root: root,
          trail: _trail,
          onToday: _today,
          today: today,
          ascending: _ascending,
          sort: () => _view(ascending: !_ascending),
          onChoose: _choose,
          search: root ? _historyFocus : _search,
          query: _query,
          focus: _focus,
          exit: () {
            if (!_dayOnly) _trail._clear();
            _query.clear();
            _view(root: false);
          },
          draftFor: widget.draftFor,
          dayOnly: _dayOnly,
          scope: () => _view(dayOnly: !_dayOnly, root: true, search: true),
          onCalendar: widget.onCalendar,
        );
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(
              LogicalKeyboardKey.keyF,
              control: true,
              shift: true,
            ): () =>
                _view(root: true, search: true),
            const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
                _view(
                  root: _root || !fits,
                  dayOnly: _root ? _dayOnly : !fits,
                  rail: fits && !_root ? true : null,
                  search: true,
                ),
            if (!_root) ...{
              const SingleActivator(
                LogicalKeyboardKey.keyU,
                control: true,
                shift: true,
              ): () =>
                  _files.currentState?.attach(),
              const SingleActivator(
                LogicalKeyboardKey.keyN,
                control: true,
                shift: true,
              ): () =>
                  _changeEditor(_focus, draft.addNote),
              const SingleActivator(LogicalKeyboardKey.keyJ, control: true):
                  _history,
            } else
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  _view(root: false),
            const SingleActivator(LogicalKeyboardKey.keyS, control: true):
                draft.save,
          },
          child: ColoredBox(
            color: c(VectorColor.bg0),
            child: _root
                ? browser(true)
                : Row(
                    children: [
                      if (rail)
                        SizedBox(
                          width: railWidth,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: c(VectorColor.bg2),
                              border: Border(
                                right: BorderSide(
                                  color: c(VectorColor.stroke2),
                                ),
                              ),
                            ),
                            child: Column(
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    8,
                                    8,
                                    6,
                                    6,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Align(
                                          alignment: Alignment.centerLeft,
                                          child: all,
                                        ),
                                      ),
                                      panelSwitch,
                                    ],
                                  ),
                                ),
                                Expanded(
                                  child: ListenableBuilder(
                                    listenable: draft,
                                    builder: (_, _) => browser(false),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (rail)
                        Semantics(
                          label: 'Ширина списка заметок',
                          value: '${railWidth.round()}',
                          increasedValue:
                              '${(railWidth + 20).clamp(204.0, maxWidth).round()}',
                          decreasedValue:
                              '${(railWidth - 20).clamp(204.0, maxWidth).round()}',
                          onIncrease: () => resize(railWidth + 20),
                          onDecrease: () => resize(railWidth - 20),
                          child: MouseRegion(
                            cursor: SystemMouseCursors.resizeColumn,
                            child: GestureDetector(
                              key: const ValueKey('diary-resize'),
                              behavior: HitTestBehavior.opaque,
                              onDoubleTap: () => resize(defaultWidth),
                              onHorizontalDragUpdate: (e) => resize(
                                (_width ?? railWidth).clamp(204.0, maxWidth) +
                                    e.delta.dx,
                                save: false,
                              ),
                              onHorizontalDragEnd: (_) =>
                                  draft._remember(rail: true, width: _width),
                              child: SizedBox(
                                width: 6,
                                child: Center(
                                  child: Container(
                                    width: 2,
                                    height: 34,
                                    color: c(VectorColor.stroke3),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      Expanded(
                        key: const ValueKey('day-editor'),
                        child: Align(
                          alignment: rail
                              ? Alignment.topLeft
                              : Alignment.topCenter,
                          child: Container(
                            margin: EdgeInsets.all(compact ? 0 : 12),
                            decoration: compact
                                ? null
                                : context.workPanel(base: VectorColor.bg1),
                            constraints: BoxConstraints(
                              maxWidth: context.appearance.editorWidth,
                            ),
                            child: Padding(
                              padding: compact
                                  ? const EdgeInsets.fromLTRB(16, 16, 16, 8)
                                  : const EdgeInsets.fromLTRB(20, 15, 20, 14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (!rail)
                                    Row(
                                      children: [
                                        panelSwitch,
                                        all,
                                        if (!current && short)
                                          TextButton(
                                            style: vectorActionStyle(
                                              appearance: context.appearance,
                                            ),
                                            onPressed: _today,
                                            child: const Text('Сегодня'),
                                          ),
                                        const Spacer(),
                                        calendar,
                                      ],
                                    ),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            if (!short) ...[
                                              Text(
                                                '$label  ·  ${weekdays[date.weekday - 1]}',
                                                style: TextStyle(
                                                  color: c(VectorColor.accent),
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              const SizedBox(height: 6),
                                            ],
                                            if (short)
                                              FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: Text.rich(
                                                  TextSpan(
                                                    children: [
                                                      if (label !=
                                                          'Открытая дата')
                                                        TextSpan(
                                                          text: '$label  ·  ',
                                                          style: TextStyle(
                                                            color: c(
                                                              VectorColor
                                                                  .accent,
                                                            ),
                                                          ),
                                                        ),
                                                      TextSpan(
                                                        text:
                                                            '${date.day} ${months[date.month - 1]} ${date.year}',
                                                      ),
                                                    ],
                                                  ),
                                                  style: TextStyle(
                                                    fontSize: 18,
                                                    fontWeight: FontWeight.w700,
                                                    color: c(VectorColor.text1),
                                                  ),
                                                ),
                                              )
                                            else if (compact)
                                              Text(
                                                '${date.day} ${months[date.month - 1]} ${date.year}',
                                                style: TextStyle(
                                                  fontSize: 21,
                                                  fontWeight: FontWeight.w700,
                                                  color: c(VectorColor.text1),
                                                ),
                                              )
                                            else
                                              WorkspaceTitle(
                                                '${date.day} ${months[date.month - 1]} ${date.year}',
                                                Icons.book_outlined,
                                              ),
                                          ],
                                        ),
                                      ),
                                      if (rail) calendar,
                                      if (!current &&
                                          (rail || !short) &&
                                          compact &&
                                          box.maxWidth < 780)
                                        TextButton(
                                          style: vectorActionStyle(
                                            appearance: context.appearance,
                                          ),
                                          onPressed: _today,
                                          child: const Text('Сегодня'),
                                        )
                                      else if (!current && (rail || !short))
                                        TextButton(
                                          onPressed: _today,
                                          child: const Text('Открыть сегодня'),
                                        ),
                                      IconButton(
                                        tooltip: 'Предыдущая запись',
                                        onPressed: older == null
                                            ? null
                                            : () => _open(older),
                                        icon: const VectorIcon(
                                          Icons.chevron_left,
                                          size: 18,
                                        ),
                                      ),
                                      TextButton.icon(
                                        key: const ValueKey('diary-history'),
                                        style: vectorActionStyle(
                                          appearance: context.appearance,
                                        ),
                                        onPressed: _history,
                                        icon: VectorIcon(
                                          Icons.history,
                                          size: 17,
                                          color: c(VectorColor.accent),
                                        ),
                                        label: const Text('Даты'),
                                      ),
                                      IconButton(
                                        tooltip: 'Следующая запись',
                                        onPressed: newer == null
                                            ? null
                                            : () => _open(newer),
                                        icon: const VectorIcon(
                                          Icons.chevron_right,
                                          size: 18,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Expanded(
                                    child: ListenableBuilder(
                                      listenable: draft,
                                      builder: (_, _) {
                                        if (!draft.available ||
                                            !draft._activeNote) {
                                          return const Center(
                                            child: Text('Заметка недоступна'),
                                          );
                                        }
                                        return CallbackShortcuts(
                                          bindings: {
                                            if (draft._composingNew)
                                              const SingleActivator(
                                                LogicalKeyboardKey.escape,
                                              ): _cancelNew,
                                          },
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              if (!rail)
                                                SizedBox(
                                                  height: 40,
                                                  child: _DayNotes(
                                                    today: today,
                                                    draft: draft,
                                                    focus: _focus,
                                                  ),
                                                ),
                                              Divider(
                                                height: 1,
                                                color: c(VectorColor.stroke2),
                                              ),
                                              const SizedBox(height: 12),
                                              if (draft.store.recovery != null)
                                                _DiaryRecovery(
                                                  draft: draft,
                                                  focus: _focus,
                                                ),
                                              if (draft._selected != null)
                                                TextField(
                                                  key: ObjectKey(draft.title),
                                                  controller: draft.title,
                                                  selectAllOnFocus: false,
                                                  readOnly: draft.readOnly,
                                                  onChanged: draft.rename,
                                                  onSubmitted: (_) =>
                                                      _focus.requestFocus(),
                                                  style: TextStyle(
                                                    fontSize: 19,
                                                    fontWeight: FontWeight.w600,
                                                    color: c(VectorColor.text1),
                                                  ),
                                                  decoration:
                                                      InputDecoration.collapsed(
                                                        hintText:
                                                            'Название заметки',
                                                        hintStyle: TextStyle(
                                                          color: c(
                                                            VectorColor.text3,
                                                          ),
                                                        ),
                                                      ),
                                                ),
                                              if (draft._selected != null)
                                                const SizedBox(height: 8),
                                              Expanded(
                                                child: KeyedSubtree(
                                                  key: ObjectKey(
                                                    draft.controller,
                                                  ),
                                                  child: TextField(
                                                    key: const ValueKey(
                                                      'diary-body',
                                                    ),
                                                    controller:
                                                        draft.controller,
                                                    readOnly: draft.readOnly,
                                                    focusNode: _focus,
                                                    expands: true,
                                                    minLines: null,
                                                    maxLines: null,
                                                    textAlignVertical:
                                                        TextAlignVertical.top,
                                                    keyboardType:
                                                        TextInputType.multiline,
                                                    cursorColor: c(
                                                      VectorColor.accent,
                                                    ),
                                                    style: TextStyle(
                                                      fontSize: 16,
                                                      height: 1.55,
                                                      color: c(
                                                        VectorColor.text1,
                                                      ),
                                                    ),
                                                    decoration:
                                                        InputDecoration.collapsed(
                                                          hintText:
                                                              draft.readOnly
                                                              ? 'Нет текста'
                                                              : 'Что хочется запомнить?',
                                                          hintStyle: TextStyle(
                                                            color: c(
                                                              VectorColor.text3,
                                                            ),
                                                          ),
                                                        ),
                                                    onChanged: draft.edit,
                                                  ),
                                                ),
                                              ),
                                              if (!short || !draft.empty)
                                                _DiaryFileBar(
                                                  key: _files,
                                                  draft: draft,
                                                ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                  Divider(
                                    height: 16,
                                    color: c(VectorColor.stroke1),
                                  ),
                                  ListenableBuilder(
                                    listenable: draft,
                                    builder: (_, _) => Row(
                                      children: [
                                        VectorIcon(
                                          draft.failed
                                              ? Icons.error_outline
                                              : draft.readOnly
                                              ? Icons.lock_outline
                                              : draft.dirty
                                              ? Icons.edit_outlined
                                              : draft.empty
                                              ? Icons.book_outlined
                                              : Icons.check_circle_outline,
                                          size: 15,
                                          color: c(
                                            draft.failed
                                                ? VectorColor.danger
                                                : VectorColor.text2,
                                          ),
                                        ),
                                        const SizedBox(width: 6),

                                        Expanded(
                                          child: Text(
                                            draft.failed
                                                ? 'Не сохранено · Черновик остался в памяти'
                                                : draft.readOnly
                                                ? 'Только чтение'
                                                : draft.dirty
                                                ? 'Черновик'
                                                : draft.empty
                                                ? 'Запись появится после ввода текста'
                                                : 'Сохранено в этом пространстве',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: c(
                                                draft.failed
                                                    ? VectorColor.danger
                                                    : VectorColor.text3,
                                              ),
                                            ),
                                          ),
                                        ),
                                        if (rail && draft.available)
                                          _DayNotes(
                                            today: today,
                                            draft: draft,
                                            focus: _focus,
                                            rail: true,
                                          ),
                                        if (draft._composingNew)
                                          TextButton(
                                            key: const ValueKey('diary-cancel'),
                                            onPressed: _cancelNew,
                                            child: const Text(
                                              'Отменить  ·  Esc',
                                            ),
                                          )
                                        else
                                          TextButton(
                                            onPressed:
                                                draft.dirty && !draft._dayLocked
                                                ? draft.save
                                                : null,
                                            child: Text(
                                              draft.failed
                                                  ? 'Повторить'
                                                  : 'Сохранить  ·  Ctrl+S',
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }
}
