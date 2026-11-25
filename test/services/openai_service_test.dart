import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:ai_core/models/ai_exception.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/services/api_key_storage.dart';
import 'package:ai_core/services/openai_service.dart';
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
    if (key == ApiKeyStorage.openAiApiKeyStorageKey) {
      return initialKey;
    }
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

ResponseBody jsonResponse(Map<String, dynamic> data, int statusCode) {
  return ResponseBody.fromString(
    jsonEncode(data),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  group('OpenAiService', () {
    const testApiKey = 'sk-proj-testOpenAiSecretKey1234567890';
    late ApiKeyStorage apiKeyStorage;

    setUp(() {
      apiKeyStorage = ApiKeyStorage(storage: MockStorage(testApiKey));
    });

    test('implements AiProvider interface properties correctly', () {
      final service = OpenAiService(apiKeyStorage: apiKeyStorage);
      expect(service.id, 'openai');
      expect(service.displayName, 'OpenAI');
      expect(service.defaultModelId, 'gpt-4o-mini');
      expect(service.supportedModelIds, contains('gpt-4o-mini'));
      expect(service.supportedModelIds, contains('gpt-4o'));
      expect(service.supportedModelIds, contains('gpt-3.5-turbo'));
    });

    test('isConfigured returns true when OpenAI key is stored', () async {
      final service = OpenAiService(apiKeyStorage: apiKeyStorage);
      final configured = await service.isConfigured();
      expect(configured, isTrue);
    });

    test('isConfigured returns false when OpenAI key is missing', () async {
      final emptyStorage = ApiKeyStorage(storage: MockStorage(null));
      final service = OpenAiService(apiKeyStorage: emptyStorage);
      final configured = await service.isConfigured();
      expect(configured, isFalse);
    });

    test('throws AiApiKeyMissingException when key is null or empty', () async {
      final emptyStorage = ApiKeyStorage(storage: MockStorage('   '));
      final service = OpenAiService(apiKeyStorage: emptyStorage);
      final history = [userMsg('Hello')];

      expect(
        () => service.sendMessage(history: history),
        throwsA(isA<AiApiKeyMissingException>()),
      );
    });

    test('validates conversation history is non-empty', () async {
      final service = OpenAiService(apiKeyStorage: apiKeyStorage);

      expect(
        () => service.sendMessage(history: []),
        throwsA(isA<ArgumentError>()),
      );

      expect(
        () => service.sendMessage(history: [userMsg('   ')]),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('sends correctly formed request to /chat/completions', () async {
      RequestOptions? capturedOptions;
      Map<String, dynamic>? capturedBody;

      final dio = Dio();
      dio.httpClientAdapter = MockHttpClientAdapter((options) async {
        capturedOptions = options;
        if (options.data is String) {
          capturedBody =
              jsonDecode(options.data as String) as Map<String, dynamic>;
        } else if (options.data is Map<String, dynamic>) {
          capturedBody = options.data as Map<String, dynamic>;
        }

        return jsonResponse({
          'id': 'chatcmpl-test-123',
          'choices': [
            {
              'message': {'role': 'assistant', 'content': 'Hello from OpenAI!'},
              'finish_reason': 'stop',
            },
          ],
        }, 200);
      });

      final service = OpenAiService(apiKeyStorage: apiKeyStorage, dio: dio);
      final history = [
        userMsg('Hello'),
        modelMsg('Hi there!'),
        userMsg('How are you?'),
      ];

      final reply = await service.sendMessage(history: history);

      expect(reply, 'Hello from OpenAI!');
      expect(capturedOptions, isNotNull);
      expect(capturedOptions!.path, '/chat/completions');
      expect(capturedOptions!.headers['Authorization'], 'Bearer $testApiKey');
      expect(capturedOptions!.headers['Content-Type'], 'application/json');

      // Verify payload
      expect(capturedBody, isNotNull);
      expect(capturedBody!['model'], 'gpt-4o-mini');
      final messages = capturedBody!['messages'] as List;
      expect(messages.length, 3);
      expect(messages[0]['role'], 'user');
      expect(messages[0]['content'], 'Hello');
      expect(messages[1]['role'], 'assistant');
      expect(messages[1]['content'], 'Hi there!');
      expect(messages[2]['role'], 'user');
      expect(messages[2]['content'], 'How are you?');
    });

    test('uses custom model when specified', () async {
      Map<String, dynamic>? capturedBody;

      final dio = Dio();
      dio.httpClientAdapter = MockHttpClientAdapter((options) async {
        if (options.data is String) {
          capturedBody =
              jsonDecode(options.data as String) as Map<String, dynamic>;
        } else if (options.data is Map<String, dynamic>) {
          capturedBody = options.data as Map<String, dynamic>;
        }
        return jsonResponse({
          'choices': [
            {
              'message': {'role': 'assistant', 'content': 'GPT-4o response'},
            },
          ],
        }, 200);
      });

      final service = OpenAiService(apiKeyStorage: apiKeyStorage, dio: dio);
      final reply = await service.sendMessage(
        history: [userMsg('Complex question')],
        modelId: 'gpt-4o',
      );

      expect(reply, 'GPT-4o response');
      expect(capturedBody!['model'], 'gpt-4o');
    });

    test('throws AiEmptyResponseException when content is empty', () async {
      final dio = Dio();
      dio.httpClientAdapter = MockHttpClientAdapter((_) async {
        return jsonResponse({
          'choices': [
            {
              'message': {'role': 'assistant', 'content': '   '},
            },
          ],
        }, 200);
      });

      final service = OpenAiService(apiKeyStorage: apiKeyStorage, dio: dio);
      expect(
        () => service.sendMessage(history: [userMsg('Hi')]),
        throwsA(isA<AiEmptyResponseException>()),
      );
    });

    group('HTTP error handling & mapping', () {
      test('maps HTTP 401 Unauthorized to AiAuthException', () async {
        final dio = Dio();
        dio.httpClientAdapter = MockHttpClientAdapter((_) async {
          return jsonResponse({
            'error': {
              'message': 'Incorrect API key provided',
              'type': 'invalid_request_error',
              'code': 'invalid_api_key',
            },
          }, 401);
        });

        final service = OpenAiService(apiKeyStorage: apiKeyStorage, dio: dio);
        expect(
          () => service.sendMessage(history: [userMsg('Hi')]),
          throwsA(
            isA<AiAuthException>().having(
              (e) => e.message,
              'message',
              contains('Authentication error'),
            ),
          ),
        );
      });

      test(
        'maps HTTP 429 quota exhaustion to AiRateLimitException with quota message',
        () async {
          final dio = Dio();
          dio.httpClientAdapter = MockHttpClientAdapter((_) async {
            return jsonResponse({
              'error': {
                'message':
                    'You exceeded your current quota, please check your plan and billing details.',
                'type': 'insufficient_quota',
                'code': 'insufficient_quota',
              },
            }, 429);
          });

          final service = OpenAiService(apiKeyStorage: apiKeyStorage, dio: dio);
          expect(
            () => service.sendMessage(history: [userMsg('Hi')]),
            throwsA(
              isA<AiRateLimitException>().having(
                (e) => e.message,
                'message',
                contains('quota exceeded'),
              ),
            ),
          );
        },
      );

      test(
        'maps standard HTTP 429 rate limit to AiRateLimitException',
        () async {
          final dio = Dio();
          dio.httpClientAdapter = MockHttpClientAdapter((_) async {
            return jsonResponse({
              'error': {
                'message': 'Rate limit reached for requests',
                'type': 'requests',
                'code': 'rate_limit_exceeded',
              },
            }, 429);
          });

          final service = OpenAiService(apiKeyStorage: apiKeyStorage, dio: dio);
          expect(
            () => service.sendMessage(history: [userMsg('Hi')]),
            throwsA(
              isA<AiRateLimitException>().having(
                (e) => e.message,
                'message',
                contains('rate limit exceeded'),
              ),
            ),
          );
        },
      );

      test('maps HTTP 404 to AiNotFoundException', () async {
        final dio = Dio();
        dio.httpClientAdapter = MockHttpClientAdapter((_) async {
          return jsonResponse({
            'error': {'message': 'The model gpt-unknown does not exist'},
          }, 404);
        });

        final service = OpenAiService(apiKeyStorage: apiKeyStorage, dio: dio);
        expect(
          () => service.sendMessage(history: [userMsg('Hi')]),
          throwsA(isA<AiNotFoundException>()),
        );
      });

      test('maps HTTP 500 / 503 to AiServerException', () async {
        final dio = Dio();
        dio.httpClientAdapter = MockHttpClientAdapter((_) async {
          return jsonResponse({
            'error': {
              'message': 'The server had an error processing your request.',
            },
          }, 500);
        });

        final service = OpenAiService(apiKeyStorage: apiKeyStorage, dio: dio);
        expect(
          () => service.sendMessage(history: [userMsg('Hi')]),
          throwsA(isA<AiServerException>()),
        );
      });

      test('maps connection timeout to AiNetworkException', () async {
        final dio = Dio();
        dio.httpClientAdapter = MockHttpClientAdapter((options) async {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionTimeout,
            error: 'Connection timed out',
          );
        });

        final service = OpenAiService(apiKeyStorage: apiKeyStorage, dio: dio);
        expect(
          () => service.sendMessage(history: [userMsg('Hi')]),
          throwsA(isA<AiNetworkException>()),
        );
      });

      test('maps SocketException to AiNetworkException', () async {
        final dio = Dio();
        dio.httpClientAdapter = MockHttpClientAdapter((options) async {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.unknown,
            error: const SocketException('Failed host lookup: api.openai.com'),
          );
        });

        final service = OpenAiService(apiKeyStorage: apiKeyStorage, dio: dio);
        expect(
          () => service.sendMessage(history: [userMsg('Hi')]),
          throwsA(isA<AiNetworkException>()),
        );
      });

      test('never leaks API key in exception messages', () async {
        final dio = Dio();
        dio.httpClientAdapter = MockHttpClientAdapter((options) async {
          return jsonResponse({
            'error': {'message': 'Auth failure for token $testApiKey'},
          }, 401);
        });

        final service = OpenAiService(apiKeyStorage: apiKeyStorage, dio: dio);
        try {
          await service.sendMessage(history: [userMsg('Hi')]);
          fail('Should have thrown');
        } catch (e) {
          expect(e.toString().contains(testApiKey), isFalse);
        }
      });
    });

    group('testConnection()', () {
      test('succeeds on HTTP 200 from /models', () async {
        RequestOptions? capturedOptions;
        final dio = Dio();
        dio.httpClientAdapter = MockHttpClientAdapter((options) async {
          capturedOptions = options;
          return jsonResponse({
            'object': 'list',
            'data': [
              {'id': 'gpt-4o-mini', 'object': 'model'},
            ],
          }, 200);
        });

        final service = OpenAiService(apiKeyStorage: apiKeyStorage, dio: dio);
        final result = await service.testConnection();

        expect(result, isTrue);
        expect(capturedOptions!.path, '/models');
        expect(capturedOptions!.method, 'GET');
        expect(capturedOptions!.headers['Authorization'], 'Bearer $testApiKey');
      });

      test('throws AiApiKeyMissingException when key is not present', () async {
        final emptyStorage = ApiKeyStorage(storage: MockStorage(null));
        final service = OpenAiService(apiKeyStorage: emptyStorage);

        expect(
          () => service.testConnection(),
          throwsA(isA<AiApiKeyMissingException>()),
        );
      });

      test('throws AiAuthException on 401 response', () async {
        final dio = Dio();
        dio.httpClientAdapter = MockHttpClientAdapter((_) async {
          return jsonResponse({
            'error': {'message': 'Invalid API key'},
          }, 401);
        });

        final service = OpenAiService(apiKeyStorage: apiKeyStorage, dio: dio);
        expect(() => service.testConnection(), throwsA(isA<AiAuthException>()));
      });
    });
  });
}
