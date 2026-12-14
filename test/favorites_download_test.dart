import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:raphlex/features/favorites/favorites_screen.dart';

void main() {
  test('Favoritenliste per Link laden', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) {
      req.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'ok': req.uri.path}))
        ..close();
    });
    addTearDown(server.close);
    final text = await downloadFavoritesText('http://127.0.0.1:${server.port}/liste.json');
    expect(jsonDecode(text), {'ok': '/liste.json'});
  });

  test('Ungültiger Link wird abgelehnt', () {
    expect(() => downloadFavoritesText('ftp://x'), throwsFormatException);
  });
}
