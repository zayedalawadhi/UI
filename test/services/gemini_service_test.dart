import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/services/api_key_storage.dart';
import 'package:ai_core/services/gemini_service.dart';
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
  group('GeminiService', () {
    const testApiKey = 'AIzaSyTestSecretApiKey1234567890';
    late ApiKeyStorage apiKeyStorage;
    late Dio dio;
    late List<RequestOptions> capturedRequests;

    setUp(() {
      capturedRequests = [];
      apiKeyStorage = ApiKeyStorage(storage: MockStorage(testApiKey));
      dio = Dio(
        BaseOptions(
          baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
        ),
      );
    });

    test(
      'throws GeminiApiKeyMissingException when API key is missing',
      () async {
        final emptyStorage = ApiKeyStorage(storage: MockStorage(null));
        final service = GeminiService(apiKeyStorage: emptyStorage, dio: dio);

        final history = [
          ChatMessage(
            id: '1',
            text: 'Hello',
            isUser: true,
            timestamp: DateTime.now(),
          ),
        ];

        expect(
          () => service.sendMessage(history: history),
          throwsA(isA<GeminiApiKeyMissingException>()),
        );
      },
    );

    test(
      'throws GeminiAuthException when stored key contains invalid characters',
      () async {
        final invalidStorage = ApiKeyStorage(
          storage: MockStorage('كيف تتعامل مع تقييمات العملاء؟'),
        );
        final service = GeminiService(apiKeyStorage: invalidStorage, dio: dio);

        final history = [
          ChatMessage(
            id: '1',
            text: 'Hello',
            isUser: true,
            timestamp: DateTime.now(),
          ),
        ];

        expect(
          () => service.sendMessage(history: history),
          throwsA(
            predicate<GeminiAuthException>(
              (e) => e.message.contains('invalid characters'),
            ),
          ),
        );
      },
    );

    test(
      'throws ArgumentError on empty or blank conversation history',
      () async {
        final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);

        expect(
          () => service.sendMessage(history: []),
          throwsA(isA<ArgumentError>()),
        );

        expect(
          () => service.sendMessage(
            history: [
              ChatMessage(
                id: '1',
                text: '   ',
                isUser: true,
                timestamp: DateTime.now(),
              ),
            ],
          ),
          throwsA(isA<ArgumentError>()),
        );
      },
    );

    test(
      'successfully parses valid Gemini response and passes x-goog-api-key header',
      () async {
        dio.httpClientAdapter = MockHttpClientAdapter((options) async {
          capturedRequests.add(options);
          return jsonResponse({
            'candidates': [
              {
                'content': {
                  'role': 'model',
                  'parts': [
                    {'text': 'Hello! How can I assist you today?'},
                  ],
                },
                'finishReason': 'STOP',
              },
            ],
          }, 200);
        });

        final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);

        final history = [
          ChatMessage(
            id: '1',
            text: 'Hi Gemini',
            isUser: true,
            timestamp: DateTime.now(),
          ),
        ];

        final reply = await service.sendMessage(history: history);
        expect(reply, 'Hello! How can I assist you today?');
        expect(capturedRequests.length, 1);
        expect(capturedRequests.first.headers['x-goog-api-key'], testApiKey);
        expect(
          capturedRequests.first.path,
          '/models/gemini-3.8-flash:generateContent',
        );
      },
    );

    test('concatenates multiple content parts correctly', () async {
      dio.httpClientAdapter = MockHttpClientAdapter((options) async {
        return jsonResponse({
          'candidates': [
            {
              'content': {
                'role': 'model',
                'parts': [
                  {'text': 'First part. '},
                  {'text': 'Second part.'},
                ],
              },
              'finishReason': 'STOP',
            },
          ],
        }, 200);
      });

      final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);

      final reply = await service.sendMessage(
        history: [
          ChatMessage(
            id: '1',
            text: 'Tell me a story',
            isUser: true,
            timestamp: DateTime.now(),
          ),
        ],
      );
      expect(reply, 'First part. Second part.');
    });

    test('handles safety block in prompt feedback', () async {
      dio.httpClientAdapter = MockHttpClientAdapter((options) async {
        return jsonResponse({
          'promptFeedback': {'blockReason': 'SAFETY'},
        }, 200);
      });

      final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);

      expect(
        () => service.sendMessage(
          history: [
            ChatMessage(
              id: '1',
              text: 'Unsafe prompt',
              isUser: true,
              timestamp: DateTime.now(),
            ),
          ],
        ),
        throwsA(isA<GeminiContentBlockedException>()),
      );
    });

    test('handles safety and recitation finishReason in candidates', () async {
      dio.httpClientAdapter = MockHttpClientAdapter((options) async {
        return jsonResponse({
          'candidates': [
            {'finishReason': 'SAFETY'},
          ],
        }, 200);
      });

      final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);

      expect(
        () => service.sendMessage(
          history: [
            ChatMessage(
              id: '1',
              text: 'Test',
              isUser: true,
              timestamp: DateTime.now(),
            ),
          ],
        ),
        throwsA(isA<GeminiContentBlockedException>()),
      );
    });

    test('handles empty candidates or missing text parts', () async {
      dio.httpClientAdapter = MockHttpClientAdapter((options) async {
        return jsonResponse({'candidates': []}, 200);
      });

      final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);

      expect(
        () => service.sendMessage(
          history: [
            ChatMessage(
              id: '1',
              text: 'Test',
              isUser: true,
              timestamp: DateTime.now(),
            ),
          ],
        ),
        throwsA(isA<GeminiEmptyResponseException>()),
      );
    });

    test('handles empty text parts within candidate', () async {
      dio.httpClientAdapter = MockHttpClientAdapter((options) async {
        return jsonResponse({
          'candidates': [
            {
              'content': {
                'role': 'model',
                'parts': [
                  {'text': '   '},
                ],
              },
              'finishReason': 'STOP',
            },
          ],
        }, 200);
      });

      final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);

      expect(
        () => service.sendMessage(
          history: [
            ChatMessage(
              id: '1',
              text: 'Test',
              isUser: true,
              timestamp: DateTime.now(),
            ),
          ],
        ),
        throwsA(isA<GeminiEmptyResponseException>()),
      );
    });

    group('HTTP error mapping', () {
      void setupErrorResponse(int status, String message) {
        dio.httpClientAdapter = MockHttpClientAdapter((options) async {
          return jsonResponse({
            'error': {'code': status, 'message': message, 'status': 'FAILED'},
          }, status);
        });
      }

      final sampleHistory = [
        ChatMessage(
          id: '1',
          text: 'Hello',
          isUser: true,
          timestamp: DateTime.now(),
        ),
      ];

      test('maps 400 Bad Request to GeminiBadRequestException', () async {
        setupErrorResponse(400, 'Invalid argument specified');
        final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);
        expect(
          () => service.sendMessage(history: sampleHistory),
          throwsA(isA<GeminiBadRequestException>()),
        );
      });

      test('maps 401 Unauthorized to GeminiAuthException', () async {
        setupErrorResponse(401, 'API key not valid');
        final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);
        expect(
          () => service.sendMessage(history: sampleHistory),
          throwsA(isA<GeminiAuthException>()),
        );
      });

      test('maps 403 Forbidden to GeminiAuthException', () async {
        setupErrorResponse(403, 'Permission denied');
        final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);
        expect(
          () => service.sendMessage(history: sampleHistory),
          throwsA(isA<GeminiAuthException>()),
        );
      });

      test('maps 404 Not Found to GeminiNotFoundException', () async {
        setupErrorResponse(404, 'models/gemini-3.8-flash not found');
        final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);
        expect(
          () => service.sendMessage(history: sampleHistory),
          throwsA(isA<GeminiNotFoundException>()),
        );
      });

      test('maps 429 Too Many Requests to GeminiRateLimitException', () async {
        setupErrorResponse(429, 'Resource has been exhausted');
        final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);
        expect(
          () => service.sendMessage(history: sampleHistory),
          throwsA(isA<GeminiRateLimitException>()),
        );
      });

      test('maps 500/503 to GeminiServerException', () async {
        setupErrorResponse(500, 'Internal server error');
        final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);
        expect(
          () => service.sendMessage(history: sampleHistory),
          throwsA(isA<GeminiServerException>()),
        );
      });
    });

    group('Network timeout and connection failure handling', () {
      final sampleHistory = [
        ChatMessage(
          id: '1',
          text: 'Hello',
          isUser: true,
          timestamp: DateTime.now(),
        ),
      ];

      test('maps connection timeout to GeminiNetworkException', () async {
        dio.httpClientAdapter = MockHttpClientAdapter((options) async {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionTimeout,
            error: 'Connection timed out',
          );
        });

        final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);
        expect(
          () => service.sendMessage(history: sampleHistory),
          throwsA(isA<GeminiNetworkException>()),
        );
      });

      test('maps receive timeout to GeminiNetworkException', () async {
        dio.httpClientAdapter = MockHttpClientAdapter((options) async {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.receiveTimeout,
            error: 'Receive timed out',
          );
        });

        final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);
        expect(
          () => service.sendMessage(history: sampleHistory),
          throwsA(isA<GeminiNetworkException>()),
        );
      });

      test('maps send timeout to GeminiNetworkException', () async {
        dio.httpClientAdapter = MockHttpClientAdapter((options) async {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.sendTimeout,
            error: 'Send timed out',
          );
        });

        final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);
        expect(
          () => service.sendMessage(history: sampleHistory),
          throwsA(isA<GeminiNetworkException>()),
        );
      });

      test('maps badCertificate to GeminiNetworkException', () async {
        dio.httpClientAdapter = MockHttpClientAdapter((options) async {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.badCertificate,
            error: 'CERTIFICATE_VERIFY_FAILED',
          );
        });

        final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);
        expect(
          () => service.sendMessage(history: sampleHistory),
          throwsA(
            predicate<GeminiNetworkException>(
              (e) => e.message.contains('TLS/Certificate verification error'),
            ),
          ),
        );
      });

      test(
        'maps DioExceptionType.unknown with HandshakeException to GeminiNetworkException',
        () async {
          dio.httpClientAdapter = MockHttpClientAdapter((options) async {
            throw DioException(
              requestOptions: options,
              type: DioExceptionType.unknown,
              error: const HandshakeException('Handshake error in client'),
            );
          });

          final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);
          expect(
            () => service.sendMessage(history: sampleHistory),
            throwsA(
              predicate<GeminiNetworkException>(
                (e) => e.message.contains('TLS/SSL Handshake failed'),
              ),
            ),
          );
        },
      );

      test(
        'maps DioExceptionType.unknown with SocketException DNS failure to GeminiNetworkException',
        () async {
          dio.httpClientAdapter = MockHttpClientAdapter((options) async {
            throw DioException(
              requestOptions: options,
              type: DioExceptionType.unknown,
              error: const SocketException(
                'Failed host lookup: generativelanguage.googleapis.com',
              ),
            );
          });

          final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);
          expect(
            () => service.sendMessage(history: sampleHistory),
            throwsA(
              predicate<GeminiNetworkException>(
                (e) => e.message.contains('DNS resolution failed'),
              ),
            ),
          );
        },
      );

      test(
        'maps DioExceptionType.unknown with header FormatException to GeminiAuthException',
        () async {
          dio.httpClientAdapter = MockHttpClientAdapter((options) async {
            throw DioException(
              requestOptions: options,
              type: DioExceptionType.unknown,
              error: const FormatException('Invalid HTTP header field value'),
            );
          });

          final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);
          expect(
            () => service.sendMessage(history: sampleHistory),
            throwsA(
              predicate<GeminiAuthException>(
                (e) => e.message.contains(
                  'Invalid characters in API key or request headers',
                ),
              ),
            ),
          );
        },
      );

      test('maps connectionError to GeminiNetworkException', () async {
        dio.httpClientAdapter = MockHttpClientAdapter((options) async {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
            error: 'Failed host lookup',
          );
        });

        final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);
        expect(
          () => service.sendMessage(history: sampleHistory),
          throwsA(isA<GeminiNetworkException>()),
        );
      });
    });

    test('never leaks API key in exceptions', () async {
      dio.httpClientAdapter = MockHttpClientAdapter((options) async {
        return jsonResponse({
          'error': {'code': 401, 'message': 'API_KEY_INVALID'},
        }, 401);
      });

      final service = GeminiService(apiKeyStorage: apiKeyStorage, dio: dio);

      try {
        await service.sendMessage(
          history: [
            ChatMessage(
              id: '1',
              text: 'test',
              isUser: true,
              timestamp: DateTime.now(),
            ),
          ],
        );
        fail('Should have thrown an exception');
      } on GeminiException catch (e) {
        expect(e.toString().contains(testApiKey), isFalse);
        expect(e.message.contains(testApiKey), isFalse);
      }
    });
  });
}
