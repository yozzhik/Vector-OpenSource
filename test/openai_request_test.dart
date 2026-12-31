import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector/domain/ai_context.dart';
import 'package:vector/features/ai/chatgpt.dart';

class _Client extends Fake implements HttpClient {
  final request = _Request();
  Uri? url;
  @override
  set connectionTimeout(Duration? duration) {}
  @override
  Future<HttpClientRequest> postUrl(Uri uri) async {
    url = uri;
    return request;
  }

  @override
  void close({bool force = false}) {}
}

class _Request extends Fake implements HttpClientRequest {
  @override
  final _Headers headers = _Headers();
  @override
  bool followRedirects = true;
  final bytes = <int>[];
  @override
  void add(List<int> data) => bytes.addAll(data);
  @override
  Future<HttpClientResponse> close() async => _Response();
}

class _Headers extends Fake implements HttpHeaders {
  @override
  ContentType? contentType;
  final fields = <String, Object>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    fields[name] = value;
  }
}

class _Response extends Fake implements HttpClientResponse {
  @override
  int get statusCode => 200;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> data)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    final bytes = utf8.encode(
      jsonEncode({
        'status': 'completed',
        'output': [
          {
            'role': 'assistant',
            'type': 'message',
            'content': [
              {'type': 'output_text', 'text': 'Первый шаг'},
            ],
          },
        ],
      }),
    );
    return Stream.fromIterable([
      bytes.sublist(0, bytes.length - 9),
      bytes.sublist(bytes.length - 9),
    ]).listen(
      onData,
      onDone: onDone,
      onError: onError,
      cancelOnError: cancelOnError,
    );
  }
}

void main() {
  test('OpenAI posts one fresh question to a fixed HTTPS endpoint without redirects', () async {
    final fake = _Client();
    await HttpOverrides.runZoned(() async {
      final api = OpenAIClient('test-only');
      try {
        final answer = await api.ask(
          'Alice',
          () => (
            prompt: 'План',
            context: const [
              (kind: ContextKind.task, title: 'Правки', status: 'В работе'),
            ],
          ),
        );
        expect(answer, 'Первый шаг');
        expect(fake.url.toString(), 'https://api.openai.com/v1/responses');
        final req = fake.request;
        expect(req.followRedirects, isFalse);
        expect(
          req.headers.fields[HttpHeaders.authorizationHeader],
          'Bearer test-only',
        );
        final data = utf8.decode(req.bytes);
        expect(data, isNot(contains('test-only')));
        expect(jsonDecode(data)['store'], isFalse);
        expect(jsonDecode(data)['input'], contains('Правки'));
      } finally {
        api.close();
      }
    }, createHttpClient: (_) => fake);
  });
}
