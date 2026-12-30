import 'dart:io';

/// Standalone OSS storage identity, deliberately different from the earlier app.
const vectorProfileFolder = 'Vector-OpenSource';

Directory vectorProfileDirectory(String localAppData) => Directory.fromUri(
  Directory(localAppData).uri.resolve('$vectorProfileFolder/'),
);

Directory vectorDataDirectory(String localAppData) => Directory.fromUri(
  vectorProfileDirectory(localAppData).uri.resolve('data/'),
);

Directory vectorUpdateDirectory(String localAppData) => Directory.fromUri(
  vectorProfileDirectory(localAppData).uri.resolve('updates/'),
);
