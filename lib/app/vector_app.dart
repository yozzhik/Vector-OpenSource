import 'dart:io';

import 'package:vector/shared/vector_motion.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/workspace_ui.dart';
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

class MyApp extends StatefulWidget {
  const MyApp({
    super.key,
    required this.store,
    this.enableAutomaticUpdates = true,
    this.diaryClock = DateTime.now,
  });
  final WorkspaceStore store;
  final bool enableAutomaticUpdates;
  final DateTime Function() diaryClock;
  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late VectorAppearance _look = VectorAppearance.decode(
    widget.store.appearanceData,
  );

  void _refreshAppearance() {
    final next = VectorAppearance.decode(widget.store.appearanceData);
    if (_look != next) setState(() => _look = next);
  }

  @override
  void didUpdateWidget(MyApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    _look = VectorAppearance.decode(widget.store.appearanceData);
  }

  @override
  Widget build(BuildContext context) {
    final look = MediaQuery.highContrastOf(context)
        ? _look.copyWith(contrast: true)
        : _look;
    final color = look.color;
    final base = look.light ? ThemeData.light() : ThemeData.dark();
    final popupShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
      side: BorderSide(color: color(VectorColor.stroke3)),
    );
    return AppearanceScope(
      value: look,
      update: (change) async {
        final next = change(
          VectorAppearance.decode(widget.store.appearanceData),
        );
        try {
          await widget.store.saveAppearance(next.encode());
        } finally {
          if (mounted) _refreshAppearance();
        }
      },
      child: MaterialApp(
        themeAnimationDuration: Duration.zero,
        title: 'Vector',
        locale: Locale(look.english ? 'en' : 'ru'),
        supportedLocales: const [Locale('ru'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        debugShowCheckedModeBanner: false,
        theme: base.copyWith(
          textTheme: base.textTheme.apply(
            fontFamily: 'Segoe UI',
            bodyColor: color(VectorColor.text1),
            displayColor: color(VectorColor.text1),
          ),
          colorScheme: base.colorScheme.copyWith(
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
          splashFactory: VectorMotion.reduced(context)
              ? NoSplash.splashFactory
              : SurfacePress(color(VectorColor.text1)),
          dialogTheme: DialogThemeData(
            backgroundColor: color(VectorColor.bg2),
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: color(VectorColor.stroke3)),
            ),
          ),
          filledButtonTheme: FilledButtonThemeData(
            style: ButtonStyle(
              foregroundBuilder: VectorMotion.button,
              shape: WidgetStatePropertyAll(
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
              ),
              animationDuration: context.feedbackDuration,
            ),
          ),
          iconButtonTheme: IconButtonThemeData(
            style:
                IconButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  hoverColor: color(VectorColor.active),
                  focusColor: color(VectorColor.accentSoft),
                ).copyWith(
                  animationDuration: context.feedbackDuration,
                  foregroundBuilder: VectorMotion.icon,
                  side: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.focused)
                        ? BorderSide(
                            color: color(VectorColor.accent),
                            width: 1.5,
                          )
                        : BorderSide.none,
                  ),
                ),
          ),
          textButtonTheme: TextButtonThemeData(
            style:
                TextButton.styleFrom(
                  animationDuration: context.feedbackDuration,
                  textStyle: const TextStyle(
                    fontFamily: 'Segoe UI',
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ).copyWith(
                  foregroundBuilder: VectorMotion.button,
                  side: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.focused)
                        ? BorderSide(
                            color: color(VectorColor.accent),
                            width: 1.5,
                          )
                        : BorderSide.none,
                  ),
                ),
          ),
          tooltipTheme: TooltipThemeData(
            waitDuration: const Duration(milliseconds: 410),
            exitDuration: const Duration(milliseconds: 75),
            decoration: BoxDecoration(
              color: color(VectorColor.bg3),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: color(VectorColor.stroke3)),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black26,
                  blurRadius: 10,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            textStyle: TextStyle(
              fontFamily: 'Segoe UI',
              fontSize: 12.5,
              color: color(VectorColor.text1),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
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
            menuPadding: const EdgeInsets.symmetric(vertical: 5),
            shape: popupShape,
            elevation: 5,
            shadowColor: Colors.black38,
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
            cancelButtonStyle: vectorActionStyle(appearance: look),
            confirmButtonStyle: vectorActionStyle(
              appearance: look,
              primary: true,
            ),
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
            hintStyle: TextStyle(
              color: color(VectorColor.text4),
              fontSize: 13.5,
            ),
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
            ).copyWith(foregroundBuilder: VectorMotion.button),
          ),
          scaffoldBackgroundColor: color(VectorColor.bg0),
          visualDensity: VisualDensity.compact,
        ),
        // A single coordinate space for pages, the navigator and its overlays.
        // Keep this subtree mounted even when returning to 100%.
        builder: (context, navigator) {
          final media = MediaQuery.of(context);
          final scale = look.scale / 100;
          final size = media.size / scale;
          return FittedBox(
            fit: BoxFit.fill,
            alignment: Alignment.topLeft,
            child: SizedBox.fromSize(
              size: size,
              child: MediaQuery(
                data: media.copyWith(
                  size: size,
                  padding: media.padding / scale,
                  viewPadding: media.viewPadding / scale,
                  viewInsets: media.viewInsets / scale,
                  systemGestureInsets: media.systemGestureInsets / scale,
                ),
                child: navigator!,
              ),
            ),
          );
        },
        home: MyHomePage(
          store: widget.store,
          onAppearanceChanged: _refreshAppearance,
          enableAutomaticUpdates: widget.enableAutomaticUpdates,
          diaryClock: widget.diaryClock,
        ),
      ),
    );
  }
}
