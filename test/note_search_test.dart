import 'package:flutter_test/flutter_test.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/domain/note_search.dart';

void main() {
  test(
    'Title first, duplicate labels, draft text, hidden and archived notes',
    () {
      final rows = <JsonObject>[
        {'id': 'a', 'title': 'Черновик', 'body': 'Ёлка'},
        {'id': 'b', 'title': 'Елка', 'body': 'Ёлка'},
        {'id': 'c', 'title': 'Елка', 'body': '', 'archived': true},
        {'id': 'd', 'title': 'Елка', 'hidden': true},
        {'id': 'e', 'title': 'Елка'},
      ];
      final q = NoteQuery('  ЕЛКА ');
      expect(q.search(rows), [rows[1], rows[4], rows[0]]);
      expect(
        q.search(
          rows,
          draft: rows[0],
          draftTitle: 'Новое',
          draftBody: 'Изменено',
        ),
        [rows[1], rows[4]],
      );
      expect(rows[0]['body'], 'Ёлка');
      expect(NoteQuery(' ').search(rows), isEmpty);
    },
  );

  test('Source offsets cover repeats, emoji, CRLF and aliases without rewriting markup', () {
    final q = NoteQuery('ель');
    const title = 'Ель и ЕЛЬ';
    const body = '🎄 **Ель**\r\n[[note:q|Ель]] и ель';
    final found = NoteMatches(q, title, body);
    expect(found.length, 5);
    expect(found.lowerBound(true, 1), 1);
    expect(found.lowerBound(false, 0), 2);
    expect(found.lowerBound(false, body.length), 5);
    expect(found[2].start, body.indexOf('Ель'));
    expect(found[3].start, body.indexOf('|') + 1);
    for (int i = 0; i < found.length; i++) {
      final range = found[i];
      expect(
        (range.title ? title : body)
            .substring(range.start, range.end)
            .toLowerCase(),
        'ель',
      );
    }
    expect(q.excerpt(body).match, 'Ель');
    expect(NoteQuery('[[').excerpt(body).match, '[[');
    expect(NoteMatches(NoteQuery('аа'), '', 'ааааа').length, 2);
    expect(NoteMatches(NoteQuery(' '), '', '').length, 0);
  });

  test('A repeated heading is matched in both fields and snippets preserve surrogate pairs', () {
    final label = '🍋12345678лимон';
    final query = NoteQuery('лимон');
    final shown = query.excerpt(label);
    expect(shown.before, '🍋12345678');
    expect(shown.match, 'лимон');
    expect(NoteMatches(query, label, label).length, 2);
    final text = "${List.filled(109, 'x').join()}🍋";
    expect(query.excerpt(text).after.length, 109);
  });
}
