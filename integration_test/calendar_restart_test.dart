import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const path = String.fromEnvironment('VECTOR_RESTART_TEST_DIR');
  const read = bool.fromEnvironment('VECTOR_RESTART_READ');
  testWidgets('calendar event survives a new Windows application process', (
    tester,
  ) async {
    final store = await WorkspaceStore.open(Directory(path));
    try {
      tester.testTextInput.register();
      await tester.pumpWidget(
        MyApp(store: store, enableAutomaticUpdates: false),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('События'));
      await tester.pumpAndSettle();
      if (read) {
        expect(find.textContaining('Проверка перезапуска'), findsWidgets);
        final event = store.document.data['events'].single;
        expect(event['time'], '14:25');
        expect(event['note'], 'Синтетическая запись');
      } else {
        expect(store.document.data['events'], isEmpty);
        await tester.tap(find.text('Событие').last);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextFormField).at(0),
          'Проверка перезапуска',
        );
        await tester.enterText(find.byType(TextFormField).at(1), '14:25');
        await tester.enterText(
          find.byType(TextFormField).last,
          'Синтетическая запись',
        );
        await tester.pump();
        await tester.tap(find.text('Добавить событие'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Проверка перезапуска'), findsWidgets);
      }
    } finally {
      await tester.pumpWidget(const SizedBox());
      await store.close();
    }
  }, skip: path.isEmpty);
}
