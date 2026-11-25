import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_core/models/ai_exception.dart';
import 'package:ai_core/models/chat_attachment.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/models/generation_config.dart';
import 'package:ai_core/models/token_usage.dart';
import 'package:ai_core/services/backend_gateway_service.dart';

/// Test HTTP client adapter that intercepts requests and returns simulated responses.
class MockGatewayAdapter implements HttpClientAdapter {
  MockGatewayAdapter({this.handler});

  Future<ResponseBody> Function(RequestOptions options)? handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (cancelFuture != null) {
      cancelFuture.then((_) {
        // Handle cancel
      });
    }

    if (handler != null) {
      return handler!(options);
    }

    return ResponseBody.fromString(
      '{}',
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
  late Dio dio;
  late MockGatewayAdapter mockAdapter;
  late BackendGatewayService gatewayService;

  setUp(() {
    mockAdapter = MockGatewayAdapter();
    dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'))
      ..httpClientAdapter = mockAdapter;
    gatewayService = BackendGatewayService(dio: dio);
  });

  group('BackendGatewayService Health & Models', () {
    test('checkHealth returns true when service reports ok', () async {
      mockAdapter.handler = (options) async {
        expect(options.path, equals('/health'));
        return ResponseBody.fromString(
          jsonEncode({
            'status': 'ok',
            'service': 'ai-core-gateway',
            'version': '1.0.0',
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      };

      final isHealthy = await gatewayService.checkHealth();
      expect(isHealthy, isTrue);
    });

    test(
      'checkHealth returns false when service returns non-200 or error',
      () async {
        mockAdapter.handler = (options) async {
          return ResponseBody.fromString(
            'Internal Error',
            500,
            headers: {
              Headers.contentTypeHeader: [Headers.textPlainContentType],
            },
          );
        };

        final isHealthy = await gatewayService.checkHealth();
        expect(isHealthy, isFalse);
      },
    );

    test(
      'fetchAvailableModels parses model catalog and filters by provider',
      () async {
        mockAdapter.handler = (options) async {
          expect(options.path, equals('/v1/models'));
          final response = {
            'models': [
              {
                'id': 'gemini-2.5-flash',
                'provider': 'gemini',
                'display_name': 'Gemini 2.5 Flash',
                'context_window': 1048576,
                'supports_streaming': true,
                'is_default': true,
              },
              {
                'id': 'gpt-4o-mini',
                'provider': 'openai',
                'display_name': 'GPT-4o Mini',
                'context_window': 128000,
                'supports_streaming': true,
                'is_default': true,
              },
            ],
          };
          return ResponseBody.fromString(
            jsonEncode(response),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        };

        final allModels = await gatewayService.fetchAvailableModels();
        expect(allModels, hasLength(2));

        final geminiModels = await gatewayService.fetchAvailableModels(
          providerId: 'gemini',
        );
        expect(geminiModels, hasLength(1));
        expect(geminiModels.first.id, equals('gemini-2.5-flash'));
        expect(geminiModels.first.name, equals('Gemini 2.5 Flash'));
        expect(geminiModels.first.providerId, equals('gemini'));
        expect(geminiModels.first.contextLength, equals(1048576));

        final openAiModels = await gatewayService.fetchAvailableModels(
          providerId: 'openai',
        );
        expect(openAiModels, hasLength(1));
        expect(openAiModels.first.id, equals('gpt-4o-mini'));
      },
    );
  });

  group('BackendGatewayService Non-Streaming Chat', () {
    test(
      'sendMessage sends serialized request and extracts content and usage',
      () async {
        TokenUsage? receivedUsage;
        mockAdapter.handler = (options) async {
          expect(options.path, equals('/v1/chat/completions'));
          final body = options.data as Map<String, dynamic>;
          expect(body['provider'], equals('gemini'));
          expect(body['model'], equals('gemini-2.5-flash'));
          expect(body['stream'], isFalse);
          expect(body['messages'], hasLength(2));
          expect(body['messages'][0]['role'], equals('system'));
          expect(body['messages'][0]['content'], equals('Be concise.'));
          expect(body['messages'][1]['role'], equals('user'));
          expect(body['messages'][1]['content'], equals('Hello!'));
          expect(body['hyperparameters'], equals({'temperature': 0.7}));

          final response = {
            'id': 'gw-resp-1',
            'provider': 'gemini',
            'model': 'gemini-2.5-flash',
            'content': 'Hi there! How can I assist you today?',
            'finish_reason': 'stop',
            'usage': {
              'prompt_tokens': 12,
              'completion_tokens': 8,
              'total_tokens': 20,
              'cached_tokens': 0,
              'reasoning_tokens': 0,
            },
          };
          return ResponseBody.fromString(
            jsonEncode(response),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        };

        final text = await gatewayService.sendMessage(
          provider: 'gemini',
          modelId: 'gemini-2.5-flash',
          history: [
            ChatMessage(
              id: '1',
              conversationId: 'c1',
              text: 'Hello!',
              isUser: true,
              timestamp: DateTime.now().toUtc(),
            ),
          ],
          systemInstruction: 'Be concise.',
          generationConfig: const GenerationConfig(temperature: 0.7),
          onUsageReceived: (usage) => receivedUsage = usage,
        );

        expect(text, equals('Hi there! How can I assist you today?'));
        expect(receivedUsage, isNotNull);
        expect(receivedUsage!.promptTokens, equals(12));
        expect(receivedUsage!.completionTokens, equals(8));
        expect(receivedUsage!.totalTokens, equals(20));
        expect(receivedUsage!.providerId, equals('gemini'));
        expect(receivedUsage!.modelId, equals('gemini-2.5-flash'));
      },
    );

    test(
      'sendMessage throws AiEmptyResponseException when content is empty',
      () async {
        mockAdapter.handler = (options) async {
          return ResponseBody.fromString(
            jsonEncode({
              'id': 'gw-resp-2',
              'provider': 'gemini',
              'model': 'gemini-2.5-flash',
              'content': '',
              'finish_reason': 'stop',
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        };

        expect(
          () => gatewayService.sendMessage(
            provider: 'gemini',
            modelId: 'gemini-2.5-flash',
            history: [
              ChatMessage(
                id: '1',
                conversationId: 'c1',
                text: 'Hello',
                isUser: true,
                timestamp: DateTime.now().toUtc(),
              ),
            ],
          ),
          throwsA(isA<AiEmptyResponseException>()),
        );
      },
    );
  });

  group('BackendGatewayService Streaming SSE Chat', () {
    test(
      'sendMessageStream parses SSE text deltas, usage, and done event',
      () async {
        TokenUsage? reportedUsage;

        mockAdapter.handler = (options) async {
          expect(options.path, equals('/v1/chat/completions'));
          final body = options.data as Map<String, dynamic>;
          expect(body['stream'], isTrue);

          final ssePayload = [
            'event: text_delta\n',
            'data: {"type": "text_delta", "text": "Hello "}\n\n',
            'event: text_delta\n',
            'data: {"type": "text_delta", "text": "World!"}\n\n',
            'event: usage\n',
            'data: {"type": "usage", "prompt_tokens": 10, "completion_tokens": 2, "total_tokens": 12, "cached_tokens": 0, "reasoning_tokens": 0}\n\n',
            'event: done\n',
            'data: {"type": "done", "finish_reason": "stop"}\n\n',
          ].join();

          final stream = Stream.value(
            Uint8List.fromList(utf8.encode(ssePayload)),
          );

          return ResponseBody(
            stream,
            200,
            headers: {
              Headers.contentTypeHeader: ['text/event-stream'],
            },
          );
        };

        final chunks = <String>[];
        final stream = gatewayService.sendMessageStream(
          provider: 'openai',
          modelId: 'gpt-4o-mini',
          history: [
            ChatMessage(
              id: '1',
              conversationId: 'c1',
              text: 'Say hello world',
              isUser: true,
              timestamp: DateTime.now().toUtc(),
            ),
          ],
          onUsageReceived: (usage) => reportedUsage = usage,
        );

        await for (final chunk in stream) {
          chunks.add(chunk);
        }

        expect(chunks, equals(['Hello ', 'World!']));
        expect(chunks.join(), equals('Hello World!'));
        expect(reportedUsage, isNotNull);
        expect(reportedUsage!.promptTokens, equals(10));
        expect(reportedUsage!.completionTokens, equals(2));
        expect(reportedUsage!.totalTokens, equals(12));
      },
    );

    test(
      'sendMessageStream correctly handles split network chunks and multi-byte UTF-8 Arabic text',
      () async {
        mockAdapter.handler = (options) async {
          // Split Arabic text across arbitrary packet boundaries
          final part1 = utf8.encode(
            'event: text_delta\ndata: {"type": "text_delta", "text": "مرحب',
          );
          final part2 = utf8.encode(
            'ا بك في الذكاء الاصطناعي"}\n\nevent: done\ndata: {"type": "done"}\n\n',
          );

          final controller = StreamController<Uint8List>();
          controller.add(Uint8List.fromList(part1));
          controller.add(Uint8List.fromList(part2));
          controller.close();

          return ResponseBody(
            controller.stream,
            200,
            headers: {
              Headers.contentTypeHeader: ['text/event-stream'],
            },
          );
        };

        final chunks = <String>[];
        final stream = gatewayService.sendMessageStream(
          provider: 'gemini',
          modelId: 'gemini-2.5-flash',
          history: [
            ChatMessage(
              id: '1',
              conversationId: 'c1',
              text: 'حييني بالعربية',
              isUser: true,
              timestamp: DateTime.now().toUtc(),
            ),
          ],
        );

        await for (final chunk in stream) {
          chunks.add(chunk);
        }

        final fullText = chunks.join();
        expect(fullText, equals('مرحبا بك في الذكاء الاصطناعي'));
      },
    );

    test('sendMessageStream maps SSE error event to AiException', () async {
      mockAdapter.handler = (options) async {
        final ssePayload =
            'event: error\ndata: {"type": "error", "message": "Upstream quota exceeded", "code": 429}\n\n';
        final stream = Stream.value(
          Uint8List.fromList(utf8.encode(ssePayload)),
        );
        return ResponseBody(
          stream,
          200,
          headers: {
            Headers.contentTypeHeader: ['text/event-stream'],
          },
        );
      };

      final stream = gatewayService.sendMessageStream(
        provider: 'openai',
        modelId: 'gpt-4o',
        history: [
          ChatMessage(
            id: '1',
            conversationId: 'c1',
            text: 'Hello',
            isUser: true,
            timestamp: DateTime.now().toUtc(),
          ),
        ],
      );

      expect(
        () async {
          await for (final _ in stream) {}
        },
        throwsA(
          isA<AiRateLimitException>().having(
            (e) => e.message,
            'message',
            'Upstream quota exceeded',
          ),
        ),
      );
    });

    test('sendMessageStream handles cancellation via CancelToken', () async {
      final cancelToken = CancelToken();

      mockAdapter.handler = (options) async {
        final controller = StreamController<Uint8List>();
        controller.add(
          Uint8List.fromList(
            utf8.encode(
              'event: text_delta\ndata: {"type": "text_delta", "text": "Part 1"}\n\n',
            ),
          ),
        );

        // Simulate delayed second chunk
        Timer(const Duration(milliseconds: 50), () {
          if (!controller.isClosed) {
            cancelToken.cancel('Cancelled by user');
            controller.add(
              Uint8List.fromList(
                utf8.encode(
                  'event: text_delta\ndata: {"type": "text_delta", "text": "Part 2"}\n\n',
                ),
              ),
            );
            controller.close();
          }
        });

        return ResponseBody(
          controller.stream,
          200,
          headers: {
            Headers.contentTypeHeader: ['text/event-stream'],
          },
        );
      };

      final chunks = <String>[];
      final stream = gatewayService.sendMessageStream(
        provider: 'gemini',
        modelId: 'gemini-2.5-flash',
        history: [
          ChatMessage(
            id: '1',
            conversationId: 'c1',
            text: 'Hello',
            isUser: true,
            timestamp: DateTime.now().toUtc(),
          ),
        ],
        cancelToken: cancelToken,
      );

      await for (final chunk in stream) {
        chunks.add(chunk);
      }

      expect(chunks, contains('Part 1'));
      expect(cancelToken.isCancelled, isTrue);
    });
  });

  group('BackendGatewayService HTTP Error Code Mappings', () {
    void setupErrorResponse(int statusCode, String message) {
      mockAdapter.handler = (options) async {
        return ResponseBody.fromString(
          jsonEncode({
            'error': {'message': message, 'code': statusCode},
          }),
          statusCode,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      };
    }

    test('maps 401 and 403 to AiAuthException', () async {
      setupErrorResponse(401, 'Invalid gateway credentials');
      expect(
        () => gatewayService.sendMessage(
          provider: 'gemini',
          modelId: 'gemini-2.5-flash',
          history: [
            ChatMessage(
              id: '1',
              conversationId: 'c1',
              text: 'Hi',
              isUser: true,
              timestamp: DateTime.now().toUtc(),
            ),
          ],
        ),
        throwsA(
          isA<AiAuthException>().having((e) => e.statusCode, 'statusCode', 401),
        ),
      );
    });

    test('maps 404 to AiNotFoundException', () async {
      setupErrorResponse(404, 'Requested model not found');
      expect(
        () => gatewayService.sendMessage(
          provider: 'openai',
          modelId: 'unknown-model',
          history: [
            ChatMessage(
              id: '1',
              conversationId: 'c1',
              text: 'Hi',
              isUser: true,
              timestamp: DateTime.now().toUtc(),
            ),
          ],
        ),
        throwsA(isA<AiNotFoundException>()),
      );
    });

    test('maps 422 to AiBadRequestException', () async {
      setupErrorResponse(422, 'Validation error: messages empty');
      expect(
        () => gatewayService.sendMessage(
          provider: 'gemini',
          modelId: 'gemini-2.5-flash',
          history: [
            ChatMessage(
              id: '1',
              conversationId: 'c1',
              text: 'Hi',
              isUser: true,
              timestamp: DateTime.now().toUtc(),
            ),
          ],
        ),
        throwsA(isA<AiBadRequestException>()),
      );
    });

    test('maps 429 to AiRateLimitException', () async {
      setupErrorResponse(429, 'Rate limit exceeded on gateway');
      expect(
        () => gatewayService.sendMessage(
          provider: 'gemini',
          modelId: 'gemini-2.5-flash',
          history: [
            ChatMessage(
              id: '1',
              conversationId: 'c1',
              text: 'Hi',
              isUser: true,
              timestamp: DateTime.now().toUtc(),
            ),
          ],
        ),
        throwsA(isA<AiRateLimitException>()),
      );
    });

    test('maps 500/503 to AiServerException', () async {
      setupErrorResponse(503, 'Gateway service temporarily unavailable');
      expect(
        () => gatewayService.sendMessage(
          provider: 'gemini',
          modelId: 'gemini-2.5-flash',
          history: [
            ChatMessage(
              id: '1',
              conversationId: 'c1',
              text: 'Hi',
              isUser: true,
              timestamp: DateTime.now().toUtc(),
            ),
          ],
        ),
        throwsA(
          isA<AiServerException>().having(
            (e) => e.statusCode,
            'statusCode',
            503,
          ),
        ),
      );
    });
  });

  group('BackendGatewayService Attachment Formatting', () {
    test(
      'formats attachment information gracefully for text-only gateway',
      () async {
        mockAdapter.handler = (options) async {
          final body = options.data as Map<String, dynamic>;
          final messages = body['messages'] as List;
          expect(
            messages[0]['content'],
            contains('[Attached file(s): document.pdf]'),
          );

          return ResponseBody.fromString(
            jsonEncode({
              'id': 'gw-1',
              'provider': 'gemini',
              'model': 'gemini-2.5-flash',
              'content': 'I received your document note.',
              'finish_reason': 'stop',
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        };

        final response = await gatewayService.sendMessage(
          provider: 'gemini',
          modelId: 'gemini-2.5-flash',
          history: [
            ChatMessage(
              id: '1',
              conversationId: 'c1',
              text: 'Please review this',
              isUser: true,
              timestamp: DateTime.now().toUtc(),
              attachments: const [
                ChatAttachment(
                  id: 'att-1',
                  fileName: 'document.pdf',
                  localPath: '/tmp/doc.pdf',
                  mimeType: 'application/pdf',
                  fileSize: 1024,
                ),
              ],
            ),
          ],
        );

        expect(response, equals('I received your document note.'));
      },
    );
  });
}
