import 'dart:convert';
import 'dart:typed_data';
import 'package:ai_core/models/ai_exception.dart';
import 'package:ai_core/models/ai_provider_model.dart';
import 'package:ai_core/services/ai_provider.dart';
import 'package:ai_core/services/api_key_storage.dart';
import 'package:ai_core/services/gemini_service.dart';
import 'package:ai_core/services/openai_service.dart';
import 'package:ai_core/services/openrouter_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class MockStorage extends FlutterSecureStorage {
  MockStorage({this.geminiKey, this.openAiKey, this.openRouterKey});

  String? geminiKey;
  String? openAiKey;
  String? openRouterKey;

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
    if (key == ApiKeyStorage.geminiApiKeyStorageKey) return geminiKey;
    if (key == ApiKeyStorage.openAiApiKeyStorageKey) return openAiKey;
    if (key == ApiKeyStorage.openRouterApiKeyStorageKey) return openRouterKey;
    return null;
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

ResponseBody jsonResponse(dynamic data, int statusCode) {
  return ResponseBody.fromString(
    jsonEncode(data),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  group('Phase 4.1: Dynamic Model Discovery Tests', () {
    const geminiTestKey = 'AIzaSyTestSecretApiKey1234567890';
    const openAiTestKey = 'sk-proj-testOpenAiKey1234567890abcdef';
    const openRouterTestKey = 'sk-or-v1-testOpenRouterKey1234567890abcdef';

    late MockStorage mockStorage;
    late ApiKeyStorage apiKeyStorage;

    setUp(() {
      mockStorage = MockStorage(
        geminiKey: geminiTestKey,
        openAiKey: openAiTestKey,
        openRouterKey: openRouterTestKey,
      );
      apiKeyStorage = ApiKeyStorage(storage: mockStorage);
    });

    // =========================================================================
    // 1. Google Gemini Tests
    // =========================================================================
    group('GeminiService.fetchAvailableModels', () {
      test('implements AiProvider interface', () {
        final service = GeminiService(apiKeyStorage: apiKeyStorage);
        expect(service, isA<AiProvider>());
      });

      test(
        'successfully parses valid models and filters out non-generateContent models',
        () async {
          final mockDio = Dio(BaseOptions(baseUrl: GeminiService.baseUrl));
          mockDio.httpClientAdapter = MockHttpClientAdapter((options) async {
            expect(options.path, '/models');
            expect(options.headers['x-goog-api-key'], geminiTestKey);

            return jsonResponse({
              'models': [
                {
                  'name': 'models/gemini-2.5-flash',
                  'displayName': 'Gemini 2.5 Flash',
                  'description':
                      'Hybrid reasoning and high-speed generative model',
                  'inputTokenLimit': 1048576,
                  'outputTokenLimit': 8192,
                  'supportedGenerationMethods': [
                    'generateContent',
                    'countTokens',
                  ],
                },
                {
                  'name': 'models/gemini-3.8-flash',
                  'displayName': 'Gemini 3.8 Flash',
                  'description': 'Flagship Flash model',
                  'inputTokenLimit': 2097152,
                  'outputTokenLimit': 8192,
                  'supportedGenerationMethods': ['generateContent'],
                },
                {
                  'name': 'models/text-embedding-004',
                  'displayName': 'Text Embedding 004',
                  'description': 'Vector embedding model',
                  'inputTokenLimit': 2048,
                  'supportedGenerationMethods': ['embedContent'],
                },
              ],
            }, 200);
          });

          final service = GeminiService(
            apiKeyStorage: apiKeyStorage,
            dio: mockDio,
          );
          final models = await service.fetchAvailableModels();

          // text-embedding-004 must be excluded because it does not support generateContent
          expect(models.length, 2);

          final flash25 = models.firstWhere((m) => m.id == 'gemini-2.5-flash');
          expect(flash25.name, 'Gemini 2.5 Flash');
          expect(flash25.providerId, 'gemini');
          expect(flash25.origin, ModelOrigin.dynamicDiscovery);
          expect(flash25.contextLength, 1048576);
          expect(flash25.isChatSupported, isTrue);
          expect(flash25.isDefault, isFalse);

          final flash38 = models.firstWhere((m) => m.id == 'gemini-3.8-flash');
          expect(flash38.name, 'Gemini 3.8 Flash');
          expect(flash38.isDefault, isTrue); // defaultModel for Gemini
          expect(flash38.contextLength, 2097152);
        },
      );

      test('returns empty list when API returns empty models list', () async {
        final mockDio = Dio(BaseOptions(baseUrl: GeminiService.baseUrl));
        mockDio.httpClientAdapter = MockHttpClientAdapter((options) async {
          return jsonResponse({'models': []}, 200);
        });

        final service = GeminiService(
          apiKeyStorage: apiKeyStorage,
          dio: mockDio,
        );
        final models = await service.fetchAvailableModels();
        expect(models, isEmpty);
      });

      test(
        'handles missing optional fields safely (displayName, description, inputTokenLimit)',
        () async {
          final mockDio = Dio(BaseOptions(baseUrl: GeminiService.baseUrl));
          mockDio.httpClientAdapter = MockHttpClientAdapter((options) async {
            return jsonResponse({
              'models': [
                {
                  'name': 'models/custom-model-id',
                  'supportedGenerationMethods': ['generateContent'],
                },
              ],
            }, 200);
          });

          final service = GeminiService(
            apiKeyStorage: apiKeyStorage,
            dio: mockDio,
          );
          final models = await service.fetchAvailableModels();

          expect(models.length, 1);
          final m = models.first;
          expect(m.id, 'custom-model-id');
          expect(m.name, 'custom-model-id'); // fallback to ID
          expect(m.description, '');
          expect(m.contextLength, isNull);
          expect(m.origin, ModelOrigin.dynamicDiscovery);
        },
      );

      test(
        'throws GeminiEmptyResponseException on malformed response structure',
        () async {
          final mockDio = Dio(BaseOptions(baseUrl: GeminiService.baseUrl));
          mockDio.httpClientAdapter = MockHttpClientAdapter((options) async {
            return ResponseBody.fromString(
              'not a json map',
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.textPlainContentType],
              },
            );
          });

          final service = GeminiService(
            apiKeyStorage: apiKeyStorage,
            dio: mockDio,
          );
          expect(
            () => service.fetchAvailableModels(),
            throwsA(isA<GeminiEmptyResponseException>()),
          );
        },
      );

      test(
        'throws GeminiApiKeyMissingException when key is not configured',
        () async {
          final unconfiguredStorage = ApiKeyStorage(storage: MockStorage());
          final service = GeminiService(apiKeyStorage: unconfiguredStorage);

          expect(
            () => service.fetchAvailableModels(),
            throwsA(isA<GeminiApiKeyMissingException>()),
          );
        },
      );

      test('throws GeminiAuthException on HTTP 401 error', () async {
        final mockDio = Dio(BaseOptions(baseUrl: GeminiService.baseUrl));
        mockDio.httpClientAdapter = MockHttpClientAdapter((options) async {
          return jsonResponse({
            'error': {'code': 401, 'message': 'API_KEY_INVALID'},
          }, 401);
        });

        final service = GeminiService(
          apiKeyStorage: apiKeyStorage,
          dio: mockDio,
        );
        expect(
          () => service.fetchAvailableModels(),
          throwsA(isA<GeminiAuthException>()),
        );
      });

      test('throws GeminiRateLimitException on HTTP 429 error', () async {
        final mockDio = Dio(BaseOptions(baseUrl: GeminiService.baseUrl));
        mockDio.httpClientAdapter = MockHttpClientAdapter((options) async {
          return jsonResponse({
            'error': {'code': 429, 'message': 'Resource exhausted'},
          }, 429);
        });

        final service = GeminiService(
          apiKeyStorage: apiKeyStorage,
          dio: mockDio,
        );
        expect(
          () => service.fetchAvailableModels(),
          throwsA(isA<GeminiRateLimitException>()),
        );
      });
    });

    // =========================================================================
    // 2. Direct OpenAI Tests
    // =========================================================================
    group('OpenAiService.fetchAvailableModels', () {
      test('implements AiProvider interface', () {
        final service = OpenAiService(apiKeyStorage: apiKeyStorage);
        expect(service, isA<AiProvider>());
      });

      test(
        'parses models and excludes non-chat models (embeddings, audio, image, moderation)',
        () async {
          final mockDio = Dio(BaseOptions(baseUrl: OpenAiService.baseUrl));
          mockDio.httpClientAdapter = MockHttpClientAdapter((options) async {
            expect(options.path, '/models');
            expect(options.headers['Authorization'], 'Bearer $openAiTestKey');

            return jsonResponse({
              'object': 'list',
              'data': [
                {
                  'id': 'gpt-4o-mini',
                  'object': 'model',
                  'created': 1721272737,
                  'owned_by': 'system',
                },
                {
                  'id': 'gpt-4o',
                  'object': 'model',
                  'created': 1715368132,
                  'owned_by': 'system',
                },
                {
                  'id': 'o1-mini',
                  'object': 'model',
                  'created': 1725555555,
                  'owned_by': 'system',
                },
                {
                  'id': 'text-embedding-3-small',
                  'object': 'model',
                  'created': 1705948997,
                  'owned_by': 'system',
                },
                {
                  'id': 'whisper-1',
                  'object': 'model',
                  'created': 1677532384,
                  'owned_by': 'openai-internal',
                },
                {
                  'id': 'tts-1',
                  'object': 'model',
                  'created': 1681940951,
                  'owned_by': 'openai-internal',
                },
                {
                  'id': 'dall-e-3',
                  'object': 'model',
                  'created': 1698785189,
                  'owned_by': 'system',
                },
                {
                  'id': 'babbage-002',
                  'object': 'model',
                  'created': 1692634615,
                  'owned_by': 'system',
                },
                {
                  'id': 'text-moderation-latest',
                  'object': 'model',
                  'created': 1677613868,
                  'owned_by': 'system',
                },
              ],
            }, 200);
          });

          final service = OpenAiService(
            apiKeyStorage: apiKeyStorage,
            dio: mockDio,
          );
          final models = await service.fetchAvailableModels();

          // Only gpt-4o-mini, gpt-4o, and o1-mini should be retained
          expect(models.length, 3);

          final gpt4oMini = models.firstWhere((m) => m.id == 'gpt-4o-mini');
          expect(gpt4oMini.name, 'GPT-4o mini'); // Curated catalog name
          expect(gpt4oMini.providerId, 'openai');
          expect(gpt4oMini.isDefault, isTrue); // defaultModel for OpenAI
          expect(gpt4oMini.origin, ModelOrigin.dynamicDiscovery);
          expect(gpt4oMini.isChatSupported, isTrue);

          final o1Mini = models.firstWhere((m) => m.id == 'o1-mini');
          expect(o1Mini.name, 'o1-mini');
          expect(o1Mini.providerId, 'openai');
          expect(o1Mini.isDefault, isFalse);
          expect(o1Mini.isChatSupported, isTrue);
        },
      );

      test('returns empty list when data list is empty', () async {
        final mockDio = Dio(BaseOptions(baseUrl: OpenAiService.baseUrl));
        mockDio.httpClientAdapter = MockHttpClientAdapter((options) async {
          return jsonResponse({'object': 'list', 'data': []}, 200);
        });

        final service = OpenAiService(
          apiKeyStorage: apiKeyStorage,
          dio: mockDio,
        );
        final models = await service.fetchAvailableModels();
        expect(models, isEmpty);
      });

      test(
        'throws AiEmptyResponseException on malformed response structure',
        () async {
          final mockDio = Dio(BaseOptions(baseUrl: OpenAiService.baseUrl));
          mockDio.httpClientAdapter = MockHttpClientAdapter((options) async {
            return ResponseBody.fromString(
              'invalid data',
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.textPlainContentType],
              },
            );
          });

          final service = OpenAiService(
            apiKeyStorage: apiKeyStorage,
            dio: mockDio,
          );
          expect(
            () => service.fetchAvailableModels(),
            throwsA(isA<AiEmptyResponseException>()),
          );
        },
      );

      test(
        'throws AiApiKeyMissingException when OpenAI key is not configured',
        () async {
          final unconfiguredStorage = ApiKeyStorage(storage: MockStorage());
          final service = OpenAiService(apiKeyStorage: unconfiguredStorage);

          expect(
            () => service.fetchAvailableModels(),
            throwsA(isA<AiApiKeyMissingException>()),
          );
        },
      );

      test('throws AiAuthException on HTTP 401', () async {
        final mockDio = Dio(BaseOptions(baseUrl: OpenAiService.baseUrl));
        mockDio.httpClientAdapter = MockHttpClientAdapter((options) async {
          return jsonResponse({
            'error': {
              'message': 'Incorrect API key provided',
              'type': 'invalid_request_error',
            },
          }, 401);
        });

        final service = OpenAiService(
          apiKeyStorage: apiKeyStorage,
          dio: mockDio,
        );
        expect(
          () => service.fetchAvailableModels(),
          throwsA(isA<AiAuthException>()),
        );
      });

      test(
        'throws AiRateLimitException with isQuotaExceeded on insufficient_quota 429',
        () async {
          final mockDio = Dio(BaseOptions(baseUrl: OpenAiService.baseUrl));
          mockDio.httpClientAdapter = MockHttpClientAdapter((options) async {
            return jsonResponse({
              'error': {
                'message': 'You exceeded your current quota',
                'type': 'insufficient_quota',
                'code': 'insufficient_quota',
              },
            }, 429);
          });

          final service = OpenAiService(
            apiKeyStorage: apiKeyStorage,
            dio: mockDio,
          );
          try {
            await service.fetchAvailableModels();
            fail('Should have thrown AiRateLimitException');
          } on AiRateLimitException catch (e) {
            expect(e.isQuotaExceeded, isTrue);
            expect(e.statusCode, 429);
          }
        },
      );
    });

    // =========================================================================
    // 3. OpenRouter Tests
    // =========================================================================
    group('OpenRouterService.fetchAvailableModels', () {
      test('implements AiProvider interface', () {
        final service = OpenRouterService(apiKeyStorage: apiKeyStorage);
        expect(service, isA<AiProvider>());
      });

      test(
        'preserves full vendor-prefixed model IDs, display names, and context lengths',
        () async {
          final mockDio = Dio(BaseOptions(baseUrl: OpenRouterService.baseUrl));
          mockDio.httpClientAdapter = MockHttpClientAdapter((options) async {
            expect(options.path, '/models');
            expect(
              options.headers['Authorization'],
              'Bearer $openRouterTestKey',
            );
            expect(
              options.headers['HTTP-Referer'],
              'https://github.com/aicore',
            );
            expect(options.headers['X-Title'], 'AI Core');

            return jsonResponse({
              'data': [
                {
                  'id': 'openai/gpt-4o-mini',
                  'name': 'OpenAI: GPT-4o-mini',
                  'description': 'Cost-efficient intelligent model',
                  'context_length': 128000,
                  'architecture': {'modality': 'text+image->text'},
                },
                {
                  'id': 'anthropic/claude-3.5-sonnet',
                  'name': 'Anthropic: Claude 3.5 Sonnet',
                  'description': 'Advanced reasoning and code model',
                  'context_length': 200000,
                },
                {
                  'id': 'google/gemini-2.5-flash',
                  'name': 'Google: Gemini 2.5 Flash',
                  'description': 'Fast multimodal model',
                  'context_length': 1000000,
                },
              ],
            }, 200);
          });

          final service = OpenRouterService(
            apiKeyStorage: apiKeyStorage,
            dio: mockDio,
          );
          final models = await service.fetchAvailableModels();

          expect(models.length, 3);

          final gpt = models.firstWhere((m) => m.id == 'openai/gpt-4o-mini');
          expect(
            gpt.id,
            'openai/gpt-4o-mini',
          ); // Full vendor-prefixed ID preserved
          expect(gpt.name, 'OpenAI: GPT-4o-mini');
          expect(gpt.providerId, 'openrouter');
          expect(gpt.isDefault, isTrue); // defaultModel for OpenRouter
          expect(gpt.origin, ModelOrigin.dynamicDiscovery);
          expect(gpt.contextLength, 128000);
          expect(gpt.isChatSupported, isTrue);

          final claude = models.firstWhere(
            (m) => m.id == 'anthropic/claude-3.5-sonnet',
          );
          expect(claude.id, 'anthropic/claude-3.5-sonnet');
          expect(claude.name, 'Anthropic: Claude 3.5 Sonnet');
          expect(claude.contextLength, 200000);
        },
      );

      test(
        'handles missing optional fields safely (null name, null context_length)',
        () async {
          final mockDio = Dio(BaseOptions(baseUrl: OpenRouterService.baseUrl));
          mockDio.httpClientAdapter = MockHttpClientAdapter((options) async {
            return jsonResponse({
              'data': [
                {'id': 'meta-llama/llama-3.1-8b-instruct'},
              ],
            }, 200);
          });

          final service = OpenRouterService(
            apiKeyStorage: apiKeyStorage,
            dio: mockDio,
          );
          final models = await service.fetchAvailableModels();

          expect(models.length, 1);
          final m = models.first;
          expect(m.id, 'meta-llama/llama-3.1-8b-instruct');
          expect(m.name, 'meta-llama/llama-3.1-8b-instruct'); // Fallback to id
          expect(m.description, '');
          expect(m.contextLength, isNull);
          expect(m.origin, ModelOrigin.dynamicDiscovery);
        },
      );

      test(
        'throws AiApiKeyMissingException when OpenRouter key is not configured',
        () async {
          final unconfiguredStorage = ApiKeyStorage(storage: MockStorage());
          final service = OpenRouterService(apiKeyStorage: unconfiguredStorage);

          expect(
            () => service.fetchAvailableModels(),
            throwsA(isA<AiApiKeyMissingException>()),
          );
        },
      );

      test('throws AiAuthException on HTTP 401', () async {
        final mockDio = Dio(BaseOptions(baseUrl: OpenRouterService.baseUrl));
        mockDio.httpClientAdapter = MockHttpClientAdapter((options) async {
          return jsonResponse({
            'error': {'message': 'Invalid API Key', 'code': 401},
          }, 401);
        });

        final service = OpenRouterService(
          apiKeyStorage: apiKeyStorage,
          dio: mockDio,
        );
        expect(
          () => service.fetchAvailableModels(),
          throwsA(isA<AiAuthException>()),
        );
      });

      test(
        'throws AiRateLimitException on HTTP 402 Insufficient Credits',
        () async {
          final mockDio = Dio(BaseOptions(baseUrl: OpenRouterService.baseUrl));
          mockDio.httpClientAdapter = MockHttpClientAdapter((options) async {
            return jsonResponse({
              'error': {'message': 'Insufficient credits', 'code': 402},
            }, 402);
          });

          final service = OpenRouterService(
            apiKeyStorage: apiKeyStorage,
            dio: mockDio,
          );
          expect(
            () => service.fetchAvailableModels(),
            throwsA(isA<AiRateLimitException>()),
          );
        },
      );

      test('throws AiNetworkException on connection timeout', () async {
        final mockDio = Dio(BaseOptions(baseUrl: OpenRouterService.baseUrl));
        mockDio.httpClientAdapter = MockHttpClientAdapter((options) async {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionTimeout,
            message: 'Connection timed out',
          );
        });

        final service = OpenRouterService(
          apiKeyStorage: apiKeyStorage,
          dio: mockDio,
        );
        expect(
          () => service.fetchAvailableModels(),
          throwsA(isA<AiNetworkException>()),
        );
      });
    });

    // =========================================================================
    // 4. Bundled Defaults & ModelOrigin Preservations
    // =========================================================================
    group('Bundled Defaults & Metadata Preservation', () {
      test(
        'bundled catalog models have ModelOrigin.bundledDefault by default',
        () {
          for (final m in ProviderCatalog.geminiModels) {
            expect(m.origin, ModelOrigin.bundledDefault);
            expect(m.providerId, ProviderCatalog.geminiProviderId);
            expect(m.isChatSupported, isTrue);
          }
          for (final m in ProviderCatalog.openAiModels) {
            expect(m.origin, ModelOrigin.bundledDefault);
            expect(m.providerId, ProviderCatalog.openAiProviderId);
            expect(m.isChatSupported, isTrue);
          }
          for (final m in ProviderCatalog.openRouterModels) {
            expect(m.origin, ModelOrigin.bundledDefault);
            expect(m.providerId, ProviderCatalog.openRouterId);
            expect(m.isChatSupported, isTrue);
          }
        },
      );

      test('AiModelInfo copyWith and equality work reliably', () {
        const original = AiModelInfo(
          id: 'test-model',
          name: 'Test Model',
          providerId: 'gemini',
          description: 'A test model',
          isDefault: true,
          origin: ModelOrigin.bundledDefault,
          contextLength: 4096,
          isChatSupported: true,
        );

        final copied = original.copyWith(
          origin: ModelOrigin.dynamicDiscovery,
          contextLength: 8192,
        );

        expect(copied.id, 'test-model');
        expect(copied.origin, ModelOrigin.dynamicDiscovery);
        expect(copied.contextLength, 8192);
        expect(original == copied, isFalse);

        final clone = original.copyWith();
        expect(clone, equals(original));
        expect(clone.hashCode, equals(original.hashCode));
      });
    });
  });
}
