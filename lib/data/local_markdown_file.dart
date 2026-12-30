import 'local_import_file.dart';

const maxMarkdownBytes = localFileLimit;
const maxBatchBytes = 8 * maxMarkdownBytes;

class MarkdownReader extends LocalImportReader {
  MarkdownReader() : super('.md', budget: maxBatchBytes);
}
