import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';
import 'package:ai_core/models/chat_attachment.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/services/api_key_storage.dart';
import 'package:ai_core/services/gemini_service.dart';
import 'package:ai_core/services/openai_service.dart';
import 'package:ai_core/services/openrouter_service.dart';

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

void main() {
  group('Provider Multimodal Attachment Payload Mapping', () {
    late Directory tempDir;
    late File testImage;
    late File testPdf;
    late File testDoc;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('payload_test_');

      testImage = File('${tempDir.path}/test_image.png');
      await testImage.writeAsBytes([0x89, 0x50, 0x4E, 0x47, 0x01, 0x02, 0x03]);

      testPdf = File('${tempDir.path}/test_doc.pdf');
      await testPdf.writeAsBytes([0x25, 0x50, 0x44, 0x46, 0x01, 0x02]);

      testDoc = File('${tempDir.path}/code.dart');
      await testDoc.writeAsString('void main() => print("test");');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'GeminiService encodes image, PDF, and text into inlineData parts with base64',
      () async {
        RequestOptions? capturedOptions;
        final dio = Dio();
        dio.httpClientAdapter = MockHttpClientAdapter((options) async {
          capturedOptions = options;
          return jsonResponse({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': 'I see your image and document.'},
                  ],
                  'role': 'model',
                },
                'finishReason': 'STOP',
              },
            ],
          }, 200);
        });

        final service = GeminiService(
          apiKeyStorage: ApiKeyStorage(storage: MockStorage('gemini-key')),
          dio: dio,
        );

        final message = ChatMessage(
          id: 'msg-1',
          text: 'Analyze these',
          isUser: true,
          timestamp: DateTime.now().toUtc(),
          attachments: [
            ChatAttachment(
              id: 'att-1',
              fileName: 'test_image.png',
              mimeType: 'image/png',
              fileSize: 7,
              localPath: testImage.path,
            ),
            ChatAttachment(
              id: 'att-2',
              fileName: 'test_doc.pdf',
              mimeType: 'application/pdf',
              fileSize: 6,
              localPath: testPdf.path,
            ),
          ],
        );

        final reply = await service.sendMessage(
          history: [message],
          modelId: 'gemini-2.5-flash',
        );

        expect(reply, 'I see your image and document.');
        expect(capturedOptions, isNotNull);

        final contents = capturedOptions!.data['contents'] as List;
        expect(contents.length, 1);
        final parts = contents.first['parts'] as List;
        // 1 text part + 2 inlineData parts
        expect(parts.length, 3);

        final textPart = parts.firstWhere((p) => p.containsKey('text'));
        expect(textPart['text'], 'Analyze these');

        final inlineParts = parts
            .where((p) => p.containsKey('inlineData'))
            .toList();
        expect(inlineParts.length, 2);

        final imgPart = inlineParts.firstWhere(
          (p) => p['inlineData']['mimeType'] == 'image/png',
        );
        expect(
          imgPart['inlineData']['data'],
          base64Encode([0x89, 0x50, 0x4E, 0x47, 0x01, 0x02, 0x03]),
        );

        final pdfPart = inlineParts.firstWhere(
          (p) => p['inlineData']['mimeType'] == 'application/pdf',
        );
        expect(
          pdfPart['inlineData']['data'],
          base64Encode([0x25, 0x50, 0x44, 0x46, 0x01, 0x02]),
        );
      },
    );

    test(
      'OpenAiService maps image to image_url and embeds text files for vision model',
      () async {
        RequestOptions? capturedOptions;
        final dio = Dio();
        dio.httpClientAdapter = MockHttpClientAdapter((options) async {
          capturedOptions = options;
          return jsonResponse({
            'choices': [
              {
                'message': {
                  'role': 'assistant',
                  'content': 'OpenAI vision reply',
                },
                'finish_reason': 'stop',
              },
            ],
          }, 200);
        });

        final service = OpenAiService(
          apiKeyStorage: ApiKeyStorage(storage: MockStorage('openai-key')),
          dio: dio,
        );

        final message = ChatMessage(
          id: 'msg-openai',
          text: 'Describe this image and code',
          isUser: true,
          timestamp: DateTime.now().toUtc(),
          attachments: [
            ChatAttachment(
              id: 'att-img',
              fileName: 'test_image.png',
              mimeType: 'image/png',
              fileSize: 7,
              localPath: testImage.path,
            ),
            ChatAttachment(
              id: 'att-code',
              fileName: 'code.dart',
              mimeType: 'text/plain',
              fileSize: 30,
              localPath: testDoc.path,
            ),
          ],
        );

        final reply = await service.sendMessage(
          history: [message],
          modelId: 'gpt-4o',
        );

        expect(reply, 'OpenAI vision reply');
        expect(capturedOptions, isNotNull);

        final messages = capturedOptions!.data['messages'] as List;
        final userMessage = messages.firstWhere((m) => m['role'] == 'user');
        final contentParts = userMessage['content'] as List;

        // Image URL part
        final imagePart = contentParts.firstWhere(
          (p) => p['type'] == 'image_url',
        );
        expect(
          imagePart['image_url']['url'],
          startsWith('data:image/png;base64,'),
        );

        // Text parts containing original prompt and embedded file
        final textParts = contentParts
            .where((p) => p['type'] == 'text')
            .toList();
        expect(
          textParts.any(
            (p) =>
                (p['text'] as String).contains('Describe this image and code'),
          ),
          isTrue,
        );
        expect(
          textParts.any(
            (p) =>
                (p['text'] as String).contains('code.dart') &&
                (p['text'] as String).contains('void main() => print("test");'),
          ),
          isTrue,
        );
      },
    );

    test(
      'OpenAiService throws OpenAiException when PDF is sent or text-only model is used with images',
      () async {
        final dio = Dio();
        final service = OpenAiService(
          apiKeyStorage: ApiKeyStorage(storage: MockStorage('openai-key')),
          dio: dio,
        );

        // PDF attachment error
        final pdfMessage = ChatMessage(
          id: 'pdf-msg',
          text: 'Read this PDF',
          isUser: true,
          timestamp: DateTime.now().toUtc(),
          attachments: [
            ChatAttachment(
              id: 'pdf-1',
              fileName: 'test_doc.pdf',
              mimeType: 'application/pdf',
              fileSize: 6,
              localPath: testPdf.path,
            ),
          ],
        );

        expect(
          () => service.sendMessage(history: [pdfMessage], modelId: 'gpt-4o'),
          throwsA(
            isA<OpenAiException>().having(
              (e) => e.message,
              'message',
              contains('Direct binary PDF input is not supported'),
            ),
          ),
        );

        // Vision model check: gpt-3.5-turbo does not support images
        final imageMessage = ChatMessage(
          id: 'img-msg',
          text: 'Look at this',
          isUser: true,
          timestamp: DateTime.now().toUtc(),
          attachments: [
            ChatAttachment(
              id: 'img-1',
              fileName: 'photo.png',
              mimeType: 'image/png',
              fileSize: 7,
              localPath: testImage.path,
            ),
          ],
        );

        expect(
          () => service.sendMessage(
            history: [imageMessage],
            modelId: 'gpt-3.5-turbo',
          ),
          throwsA(
            isA<OpenAiException>().having(
              (e) => e.message,
              'message',
              contains('does not support file or image attachments'),
            ),
          ),
        );
      },
    );

    test(
      'OpenRouterService maps image attachments to image_url for vision-capable models',
      () async {
        RequestOptions? capturedOptions;
        final dio = Dio();
        dio.httpClientAdapter = MockHttpClientAdapter((options) async {
          capturedOptions = options;
          return jsonResponse({
            'choices': [
              {
                'message': {
                  'role': 'assistant',
                  'content': 'OpenRouter vision reply',
                },
                'finish_reason': 'stop',
              },
            ],
          }, 200);
        });

        final service = OpenRouterService(
          apiKeyStorage: ApiKeyStorage(storage: MockStorage('openrouter-key')),
          dio: dio,
        );

        final message = ChatMessage(
          id: 'msg-openrouter',
          text: 'OpenRouter vision test',
          isUser: true,
          timestamp: DateTime.now().toUtc(),
          attachments: [
            ChatAttachment(
              id: 'att-or-1',
              fileName: 'test_image.png',
              mimeType: 'image/png',
              fileSize: 7,
              localPath: testImage.path,
            ),
          ],
        );

        final reply = await service.sendMessage(
          history: [message],
          modelId: 'google/gemini-2.5-flash',
        );

        expect(reply, 'OpenRouter vision reply');
        expect(capturedOptions, isNotNull);

        final messages = capturedOptions!.data['messages'] as List;
        final userMessage = messages.firstWhere((m) => m['role'] == 'user');
        final contentParts = userMessage['content'] as List;
        final imgPart = contentParts.firstWhere(
          (p) => p['type'] == 'image_url',
        );
        expect(
          imgPart['image_url']['url'],
          startsWith('data:image/png;base64,'),
        );
      },
    );

    test(
      'OpenRouterService rejects explicitly unsupported text-only and unknown models when attachments are present',
      () async {
        final dio = Dio();
        final service = OpenRouterService(
          apiKeyStorage: ApiKeyStorage(storage: MockStorage('openrouter-key')),
          dio: dio,
        );

        final message = ChatMessage(
          id: 'msg-unsupported',
          text: 'Look at this picture',
          isUser: true,
          timestamp: DateTime.now().toUtc(),
          attachments: [
            ChatAttachment(
              id: 'att-1',
              fileName: 'test_image.png',
              mimeType: 'image/png',
              fileSize: 7,
              localPath: testImage.path,
            ),
          ],
        );

        // Explicit text-only model
        expect(
          () => service.sendMessage(
            history: [message],
            modelId: 'meta-llama/llama-3-8b-instruct',
          ),
          throwsA(
            isA<OpenRouterException>().having(
              (e) => e.message,
              'message',
              contains('does not support image or file attachments'),
            ),
          ),
        );

        // Another explicit text-only model
        expect(
          () => service.sendMessage(
            history: [message],
            modelId: 'openai/o1-mini',
          ),
          throwsA(
            isA<OpenRouterException>().having(
              (e) => e.message,
              'message',
              contains('does not support image or file attachments'),
            ),
          ),
        );

        // Unknown model without vision indicators
        expect(
          () => service.sendMessage(
            history: [message],
            modelId: 'custom-org/text-bot-v1',
          ),
          throwsA(
            isA<OpenRouterException>().having(
              (e) => e.message,
              'message',
              contains('does not support image or file attachments'),
            ),
          ),
        );
      },
    );

    test(
      'OpenRouterService.isModelVisionCapable correctly classifies model IDs',
      () {
        expect(OpenRouterService.isModelVisionCapable('openai/gpt-4o'), isTrue);
        expect(
          OpenRouterService.isModelVisionCapable('anthropic/claude-3.5-sonnet'),
          isTrue,
        );
        expect(
          OpenRouterService.isModelVisionCapable('google/gemini-2.5-flash'),
          isTrue,
        );
        expect(
          OpenRouterService.isModelVisionCapable('mistralai/pixtral-12b'),
          isTrue,
        );
        expect(
          OpenRouterService.isModelVisionCapable('qwen/qwen-vl-plus'),
          isTrue,
        );
        expect(
          OpenRouterService.isModelVisionCapable(
            'meta-llama/llama-3.2-11b-vision-instruct',
          ),
          isTrue,
        );

        expect(
          OpenRouterService.isModelVisionCapable(
            'meta-llama/llama-3-8b-instruct',
          ),
          isFalse,
        );
        expect(
          OpenRouterService.isModelVisionCapable('openai/o1-mini'),
          isFalse,
        );
        expect(
          OpenRouterService.isModelVisionCapable('deepseek/deepseek-chat'),
          isFalse,
        );
        expect(
          OpenRouterService.isModelVisionCapable('anthropic/claude-2.0'),
          isFalse,
        );
        expect(
          OpenRouterService.isModelVisionCapable('unknown/text-only-model'),
          isFalse,
        );
      },
    );

    test(
      'GeminiService throws when attachment file does not exist on disk',
      () async {
        final dio = Dio();
        final service = GeminiService(
          apiKeyStorage: ApiKeyStorage(storage: MockStorage('gemini-key')),
          dio: dio,
        );

        final messageWithMissingFile = ChatMessage(
          id: 'msg-missing',
          text: 'Analyze this missing file',
          isUser: true,
          timestamp: DateTime.now().toUtc(),
          attachments: [
            const ChatAttachment(
              id: 'missing-att-1',
              fileName: 'deleted.png',
              mimeType: 'image/png',
              fileSize: 100,
              localPath: 'C:/fake/path/does_not_exist_deleted.png',
            ),
          ],
        );

        // Non-streaming
        expect(
          () => service.sendMessage(
            history: [messageWithMissingFile],
            modelId: 'gemini-2.5-flash',
          ),
          throwsA(
            isA<GeminiException>().having(
              (e) => e.message,
              'message',
              contains('Attachment file not found: "deleted.png"'),
            ),
          ),
        );

        // Streaming
        expect(
          () => service
              .sendMessageStream(
                history: [messageWithMissingFile],
                modelId: 'gemini-2.5-flash',
              )
              .first,
          throwsA(
            isA<GeminiException>().having(
              (e) => e.message,
              'message',
              contains('Attachment file not found: "deleted.png"'),
            ),
          ),
        );
      },
    );

    test(
      'OpenAiService throws when attachment file does not exist on disk',
      () async {
        final dio = Dio();
        final service = OpenAiService(
          apiKeyStorage: ApiKeyStorage(storage: MockStorage('openai-key')),
          dio: dio,
        );

        final messageWithMissingFile = ChatMessage(
          id: 'msg-missing-openai',
          text: 'Analyze this missing file',
          isUser: true,
          timestamp: DateTime.now().toUtc(),
          attachments: [
            const ChatAttachment(
              id: 'missing-att-openai',
              fileName: 'ghost.png',
              mimeType: 'image/png',
              fileSize: 100,
              localPath: 'C:/fake/path/does_not_exist_ghost.png',
            ),
          ],
        );

        // Non-streaming
        expect(
          () => service.sendMessage(
            history: [messageWithMissingFile],
            modelId: 'gpt-4o',
          ),
          throwsA(
            isA<OpenAiException>().having(
              (e) => e.message,
              'message',
              contains('Attachment file not found: "ghost.png"'),
            ),
          ),
        );

        // Streaming
        expect(
          () => service
              .sendMessageStream(
                history: [messageWithMissingFile],
                modelId: 'gpt-4o',
              )
              .first,
          throwsA(
            isA<OpenAiException>().having(
              (e) => e.message,
              'message',
              contains('Attachment file not found: "ghost.png"'),
            ),
          ),
        );
      },
    );

    test(
      'OpenRouterService throws when attachment file does not exist on disk',
      () async {
        final dio = Dio();
        final service = OpenRouterService(
          apiKeyStorage: ApiKeyStorage(storage: MockStorage('openrouter-key')),
          dio: dio,
        );

        final messageWithMissingFile = ChatMessage(
          id: 'msg-missing-openrouter',
          text: 'Analyze this missing file',
          isUser: true,
          timestamp: DateTime.now().toUtc(),
          attachments: [
            const ChatAttachment(
              id: 'missing-att-openrouter',
              fileName: 'vanished.png',
              mimeType: 'image/png',
              fileSize: 100,
              localPath: 'C:/fake/path/does_not_exist_vanished.png',
            ),
          ],
        );

        // Non-streaming
        expect(
          () => service.sendMessage(
            history: [messageWithMissingFile],
            modelId: 'google/gemini-2.5-flash',
          ),
          throwsA(
            isA<OpenRouterException>().having(
              (e) => e.message,
              'message',
              contains('Attachment file not found: "vanished.png"'),
            ),
          ),
        );

        // Streaming
        expect(
          () => service
              .sendMessageStream(
                history: [messageWithMissingFile],
                modelId: 'google/gemini-2.5-flash',
              )
              .first,
          throwsA(
            isA<OpenRouterException>().having(
              (e) => e.message,
              'message',
              contains('Attachment file not found: "vanished.png"'),
            ),
          ),
        );
      },
    );
  });
}
