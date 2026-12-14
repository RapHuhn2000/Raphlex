import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:raphlex/features/remote/remote_control.dart';

void main() {
  const input = RemoteInput();

  Widget app(Widget home) => MaterialApp(
        navigatorKey: rootNavigatorKey,
        shortcuts: <ShortcutActivator, Intent>{
          ...WidgetsApp.defaultShortcuts,
          const SingleActivator(LogicalKeyboardKey.select): const ActivateIntent(),
        },
        home: home,
      );

  testWidgets('Pfeiltasten bewegen den Fokus, OK löst aus', (tester) async {
    var pressed = '';
    await tester.pumpWidget(app(Scaffold(
      body: Column(children: [
        TextButton(autofocus: true, onPressed: () => pressed = 'A', child: const Text('A')),
        TextButton(onPressed: () => pressed = 'B', child: const Text('B')),
      ]),
    )));
    await tester.pump();

    expect(input.key('down'), isTrue);
    await tester.pump();
    expect(input.key('ok'), isTrue);
    await tester.pump();
    expect(pressed, 'B');
    expect(input.key('gibtsnicht'), isFalse);
  });

  testWidgets('Text landet im fokussierten Suchfeld', (tester) async {
    final controller = TextEditingController();
    await tester.pumpWidget(app(Scaffold(body: TextField(autofocus: true, controller: controller))));
    await tester.pump();
    expect(input.text('Tatort'), isTrue);
    await tester.pump();
    expect(controller.text, 'Tatort');
  });

  testWidgets('Zurück und Start schließen Seiten', (tester) async {
    await tester.pumpWidget(app(const Scaffold(body: Text('Start'))));
    rootNavigatorKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Text('Seite 1')));
    await tester.pumpAndSettle();
    rootNavigatorKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Text('Seite 2')));
    await tester.pumpAndSettle();

    await input.back();
    await tester.pumpAndSettle();
    expect(find.text('Seite 1'), findsOneWidget);

    input.home();
    await tester.pumpAndSettle();
    expect(find.text('Start'), findsOneWidget);
    expect(find.text('Seite 1'), findsNothing);
  });
}
