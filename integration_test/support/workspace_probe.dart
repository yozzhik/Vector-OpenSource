import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:vector/data/workspace_store.dart';
import 'package:vector/main.dart';

/// Real Windows shell with an isolated, synthetic workspace and no updater.
void windowsFocusTests(
  String label,
  Future<void> Function(WorkspaceProbe) run,
) {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  for (final narrow in [false, true]) {
    final mode = narrow ? '150' : '100';
    testWidgets('$label at $mode percent', (t) async {
      final dir = await Directory.systemTemp.createTemp('vector-focus-');
      final store = await openVectorWorkspace(dir);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = narrow
          ? const Size(800, 740)
          : const Size(1440, 900);
      t.testTextInput.register();
      final probe = WorkspaceProbe(t, store, mode, narrow);
      try {
        await run(probe);
      } finally {
        await t.pumpWidget(const SizedBox());
        await probe.store.close();
        await dir.delete(recursive: true);
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
      }
    });
  }
}

class WorkspaceProbe {
  WorkspaceProbe(this.t, this.store, this.mode, this.narrow);
  final WidgetTester t;
  WorkspaceStore store;
  final String mode;
  final bool narrow;
  final frame = GlobalKey();

  Future<void> restart({required DateTime Function() diaryClock}) async {
    final dir = store.directory;
    await t.pumpWidget(const SizedBox());
    await store.close();
    store = await openVectorWorkspace(dir);
    await start(diaryClock: diaryClock);
  }

  Future<void> start({DateTime Function() diaryClock = DateTime.now}) async {
    await store.save();
    await t.pumpWidget(
      RepaintBoundary(
        key: frame,
        child: MyApp(
          store: store,
          enableAutomaticUpdates: false,
          diaryClock: diaryClock,
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  static const output = String.fromEnvironment('VECTOR_CAPTURE_DIR');
  Future<void> shot(String name) async {
    if (output.isEmpty) return;
    final boundary =
        frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory(output).create(recursive: true);
      await File('$output/$mode-$name.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  }

  Finder key(String name) => find.byKey(ValueKey(name));
  Future<void> tap(Finder f) async {
    await t.tap(f, kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
  }

  Future<void> chord(
    LogicalKeyboardKey key, {
    bool shift = false,
    bool alt = false,
  }) async {
    final mod = alt
        ? LogicalKeyboardKey.altLeft
        : LogicalKeyboardKey.controlLeft;
    final physical = alt
        ? PhysicalKeyboardKey.altLeft
        : PhysicalKeyboardKey.controlLeft;
    await t.sendKeyDownEvent(mod, physicalKey: physical);
    if (shift) {
      await t.sendKeyDownEvent(
        LogicalKeyboardKey.shiftLeft,
        physicalKey: PhysicalKeyboardKey.shiftLeft,
      );
    }
    await t.sendKeyEvent(
      key,
      physicalKey: {
        LogicalKeyboardKey.keyA: PhysicalKeyboardKey.keyA,
        LogicalKeyboardKey.keyB: PhysicalKeyboardKey.keyB,
        LogicalKeyboardKey.keyE: PhysicalKeyboardKey.keyE,
        LogicalKeyboardKey.keyM: PhysicalKeyboardKey.keyM,
        LogicalKeyboardKey.keyW: PhysicalKeyboardKey.keyW,
        LogicalKeyboardKey.keyK: PhysicalKeyboardKey.keyK,
        LogicalKeyboardKey.keyF: PhysicalKeyboardKey.keyF,
        LogicalKeyboardKey.digit1: PhysicalKeyboardKey.digit1,
        LogicalKeyboardKey.digit2: PhysicalKeyboardKey.digit2,

        LogicalKeyboardKey.tab: PhysicalKeyboardKey.tab,
        LogicalKeyboardKey.enter: PhysicalKeyboardKey.enter,
        LogicalKeyboardKey.arrowLeft: PhysicalKeyboardKey.arrowLeft,
      }[key]!,
    );
    if (shift) {
      await t.sendKeyUpEvent(
        LogicalKeyboardKey.shiftLeft,
        physicalKey: PhysicalKeyboardKey.shiftLeft,
      );
    }
    await t.sendKeyUpEvent(mod, physicalKey: physical);
  }

  TextField field(Finder f) => t.widget<TextField>(f);
  bool focused(Finder f) => t
      .widget<EditableText>(
        find.descendant(of: f, matching: find.byType(EditableText)),
      )
      .focusNode
      .hasFocus;

  Future<void> combo(LogicalKeyboardKey k, {bool shift = false}) async {
    await chord(k, shift: shift);
    await t.pumpAndSettle();
  }

  Future<void> esc() async {
    await t.sendKeyEvent(
      LogicalKeyboardKey.escape,
      physicalKey: PhysicalKeyboardKey.escape,
    );
    await t.pumpAndSettle();
  }

  Future<void> tab({bool back = false}) async {
    if (back) {
      await t.sendKeyDownEvent(
        LogicalKeyboardKey.shiftLeft,
        physicalKey: PhysicalKeyboardKey.shiftLeft,
      );
    }
    await t.sendKeyEvent(
      LogicalKeyboardKey.tab,
      physicalKey: PhysicalKeyboardKey.tab,
    );
    if (back) {
      await t.sendKeyUpEvent(
        LogicalKeyboardKey.shiftLeft,
        physicalKey: PhysicalKeyboardKey.shiftLeft,
      );
    }
    await t.pumpAndSettle();
  }

  void checkField(String label, Finder f, {TextSelection? selection}) {
    expect(f, findsOneWidget, reason: label);
    final value = field(f).controller!.value;
    debugPrint(
      'STATE $mode $label focus=${focused(f)} sel=${value.selection.start}-${value.selection.end} len=${value.text.length}',
    );
    expect(focused(f), isTrue, reason: label);
    if (selection != null) expect(value.selection, selection, reason: label);
  }
}
