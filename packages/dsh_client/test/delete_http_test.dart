import 'dart:convert';
import 'dart:io';

import 'package:dsh_client/dsh_client.dart';
import 'package:test/test.dart';

void main() {
  test('delete() sends an authenticated DELETE and returns the decoded body', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    String? seenMethod;
    String? seenPath;
    server.listen((request) async {
      seenMethod = request.method;
      seenPath = request.uri.path;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'ok': true, 'cleared': 3}));
      await request.response.close();
    });
    final connection = DshConnection(Uri.parse('http://127.0.0.1:${server.port}'));
    try {
      final response = await connection.delete('/audit', query: {'direction': 'all'});
      expect(seenMethod, 'DELETE');
      expect(seenPath, '/audit');
      expect(response.statusCode, 200);
      expect(jsonDecode(response.text)['cleared'], 3);
    } finally {
      connection.close(force: true);
      await server.close(force: true);
    }
  });
}
