import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/settings.dart';
import 'tv_text_gate.dart';

/// Fragt die Kindersicherungs-PIN ab. Liefert `true`, wenn korrekt
/// (oder keine PIN gesetzt ist).
Future<bool> verifyPin(BuildContext context, WidgetRef ref) async {
  final settings = ref.read(settingsProvider);
  if (!settings.hasPin) return true;
  final pin = await askPin(context, title: 'PIN eingeben');
  if (pin == null) return false;
  final ok = ref.read(settingsProvider.notifier).verifyPin(pin);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Falsche PIN')));
  }
  return ok;
}

/// Eingabedialog für eine 4-stellige PIN.
Future<String?> askPin(BuildContext context, {required String title}) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 260,
        child: TvTextGate(autofocus: true, child: TextField(
          controller: controller,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          maxLength: 4,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 28, letterSpacing: 12),
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(counterText: '', hintText: '••••'),
          onChanged: (v) {
            if (v.length == 4) Navigator.pop(ctx, v);
          },
          onSubmitted: (v) => Navigator.pop(ctx, v.length == 4 ? v : null),
        )),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
      ],
    ),
  ).whenComplete(controller.dispose);
}
