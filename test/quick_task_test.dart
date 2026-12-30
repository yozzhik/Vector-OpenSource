import 'package:flutter_test/flutter_test.dart';
import 'package:vector/domain/quick_task.dart';

void main() {
  test('calendar arithmetic at month and week boundaries', () {
    final saturday = DateTime(2026, 1, 31, 23, 59);
    expect(parseDateToken('месяц', saturday), '2026-02-28');
    expect(parseDateToken('выходные', saturday), '2026-01-31');
    expect(parseDateToken('сб', saturday), '2026-02-07');
    expect(parseDateToken('1.01', saturday), '2027-01-01');
    expect(parseDateToken('31.02', saturday), isNull);
  });
  test('keeps unknown tokens and matches groups before stages', () {
    final task = parseQuickTask(
      'План !пн !2 #сбо @фед !нет @нет',
      today: DateTime(2026, 12, 26),
      members: [(id: 'm', label: 'Фёдор')],
      stages: [(id: 's', label: 'Сборка')],
      groups: [(id: 'g', label: 'Сборка')],
    );
    expect(task, (
      title: 'План !нет @нет',
      due: '2026-12-28',
      priority: 'med',
      assignee: 'm',
      groupId: 'g',
      stageId: null,
    ));
  });
  test('Ambiguous prefixes are literal outside the project chooser, unique exact wins', () {
    final parsed = parseQuickTask(
      'Тест @ол #про @иван',
      today: DateTime(2030),
      groups: [(id: 'a', label: 'Проверка'), (id: 'b', label: 'Проверка')],
      members: [
        (id: 'm', label: 'Ольга'),
        (id: 'n', label: 'Олег'),
        (id: 'i', label: 'Иванов'),
        (id: 'j', label: 'Иван'),
      ],
    );
    expect(parsed.title, 'Тест @ол #про');
    expect(parsed.assignee, 'j');
    expect(parsed.groupId, isNull);
  });
  test(
    'Revocation cannot turn an ambiguous prefix into a different assignment',
    () {
      final bindings = QuickBindings();
      final targets = [
        for (final name in ['Фёдор', 'Федотов'])
          (
            id: name,
            label: name,
            path: name,
            kind: QuickKind.member,
            parent: null,
          ),
      ];
      const text = 'Монтаж @фед';
      final tokens = quickTokens(text, targets, bindings).toList();
      expect(tokens.single.needsChoice, isTrue);
      bindings.remember(text, tokens);
      final after = quickTokens(text, [targets.first], bindings);
      expect(after.single.needsChoice, isTrue);
      expect(
        () => parseQuickTask(text, today: DateTime(2030), resolved: after),
        throwsStateError,
      );
      expect(
        quickTokens('Монтаж @ФЕДОР', [
          targets.first,
        ], bindings).single.choice?.id,
        'Фёдор',
      );
    },
  );
}
