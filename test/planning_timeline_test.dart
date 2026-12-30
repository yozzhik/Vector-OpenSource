import 'package:flutter_test/flutter_test.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/domain/planning_timeline.dart';
import 'package:vector/domain/planning_tree.dart';

const _today = 20814; // 2026-12-27, like planDay('2026-12-27')

List<JsonObject> _nodes() => [
  {'id': 'goal', 'due': '2027-01-05', 'x': 999, 'y': 200},
  {'id': 'early', 'parent': 'goal', 'due': '2026-12-27', 'x': 25, 'y': 40},
  {'id': 'same', 'due': '2026-12-27'},
  {'id': 'undated'},
];

num _n(double value) =>
    value == value.truncateToDouble() ? value.toInt() : value;

Map<String, dynamic> _timelineJson(PlanTimelineLayout layout) => {
  'positions': {
    for (final entry in layout.positions.entries)
      entry.key: {
        'x': _n(entry.value.x),
        'y': _n(entry.value.y),
        'day': entry.value.day,
      },
  },
  'width': _n(layout.width),
  'height': _n(layout.height),
  'start': layout.start,
  'end': layout.end,
  'px': _n(layout.px),
  'boundary': _n(layout.boundary),
  'ticks': [
    for (final tick in layout.ticks)
      {'day': tick.day, 'x': _n(tick.x), 'label': tick.label},
  ],
  'todayX': _n(layout.todayX),
  'undatedCount': layout.undatedCount,
};

Map<String, dynamic> _mapJson(PlanMapLayout layout) => {
  'positions': {
    for (final entry in layout.positions.entries)
      entry.key: {
        'depth': entry.value.depth,
        'x': _n(entry.value.x),
        'y': _n(entry.value.y),
      },
  },
  'width': _n(layout.width),
  'height': _n(layout.height),
};

void main() {
  group('calendar dates', () {
    test('planDay is strict and crosses year boundaries', () {
      for (final invalid in [
        '2026-02-30',
        '2026-02-29',
        '2026-13-01',
        '2026-00-10',
        '2026-1-5',
        '',
        'abc',
        '2026-12-27 ',
        null,
        20814,
      ]) {
        expect(planDay(invalid), isNull, reason: '$invalid');
      }
      expect(planDay('2028-02-29'), isNotNull);
      expect(planDay('2024-02-29'), isNotNull);
      expect(planISO(planDay('2028-02-29')!), '2028-02-29');
      expect(planDay('2027-01-01')! - planDay('2026-12-31')!, 1);
      expect(planDay('2027-01-01'), planDay('2026-12-31')! + 1);
      expect(planDay('2026-03-01')! - planDay('2026-02-28')!, 1);
      expect(planDay('2026-12-27'), _today);
    });

    test('day numbers match the JavaScript planDay values', () {
      const expected = {
        '2026-12-27': 20814,
        '2026-01-01': 20454,
        '2026-01-31': 20484,
        '2026-02-28': 20512,
        '2026-03-01': 20513,
        '2026-12-31': 20818,
        '2027-01-01': 20819,
        '2028-02-29': 21243,
        '2024-02-29': 19782,
        '0000-01-01': -719528,
        '9999-12-31': 2932896,
      };
      for (final entry in expected.entries) {
        expect(planDay(entry.key), entry.value, reason: entry.key);
        expect(planISO(entry.value), entry.key);
      }
    });

    test('planToday uses the explicit date without time zone shift', () {
      expect(planToday(DateTime(2026, 12, 27, 23, 59)), _today);
      expect(planToday(DateTime(2026, 12, 27, 0, 1)), _today);
      expect(planToday(DateTime.utc(2026, 12, 27, 23, 30)), _today);
      expect(planToday(DateTime.utc(2027, 1, 1)), planDay('2027-01-01'));
      // Полночь по UTC и местному времени не сдвигает календарный день.
      expect(planISO(planToday(DateTime(2026, 3, 1, 0, 0))), '2026-03-01');
      expect(planISO(planToday(DateTime(2026, 3, 1, 23, 59))), '2026-03-01');
    });

    test('Russian labels match the prototype Intl output', () {
      expect(formatPlanDay(planDay('2026-12-27')!), '27 дек. 2026 г.');
      expect(formatPlanDay(planDay('2026-01-01')!), '1 янв. 2026 г.');
      expect(formatPlanDay(planDay('2026-02-28')!), '28 февр. 2026 г.');
      expect(formatPlanDay(planDay('2026-03-01')!), '1 мар. 2026 г.');
      expect(formatPlanDay(planDay('2026-05-01')!), '1 мая 2026 г.');
      expect(formatPlanDay(planDay('2026-06-15')!), '15 июн. 2026 г.');
      expect(formatPlanDay(planDay('2026-07-15')!), '15 июл. 2026 г.');
      expect(formatPlanDay(planDay('2028-02-29')!), '29 февр. 2028 г.');
      expect(formatPlanMonth(planDay('2026-12-15')!), 'декабрь 2026 г.');
      expect(formatPlanMonth(planDay('2027-01-01')!), 'январь 2027 г.');
      expect(formatPlanMonth(planDay('2026-05-01')!), 'май 2026 г.');
    });
  });

  group('timeline layout', () {
    test('day mode matches the JavaScript layout', () {
      final layout = planTimelineLayout(_nodes(), unit: 'day', today: _today);
      expect(_timelineJson(layout), {
        'positions': {
          'early': {'x': 424, 'y': 111, 'day': 20814},
          'same': {'x': 424, 'y': 217, 'day': 20814},
          'goal': {'x': 2224, 'y': 111, 'day': 20823},
          'undated': {'x': 3070, 'y': 111, 'day': null},
        },
        'width': 3286,
        'height': 420,
        'start': 20812,
        'end': 20825,
        'px': 200,
        'boundary': 3046,
        'ticks': [
          {'day': 20812, 'x': 24, 'label': '25 дек. 2026 г.'},
          {'day': 20813, 'x': 224, 'label': '26 дек. 2026 г.'},
          {'day': 20814, 'x': 424, 'label': '27 дек. 2026 г.'},
          {'day': 20815, 'x': 624, 'label': '28 дек. 2026 г.'},
          {'day': 20816, 'x': 824, 'label': '29 дек. 2026 г.'},
          {'day': 20817, 'x': 1024, 'label': '30 дек. 2026 г.'},
          {'day': 20818, 'x': 1224, 'label': '31 дек. 2026 г.'},
          {'day': 20819, 'x': 1424, 'label': '1 янв. 2027 г.'},
          {'day': 20820, 'x': 1624, 'label': '2 янв. 2027 г.'},
          {'day': 20821, 'x': 1824, 'label': '3 янв. 2027 г.'},
          {'day': 20822, 'x': 2024, 'label': '4 янв. 2027 г.'},
          {'day': 20823, 'x': 2224, 'label': '5 янв. 2027 г.'},
          {'day': 20824, 'x': 2424, 'label': '6 янв. 2027 г.'},
          {'day': 20825, 'x': 2624, 'label': '7 янв. 2027 г.'},
        ],
        'todayX': 424,
        'undatedCount': 1,
      });
    });

    test('week mode matches the JavaScript layout', () {
      final layout = planTimelineLayout(_nodes(), unit: 'week', today: _today);
      expect(_timelineJson(layout), {
        'positions': {
          'early': {'x': 518, 'y': 111, 'day': 20814},
          'same': {'x': 518, 'y': 217, 'day': 20814},
          'goal': {'x': 860, 'y': 111, 'day': 20823},
          'undated': {'x': 1600, 'y': 111, 'day': null},
        },
        'width': 1816,
        'height': 420,
        'start': 20801,
        'end': 20835,
        'px': 38,
        'boundary': 1576,
        'ticks': [
          {'day': 20801, 'x': 24, 'label': '14 дек. 2026 г.'},
          {'day': 20808, 'x': 290, 'label': '21 дек. 2026 г.'},
          {'day': 20815, 'x': 556, 'label': '28 дек. 2026 г.'},
          {'day': 20822, 'x': 822, 'label': '4 янв. 2027 г.'},
          {'day': 20829, 'x': 1088, 'label': '11 янв. 2027 г.'},
        ],
        'todayX': 518,
        'undatedCount': 1,
      });
    });

    test('month mode matches the JavaScript layout', () {
      final layout = planTimelineLayout(_nodes(), unit: 'month', today: _today);
      expect(_timelineJson(layout), {
        'positions': {
          'early': {'x': 696, 'y': 111, 'day': 20814},
          'same': {'x': 696, 'y': 217, 'day': 20814},
          'goal': {'x': 804, 'y': 323, 'day': 20823},
          'undated': {'x': 1710, 'y': 111, 'day': null},
        },
        'width': 1926,
        'height': 478,
        'start': 20758,
        'end': 20877,
        'px': 12,
        'boundary': 1686,
        'ticks': [
          {'day': 20758, 'x': 24, 'label': 'ноябрь 2026 г.'},
          {'day': 20788, 'x': 384, 'label': 'декабрь 2026 г.'},
          {'day': 20819, 'x': 756, 'label': 'январь 2027 г.'},
          {'day': 20850, 'x': 1128, 'label': 'февраль 2027 г.'},
        ],
        'todayX': 696,
        'undatedCount': 1,
      });
    });

    test('empty layouts and repeated dates match JavaScript', () {
      expect(
        _timelineJson(planTimelineLayout([], unit: 'week', today: _today)),
        {
          'positions': {},
          'width': 1044,
          'height': 420,
          'start': 20801,
          'end': 20821,
          'px': 38,
          'boundary': 1044,
          'ticks': [
            {'day': 20801, 'x': 24, 'label': '14 дек. 2026 г.'},
            {'day': 20808, 'x': 290, 'label': '21 дек. 2026 г.'},
            {'day': 20815, 'x': 556, 'label': '28 дек. 2026 г.'},
          ],
          'todayX': 518,
          'undatedCount': 0,
        },
      );
      expect(
        planTimelineLayout([], unit: 'day', today: _today).width,
        greaterThanOrEqualTo(800),
      );
      final many = [
        for (var i = 0; i < 40; i++)
          <String, dynamic>{'id': 'n$i', 'due': '2026-12-27'},
      ];
      final lanes = planTimelineLayout(many, unit: 'week', today: _today);
      expect(lanes.positions['n0']!.x, 518);
      expect(lanes.positions['n0']!.y, 111);
      expect(lanes.positions['n5']!.x, 518);
      expect(lanes.positions['n5']!.y, 641);
      expect(lanes.height, 4400);
      expect(lanes.width, 1044);
      expect(lanes.boundary, 1044);
      // Одинаковые даты сохраняют порядок входа.
      final first = planTimelineLayout(
        [
          {'id': 'first', 'due': '2026-12-27'},
          {'id': 'second', 'due': '2026-12-27'},
        ],
        unit: 'week',
        today: _today,
      );
      expect(first.positions['first']!.y, 111);
      expect(first.positions['second']!.y, 217);
    });

    test('month mode handles month and year transitions and leap years', () {
      final leap = planTimelineLayout(
        [
          {'id': 'a', 'due': '2024-02-29'},
          {'id': 'b', 'due': '2024-03-01'},
          {'id': 'c', 'due': '2023-12-31'},
        ],
        unit: 'month',
        today: planDay('2024-02-29')!,
      );
      expect(_timelineJson(leap), {
        'positions': {
          'c': {'x': 384, 'y': 111, 'day': 19722},
          'a': {'x': 1104, 'y': 111, 'day': 19782},
          'b': {'x': 1116, 'y': 217, 'day': 19783},
        },
        'width': 1710,
        'height': 420,
        'start': 19692,
        'end': 19813,
        'px': 12,
        'boundary': 1710,
        'ticks': [
          {'day': 19692, 'x': 24, 'label': 'декабрь 2023 г.'},
          {'day': 19723, 'x': 396, 'label': 'январь 2024 г.'},
          {'day': 19754, 'x': 768, 'label': 'февраль 2024 г.'},
          {'day': 19783, 'x': 1116, 'label': 'март 2024 г.'},
        ],
        'todayX': 1104,
        'undatedCount': 0,
      });
      final year = planTimelineLayout(
        [
          {'id': 'jan', 'due': '2027-01-05'},
          {'id': 'dec', 'due': '2026-12-31'},
        ],
        unit: 'month',
        today: planDay('2026-12-27')!,
      );
      expect(year.ticks.map((t) => planISO(t.day)), [
        '2026-11-01',
        '2026-12-01',
        '2027-01-01',
        '2027-02-01',
      ]);
      expect(year.positions['dec']!.x, 744);
      expect(year.positions['jan']!.x, 804);
      expect(year.positions['jan']!.y, 217);
      expect(year.todayX, 696);
      for (final unit in ['day', 'week', 'month']) {
        final layout = planTimelineLayout(
          [
            {'id': 'leap', 'due': '2028-02-29'},
          ],
          unit: unit,
          today: planDay('2028-02-29')!,
        );
        expect(layout.positions['leap']!.day, 21243);
        expect(layout.undatedCount, 0);
      }
    });

    test('layout does not modify nodes or free map coordinates', () {
      final nodes = _nodes();
      final snapshot = nodes.toString();
      planTimelineLayout(nodes, unit: 'month', today: _today);
      planLayout(nodes);
      expect(nodes.toString(), snapshot);
      expect(planLayout(nodes).positions['goal']!.x, 999);
      expect(planLayout(nodes).positions['goal']!.y, 200);
    });
  });

  group('map layout', () {
    test('matches the JavaScript layout', () {
      expect(_mapJson(planLayout(_nodes())), {
        'positions': {
          'early': {'depth': 1, 'x': 25, 'y': 40},
          'goal': {'depth': 0, 'x': 999, 'y': 200},
          'same': {'depth': 0, 'x': 290, 'y': 152},
          'undated': {'depth': 0, 'x': 290, 'y': 244},
        },
        'width': 1239,
        'height': 420,
      });
      final empty = planLayout(const []);
      expect(empty.positions, isEmpty);
      expect(empty.width, 800);
      expect(empty.height, 420);
    });

    test('deep tree and cycles are safe', () {
      const depth = 10000;
      final chain = <JsonObject>[
        for (var i = 0; i < depth; i++)
          {'id': 'n$i', 'parent': i == 0 ? null : 'n${i - 1}'},
      ];
      final layout = planLayout(chain);
      expect(layout.positions.length, depth);
      expect(layout.positions['n0']!.depth, 0);
      // Корень находится справа, каждый следующий уровень левее на 250 px.
      expect(layout.positions['n0']!.x, 40 + 9999 * 250);
      expect(layout.positions['n9999']!.depth, 9999);
      expect(layout.positions['n9999']!.x, 40);
      expect(layout.positions['n0']!.y, 60);
      expect(layout.width, 2500080);
      expect(layout.height, 420);
      final cyclic = planLayout([
        {'id': 'a', 'parent': 'b'},
        {'id': 'b', 'parent': 'a'},
        {'id': 'c', 'parent': 'c'},
      ]);
      expect(cyclic.positions.keys.toSet(), {'a', 'b', 'c'});
    });
  });

  group('connections and drags', () {
    test('planPath matches the JavaScript strings', () {
      expect(
        planPath((x: 100, y: 100), (x: 300, y: 200), timeline: true),
        'M290 100 C295 100,295 200,300 200',
      );
      expect(
        planPath((x: 100, y: 100), (x: 0, y: 200), timeline: true),
        'M290 100 C314 100,314 200,190 200',
      );
      expect(
        planPath((x: 100, y: 100), (x: 100, y: 200), timeline: true),
        'M290 100 C314 100,314 200,290 200',
      );
      expect(
        planPath((x: 100, y: 100), (x: 200, y: 200)),
        'M290 100 C320 100,170 200,200 200',
      );
    });

    test('dragging in the chronology changes the due date only', () {
      final data = <String, dynamic>{
        'activeWs': 'ws',
        'planning': _nodes().map((n) => Map<String, dynamic>.of(n)).toList(),
      };
      final layout = planTimelineLayout(
        planningNodes(data),
        unit: 'week',
        today: _today,
      );
      final early = layout.positions['early']!;
      final target = planTimelineDragTarget(
        layout: layout,
        startLeft: early.x,
        deltaX: 342,
        undated: false,
      );
      expect(target.day, 20823);
      expect(target.x, 860);
      setPlanningNodeDue(
        data,
        spaceId: 'ws',
        nodeId: 'early',
        due: planISO(target.day!),
      );
      final node = planningNodes(data).firstWhere((n) => n['id'] == 'early');
      expect(node['due'], '2027-01-05');
      expect(node['x'], 25);
      expect(node['y'], 40);

      // Ограничение краями шкалы.
      expect(
        planTimelineDragTarget(
          layout: layout,
          startLeft: early.x,
          deltaX: 100000,
          undated: false,
        ).day,
        layout.end,
      );
      expect(
        planTimelineDragTarget(
          layout: layout,
          startLeft: early.x,
          deltaX: -100000,
          undated: false,
        ).day,
        layout.start,
      );
    });

    test('undated node keeps its due date in the undated zone', () {
      final layout = planTimelineLayout(_nodes(), unit: 'week', today: _today);
      final undated = layout.positions['undated']!;
      final stay = planTimelineDragTarget(
        layout: layout,
        startLeft: undated.x,
        deltaX: 10,
        undated: true,
      );
      expect(stay.day, isNull);
      expect(stay.x, undated.x);
      final inside = planTimelineDragTarget(
        layout: layout,
        startLeft: undated.x,
        deltaX: -1000,
        undated: true,
      );
      expect(inside.day, 20816);
      expect(inside.x, 594);
      expect(planISO(inside.day!), '2026-12-29');
      // Узел со сроком нельзя перетащить в зону без срока.
      final dated = planTimelineDragTarget(
        layout: layout,
        startLeft: layout.positions['early']!.x,
        deltaX: 100000,
        undated: false,
      );
      expect(dated.day, layout.end);
    });

    test('map drag clamps to bounds and respects zoom', () {
      final still = planMapDragPosition(
        startLeft: 55,
        startTop: 70,
        deltaX: 0,
        deltaY: 0,
      );
      expect(still.x, 55);
      expect(still.y, 100);
      final clamped = planMapDragPosition(
        startLeft: 10,
        startTop: -50,
        deltaX: -100,
        deltaY: -100,
      );
      expect(clamped.x, 20);
      expect(clamped.y, 30);
      final zoomed = planMapDragPosition(
        startLeft: 55,
        startTop: 70,
        deltaX: 20,
        deltaY: 20,
        zoom: 2,
      );
      expect(zoomed.x, 65);
      expect(zoomed.y, 110);
      final data = <String, dynamic>{
        'activeWs': 'ws',
        'planning': [
          {'id': 'goal', 'parent': null, 'title': 'Цель', 'done': false},
        ],
      };
      movePlanningNode(
        data,
        spaceId: 'ws',
        nodeId: 'goal',
        x: zoomed.x,
        y: zoomed.y,
      );
      expect(planningNodes(data).single['x'], 65);
      expect(planningNodes(data).single['y'], 110);
    });
  });
}
