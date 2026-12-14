import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:raphlex/ui/device.dart';
import 'package:raphlex/ui/widgets/tv_text_gate.dart';

void main() {
  Widget app(DeviceType type) => ProviderScope(
    overrides: [deviceTypeProvider.overrideWithValue(type)],
    child: MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            const TvTextGate(autofocus: true, child: TextField(key: Key('a'))),
            const TvTextGate(child: TextField(key: Key('b'))),
            TextButton(key: const Key('ok'), onPressed: () {}, child: const Text('OK')),
          ],
        ),
      ),
    ),
  );

  bool editing(WidgetTester t, String key) => t
      .widget<EditableText>(
        find.descendant(of: find.byKey(Key(key)), matching: find.byType(EditableText)),
      )
      .focusNode
      .hasFocus;

  testWidgets('TV: Feld erst nach OK beschreibbar, Hoch/Runter verlässt es', (t) async {
    await t.pumpWidget(app(DeviceType.tv));
    await t.pump();
    expect(editing(t, 'a'), isFalse);

    // Runter navigiert zum nächsten Feld, ohne zu schreiben.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(editing(t, 'a'), isFalse);
    expect(editing(t, 'b'), isFalse);

    // OK startet das Schreiben.
    await t.sendKeyEvent(LogicalKeyboardKey.select);
    await t.pump();
    await t.pump();
    expect(editing(t, 'b'), isTrue);
    await t.enterText(find.byKey(const Key('b')), 'abc');

    // Runter verlässt das Feld zum Button.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    await t.pump();
    expect(editing(t, 'b'), isFalse);
    final ok = Focus.of(t.element(find.text('OK')));
    expect(ok.hasFocus, isTrue);

    // Hoch wieder aufs Feld (nur markiert), Zurück beendet nach OK das Schreiben.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    await t.pump();
    expect(editing(t, 'b'), isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(editing(t, 'b'), isFalse);
  });

  testWidgets('Handy: Textfeld unverändert', (t) async {
    await t.pumpWidget(app(DeviceType.mobile));
    expect(find.byType(Focus), findsWidgets);
    await t.tap(find.byKey(const Key('a')));
    await t.pump();
    expect(editing(t, 'a'), isTrue);
  });
}
