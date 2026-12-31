/// Named suggestions in the same display order as the current project.
typedef QuickChoice = ({String id, String label});
typedef QuickTask = ({
  String title,
  String? due,
  String? priority,
  String? assignee,
  String? stageId,
  String? groupId,
});

String _normalize(String word) => word
    .trim()
    .toLowerCase()
    .replaceAll('ё', 'е')
    .replaceAll(RegExp(r'\s+'), ' ');

enum QuickKind { member, group, stage }

typedef QuickTarget = ({
  QuickKind kind,
  String id,
  String label,
  String path,
  String? parent,
});

class QuickToken {
  QuickToken(
    this.start,
    this.end,
    this.options,
    this.choice, {
    this.stale = false,
  });
  final int start, end;
  final List<QuickTarget> options;
  final QuickTarget? choice;
  final bool stale;
  bool get needsChoice => stale || (options.isNotEmpty && choice == null);
}

/// Per draft. Never turn a previously ambiguous prefix into an assignment
/// merely because a member disappeared while the field was open.
class QuickBindings {
  final picks = <String, QuickTarget>{};
  final _seen = <String, QuickTarget?>{};

  // Only for the encrypted local draft. A later name match is not proof
  // that the selected member or stage is still the same object.
  Map<String, dynamic>? snapshot(String text) {
    if (picks.isEmpty && _seen.isEmpty) return null;
    Map<String, dynamic> encode(QuickTarget target) => {
      'kind': target.kind.name,
      'id': target.id,
      'label': target.label,
      'path': target.path,
      'parent': target.parent,
    };
    return {
      'picks': {
        for (final e in picks.entries)
          if (text.contains(e.key)) e.key: encode(e.value),
      },
      'seen': {
        for (final e in _seen.entries)
          e.key: e.value == null ? null : encode(e.value!),
      },
    };
  }

  void restore(Map<String, dynamic>? value) {
    clear();
    if (value == null) return;
    QuickTarget read(Map row) => (
      kind: QuickKind.values.byName(row['kind']),
      id: row['id'],
      label: row['label'],
      path: row['path'],
      parent: row['parent'],
    );
    for (final e in (value['picks'] as Map).entries) {
      picks[e.key] = read(e.value);
    }
    for (final e in (value['seen'] as Map).entries) {
      _seen[e.key] = e.value == null ? null : read(e.value);
    }
  }

  void remember(String text, Iterable<QuickToken> tokens) {
    final current = <String, QuickTarget?>{};
    for (final token in tokens) {
      final word = text.substring(token.start, token.end);
      if (!picks.containsKey(word)) {
        current[word] = _seen.containsKey(word) ? _seen[word] : token.choice;
      }
    }
    _seen
      ..clear()
      ..addAll(current);
  }

  void clear() {
    picks.clear();
    _seen.clear();
  }
}

final _marker = RegExp(r'(?<!\S)([@#])(\[[^\]]*\]|\S*)');
final _continuation = RegExp(r'\s+([^@#!\s]\S*)');

/// Only consume additional words while they still narrow a known name.
/// Bracketed labels are bound to an explicit choice in this draft, never
/// looked up by their display text after the project changes.
Iterable<QuickToken> quickTokens(
  String input,
  List<QuickTarget> targets,
  QuickBindings bindings,
) sync* {
  for (final m in _marker.allMatches(input)) {
    final raw = m[0]!;
    if (raw.endsWith(']') && raw.length > 2 && raw[1] == '[') {
      final picked = bindings.picks[raw];
      if (picked != null && !targets.contains(picked)) {
        yield QuickToken(m.start, m.end, [], null, stale: true);
      } else {
        yield QuickToken(m.start, m.end, [], picked);
      }
      continue;
    }
    final member = m[1] == '@';
    var query = _normalize(m[2]!);
    var end = m.end;
    var matches = targets
        .where(
          (e) =>
              (e.kind == QuickKind.member) == member &&
              _normalize(e.label).startsWith(query),
        )
        .toList();
    while (query.isNotEmpty && matches.isNotEmpty) {
      final more = _continuation.matchAsPrefix(input, end);
      if (more == null) break;
      final extended = '$query ${_normalize(more[1]!)}';
      final narrowed = matches
          .where((e) => _normalize(e.label).startsWith(extended))
          .toList();
      if (narrowed.isEmpty) break;
      matches = narrowed;
      query = extended;
      end = more.end;
    }
    final exact = matches
        .where((e) => _normalize(e.label) == query)
        .singleOrNull;
    final choice = query.isEmpty ? null : exact ?? matches.singleOrNull;
    final word = input.substring(m.start, end);
    final changed =
        bindings._seen.containsKey(word) && bindings._seen[word] != choice;
    yield QuickToken(
      m.start,
      end,
      matches,
      changed ? null : choice,
      stale: changed,
    );
  }
}

String _iso(DateTime day) => day.toIso8601String().substring(0, 10);

String? parseDateToken(String token, DateTime today) {
  final word = token.toLowerCase().replaceFirst(RegExp(r'[.,;:!?]+$'), '');
  final date = DateTime.utc(today.year, today.month, today.day);
  const offsets = {
    'сегодня': 0,
    'завтра': 1,
    'послезавтра': 2,
    'неделя': 7,
    'неделю': 7,
  };
  final offset = offsets[word];
  if (offset != null) return _iso(date.add(Duration(days: offset)));
  if (word == 'месяц') {
    final last = DateTime.utc(date.year, date.month + 2, 0).day;
    return _iso(
      DateTime.utc(date.year, date.month + 1, date.day.clamp(1, last)),
    );
  }
  if (word == 'выходные' || word == 'суббота') {
    return _iso(date.add(Duration(days: (6 - date.weekday) % 7)));
  }
  const short = ['пн', 'вт', 'ср', 'чт', 'пт', 'сб', 'вс'];
  const prefixes = ['пон', 'вто', 'сре', 'чет', 'пят', 'суб', 'вос'];
  final weekday = word.length >= 3 && word.length <= 12
      ? prefixes.indexOf(word.substring(0, 3))
      : short.indexOf(word);
  if (weekday >= 0) {
    final delta = (weekday + 1 - date.weekday) % 7;
    return _iso(date.add(Duration(days: delta == 0 ? 7 : delta)));
  }
  final parts = RegExp(r'^(\d{1,2})\.(\d{1,2})(?:\.(\d{2,4}))?$')
      .firstMatch(word);
  if (parts == null) return null;
  final day = int.parse(parts[1]!);
  final month = int.parse(parts[2]!);
  final yearToken = parts[3];
  var year = yearToken == null ? date.year : int.parse(yearToken);
  if (yearToken?.length == 2) year += 2000;
  var result = DateTime.utc(year, month, day);
  if (result.month != month) return null;
  if (yearToken == null && result.isBefore(date)) {
    result = DateTime.utc(year + 1, month, day);
  }
  return _iso(result);
}

QuickTask parseQuickTask(
  String input, {
  required DateTime today,
  List<QuickChoice> members = const [],
  List<QuickChoice> groups = const [],
  List<QuickChoice> stages = const [],
  Iterable<QuickToken>? resolved,
}) {
  final title = <String>[];
  String? due, priority, assignee, stageId, groupId;
  if (resolved != null) {
    final remaining = StringBuffer();
    int offset = 0;
    for (final token in resolved) {
      if (token.needsChoice) throw StateError('Уточните выбор');
      final choice = token.choice;
      if (choice == null) continue;
      remaining.write(input.substring(offset, token.start));
      offset = token.end;
      switch (choice.kind) {
        case QuickKind.member:
          assignee = choice.id;
        case QuickKind.group:
          groupId = choice.id;
          stageId = null;
        case QuickKind.stage:
          stageId = choice.id;
          groupId = null;
      }
    }
    input = (remaining..write(input.substring(offset))).toString();
  }
  const priorities = {
    '!1': 'high',
    '!2': 'med',
    '!3': 'low',
    '!важно': 'high',
    '!срочно': 'high',
  };
  for (final word in input.trim().split(RegExp(r'\s+'))) {
    final key = _normalize(word);
    if (priorities[key] case final value?) {
      priority = value;
      continue;
    }
    if (key.startsWith('!')) {
      final value = parseDateToken(key.substring(1), today);
      if (value != null) {
        due = value;
        continue;
      }
    }
    if (resolved != null &&
        (word.startsWith(r'\@') || word.startsWith(r'\#'))) {
      title.add(word.substring(1));
      continue;
    }
    if (resolved == null &&
        key.length > 1 &&
        (key.startsWith('@') || key.startsWith('#'))) {
      final query = key.substring(1);
      final options = key.startsWith('@') ? members : groups;
      final matches = options.where(
        (e) => _normalize(e.label).startsWith(query),
      );
      final stage = key.startsWith('#') && matches.isEmpty;
      final pool = stage
          ? stages.where((e) => _normalize(e.label).startsWith(query))
          : matches;
      final found =
          pool.where((e) => _normalize(e.label) == query).singleOrNull ??
          pool.singleOrNull;
      if (found != null) {
        if (stage) {
          stageId = found.id;
        } else if (key.startsWith('@')) {
          assignee = found.id;
        } else {
          groupId = found.id;
        }
        continue;
      }
    }
    title.add(word);
  }
  return (
    title: title.join(' '),
    due: due,
    priority: priority,
    assignee: assignee,
    groupId: groupId,
    stageId: stageId,
  );
}
