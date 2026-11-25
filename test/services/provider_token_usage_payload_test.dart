import 'dart:convert';
import 'dart:typed_data';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/models/token_usage.dart';
import 'package:ai_core/services/api_key_storage.dart';
import 'package:ai_core/services/gemini_service.dart';
import 'package:ai_core/services/openai_service.dart';
import 'package:ai_core/services/openrouter_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class MockStorage extends FlutterSecureStorage {
  MockStorage([this.initialKey = 'test-key']);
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

ResponseBody jsonResponse(Map<String, dynamic> data, int statusCode) {
  return ResponseBody.fromString(
    jsonEncode(data),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

ResponseBody sseStreamResponse(List<String> chunks) {
  final stream = Stream.fromIterable(
    chunks.map((s) => Uint8List.fromList(utf8.encode(s))),
  );
  return ResponseBody(
    stream,
    200,
    headers: {
      Headers.contentTypeHeader: ['text/event-stream'],
    },
  );
}

void main() {
  group('Provider Token Usage Payload & Streaming Tests', () {
    test(
      'Gemini unary extracts usageMetadata including cached and reasoning tokens',
      () async {
        TokenUsage? receivedUsage;

        final dio = Dio();
        dio.httpClientAdapter = MockHttpClientAdapter((options) async {
          return jsonResponse({
            'candidates': [
              {
                'content': {
                  'role': 'model',
                  'parts': [
                    {'text': 'Hello Gemini!'},
                  ],
                },
              },
            ],
            'usageMetadata': {
              'promptTokenCount': 120,
              'candidatesTokenCount': 45,
              'totalTokenCount': 165,
              'cachedContentTokenCount': 25,
              'thoughtsTokenCount': 10,
            },
          }, 200);
        });

        final storage = ApiKeyStorage(storage: MockStorage('test-gemini-key'));
        final service = GeminiService(dio: dio, apiKeyStorage: storage);

        final response = await service.sendMessage(
          history: [
            ChatMessage(
              id: 'm1',
              conversationId: 'c1',
              isUser: true,
              text: 'Hi',
              timestamp: DateTime.now(),
              status: MessageStatus.completed,
            ),
          ],
          onUsageReceived: (usage) {
            receivedUsage = usage;
          },
        );

        expect(response, 'Hello Gemini!');
        expect(receivedUsage, isNotNull);
        expect(receivedUsage!.promptTokens, 120);
        expect(receivedUsage!.completionTokens, 45);
        expect(receivedUsage!.totalTokens, 165);
        expect(receivedUsage!.cachedPromptTokens, 25);
        expect(receivedUsage!.reasoningTokens, 10);
        expect(receivedUsage!.status, TokenUsageStatus.reported);
      },
    );

    test('Gemini streaming extracts usageMetadata from SSE stream', () async {
      TokenUsage? receivedUsage;

      final sseEvents = [
        'data: ${jsonEncode({
          'candidates': [
            {
              'content': {
                'role': 'model',
                'parts': [
                  {'text': 'Stream chunk 1'},
                ],
              },
            },
          ],
        })}\n\n',
        'data: ${jsonEncode({
          'candidates': [
            {
              'content': {
                'role': 'model',
                'parts': [
                  {'text': ' and chunk 2'},
                ],
              },
            },
          ],
          'usageMetadata': {'promptTokenCount': 80, 'candidatesTokenCount': 30, 'totalTokenCount': 110},
        })}\n\n',
      ];

      final dio = Dio();
      dio.httpClientAdapter = MockHttpClientAdapter((options) async {
        return sseStreamResponse(sseEvents);
      });

      final storage = ApiKeyStorage(storage: MockStorage('test-gemini-key'));
      final service = GeminiService(dio: dio, apiKeyStorage: storage);

      final stream = service.sendMessageStream(
        history: [
          ChatMessage(
            id: 'm1',
            conversationId: 'c1',
            isUser: true,
            text: 'Stream me',
            timestamp: DateTime.now(),
            status: MessageStatus.completed,
          ),
        ],
        onUsageReceived: (usage) {
          receivedUsage = usage;
        },
      );

      final text = await stream.join();
      expect(text, 'Stream chunk 1 and chunk 2');
      expect(receivedUsage, isNotNull);
      expect(receivedUsage!.promptTokens, 80);
      expect(receivedUsage!.completionTokens, 30);
      expect(receivedUsage!.totalTokens, 110);
    });

    test(
      'OpenAI unary extracts usage with details (cached and reasoning tokens)',
      () async {
        TokenUsage? receivedUsage;

        final dio = Dio();
        dio.httpClientAdapter = MockHttpClientAdapter((options) async {
          return jsonResponse({
            'choices': [
              {
                'message': {
                  'role': 'assistant',
                  'content': 'Hello from OpenAI!',
                },
              },
            ],
            'usage': {
              'prompt_tokens': 200,
              'completion_tokens': 75,
              'total_tokens': 275,
              'prompt_tokens_details': {'cached_tokens': 50},
              'completion_tokens_details': {'reasoning_tokens': 20},
            },
          }, 200);
        });

        final storage = ApiKeyStorage(storage: MockStorage('test-openai-key'));
        final service = OpenAiService(dio: dio, apiKeyStorage: storage);

        final response = await service.sendMessage(
          history: [
            ChatMessage(
              id: 'm1',
              conversationId: 'c1',
              isUser: true,
              text: 'Hello',
              timestamp: DateTime.now(),
              status: MessageStatus.completed,
            ),
          ],
          onUsageReceived: (usage) {
            receivedUsage = usage;
          },
        );

        expect(response, 'Hello from OpenAI!');
        expect(receivedUsage, isNotNull);
        expect(receivedUsage!.promptTokens, 200);
        expect(receivedUsage!.completionTokens, 75);
        expect(receivedUsage!.totalTokens, 275);
        expect(receivedUsage!.cachedPromptTokens, 50);
        expect(receivedUsage!.reasoningTokens, 20);
      },
    );

    test(
      'OpenAI streaming includes stream_options and parses usage-only chunk',
      () async {
        TokenUsage? receivedUsage;
        Map<String, dynamic>? capturedBody;

        final sseEvents = [
          'data: ${jsonEncode({
            'choices': [
              {
                'delta': {'content': 'OpenAI stream'},
              },
            ],
          })}\n\n',
          // Usage-only chunk where choices is empty right before [DONE]
          'data: ${jsonEncode({
            'choices': <dynamic>[],
            'usage': {
              'prompt_tokens': 150,
              'completion_tokens': 40,
              'total_tokens': 190,
              'prompt_tokens_details': {'cached_tokens': 10},
            },
          })}\n\n',
          'data: [DONE]\n\n',
        ];

        final dio = Dio();
        dio.httpClientAdapter = MockHttpClientAdapter((options) async {
          capturedBody = options.data as Map<String, dynamic>?;
          return sseStreamResponse(sseEvents);
        });

        final storage = ApiKeyStorage(storage: MockStorage('test-openai-key'));
        final service = OpenAiService(dio: dio, apiKeyStorage: storage);

        final stream = service.sendMessageStream(
          history: [
            ChatMessage(
              id: 'm1',
              conversationId: 'c1',
              isUser: true,
              text: 'Stream test',
              timestamp: DateTime.now(),
              status: MessageStatus.completed,
            ),
          ],
          onUsageReceived: (usage) {
            receivedUsage = usage;
          },
        );

        final text = await stream.join();
        expect(text, 'OpenAI stream');

        // Verify stream_options parameter was sent
        expect(capturedBody, isNotNull);
        expect(
          capturedBody!['stream_options'],
          equals({'include_usage': true}),
        );

        // Verify usage was parsed without throwing from empty choices
        expect(receivedUsage, isNotNull);
        expect(receivedUsage!.promptTokens, 150);
        expect(receivedUsage!.completionTokens, 40);
        expect(receivedUsage!.totalTokens, 190);
        expect(receivedUsage!.cachedPromptTokens, 10);
      },
    );

    test(
      'OpenRouter streaming includes stream_options and extracts usage',
      () async {
        TokenUsage? receivedUsage;
        Map<String, dynamic>? capturedBody;

        final sseEvents = [
          'data: ${jsonEncode({
            'choices': [
              {
                'delta': {'content': 'Router reply'},
              },
            ],
          })}\n\n',
          'data: ${jsonEncode({
            'choices': <dynamic>[],
            'usage': {'prompt_tokens': 300, 'completion_tokens': 90, 'total_tokens': 390},
          })}\n\n',
          'data: [DONE]\n\n',
        ];

        final dio = Dio();
        dio.httpClientAdapter = MockHttpClientAdapter((options) async {
          capturedBody = options.data as Map<String, dynamic>?;
          return sseStreamResponse(sseEvents);
        });

        final storage = ApiKeyStorage(storage: MockStorage('test-router-key'));
        final service = OpenRouterService(dio: dio, apiKeyStorage: storage);

        final stream = service.sendMessageStream(
          history: [
            ChatMessage(
              id: 'm1',
              conversationId: 'c1',
              isUser: true,
              text: 'Router stream',
              timestamp: DateTime.now(),
              status: MessageStatus.completed,
            ),
          ],
          onUsageReceived: (usage) {
            receivedUsage = usage;
          },
        );

        final text = await stream.join();
        expect(text, 'Router reply');

        expect(
          capturedBody!['stream_options'],
          equals({'include_usage': true}),
        );
        expect(receivedUsage, isNotNull);
        expect(receivedUsage!.promptTokens, 300);
        expect(receivedUsage!.completionTokens, 90);
        expect(receivedUsage!.totalTokens, 390);
      },
    );
  });
}
