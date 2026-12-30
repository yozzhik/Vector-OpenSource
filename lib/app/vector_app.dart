import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:vector/core/updates/updates.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/shared/vector_palette.dart';

import '../shared/vector_dialog.dart';
import 'shell_page.dart';

/// Opens the workspace and routes the "save before update" hook to it.
Future<WorkspaceStore> openVectorWorkspace(Directory directory) async {
  final store = await WorkspaceStore.open(directory);
  vectorSaveBeforeUpdate = store.save;
  return store;
}

class MyApp extends StatelessWidget {
  const MyApp({
    super.key,
    required this.store,
    this.enableAutomaticUpdates = true,
  });
  final WorkspaceStore store;
  final bool enableAutomaticUpdates;
  @override
  Widget build(BuildContext context) {
    final color = VectorTheme.dark.color;
    final popupShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(9),
      side: BorderSide(color: color(VectorColor.stroke3)),
    );
    return MaterialApp(
      title: 'Vector',
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        textTheme: ThemeData.dark().textTheme.apply(
          fontFamily: 'Segoe UI',
          bodyColor: color(VectorColor.text1),
          displayColor: color(VectorColor.text1),
        ),
        colorScheme: ColorScheme.dark(
          primary: color(VectorColor.accent),
          onPrimary: color(VectorColor.onAccent),
          secondary: color(VectorColor.accent),
          onSecondary: color(VectorColor.onAccent),
          secondaryContainer: color(VectorColor.accentSoft),
          onSecondaryContainer: color(VectorColor.accent),
          surface: color(VectorColor.bg2),
          surfaceContainer: color(VectorColor.bg2),
          surfaceContainerHigh: color(VectorColor.bg3),
          surfaceContainerLow: color(VectorColor.bg1),
          surfaceContainerHighest: color(VectorColor.bg4),
          onSurfaceVariant: color(VectorColor.text2),
          outline: color(VectorColor.stroke4),
          outlineVariant: color(VectorColor.stroke3),
          error: color(VectorColor.danger),
          onSurface: color(VectorColor.text1),
        ),
        canvasColor: color(VectorColor.bg2),
        focusColor: color(VectorColor.accentSoft),
        hoverColor: color(VectorColor.hover),
        textSelectionTheme: TextSelectionThemeData(
          cursorColor: color(VectorColor.accent),
          selectionColor: color(VectorColor.accentLine),
          selectionHandleColor: color(VectorColor.accent),
        ),
        progressIndicatorTheme: ProgressIndicatorThemeData(
          color: color(VectorColor.accent),
          linearTrackColor: color(VectorColor.stroke2),
          stopIndicatorRadius: 0,
        ),
        snackBarTheme: SnackBarThemeData(
          backgroundColor: color(VectorColor.bg3),
          contentTextStyle: TextStyle(
            color: color(VectorColor.text1),
            fontFamily: 'Segoe UI',
            fontSize: 13.5,
          ),
          actionTextColor: color(VectorColor.accent),
          behavior: SnackBarBehavior.floating,
          shape: popupShape,
          width: 460,
          showCloseIcon: true,
          closeIconColor: color(VectorColor.text2),
          elevation: 0,
        ),
        popupMenuTheme: PopupMenuThemeData(
          shape: popupShape,
          color: color(VectorColor.bg2),
          surfaceTintColor: Colors.transparent,
          textStyle: TextStyle(
            color: color(VectorColor.text1),
            fontFamily: 'Segoe UI',
            fontSize: 13.5,
          ),
        ),
        datePickerTheme: DatePickerThemeData(
          shape: popupShape,
          backgroundColor: color(VectorColor.bg2),
          surfaceTintColor: Colors.transparent,
          headerBackgroundColor: color(VectorColor.bg1),
          headerForegroundColor: color(VectorColor.text1),
          dividerColor: color(VectorColor.stroke2),
          headerHeadlineStyle: const TextStyle(
            fontFamily: 'Segoe UI',
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
          cancelButtonStyle: vectorActionStyle(),
          confirmButtonStyle: vectorActionStyle(primary: true),
        ),
        checkboxTheme: CheckboxThemeData(
          shape: const CircleBorder(),
          side: BorderSide(color: color(VectorColor.stroke4), width: 1),
        ),
        dividerTheme: DividerThemeData(
          color: color(VectorColor.stroke2),
          thickness: 1,
        ),
        inputDecorationTheme: InputDecorationTheme(
          hintStyle: TextStyle(color: color(VectorColor.text4), fontSize: 13.5),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: color(VectorColor.text1),
            backgroundColor: color(VectorColor.bg3),
            side: BorderSide(color: color(VectorColor.stroke3)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            textStyle: const TextStyle(
              fontFamily: 'Segoe UI',
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
            minimumSize: const Size(0, 27),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
        scaffoldBackgroundColor: color(VectorColor.bg0),
        visualDensity: VisualDensity.compact,
      ),
      home: MyHomePage(
        store: store,
        enableAutomaticUpdates: enableAutomaticUpdates,
      ),
    );
  }
}
