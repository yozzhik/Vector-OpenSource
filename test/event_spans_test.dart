import 'package:flutter_test/flutter_test.dart';
import 'package:vector/features/calendar/event_spans.dart';

void main() {
  test('inclusive ranges share a lane only after the previous range ends', () {
    final days = List.generate(
      14,
      (i) => DateTime(2026, 12, 7 + i).toIso8601String().substring(0, 10),
    );
    final weeks = calendarWeeks(days, [
      {'start': '2026-11-30', 'end': days[7]},
      {'start': days[7], 'end': days[9]},
      {'start': days[8], 'end': '2027-01-02'},
    ]);
    expect(weeks.first.single.first, 0);
    expect(weeks.first.single.continuesLeft, true);
    expect(weeks.first.single.continuesRight, true);
    expect(weeks.last.map((r) => (r.first, r.last, r.lane)), [
      (0, 0, 0),
      (0, 2, 1),
      (1, 6, 0),
    ]);
    expect(weeks.last.last.continuesRight, true);
  });
}
