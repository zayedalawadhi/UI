import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/models/generation_config.dart';
import 'package:ai_core/services/api_key_storage.dart';
import 'package:ai_core/services/gemini_service.dart';
import 'package:ai_core/services/openai_service.dart';
import 'package:ai_core/services/openrouter_service.dart';

class MockApiKeyStorage extends Fake implements ApiKeyStorage {
  @override
  Future<String?> getApiKey() async => 'AIzaSyFakeGeminiApiKeyForTesting123';
  @override
  Future<String?> getOpenAiApiKey() async => 'sk-FakeOpenAiApiKeyForTesting123';
  @override
  Future<String?> getOpenRouterApiKey() async => 'sk-or-FakeOpenRouterKey123';
  @override
  Future<bool> hasApiKey() async => true;
  @override
  Future<bool> hasOpenAiApiKey() async => true;
  @override
  Future<bool> hasOpenRouterApiKey() async => true;
}

void main() {
  group('Provider Hyperparameters Payload Mapping Tests', () {
    late MockApiKeyStorage keyStorage;
    late Dio dio;
    late List<Map<String, dynamic>> capturedBodies;

    setUp(() {
      keyStorage = MockApiKeyStorage();
      capturedBodies = [];
      dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.data is Map<String, dynamic>) {
              capturedBodies.add(Map<String, dynamic>.from(options.data));
            } else if (options.data is Map) {
              capturedBodies.add(
                Map<String, dynamic>.from(options.data as Map),
              );
            }

            if (options.responseType == ResponseType.stream) {
              // Return a mocked SSE response body with content chunk followed by [DONE]
              final sseData = utf8.encode(
                'data: {"candidates":[{"content":{"parts":[{"text":"Streamed chunk"}]}}],"choices":[{"delta":{"content":"Streamed chunk"}}]}\n\ndata: [DONE]\n\n',
              );
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: ResponseBody.fromBytes(sseData, 200),
                ),
              );
            }

            // Return mock JSON for normal POST
            final mockResponse = {
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {'text': 'Hello Gemini'},
                    ],
                  },
                },
              ],
              'choices': [
                {
                  'message': {'content': 'Hello AI'},
                },
              ],
            };
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: mockResponse,
              ),
            );
          },
        ),
      );
    });

    final testHistory = [
      ChatMessage(
        id: '1',
        conversationId: 'c1',
        text: 'Explain quantum mechanics',
        isUser: true,
        timestamp: DateTime.now().toUtc(),
      ),
    ];

    test('GeminiService maps generationConfig when configured', () async {
      final service = GeminiService(apiKeyStorage: keyStorage, dio: dio);

      const config = GenerationConfig(
        temperature: 0.7,
        topP: 0.95,
        maxOutputTokens: 2048,
      );

      await service.sendMessage(history: testHistory, generationConfig: config);

      expect(capturedBodies, hasLength(1));
      final body = capturedBodies.first;
      expect(body['generationConfig'], isNotNull);
      final genMap = body['generationConfig'] as Map<String, dynamic>;
      expect(genMap['temperature'], 0.7);
      expect(genMap['topP'], 0.95);
      expect(genMap['maxOutputTokens'], 2048);
    });

    test('GeminiService omits generationConfig when unset', () async {
      final service = GeminiService(apiKeyStorage: keyStorage, dio: dio);

      await service.sendMessage(
        history: testHistory,
        generationConfig: const GenerationConfig(),
      );

      expect(capturedBodies, hasLength(1));
      expect(capturedBodies.first.containsKey('generationConfig'), isFalse);
    });

    test('GeminiService preserves streaming generationConfig parity', () async {
      final service = GeminiService(apiKeyStorage: keyStorage, dio: dio);

      const config = GenerationConfig(temperature: 1.2, topP: 0.8);
      final stream = service.sendMessageStream(
        history: testHistory,
        generationConfig: config,
      );
      await stream.drain();

      expect(capturedBodies, hasLength(1));
      final genMap =
          capturedBodies.first['generationConfig'] as Map<String, dynamic>;
      expect(genMap['temperature'], 1.2);
      expect(genMap['topP'], 0.8);
      expect(genMap.containsKey('maxOutputTokens'), isFalse);
    });

    test(
      'OpenAiService maps temperature, top_p, and max_tokens for chat models',
      () async {
        final service = OpenAiService(apiKeyStorage: keyStorage, dio: dio);

        const config = GenerationConfig(
          temperature: 0.5,
          topP: 0.9,
          maxOutputTokens: 1000,
        );

        await service.sendMessage(
          history: testHistory,
          modelId: 'gpt-4o-mini',
          generationConfig: config,
        );

        expect(capturedBodies, hasLength(1));
        final body = capturedBodies.first;
        expect(body['temperature'], 0.5);
        expect(body['top_p'], 0.9);
        expect(body['max_tokens'], 1000);
        expect(body.containsKey('max_completion_tokens'), isFalse);
      },
    );

    test(
      'OpenAiService maps max_completion_tokens for o1/o3 reasoning models',
      () async {
        final service = OpenAiService(apiKeyStorage: keyStorage, dio: dio);

        const config = GenerationConfig(
          temperature: 1.0,
          topP: 1.0,
          maxOutputTokens: 5000,
        );

        await service.sendMessage(
          history: testHistory,
          modelId: 'o1-mini',
          generationConfig: config,
        );

        expect(capturedBodies, hasLength(1));
        final body = capturedBodies.first;
        expect(body['max_completion_tokens'], 5000);
        expect(body.containsKey('temperature'), isFalse);
        expect(body.containsKey('max_tokens'), isFalse);
      },
    );

    test('OpenAiService omits parameters when unset', () async {
      final service = OpenAiService(apiKeyStorage: keyStorage, dio: dio);

      await service.sendMessage(
        history: testHistory,
        generationConfig: const GenerationConfig(),
      );

      expect(capturedBodies, hasLength(1));
      final body = capturedBodies.first;
      expect(body.containsKey('temperature'), isFalse);
      expect(body.containsKey('top_p'), isFalse);
      expect(body.containsKey('max_tokens'), isFalse);
    });

    test(
      'OpenRouterService maps temperature, top_p, and max_tokens correctly',
      () async {
        final service = OpenRouterService(apiKeyStorage: keyStorage, dio: dio);

        const config = GenerationConfig(
          temperature: 0.85,
          topP: 0.75,
          maxOutputTokens: 3500,
        );

        await service.sendMessage(
          history: testHistory,
          modelId: 'openai/gpt-4o-mini',
          generationConfig: config,
        );

        expect(capturedBodies, hasLength(1));
        final body = capturedBodies.first;
        expect(body['temperature'], 0.85);
        expect(body['top_p'], 0.75);
        expect(body['max_tokens'], 3500);
      },
    );

    test('OpenRouterService omits parameters when unset', () async {
      final service = OpenRouterService(apiKeyStorage: keyStorage, dio: dio);

      await service.sendMessage(
        history: testHistory,
        generationConfig: const GenerationConfig(),
      );

      expect(capturedBodies, hasLength(1));
      final body = capturedBodies.first;
      expect(body.containsKey('temperature'), isFalse);
      expect(body.containsKey('top_p'), isFalse);
      expect(body.containsKey('max_tokens'), isFalse);
    });

    test(
      'All providers reject invalid hyperparameters before sending network requests',
      () async {
        final gemini = GeminiService(apiKeyStorage: keyStorage, dio: dio);
        final openAi = OpenAiService(apiKeyStorage: keyStorage, dio: dio);
        final openRouter = OpenRouterService(
          apiKeyStorage: keyStorage,
          dio: dio,
        );

        const invalidConfig = GenerationConfig(temperature: 2.5);

        expect(
          () => gemini.sendMessage(
            history: testHistory,
            generationConfig: invalidConfig,
          ),
          throwsArgumentError,
        );
        expect(
          () => openAi.sendMessage(
            history: testHistory,
            generationConfig: invalidConfig,
          ),
          throwsArgumentError,
        );
        expect(
          () => openRouter.sendMessage(
            history: testHistory,
            generationConfig: invalidConfig,
          ),
          throwsArgumentError,
        );

        expect(capturedBodies, isEmpty);
      },
    );
  });
}
