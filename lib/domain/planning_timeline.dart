import '../data/vector_document.dart';

/// Calendar, layout and drag calculations of the global planning prototype
/// (`interface/features/planning/planning.js`), ported to pure Dart.
///
/// All dates are day numbers counted from 1970-01-01 in UTC. The current day
/// is always passed in explicitly (see [planToday]), so tests and callers do
/// not depend on the machine clock or time zone offset.
const planDayMilliseconds = 86400000;
const planNodeWidth = 190.0;
const planAxisLeft = 24.0;
const planScales = <String, double>{'day': 200, 'week': 38, 'month': 12};

const _monthsShort = [
  'янв.',
  'февр.',
  'мар.',
  'апр.',
  'мая',
  'июн.',
  'июл.',
  'авг.',
  'сент.',
  'окт.',
  'нояб.',
  'дек.',
];
const _monthsLong = [
  'январь',
  'февраль',
  'март',
  'апрель',
  'май',
  'июнь',
  'июль',
  'август',
  'сентябрь',
  'октябрь',
  'ноябрь',
  'декабрь',
];
final _datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// Strict `YYYY-MM-DD` date to a day number. Invalid calendar dates such as
/// `2026-02-30` return null, as in the prototype `planDay`.
int? planDay(Object? value) {
  if (value is! String || !_datePattern.hasMatch(value)) return null;
  final year = int.parse(value.substring(0, 4));
  final month = int.parse(value.substring(5, 7));
  final day = int.parse(value.substring(8, 10));
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final date = DateTime.utc(year, month, day);
  if (date.year != year || date.month != month || date.day != day) {
    return null;
  }
  return date.millisecondsSinceEpoch ~/ planDayMilliseconds;
}

/// Day number back to `YYYY-MM-DD` (UTC calendar, like `planISO`).
String planISO(int day) {
  final date = _date(day);
  return '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}

/// Local calendar date of [now] as a day number. The prototype `planToday`
/// uses local year, month and day; the time zone of the machine does not
/// shift the date because no UTC conversion is made here.
int planToday(DateTime now) {
  final value = planDay(
    '${now.year.toString().padLeft(4, '0')}-'
    '${now.month.toString().padLeft(2, '0')}-'
    '${now.day.toString().padLeft(2, '0')}',
  );
  return value!;
}

/// Russian date label of the prototype `planDateFormat` with UTC time zone.
String formatPlanDay(int day) {
  final date = _date(day);
  return '${date.day} ${_monthsShort[date.month - 1]} ${date.year} г.';
}

/// Russian month label of the prototype `planMonthFormat` with UTC time zone.
String formatPlanMonth(int day) {
  final date = _date(day);
  return '${_monthsLong[date.month - 1]} ${date.year} г.';
}

class PlanTimelinePosition {
  const PlanTimelinePosition({
    required this.x,
    required this.y,
    required this.day,
  });

  final double x;
  final double y;
  final int? day;
}

class PlanTimelineTick {
  const PlanTimelineTick({
    required this.day,
    required this.x,
    required this.label,
  });

  final int day;
  final double x;
  final String label;
}

class PlanTimelineLayout {
  const PlanTimelineLayout({
    required this.positions,
    required this.width,
    required this.height,
    required this.start,
    required this.end,
    required this.px,
    required this.boundary,
    required this.ticks,
    required this.todayX,
    required this.undatedCount,
  });

  final Map<String, PlanTimelinePosition> positions;
  final double width;
  final double height;
  final int start;
  final int end;
  final double px;
  final double boundary;
  final List<PlanTimelineTick> ticks;
  final double todayX;
  final int undatedCount;
}

/// Horizontal chronology layout of `planTimelineLayout`. Nodes with the same
/// due date keep their input order and get separate lanes; undated nodes are
/// placed in a zone to the right of [boundary]. Nodes are not modified.
PlanTimelineLayout planTimelineLayout(
  Iterable<JsonObject> nodes, {
  String unit = 'week',
  required int today,
}) {
  final dated = <({String key, int day, int order})>[];
  final undated = <String>[];
  var order = 0;
  for (final node in nodes) {
    final key = '${node['id']}';
    final day = planDay(node['due']);
    if (day == null) {
      undated.add(key);
    } else {
      dated.add((key: key, day: day, order: order));
    }
    order++;
  }
  dated.sort((a, b) {
    final byDay = a.day.compareTo(b.day);
    return byDay != 0 ? byDay : a.order.compareTo(b.order);
  });

  final padding = unit == 'day'
      ? 2
      : unit == 'month'
      ? 30
      : 7;
  final firstDay = dated.isNotEmpty ? dated.first.day : today;
  final lastDay = dated.isNotEmpty ? dated.last.day : today;
  var start = (today < firstDay ? today : firstDay) - padding;
  var end = (today > lastDay ? today : lastDay) + padding;
  if (unit == 'week') {
    start -= (_jsWeekday(start) + 6) % 7;
    end += 6 - ((_jsWeekday(end) + 6) % 7);
  }
  if (unit == 'month') {
    start = _monthStart(start);
    end = _monthStartOfNext(end) - 1;
  }
  final scale = planScales[unit] ?? 38;
  final range = end - start + 1;
  final denominator = range < 1 ? 1 : range;
  final px = scale < 750000 / denominator ? scale : 750000 / denominator;

  double xFor(int day) => planAxisLeft + (day - start) * px;

  final boundary = xFor(end + 1) + planNodeWidth + 32;
  final lanes = <double>[];
  final positions = <String, PlanTimelinePosition>{};
  for (final item in dated) {
    final x = xFor(item.day);
    var lane = lanes.indexWhere((right) => right + 28 <= x);
    if (lane < 0) {
      lane = lanes.length;
      lanes.add(x + planNodeWidth);
    } else {
      lanes[lane] = x + planNodeWidth;
    }
    positions[item.key] = PlanTimelinePosition(
      x: x,
      y: 111 + lane * 106,
      day: item.day,
    );
  }
  for (var i = 0; i < undated.length; i++) {
    positions[undated[i]] = PlanTimelinePosition(
      x: boundary + 24,
      y: 111 + i * 106,
      day: null,
    );
  }

  final ticks = <PlanTimelineTick>[];
  final minGap = unit == 'day'
      ? 95
      : unit == 'week'
      ? 110
      : 120;
  var tick = start;
  var lastX = double.negativeInfinity;
  while (tick <= end) {
    final x = xFor(tick);
    if (x - lastX >= minGap) {
      ticks.add(
        PlanTimelineTick(
          day: tick,
          x: x,
          label: unit == 'month' ? formatPlanMonth(tick) : formatPlanDay(tick),
        ),
      );
      lastX = x;
    }
    if (unit == 'month') {
      final date = _date(tick);
      tick =
          DateTime.utc(date.year, date.month + 1, 1).millisecondsSinceEpoch ~/
          planDayMilliseconds;
    } else {
      tick += unit == 'week' ? 7 : _maxInt(1, (minGap / px).floor());
    }
  }

  final width = _maxDouble(800, boundary + (undated.isNotEmpty ? 240 : 0));
  final lanesCount = _maxInt(lanes.length, undated.length);
  final height = _maxDouble(420, 160 + lanesCount * 106);
  return PlanTimelineLayout(
    positions: positions,
    width: width,
    height: height,
    start: start,
    end: end,
    px: px,
    boundary: boundary,
    ticks: ticks,
    todayX: xFor(today),
    undatedCount: undated.length,
  );
}

class PlanMapPosition {
  const PlanMapPosition({
    required this.depth,
    required this.x,
    required this.y,
  });

  final int depth;
  final double x;
  final double y;
}

class PlanMapLayout {
  const PlanMapLayout({
    required this.positions,
    required this.width,
    required this.height,
  });

  final Map<String, PlanMapPosition> positions;
  final double width;
  final double height;
}

/// Free map layout of `planLayout`. Nodes with finite `x` and `y` keep their
/// coordinates (clamped to 20 and 30); the rest is placed by tree depth and
/// leaf order. The walk is iterative, so deep trees do not overflow.
PlanMapLayout planLayout(Iterable<JsonObject> nodes) {
  final list = nodes.toList();
  final seen = <Object?>{};
  final raw = <String, ({int depth, double y})>{};
  final ids = <Object?>{for (final node in list) node['id']};
  final children = <Object?, List<JsonObject>>{};
  for (final node in list) {
    (children[node['parent']] ??= []).add(node);
  }
  var leaves = 0;

  List<JsonObject> kidsOf(JsonObject node) => [
    for (final kid in children[node['id']] ?? const <JsonObject>[])
      if (!seen.contains(kid['id'])) kid,
  ];

  double? walk(JsonObject start, int depth) {
    if (!seen.add(start['id'])) return null;
    final stack = <_MapFrame>[_MapFrame(start, depth, kidsOf(start))];
    double? result;
    while (stack.isNotEmpty) {
      final frame = stack.last;
      if (frame.next < frame.kids.length) {
        final kid = frame.kids[frame.next++];
        if (!seen.add(kid['id'])) continue;
        stack.add(_MapFrame(kid, frame.depth + 1, kidsOf(kid)));
        continue;
      }
      stack.removeLast();
      final y = frame.first != null
          ? (frame.first! + frame.last!) / 2
          : 60.0 + leaves++ * 92;
      raw['${frame.node['id']}'] = (depth: frame.depth, y: y);
      result = y;
      if (stack.isNotEmpty) {
        final parent = stack.last;
        parent.first ??= y;
        parent.last = y;
      }
    }
    return result;
  }

  for (final node in list) {
    if (!ids.contains(node['parent'])) {
      walk(node, 0);
    }
  }
  for (final node in list) {
    walk(node, 0);
  }

  var maxDepth = 0;
  for (final position in raw.values) {
    if (position.depth > maxDepth) maxDepth = position.depth;
  }
  final placed = <String, ({int depth, double y, double x})>{
    for (final entry in raw.entries)
      entry.key: (
        depth: entry.value.depth,
        y: entry.value.y,
        x: 40 + (maxDepth - entry.value.depth) * 250,
      ),
  };
  for (final node in list) {
    var position = placed['${node['id']}'];
    if (position == null) continue;
    final x = node['x'];
    final y = node['y'];
    if (x is num && x.isFinite && y is num && y.isFinite) {
      position = (
        depth: position.depth,
        x: x < 20 ? 20.0 : x.toDouble(),
        y: y < 30 ? 30.0 : y.toDouble(),
      );
      placed['${node['id']}'] = position;
    }
  }

  var width = _maxDouble(800, (maxDepth + 1) * 250 + 80);
  var height = _maxDouble(420, leaves * 92 + 80);
  final positions = <String, PlanMapPosition>{};
  for (final entry in placed.entries) {
    final position = entry.value;
    positions[entry.key] = PlanMapPosition(
      depth: position.depth,
      x: position.x,
      y: position.y,
    );
    width = _maxDouble(width, position.x + 240);
    height = _maxDouble(height, position.y + 100);
  }
  return PlanMapLayout(positions: positions, width: width, height: height);
}

typedef PlanPoint = ({num x, num y});

/// Shared cubic control points for the native painter and the SVG reference.
typedef PlanCurve = ({num start, num c1, num c2, num end});

PlanCurve planCurve(PlanPoint a, PlanPoint b, {bool timeline = false}) {
  if (!timeline) {
    return (start: a.x + planNodeWidth, c1: a.x + 220, c2: b.x - 30, end: b.x);
  }
  final forward = b.x >= a.x + planNodeWidth;
  final backward = a.x >= b.x + planNodeWidth;
  if (forward || backward) {
    final ax = a.x + (forward ? planNodeWidth : 0);
    final bx = b.x + (forward ? 0 : planNodeWidth);
    final mid = (ax + bx) / 2;
    return (start: ax, c1: mid, c2: mid, end: bx);
  }
  final ax = a.x + planNodeWidth;
  final bx = b.x + planNodeWidth;
  final edge = ax > bx ? ax : bx;
  final mid = edge + 24;
  return (start: ax, c1: mid, c2: mid, end: bx);
}

String planPath(PlanPoint a, PlanPoint b, {bool timeline = false}) {
  final c = planCurve(a, b, timeline: timeline);
  return 'M${_formatNumber(c.start)} ${_formatNumber(a.y)} '
      'C${_formatNumber(c.c1)} ${_formatNumber(a.y)},'
      '${_formatNumber(c.c2)} ${_formatNumber(b.y)},'
      '${_formatNumber(c.end)} ${_formatNumber(b.y)}';
}

/// Result of dragging a node in the chronology: the day under the pointer
/// and the snapped node position. `day == null` means the node stays undated
/// (the prototype does not clear an existing due date by dragging).
class PlanTimelineDragTarget {
  const PlanTimelineDragTarget({required this.day, required this.x});

  final int? day;
  final double x;
}

/// Target of a horizontal chronology drag from [startLeft] by [deltaX].
/// A dated node is clamped to [PlanTimelineLayout.start]..end and snapped to
/// the nearest day. An undated node keeps its due date empty while the
/// pointer is in the undated zone (`x >= boundary`).
PlanTimelineDragTarget planTimelineDragTarget({
  required PlanTimelineLayout layout,
  required num startLeft,
  required num deltaX,
  required bool undated,
}) {
  final raw = startLeft + deltaX;
  if (undated && raw >= layout.boundary) {
    return PlanTimelineDragTarget(day: null, x: startLeft.toDouble());
  }
  final offset = ((raw - planAxisLeft) / layout.px + 0.5).floor();
  final rawDay = layout.start + offset;
  final day = rawDay < layout.start
      ? layout.start
      : rawDay > layout.end
      ? layout.end
      : rawDay;
  return PlanTimelineDragTarget(
    day: day,
    x: planAxisLeft + (day - layout.start) * layout.px,
  );
}

/// Free map drag result of the prototype: `left = max(20, start + dx/zoom)`,
/// `top = max(0, start + dy/zoom)`, stored node `y = top + 30`.
({double x, double y}) planMapDragPosition({
  required num startLeft,
  required num startTop,
  required num deltaX,
  required num deltaY,
  num zoom = 1,
}) {
  final left = startLeft + deltaX / zoom;
  final top = startTop + deltaY / zoom;
  return (
    x: left < 20 ? 20 : left.toDouble(),
    y: (top < 0 ? 0 : top.toDouble()) + 30,
  );
}

class _MapFrame {
  _MapFrame(this.node, this.depth, this.kids);

  final JsonObject node;
  final int depth;
  final List<JsonObject> kids;
  int next = 0;
  double? first;
  double? last;
}

DateTime _date(int day) =>
    DateTime.fromMillisecondsSinceEpoch(day * planDayMilliseconds, isUtc: true);

int _jsWeekday(int day) => _date(day).weekday % 7;

int _monthStart(int day) {
  final date = _date(day);
  return DateTime.utc(date.year, date.month, 1).millisecondsSinceEpoch ~/
      planDayMilliseconds;
}

int _monthStartOfNext(int day) {
  final date = _date(day);
  return DateTime.utc(date.year, date.month + 1, 1).millisecondsSinceEpoch ~/
      planDayMilliseconds;
}

double _maxDouble(double a, num b) => a > b ? a : b.toDouble();

int _maxInt(int a, int b) => a > b ? a : b;

String _formatNumber(num value) {
  if (value is int) return value.toString();
  if (value == value.truncateToDouble()) return value.toInt().toString();
  return value.toString();
}
