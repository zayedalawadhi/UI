import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/services/api_key_storage.dart';
import 'package:ai_core/services/gemini_service.dart';
import 'package:ai_core/services/openai_service.dart';
import 'package:ai_core/services/openrouter_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class MockStorage extends FlutterSecureStorage {
  MockStorage(this.key);
  final String key;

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
    return this.key;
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

void main() {
  final history = [
    ChatMessage(
      id: '1',
      conversationId: 'c1',
      text: 'Hello model',
      isUser: true,
      timestamp: DateTime.now().toUtc(),
      status: MessageStatus.completed,
    ),
  ];

  group('GeminiService System Instruction Payloads', () {
    late ApiKeyStorage storage;
    late Dio dio;
    RequestOptions? capturedOptions;

    setUp(() {
      storage = ApiKeyStorage(storage: MockStorage('test-gemini-key'));
      dio = Dio(BaseOptions(baseUrl: GeminiService.baseUrl));
      dio.httpClientAdapter = MockHttpClientAdapter((options) async {
        capturedOptions = options;
        if (options.responseType == ResponseType.stream) {
          final sseData =
              'data: {"candidates":[{"content":{"parts":[{"text":"Streamed response"}]}}]}\n\n';
          return ResponseBody.fromString(
            sseData,
            200,
            headers: {
              Headers.contentTypeHeader: ['text/event-stream'],
            },
          );
        }
        final jsonStr = jsonEncode({
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': 'Hello back'},
                ],
              },
            },
          ],
        });
        return ResponseBody.fromString(
          jsonStr,
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
    });

    test(
      'sendMessage includes systemInstruction field when provided',
      () async {
        final service = GeminiService(apiKeyStorage: storage, dio: dio);
        await service.sendMessage(
          history: history,
          systemInstruction: 'Act like a physicist.',
        );

        expect(capturedOptions, isNotNull);
        final body = capturedOptions!.data as Map<String, dynamic>;
        expect(body.containsKey('systemInstruction'), isTrue);
        expect(body['systemInstruction'], {
          'parts': [
            {'text': 'Act like a physicist.'},
          ],
        });
      },
    );

    test(
      'sendMessage omits systemInstruction field when null or empty',
      () async {
        final service = GeminiService(apiKeyStorage: storage, dio: dio);
        await service.sendMessage(history: history, systemInstruction: null);

        expect(capturedOptions, isNotNull);
        final body = capturedOptions!.data as Map<String, dynamic>;
        expect(body.containsKey('systemInstruction'), isFalse);
      },
    );

    test(
      'sendMessageStream includes systemInstruction in streaming request',
      () async {
        final service = GeminiService(apiKeyStorage: storage, dio: dio);
        final stream = service.sendMessageStream(
          history: history,
          systemInstruction: 'Stream like a pirate.',
        );
        await stream.toList();

        expect(capturedOptions, isNotNull);
        final body = capturedOptions!.data as Map<String, dynamic>;
        expect(body.containsKey('systemInstruction'), isTrue);
        expect(
          body['systemInstruction']['parts'][0]['text'],
          'Stream like a pirate.',
        );
      },
    );
  });

  group('OpenAiService System Instruction Payloads', () {
    late ApiKeyStorage storage;
    late Dio dio;
    RequestOptions? capturedOptions;

    setUp(() {
      storage = ApiKeyStorage(storage: MockStorage('test-openai-key'));
      dio = Dio(BaseOptions(baseUrl: OpenAiService.baseUrl));
      dio.httpClientAdapter = MockHttpClientAdapter((options) async {
        capturedOptions = options;
        if (options.responseType == ResponseType.stream) {
          final sseData =
              'data: {"choices":[{"delta":{"content":"OpenAI chunk"}}]}\n\ndata: [DONE]\n\n';
          return ResponseBody.fromString(
            sseData,
            200,
            headers: {
              Headers.contentTypeHeader: ['text/event-stream'],
            },
          );
        }
        final jsonStr = jsonEncode({
          'choices': [
            {
              'message': {'role': 'assistant', 'content': 'OpenAI response'},
            },
          ],
        });
        return ResponseBody.fromString(
          jsonStr,
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
    });

    test(
      'sendMessage prepends system message when instruction is provided',
      () async {
        final service = OpenAiService(apiKeyStorage: storage, dio: dio);
        await service.sendMessage(
          history: history,
          systemInstruction: 'Be a helpful coder.',
        );

        expect(capturedOptions, isNotNull);
        final body = capturedOptions!.data as Map<String, dynamic>;
        final messages = body['messages'] as List<dynamic>;

        expect(messages.first, {
          'role': 'system',
          'content': 'Be a helpful coder.',
        });
        expect(messages[1], {'role': 'user', 'content': 'Hello model'});
        expect(messages.length, 2);
      },
    );

    test('sendMessage omits system message when instruction is null', () async {
      final service = OpenAiService(apiKeyStorage: storage, dio: dio);
      await service.sendMessage(history: history, systemInstruction: null);

      expect(capturedOptions, isNotNull);
      final body = capturedOptions!.data as Map<String, dynamic>;
      final messages = body['messages'] as List<dynamic>;

      expect(messages.length, 1);
      expect(messages.first['role'], 'user');
    });

    test(
      'sendMessageStream prepends system message in streaming request',
      () async {
        final service = OpenAiService(apiKeyStorage: storage, dio: dio);
        final stream = service.sendMessageStream(
          history: history,
          systemInstruction: 'Stream coder.',
        );
        await stream.toList();

        expect(capturedOptions, isNotNull);
        final body = capturedOptions!.data as Map<String, dynamic>;
        final messages = body['messages'] as List<dynamic>;

        expect(messages.first, {'role': 'system', 'content': 'Stream coder.'});
      },
    );
  });

  group('OpenRouterService System Instruction Payloads', () {
    late ApiKeyStorage storage;
    late Dio dio;
    RequestOptions? capturedOptions;

    setUp(() {
      storage = ApiKeyStorage(storage: MockStorage('test-openrouter-key'));
      dio = Dio(BaseOptions(baseUrl: OpenRouterService.baseUrl));
      dio.httpClientAdapter = MockHttpClientAdapter((options) async {
        capturedOptions = options;
        if (options.responseType == ResponseType.stream) {
          final sseData =
              'data: {"choices":[{"delta":{"content":"Router chunk"}}]}\n\ndata: [DONE]\n\n';
          return ResponseBody.fromString(
            sseData,
            200,
            headers: {
              Headers.contentTypeHeader: ['text/event-stream'],
            },
          );
        }
        final jsonStr = jsonEncode({
          'choices': [
            {
              'message': {'role': 'assistant', 'content': 'Router response'},
            },
          ],
        });
        return ResponseBody.fromString(
          jsonStr,
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
    });

    test(
      'sendMessage prepends system message when instruction is provided',
      () async {
        final service = OpenRouterService(apiKeyStorage: storage, dio: dio);
        await service.sendMessage(
          history: history,
          systemInstruction: 'OpenRouter guidelines.',
        );

        expect(capturedOptions, isNotNull);
        final body = capturedOptions!.data as Map<String, dynamic>;
        final messages = body['messages'] as List<dynamic>;

        expect(messages.first, {
          'role': 'system',
          'content': 'OpenRouter guidelines.',
        });
        expect(messages[1], {'role': 'user', 'content': 'Hello model'});
        expect(messages.length, 2);
      },
    );

    test(
      'sendMessageStream prepends system message in streaming request',
      () async {
        final service = OpenRouterService(apiKeyStorage: storage, dio: dio);
        final stream = service.sendMessageStream(
          history: history,
          systemInstruction: 'Router streaming.',
        );
        await stream.toList();

        expect(capturedOptions, isNotNull);
        final body = capturedOptions!.data as Map<String, dynamic>;
        final messages = body['messages'] as List<dynamic>;

        expect(messages.first, {
          'role': 'system',
          'content': 'Router streaming.',
        });
      },
    );
  });
}
