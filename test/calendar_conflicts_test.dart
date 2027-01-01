import 'package:flutter_test/flutter_test.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/domain/calendar_conflicts.dart';
import 'package:vector/features/calendar/event_spans.dart';

void main() {
  JsonObject meeting(String a, String b, {String type = 'localInterval'}) => {
    'start': '2027-01-01',
    type: {'from': '2027-01-01T$a', 'until': '2027-01-01T$b', 'allDay': false},
  };
  test('Overlaps use instants and exclusive ends, including nested and adjacent intervals', () {
    final long = meeting('08:00Z', '10:00Z');
    final early = meeting('11:00+03:00', '11:30+03:00', type: 'icsImport');
    final late = meeting('09:30Z', '09:45Z', type: 'taskPlan');
    final adjacent = meeting('10:00Z', '10:30Z');
    final rows = [long, early, late, adjacent];
    expect(calendarConflicts(rows), unorderedEquals([long, early, late]));
    expect(rows.first, same(long));
    expect(calendarConflicts([long, adjacent]), isEmpty);
  });
  test('Do not infer conflicts from dates, free, cancelled, stale or incomplete records', () {
    final real = meeting('11:00Z', '11:30Z');
    expect(
      calendarConflicts([
        real,
        meeting('11:00Z', '11:30Z')..['localTransp'] = 'TRANSPARENT',
        meeting('11:00Z', '11:30Z')..['status'] = 'CANCELLED',
        meeting('11:00Z', '11:30Z')..['localInterval']['allDay'] = true,
        meeting('11:00Z', '11:30Z', type: 'icsImport')
          ..['icsImport']['sourceStart'] = '2026-02-02',
        meeting('11:00', '11:30'),
        meeting('11:20Z', '11:20Z'),
        {'time': '11:05–11:25'},
        {'due': '2027-01-01'},
      ]),
      isEmpty,
    );
  });
  test('Editor ignores its own interval, hidden rows and cancelled imports across midnight', () {
    final overnight = meeting('23:30Z', '23:45Z')
      ..['localInterval']['until'] = '2027-01-02T00:15:00Z';
    final rows = [
      meeting('23:30Z', '23:40Z')..['id'] = 'mine',
      meeting('23:30Z', '23:40Z')..['hidden'] = true,
      meeting('23:30Z', '23:40Z')..['archived'] = true,
      meeting('23:30Z', '23:40Z', type: 'icsImport')
        ..['icsImport']['status'] = 'CANCELLED',
    ];
    expect(firstCalendarConflict(overnight, rows, exclude: 'mine'), isNull);
    final next = meeting('23:30Z', '23:45Z')
      ..['localInterval']['from'] = '2027-01-02T00:00:00Z'
      ..['localInterval']['until'] = '2027-01-02T00:30:00Z';
    expect(
      firstCalendarConflict(overnight, [...rows, next], exclude: 'mine'),
      same(next),
    );
    next['localInterval']['from'] = '2027-01-02T00:15:00Z';
    expect(firstCalendarConflict(overnight, [next], exclude: 'mine'), isNull);
  });
  test('A dense day does not allocate unbounded lanes or hide later days', () {
    final days = List.generate(7, (i) => '2027-01-0${i + 1}');
    final rows = <JsonObject>[
      for (int i = 0; i < 2000; i++) {'start': days.first, 'id': i},
      {'start': days[1], 'id': 'next'},
    ];
    final week = calendarWeeks(days, rows, maxLanes: 2).single;
    expect(week, hasLength(3));
    expect(week.last.lane, 0);
    expect(week.last.event['id'], 'next');
    expect(rows, hasLength(2001));
  });
}
