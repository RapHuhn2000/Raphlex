import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:raphlex/features/nas/nas_service.dart';

void main() {
  test('findet Geräte mit offenem SMB-Port und sortiert nach Adresse', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final hosts = await findSmbHosts(
      port: server.port,
      hosts: ['127.0.0.1', '203.0.113.9'],
      timeout: const Duration(milliseconds: 300),
    );
    expect(hosts, ['127.0.0.1']);
  });

  test('ohne offenen Port bleibt die Liste leer', () async {
    final hosts = await findSmbHosts(
      port: 1,
      hosts: ['127.0.0.1'],
      timeout: const Duration(milliseconds: 300),
    );
    expect(hosts, isEmpty);
  });
}
