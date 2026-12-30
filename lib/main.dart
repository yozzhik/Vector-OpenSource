import 'package:material_ui/material_ui.dart';
import 'package:vector/data/workspace_store.dart';

import 'app/vector_app.dart';

export 'app/vector_app.dart' show MyApp, openVectorWorkspace;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final store = await openVectorWorkspace(WorkspaceStore.userDirectory());

    runApp(MyApp(store: store));
  } catch (error) {
    runApp(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SelectableText(
              'Не удалось открыть хранилище Вектора.\n$error',
            ),
          ),
        ),
      ),
    );
  }
}
