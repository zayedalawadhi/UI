import 'dart:io';
import 'package:ai_core/models/ai_exception.dart';
import 'package:ai_core/models/ai_provider_model.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/services/api_key_storage.dart';
import 'package:ai_core/services/openrouter_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

ChatMessage userMsg(String text) => ChatMessage(
  id: 'msg-user-${DateTime.now().microsecondsSinceEpoch}',
  text: text,
  isUser: true,
  timestamp: DateTime.now(),
);

ChatMessage modelMsg(String text) => ChatMessage(
  id: 'msg-model-${DateTime.now().microsecondsSinceEpoch}',
  text: text,
  isUser: false,
  timestamp: DateTime.now(),
);

class MockSecureStorage extends FlutterSecureStorage {
  final Map<String, String> _data = {};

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
    return _data[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _data.remove(key);
    } else {
      _data[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _data.remove(key);
  }
}

class FakeHttpClientAdapter implements HttpClientAdapter {
  ResponseBody? responseToReturn;
  DioException? exceptionToThrow;
  RequestOptions? lastRequestOptions;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequestOptions = options;
    if (exceptionToThrow != null) {
      throw exceptionToThrow!;
    }
    return responseToReturn ??
        ResponseBody.fromString(
          '{"choices":[{"message":{"content":"Hello from OpenRouter!"}}]}',
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('OpenRouterService', () {
    late MockSecureStorage mockStorage;
    late ApiKeyStorage apiKeyStorage;
    late Dio dio;
    late FakeHttpClientAdapter fakeAdapter;
    late OpenRouterService service;

    setUp(() {
      mockStorage = MockSecureStorage();
      apiKeyStorage = ApiKeyStorage(storage: mockStorage);
      dio = Dio(BaseOptions(baseUrl: 'https://openrouter.ai/api/v1'));
      fakeAdapter = FakeHttpClientAdapter();
      dio.httpClientAdapter = fakeAdapter;
      service = OpenRouterService(apiKeyStorage: apiKeyStorage, dio: dio);
    });

    test('metadata properties match ProviderCatalog definitions', () {
      expect(service.id, ProviderCatalog.openRouterId);
      expect(service.displayName, 'OpenRouter');
      expect(service.defaultModelId, 'openai/gpt-4o-mini');
      expect(
        service.supportedModelIds,
        containsAll([
          'openai/gpt-4o-mini',
          'openai/gpt-4o',
          'openai/gpt-3.5-turbo',
          'google/gemini-2.5-flash',
        ]),
      );
    });

    test('isConfigured returns false when no key is present', () async {
      expect(await service.isConfigured(), isFalse);
    });

    test('isConfigured returns true when key is present', () async {
      await apiKeyStorage.saveOpenRouterApiKey('sk-or-v1-valid-key-1234567890');
      expect(await service.isConfigured(), isTrue);
    });

    test(
      'sendMessage throws AiApiKeyMissingException when key is not stored',
      () async {
        final history = [userMsg('Hello')];
        expect(
          () => service.sendMessage(history: history),
          throwsA(isA<AiApiKeyMissingException>()),
        );
      },
    );

    test('sendMessage throws ArgumentError when history is empty', () async {
      await apiKeyStorage.saveOpenRouterApiKey('sk-or-v1-test-key');
      expect(
        () => service.sendMessage(history: []),
        throwsA(isA<ArgumentError>()),
      );
    });

    test(
      'sendMessage sends expected headers and body to /chat/completions',
      () async {
        const testKey = 'sk-or-v1-testkey1234567890';
        await apiKeyStorage.saveOpenRouterApiKey(testKey);

        final history = [userMsg('Hello OpenRouter')];

        final reply = await service.sendMessage(history: history);
        expect(reply, 'Hello from OpenRouter!');

        final opts = fakeAdapter.lastRequestOptions;
        expect(opts, isNotNull);
        expect(opts!.path, '/chat/completions');
        expect(opts.headers['Authorization'], 'Bearer $testKey');
        expect(opts.headers['HTTP-Referer'], 'https://github.com/aicore');
        expect(opts.headers['X-Title'], 'AI Core');

        final body = opts.data as Map<String, dynamic>;
        expect(body['model'], 'openai/gpt-4o-mini');
        expect(body['messages'], isA<List>());
        final messages = body['messages'] as List;
        expect(messages.first['role'], 'user');
        expect(messages.first['content'], 'Hello OpenRouter');
      },
    );

    test('sendMessage respects explicit modelId parameter', () async {
      await apiKeyStorage.saveOpenRouterApiKey('sk-or-v1-testkey1234567890');

      final history = [userMsg('Test model override')];
      await service.sendMessage(
        history: history,
        modelId: 'google/gemini-2.5-flash',
      );

      final opts = fakeAdapter.lastRequestOptions;
      expect(opts!.data['model'], 'google/gemini-2.5-flash');
    });

    test(
      'testConnection() performs GET /models with correct headers and returns true on 200',
      () async {
        const testKey = 'sk-or-v1-testkey1234567890';
        await apiKeyStorage.saveOpenRouterApiKey(testKey);

        fakeAdapter.responseToReturn = ResponseBody.fromString(
          '{"data":[]}',
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );

        final result = await service.testConnection();
        expect(result, isTrue);

        final opts = fakeAdapter.lastRequestOptions;
        expect(opts!.path, '/models');
        expect(opts.headers['Authorization'], 'Bearer $testKey');
        expect(opts.headers['HTTP-Referer'], 'https://github.com/aicore');
        expect(opts.headers['X-Title'], 'AI Core');
      },
    );

    test('maps HTTP 401 to AiAuthException', () async {
      await apiKeyStorage.saveOpenRouterApiKey('sk-or-v1-bad-key');

      fakeAdapter.exceptionToThrow = DioException(
        requestOptions: RequestOptions(path: '/chat/completions'),
        response: Response(
          statusCode: 401,
          requestOptions: RequestOptions(path: '/chat/completions'),
          data: {
            'error': {'message': 'Invalid credentials'},
          },
        ),
        type: DioExceptionType.badResponse,
      );

      expect(
        () => service.sendMessage(history: [userMsg('Hi')]),
        throwsA(isA<AiAuthException>()),
      );
    });

    test(
      'maps HTTP 402 to AiRateLimitException with isQuotaExceeded true',
      () async {
        await apiKeyStorage.saveOpenRouterApiKey('sk-or-v1-key');

        fakeAdapter.exceptionToThrow = DioException(
          requestOptions: RequestOptions(path: '/chat/completions'),
          response: Response(
            statusCode: 402,
            requestOptions: RequestOptions(path: '/chat/completions'),
            data: {
              'error': {'message': 'Insufficient credits'},
            },
          ),
          type: DioExceptionType.badResponse,
        );

        expect(
          () => service.sendMessage(history: [userMsg('Hi')]),
          throwsA(
            isA<AiRateLimitException>()
                .having((e) => e.isQuotaExceeded, 'isQuotaExceeded', isTrue)
                .having((e) => e.statusCode, 'statusCode', 402),
          ),
        );
      },
    );

    test(
      'maps HTTP 429 to AiRateLimitException with isQuotaExceeded false when no quota keyword',
      () async {
        await apiKeyStorage.saveOpenRouterApiKey('sk-or-v1-key');

        fakeAdapter.exceptionToThrow = DioException(
          requestOptions: RequestOptions(path: '/chat/completions'),
          response: Response(
            statusCode: 429,
            requestOptions: RequestOptions(path: '/chat/completions'),
            data: {
              'error': {'message': 'Rate limit reached, please slow down'},
            },
          ),
          type: DioExceptionType.badResponse,
        );

        expect(
          () => service.sendMessage(history: [userMsg('Hi')]),
          throwsA(
            isA<AiRateLimitException>()
                .having((e) => e.isQuotaExceeded, 'isQuotaExceeded', isFalse)
                .having((e) => e.statusCode, 'statusCode', 429),
          ),
        );
      },
    );

    test('maps timeout to AiNetworkException', () async {
      await apiKeyStorage.saveOpenRouterApiKey('sk-or-v1-key');

      fakeAdapter.exceptionToThrow = DioException(
        requestOptions: RequestOptions(path: '/chat/completions'),
        type: DioExceptionType.connectionTimeout,
        error: 'Connection timed out',
      );

      expect(
        () => service.sendMessage(history: [userMsg('Hi')]),
        throwsA(isA<AiNetworkException>()),
      );
    });

    test('maps SocketException to AiNetworkException', () async {
      await apiKeyStorage.saveOpenRouterApiKey('sk-or-v1-key');

      fakeAdapter.exceptionToThrow = DioException(
        requestOptions: RequestOptions(path: '/chat/completions'),
        type: DioExceptionType.connectionError,
        error: const SocketException('Failed host lookup: openrouter.ai'),
      );

      expect(
        () => service.sendMessage(history: [userMsg('Hi')]),
        throwsA(isA<AiNetworkException>()),
      );
    });
  });
}
