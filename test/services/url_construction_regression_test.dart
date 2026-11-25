import 'dart:convert';
import 'dart:typed_data';
import 'package:ai_core/app_providers.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/services/api_key_storage.dart';
import 'package:ai_core/services/gemini_service.dart';
import 'package:ai_core/services/openai_service.dart';
import 'package:ai_core/services/openrouter_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class MockSecureStorage extends FlutterSecureStorage {
  final Map<String, String> _keys = {
    ApiKeyStorage.geminiApiKeyStorageKey: 'AIzaSyTestKeyForUrlCheck',
    ApiKeyStorage.openAiApiKeyStorageKey: 'sk-proj-testKeyForUrlCheck',
    ApiKeyStorage.openRouterApiKeyStorageKey: 'sk-or-v1-testKeyForUrlCheck',
  };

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
    return _keys[key];
  }
}

class RequestCapturingAdapter implements HttpClientAdapter {
  final List<RequestOptions> capturedOptions = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    capturedOptions.add(options);

    final path = options.path;
    final Map<String, dynamic> responseData;

    if (path.contains('generateContent')) {
      responseData = {
        'candidates': [
          {
            'content': {
              'role': 'model',
              'parts': [
                {'text': 'Gemini mock reply'},
              ],
            },
          },
        ],
      };
    } else if (path.contains('chat/completions')) {
      responseData = {
        'choices': [
          {
            'message': {
              'role': 'assistant',
              'content': 'Completion mock reply',
            },
          },
        ],
      };
    } else {
      // /models connection test
      responseData = {'data': []};
    }

    return ResponseBody.fromString(
      jsonEncode(responseData),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

ChatMessage createTestMessage(String text) => ChatMessage(
  id: 'test-msg-1',
  text: text,
  isUser: true,
  timestamp: DateTime.now(),
);

void main() {
  group('API URL Construction & Provider Host Verification Regression Tests', () {
    late ApiKeyStorage apiKeyStorage;
    late RequestCapturingAdapter adapter;

    setUp(() {
      apiKeyStorage = ApiKeyStorage(storage: MockSecureStorage());
      adapter = RequestCapturingAdapter();
    });

    group('Google Gemini URL Construction', () {
      test(
        'testConnection() resolves to absolute https://generativelanguage.googleapis.com/v1beta/models',
        () async {
          final dio = Dio();
          dio.httpClientAdapter = adapter;
          final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);

          final result = await service.testConnection();
          expect(result, isTrue);

          expect(adapter.capturedOptions.length, 1);
          final req = adapter.capturedOptions.first;

          // Verify full URI
          final uri = req.uri;
          expect(uri.scheme, 'https');
          expect(uri.host, 'generativelanguage.googleapis.com');
          expect(uri.path, '/v1beta/models');
          expect(
            uri.toString(),
            'https://generativelanguage.googleapis.com/v1beta/models',
          );
          expect(uri.host, isNotEmpty);
          expect(uri.hasScheme, isTrue);
        },
      );

      test(
        'sendMessage() resolves to absolute https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent',
        () async {
          final dio = Dio();
          dio.httpClientAdapter = adapter;
          final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);

          await service.sendMessage(
            history: [createTestMessage('Hello')],
            modelId: 'gemini-3.8-flash',
          );

          expect(adapter.capturedOptions.length, 1);
          final req = adapter.capturedOptions.first;

          final uri = req.uri;
          expect(uri.scheme, 'https');
          expect(uri.host, 'generativelanguage.googleapis.com');
          expect(uri.path, '/v1beta/models/gemini-3.8-flash:generateContent');
          expect(
            uri.toString(),
            'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash:generateContent',
          );
          expect(uri.host, isNotEmpty);
        },
      );
    });

    group('OpenRouter URL Construction', () {
      test(
        'testConnection() resolves to absolute https://openrouter.ai/api/v1/models',
        () async {
          final dio = Dio();
          dio.httpClientAdapter = adapter;
          final service = OpenRouterService(
            apiKeyStorage: apiKeyStorage,
            dio: dio,
          );

          final result = await service.testConnection();
          expect(result, isTrue);

          expect(adapter.capturedOptions.length, 1);
          final req = adapter.capturedOptions.first;

          final uri = req.uri;
          expect(uri.scheme, 'https');
          expect(uri.host, 'openrouter.ai');
          expect(uri.path, '/api/v1/models');
          expect(uri.toString(), 'https://openrouter.ai/api/v1/models');
          expect(uri.host, isNotEmpty);
        },
      );

      test(
        'sendMessage() resolves to absolute https://openrouter.ai/api/v1/chat/completions',
        () async {
          final dio = Dio();
          dio.httpClientAdapter = adapter;
          final service = OpenRouterService(
            apiKeyStorage: apiKeyStorage,
            dio: dio,
          );

          await service.sendMessage(
            history: [createTestMessage('Hello OpenRouter')],
            modelId: 'openai/gpt-4o-mini',
          );

          expect(adapter.capturedOptions.length, 1);
          final req = adapter.capturedOptions.first;

          final uri = req.uri;
          expect(uri.scheme, 'https');
          expect(uri.host, 'openrouter.ai');
          expect(uri.path, '/api/v1/chat/completions');
          expect(
            uri.toString(),
            'https://openrouter.ai/api/v1/chat/completions',
          );
          expect(uri.host, isNotEmpty);

          // Verify OpenRouter headers
          expect(req.headers['HTTP-Referer'], 'https://github.com/aicore');
          expect(req.headers['X-Title'], 'AI Core');
        },
      );
    });

    group('OpenAI Direct URL Construction', () {
      test(
        'testConnection() resolves to absolute https://api.openai.com/v1/models',
        () async {
          final dio = Dio();
          dio.httpClientAdapter = adapter;
          final service = OpenAiService(apiKeyStorage: apiKeyStorage, dio: dio);

          final result = await service.testConnection();
          expect(result, isTrue);

          expect(adapter.capturedOptions.length, 1);
          final req = adapter.capturedOptions.first;

          final uri = req.uri;
          expect(uri.scheme, 'https');
          expect(uri.host, 'api.openai.com');
          expect(uri.path, '/v1/models');
          expect(uri.toString(), 'https://api.openai.com/v1/models');
          expect(uri.host, isNotEmpty);
        },
      );

      test(
        'sendMessage() resolves to absolute https://api.openai.com/v1/chat/completions',
        () async {
          final dio = Dio();
          dio.httpClientAdapter = adapter;
          final service = OpenAiService(apiKeyStorage: apiKeyStorage, dio: dio);

          await service.sendMessage(
            history: [createTestMessage('Hello OpenAI')],
            modelId: 'gpt-4o-mini',
          );

          expect(adapter.capturedOptions.length, 1);
          final req = adapter.capturedOptions.first;

          final uri = req.uri;
          expect(uri.scheme, 'https');
          expect(uri.host, 'api.openai.com');
          expect(uri.path, '/v1/chat/completions');
          expect(uri.toString(), 'https://api.openai.com/v1/chat/completions');
          expect(uri.host, isNotEmpty);
        },
      );
    });

    group('app_providers.dart Dependency Injection & Isolation', () {
      test(
        'each provider has its own distinct Dio instance with correct baseUrl',
        () {
          final container = ProviderContainer(
            overrides: [apiKeyStorageProvider.overrideWithValue(apiKeyStorage)],
          );

          final geminiDio = container.read(geminiDioProvider);
          final openAiDio = container.read(openAiDioProvider);
          final openRouterDio = container.read(openRouterDioProvider);

          // Verify distinct instances
          expect(identical(geminiDio, openAiDio), isFalse);
          expect(identical(geminiDio, openRouterDio), isFalse);
          expect(identical(openAiDio, openRouterDio), isFalse);

          // Verify individual base URLs
          expect(
            geminiDio.options.baseUrl,
            'https://generativelanguage.googleapis.com/v1beta',
          );
          expect(openAiDio.options.baseUrl, 'https://api.openai.com/v1');
          expect(openRouterDio.options.baseUrl, 'https://openrouter.ai/api/v1');

          // Verify OpenRouter specific headers
          expect(
            openRouterDio.options.headers['HTTP-Referer'],
            'https://github.com/aicore',
          );
          expect(openRouterDio.options.headers['X-Title'], 'AI Core');

          // Ensure Gemini does NOT have OpenRouter headers
          expect(
            geminiDio.options.headers.containsKey('HTTP-Referer'),
            isFalse,
          );
          expect(
            openAiDio.options.headers.containsKey('HTTP-Referer'),
            isFalse,
          );
        },
      );

      test(
        'service providers in app_providers.dart perform requests with valid hosts',
        () async {
          final container = ProviderContainer(
            overrides: [
              apiKeyStorageProvider.overrideWithValue(apiKeyStorage),
              geminiDioProvider.overrideWith((ref) {
                final d = Dio(BaseOptions(baseUrl: GeminiService.baseUrl));
                d.httpClientAdapter = adapter;
                return d;
              }),
              openRouterDioProvider.overrideWith((ref) {
                final d = Dio(BaseOptions(baseUrl: OpenRouterService.baseUrl));
                d.httpClientAdapter = adapter;
                return d;
              }),
              openAiDioProvider.overrideWith((ref) {
                final d = Dio(BaseOptions(baseUrl: OpenAiService.baseUrl));
                d.httpClientAdapter = adapter;
                return d;
              }),
            ],
          );

          final gemini = container.read(geminiServiceProvider);
          final openRouter = container.read(openRouterServiceProvider);
          final openAi = container.read(openAiServiceProvider);

          // Test Gemini
          await gemini.testConnection();
          expect(
            adapter.capturedOptions.last.uri.host,
            'generativelanguage.googleapis.com',
          );
          expect(adapter.capturedOptions.last.uri.path, '/v1beta/models');

          // Test OpenRouter
          await openRouter.testConnection();
          expect(adapter.capturedOptions.last.uri.host, 'openrouter.ai');
          expect(adapter.capturedOptions.last.uri.path, '/api/v1/models');

          // Test OpenAI
          await openAi.testConnection();
          expect(adapter.capturedOptions.last.uri.host, 'api.openai.com');
          expect(adapter.capturedOptions.last.uri.path, '/v1/models');
        },
      );
    });
  });
}
