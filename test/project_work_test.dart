import 'package:flutter_test/flutter_test.dart';
import 'package:vector/features/projects/project_work.dart';
import 'package:vector/data/vector_document.dart';

void main() {
  test('Moving across 10000 rows keeps filtered tasks in their slots', () {
    final all = <JsonObject>[
      for (var i = 0; i < 10000; i++) {'order': i},
    ];
    final shown = all.where((t) => t['order'].isEven as bool).toList();
    placeWork(all, shown, shown.last, shown.first, true);
    expect(shown.last['order'], 0);
    expect(shown.first['order'], 2);
    expect(all.map((t) => t['order']).toSet(), hasLength(all.length));
    for (var i = 1; i < all.length; i += 2) {
      expect(all[i]['order'], i);
    }
  });
  test('Manual reorder preserves hidden slots across status columns', () {
    final a = <String, dynamic>{'order': 1},
        hidden = <String, dynamic>{'order': 2},
        b = <String, dynamic>{'order': 3},
        c = <String, dynamic>{'order': 4};
    final all = [a, hidden, b, c];
    placeWork(all, [a, b], c, a, true);
    expect(all.map((t) => t['order']), [3, 2, 4, 1]);
    placeWork(all, [c, a, b], c, b, false);
    expect(all.map((t) => t['order']), [1, 2, 3, 4]);
  });
  test(
    'Natural titles, manual ties and undated tasks last in both directions',
    () {
      final rows = <JsonObject>[
        {'title': 'Этап 10', 'order': 3},
        {'title': 'Этап 2', 'due': '2026-03-01', 'order': 1},
        {'title': 'этап 2', 'due': '2026-04-01', 'order': 2},
      ];
      void check(String mode, bool desc, List<int> expected) {
        sortWork(rows, {
          'taskSort': {'mode': mode, 'desc': desc},
        });
        expect(rows.map((t) => t['order']), expected);
      }

      check('alpha', false, [1, 2, 3]);
      check('alpha', true, [3, 1, 2]);
      check('due', false, [1, 2, 3]);
      check('due', true, [2, 1, 3]);
    },
  );
}
