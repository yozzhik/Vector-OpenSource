import 'dart:convert';
import 'dart:typed_data';

import '../data/vector_document.dart';

const attachmentLimit = 2 * 1024 * 1024;

JsonObject makeAttachment({
  required String id,
  required String name,
  required Uint8List bytes,
  required String? folder,
  required int order,
}) {
  if (bytes.length > attachmentLimit) {
    throw const FormatException('Лимит файла — 2 МБ');
  }
  final type = switch (name.split('.').last.toLowerCase()) {
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'webp' => 'image/webp',
    'gif' => 'image/gif',
    'pdf' => 'application/pdf',
    'txt' => 'text/plain',
    'md' => 'text/markdown',
    _ => 'application/octet-stream',
  };
  return {
    'id': id,
    'name': name,
    'size': bytes.length,
    'type': type,
    'data': 'data:$type;base64,${base64Encode(bytes)}',
    'folderId': folder,
    'ownerId': 'me',
    'labOrder': order,
    'created': DateTime.now().millisecondsSinceEpoch,
  };
}

Uint8List attachmentBytes(JsonObject file) {
  final raw = file['data'];
  if (raw is! String ||
      !raw.startsWith('data:') ||
      raw.length > attachmentLimit * 4 ~/ 3 + 512) {
    throw const FormatException('Недопустимый формат вложения');
  }
  final data = UriData.parse(raw);
  final bytes = data.contentAsBytes();
  if (bytes.length > attachmentLimit) {
    throw const FormatException('Лимит файла — 2 МБ');
  }
  return bytes;
}

bool linkedFile(JsonObject file, Iterable<JsonObject> notes) => notes.any((n) {
  final body = n['body'] as String? ?? '';
  return body.contains("[[${file['name']}]]") ||
      body.contains("[[file:${file['id']}|") ||
      body.contains("[[file:${file['id']}]]");
});
