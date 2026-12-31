import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector/features/ai/local_model.dart';

void main() {
  for (final scenario in ['ok', 'cloud', 'redirect', 'stale', 'empty']) {
    test('Ollama local HTTP $scenario', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final local = Ollama(port: server.port);
      addTearDown(() async {
        local.close();
        await server.close(force: true);
      });
      String? sent;
      server.listen((request) async {
        final body = await utf8.decoder.bind(request).join();
        final res = request.response;
        if (request.uri.path == '/api/tags') {
          res.write(
            jsonEncode({
              'models': [
                {'name': 'sample:1'},
                {'name': 'other:cloud'},
              ],
            }),
          );
        } else if (request.uri.path == '/api/show') {
          if (scenario == 'redirect') {
            res.statusCode = 307;
            res.headers.set('location', '/api/chat');
          }
          res.write(
            jsonEncode({
              'model_info': {},
              if (scenario == 'cloud') 'remote_host': 'example.invalid',
            }),
          );
        } else {
          sent = body;
          res.write(
            jsonEncode({
              'done': true,
              'message': {'content': scenario == 'empty' ? '' : 'План'},
            }),
          );
        }
        await res.close();
      });
      expect(await local.models(), ['sample:1']);
      final answer = local.ask('sample:1', () {
        if (scenario == 'stale') throw StateError('revoked');
        return (prompt: 'Вопрос', context: const []);
      });
      if (scenario == 'ok') {
        expect(await answer, 'План');
      } else {
        await expectLater(answer, throwsA(anything));
      }
      if (['ok', 'empty'].contains(scenario)) {
        expect(sent, contains('Вопрос'));
      } else {
        expect(sent, isNull);
      }
    });
  }
}
