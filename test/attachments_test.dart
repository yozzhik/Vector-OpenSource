import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector/domain/attachments.dart';
import 'package:vector/features/notes/lab_files.dart';

void main() {
  Map<String, dynamic> make(int n) => makeAttachment(
    id: 'a1',
    name: 'Схема.png',
    bytes: Uint8List(n)..last = 123,
    folder: 'folder',
    order: 1000,
  );
  test('Schema 1 attachment round trip and exact size boundary', () {
    final file = make(attachmentLimit);
    expect(file['type'], 'image/png');
    expect(file['ownerId'], 'me');
    expect(file['folderId'], 'folder');
    final decoded = attachmentBytes(file);
    expect(decoded, hasLength(attachmentLimit));
    expect(decoded.last, 123);
    expect(() => make(attachmentLimit + 1), throwsFormatException);
    expect(
      () => attachmentBytes({'data': 'https://example.com/image.png'}),
      throwsFormatException,
    );
  });
  test('Attachment copy is saved to the chosen path or cancelled', () async {
    final dir = await Directory.systemTemp.createTemp('vector-attachment-');
    addTearDown(() => dir.delete(recursive: true));
    final file = make(attachmentLimit);
    final target = '${dir.path}/Схема.png';
    expect(
      await saveAttachmentToDisk(
        file,
        pickPath: (name) async => name == 'Схема.png' ? target : null,
      ),
      target,
    );
    expect(await File(target).readAsBytes(), hasLength(attachmentLimit));
    expect(File(target).readAsBytesSync().last, 123);
    expect(
      await saveAttachmentToDisk(file, pickPath: (_) async => null),
      isNull,
    );
  });
  test('Catalog recognizes aliases, name embeds and file IDs only', () {
    final file = make(3);
    for (final link in [
      '![[Схема.png]]',
      '[[file:a1]]',
      '[[file:a1|Подпись]]',
    ]) {
      expect(
        linkedFile(file, [
          {'body': link},
        ]),
        isTrue,
      );
    }
    expect(
      linkedFile(file, [
        {'body': '[[file:a10]] Схема.png'},
      ]),
      isFalse,
    );
  });
}
