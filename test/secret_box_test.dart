import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:raphlex/core/secret_box.dart';

Uint8List _key(int seed) => Uint8List.fromList(List<int>.generate(32, (i) => (i * 7 + seed) % 256));

void main() {
  tearDown(() => SecretBox.useKey(null));

  test('verschlüsselt und gibt das Passwort unverändert zurück', () {
    SecretBox.useKey(_key(1));
    final box = SecretBox.instance;
    final sealed = box.seal('geheim-123 äöü €');
    expect(sealed, startsWith('enc1:'));
    expect(sealed, isNot(contains('geheim')));
    expect(box.open(sealed), 'geheim-123 äöü €');
  });

  test('zweimal verschlüsseln ergibt unterschiedlichen Text', () {
    SecretBox.useKey(_key(1));
    final box = SecretBox.instance;
    expect(box.seal('abc'), isNot(box.seal('abc')));
  });

  test('alte Klartext-Werte bleiben lesbar, schon Verschlüsseltes wird nicht doppelt verpackt', () {
    SecretBox.useKey(_key(1));
    final box = SecretBox.instance;
    expect(box.open('altes-passwort'), 'altes-passwort');
    final sealed = box.seal('x1');
    expect(box.seal(sealed), sealed);
    expect(box.seal(''), '');
  });

  test('ohne Schlüssel bleibt alles Klartext', () {
    SecretBox.useKey(null);
    final box = SecretBox.instance;
    expect(box.available, isFalse);
    expect(box.seal('abc'), 'abc');
    expect(box.open('abc'), 'abc');
  });

  test('mit falschem Schlüssel oder kaputtem Text: leer statt Absturz', () {
    SecretBox.useKey(_key(1));
    final sealed = SecretBox.instance.seal('abc');
    SecretBox.useKey(_key(2));
    expect(SecretBox.instance.open(sealed), '');
    expect(SecretBox.instance.open('enc1:kaputt!!'), '');
    expect(SecretBox.instance.open('enc1:'), '');
    SecretBox.useKey(null);
    expect(SecretBox.instance.open(sealed), '');
  });
}
