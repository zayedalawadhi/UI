import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_core/models/ai_exception.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/services/api_key_storage.dart';
import 'package:ai_core/services/gemini_service.dart';
import 'package:ai_core/services/openai_service.dart';
import 'package:ai_core/services/openrouter_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class MockStorage extends FlutterSecureStorage {
  MockStorage([this.initialKey]);
  String? initialKey;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    return initialKey;
  }
}

class MockHttpClientAdapter implements HttpClientAdapter {
  MockHttpClientAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody sseResponse(List<String> chunks, [int statusCode = 200]) {
  final stream = Stream.fromIterable(
    chunks.map((c) => Uint8List.fromList(utf8.encode(c))),
  );
  return ResponseBody(
    stream,
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['text/event-stream'],
    },
  );
}

ChatMessage makeUserMsg(String text) => ChatMessage(
  id: 'msg-1',
  text: text,
  isUser: true,
  timestamp: DateTime(2025, 1, 1),
);

void main() {
  group('GeminiService.sendMessageStream', () {
    const testApiKey = 'AIzaSyTestSecretApiKey1234567890';
    late ApiKeyStorage apiKeyStorage;
    late Dio dio;
    late GeminiService service;

    setUp(() {
      apiKeyStorage = ApiKeyStorage(storage: MockStorage(testApiKey));
      dio = Dio();
      service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);
    });

    test('streams response text incrementally', () async {
      dio.httpClientAdapter = MockHttpClientAdapter((options) async {
        expect(options.path, contains(':streamGenerateContent'));
        expect(options.path, contains('alt=sse'));
        expect(options.headers['x-goog-api-key'], testApiKey);
        expect(options.responseType, ResponseType.stream);

        return sseResponse([
          'data: {"candidates":[{"content":{"parts":[{"text":"Hello"}]}}]}\n\n',
          'data: {"candidates":[{"content":{"parts":[{"text":" world!"}]}}]}\n\n',
        ]);
      });

      final stream = service.sendMessageStream(history: [makeUserMsg('Hi')]);

      final chunks = await stream.toList();
      expect(chunks, ['Hello', ' world!']);
    });

    test('handles safety block finishReason', () async {
      dio.httpClientAdapter = MockHttpClientAdapter((options) async {
        return sseResponse([
          'data: {"candidates":[{"content":{"parts":[{"text":"Safe start"}]},"finishReason":"SAFETY"}]}\n\n',
        ]);
      });

      final stream = service.sendMessageStream(history: [makeUserMsg('Hi')]);

      expect(
        () async => await stream.toList(),
        throwsA(isA<GeminiContentBlockedException>()),
      );
    });

    test('normalizes error response on 403', () async {
      dio.httpClientAdapter = MockHttpClientAdapter((options) async {
        final errorJson = jsonEncode({
          'error': {
            'code': 403,
            'message': 'API key not valid',
            'status': 'PERMISSION_DENIED',
          },
        });
        return ResponseBody.fromString(
          errorJson,
          403,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final stream = service.sendMessageStream(history: [makeUserMsg('Hi')]);

      expect(
        () async => await stream.toList(),
        throwsA(isA<GeminiAuthException>()),
      );
    });
  });

  group('OpenAiService.sendMessageStream', () {
    const testApiKey = 'sk-test-openai-key-12345';
    late ApiKeyStorage apiKeyStorage;
    late Dio dio;
    late OpenAiService service;

    setUp(() {
      apiKeyStorage = ApiKeyStorage(storage: MockStorage(testApiKey));
      dio = Dio();
      service = OpenAiService(apiKeyStorage: apiKeyStorage, dio: dio);
    });

    test('streams OpenAI delta chunks and stops on [DONE]', () async {
      dio.httpClientAdapter = MockHttpClientAdapter((options) async {
        expect(options.path, '/chat/completions');
        final data = options.data as Map<String, dynamic>;
        expect(data['stream'], isTrue);
        expect(options.headers['Authorization'], 'Bearer $testApiKey');

        return sseResponse([
          'data: {"choices":[{"delta":{"content":"Open"}}]}\n\n',
          'data: {"choices":[{"delta":{"content":"AI rocks"}}]}\n\n',
          'data: [DONE]\n\n',
        ]);
      });

      final chunks = await service
          .sendMessageStream(history: [makeUserMsg('Tell me something')])
          .toList();

      expect(chunks, ['Open', 'AI rocks']);
    });

    test('normalizes error on 401', () async {
      dio.httpClientAdapter = MockHttpClientAdapter((options) async {
        final errorJson = jsonEncode({
          'error': {
            'message': 'Incorrect API key provided',
            'type': 'invalid_request_error',
            'code': 'invalid_api_key',
          },
        });
        return ResponseBody.fromString(
          errorJson,
          401,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final stream = service.sendMessageStream(history: [makeUserMsg('Hi')]);

      expect(
        () async => await stream.toList(),
        throwsA(isA<AiAuthException>()),
      );
    });
  });

  group('OpenRouterService.sendMessageStream', () {
    const testApiKey = 'sk-or-v1-testkey12345';
    late ApiKeyStorage apiKeyStorage;
    late Dio dio;
    late OpenRouterService service;

    setUp(() {
      apiKeyStorage = ApiKeyStorage(storage: MockStorage(testApiKey));
      dio = Dio();
      service = OpenRouterService(apiKeyStorage: apiKeyStorage, dio: dio);
    });

    test(
      'streams OpenRouter delta chunks and includes attribution headers',
      () async {
        dio.httpClientAdapter = MockHttpClientAdapter((options) async {
          expect(options.path, '/chat/completions');
          expect(options.headers['HTTP-Referer'], 'https://github.com/aicore');
          expect(options.headers['X-Title'], 'AI Core');
          expect(options.headers['Authorization'], 'Bearer $testApiKey');
          final data = options.data as Map<String, dynamic>;
          expect(data['stream'], isTrue);

          return sseResponse([
            'data: {"choices":[{"delta":{"content":"Router "}}]}\n\n',
            'data: {"choices":[{"delta":{"content":"stream"}}]}\n\n',
            'data: [DONE]\n\n',
          ]);
        });

        final chunks = await service
            .sendMessageStream(history: [makeUserMsg('Test')])
            .toList();

        expect(chunks, ['Router ', 'stream']);
      },
    );

    test('normalizes error on 429 rate limit', () async {
      dio.httpClientAdapter = MockHttpClientAdapter((options) async {
        final errorJson = jsonEncode({
          'error': {'message': 'Rate limit exceeded', 'code': 429},
        });
        return ResponseBody.fromString(
          errorJson,
          429,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final stream = service.sendMessageStream(history: [makeUserMsg('Hi')]);

      expect(
        () async => await stream.toList(),
        throwsA(isA<AiRateLimitException>()),
      );
    });
  });
}
