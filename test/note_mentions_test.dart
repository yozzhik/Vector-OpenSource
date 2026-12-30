import 'package:flutter_test/flutter_test.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/domain/note_links.dart';

void main() {
  late JsonObject dest, source, book, other, twin;
  late List<JsonObject> projects;
  NoteLinks index() => NoteLinks(projects, workspace: true);
  setUp(() {
    dest = {'id': 'same', 'title': 'Бумага', 'body': '[[Бумага]]'};
    twin = {'id': 'same', 'title': 'Бумага', 'body': ''};
    source = {
      'id': 'src',
      'title': 'План',
      'body': '📐 План\r\nСм. [[note:book:same|оттиски]] и [[note:book:same]].\n> Ещё [[note:book:same|образцы]]\n[[Бумага]]',
    };
    book = {
      'id': 'book',
      'members': ['me'],
      'notes': [dest],
    };
    other = {
      'id': 'other',
      'members': ['me'],
      'notes': [source, twin],
    };
    projects = [book, other];
  });
  test('One inbound source, one row per linked paragraph, local and qualified identities stay distinct', () {
    final links = index();
    expect(links.incoming(book, dest).single.note, same(source));
    final rows = links.mentions(book, dest);
    expect(rows.map((m) => m.line), [1, 2]);
    expect(rows.first.offset, '📐 План\r\n'.length);
    expect(rows.first.label, 'оттиски');
    expect(rows.first.before, 'См. ');
    expect(rows.first.after, ' и Бумага.');
    expect(rows.last.label, 'образцы');
    expect(links.mentions(other, twin).single.line, 3);
  });
  test('Imported bindings are authoritative. Code, example fences, embeds and missing targets do not create incoming links', () {
    source['mdImport'] = {
      'links': {'[Печать](paper.md)': 'same'},
    };
    source['body'] = '[[Бумага]]\n`[Печать](paper.md)`\n~~~\n[Печать](paper.md)\n~~~\nСм. [Печать](paper.md)';
    expect(index().mentions(other, twin).single.line, 5);
    expect(index().mentions(book, dest), isEmpty);
    source.remove('mdImport');
    source['body'] =
        '`[[Бумага]]`\n![[Бумага]]\n[[note:missing]]\n~~~\n[[Бумага]]\n~~~';
    expect(index().incoming(other, twin), isEmpty);
  });
  test('Hidden, archived, replaced and non-member sources are not disclosed, readonly sources can be read', () {
    other['readOnly'] = true;
    expect(index().mentions(book, dest), hasLength(2));
    for (final item in [source, other, dest]) {
      for (final key in ['hidden', 'archived']) {
        item[key] = true;
        expect(index().incoming(book, dest), isEmpty);
        item.remove(key);
      }
    }
    other['members'] = [];
    expect(index().mentions(book, dest), isEmpty);
    expect(index().targetsFrom(book).any((t) => t.project == other), isFalse);
    expect(index().resolveTarget(book, 'note:other:src'), isNull);
    other['members'] = ['me'];
    (other['notes'] as List).add({...source});
    expect(index().mentions(book, dest), isEmpty);
  });
  test('In-place permission and imported binding changes invalidate the workspace index', () {
    List<Object?> sources() =>
        labSourcesFingerprint(projects, [], workspace: true);
    final old = sources();
    (other['members'] as List).clear();
    expect(sameLabSources(old, sources()), isFalse);
    source['mdImport'] = {
      'links': {'[[Тест]]': 'same'},
    };
    final bound = sources();
    source['mdImport']['links']['[[Тест]]'] = 'replaced';
    expect(sameLabSources(bound, sources()), isFalse);
  });
}
