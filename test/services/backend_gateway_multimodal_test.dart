import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_core/models/ai_exception.dart';
import 'package:ai_core/models/chat_attachment.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/services/backend_gateway_service.dart';

class _MockAdapter implements HttpClientAdapter {
  Future<ResponseBody> Function(RequestOptions options)? handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (handler != null) return handler!(options);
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
  late _MockAdapter adapter;
  late BackendGatewayService gatewayService;
  late Directory tempDir;

  setUp(() async {
    adapter = _MockAdapter();
    dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'))
      ..httpClientAdapter = adapter;
    gatewayService = BackendGatewayService(dio: dio);
    tempDir = await Directory.systemTemp.createTemp('ai_core_b3_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Gateway Readiness Tests (Stage B.3)', () {
    test('checkReadiness parses gateway and provider states', () async {
      adapter.handler = (options) async {
        expect(options.path, equals('/v1/readiness'));
        return ResponseBody.fromString(
          jsonEncode({
            'status': 'ready',
            'gateway_connected': true,
            'providers': {
              'gemini': {
                'provider': 'gemini',
                'is_supported': true,
                'has_credentials': true,
                'is_ready': true,
                'status': 'ready',
                'message': 'Configured and ready',
              },
              'openai': {
                'provider': 'openai',
                'is_supported': true,
                'has_credentials': false,
                'is_ready': false,
                'status': 'missing_credentials',
                'message': 'No API key',
              },
            },
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      };

      final readiness = await gatewayService.checkReadiness();
      expect(readiness.status, equals('ready'));
      expect(readiness.gatewayConnected, isTrue);
      expect(readiness.providers.length, equals(2));
      expect(readiness.providers['gemini']!.isReady, isTrue);
      expect(readiness.providers['openai']!.isReady, isFalse);
      expect(readiness.providers['openai']!.hasCredentials, isFalse);
    });

    test('checkProviderReadiness returns provider specific details', () async {
      adapter.handler = (options) async {
        expect(options.path, equals('/v1/providers/gemini/readiness'));
        return ResponseBody.fromString(
          jsonEncode({
            'provider': 'gemini',
            'is_supported': true,
            'has_credentials': true,
            'is_ready': true,
            'status': 'ready',
            'message': 'Gemini is fully ready',
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      };

      final providerReadiness = await gatewayService.checkProviderReadiness(
        'gemini',
      );
      expect(providerReadiness.provider, equals('gemini'));
      expect(providerReadiness.isReady, isTrue);
      expect(providerReadiness.hasCredentials, isTrue);
      expect(providerReadiness.status, equals('ready'));
    });

    test('testProviderConnection returns true on status ok', () async {
      adapter.handler = (options) async {
        expect(options.path, equals('/v1/providers/gemini/test'));
        return ResponseBody.fromString(
          jsonEncode({'provider': 'gemini', 'status': 'ok'}),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      };

      final ok = await gatewayService.testProviderConnection('gemini');
      expect(ok, isTrue);
    });

    test('testProviderConnection returns false on status error', () async {
      adapter.handler = (options) async {
        expect(options.path, equals('/v1/providers/openai/test'));
        return ResponseBody.fromString(
          jsonEncode({
            'provider': 'openai',
            'status': 'error',
            'message': 'Auth error',
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      };

      final ok = await gatewayService.testProviderConnection('openai');
      expect(ok, isFalse);
    });
  });

  group('Gateway Multimodal File Uploads (Stage B.3)', () {
    test('uploadBytes sends binary data with X-Filename header', () async {
      final sampleBytes = utf8.encode('Hello Multimodal Test');

      adapter.handler = (options) async {
        expect(options.path, equals('/v1/files/upload'));
        expect(options.headers['X-Filename'], equals('sample.txt'));
        expect(options.headers['Content-Type'], equals('text/plain'));
        expect(options.data, equals(sampleBytes));

        return ResponseBody.fromString(
          jsonEncode({
            'file_id': 'file_test123',
            'filename': 'sample.txt',
            'mime_type': 'text/plain',
            'byte_size': sampleBytes.length,
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      };

      final result = await gatewayService.uploadBytes(
        bytes: sampleBytes,
        filename: 'sample.txt',
        mimeType: 'text/plain',
      );

      expect(result.fileId, equals('file_test123'));
      expect(result.filename, equals('sample.txt'));
      expect(result.mimeType, equals('text/plain'));
      expect(result.byteSize, equals(sampleBytes.length));
    });

    test(
      'uploadAttachment reads file from disk and uploads to gateway',
      () async {
        final testFile = File('${tempDir.path}/test_image.png');
        final pngBytes = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00];
        await testFile.writeAsBytes(pngBytes);

        final attachment = ChatAttachment(
          id: 'att_png_1',
          fileName: 'test_image.png',
          mimeType: 'image/png',
          fileSize: pngBytes.length,
          localPath: testFile.path,
        );

        var uploadCount = 0;
        adapter.handler = (options) async {
          if (options.path == '/v1/files/upload') {
            uploadCount++;
            expect(options.headers['X-Filename'], equals('test_image.png'));
            return ResponseBody.fromString(
              jsonEncode({
                'file_id': 'file_img_999',
                'filename': 'test_image.png',
                'mime_type': 'image/png',
                'byte_size': pngBytes.length,
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          return ResponseBody.fromString('{}', 200);
        };

        final uploadResult = await gatewayService.uploadAttachment(attachment);
        expect(uploadResult.fileId, equals('file_img_999'));
        expect(uploadCount, equals(1));

        // Second upload with same attachment should hit the in-memory cache and not call Dio
        final cachedResult = await gatewayService.uploadAttachment(attachment);
        expect(cachedResult.fileId, equals('file_img_999'));
        expect(uploadCount, equals(1)); // Unchanged
      },
    );

    test('uploadAttachment rejects files over 20MB', () async {
      // 21 MB virtual attachment test
      final largeBytes = Uint8List(21 * 1024 * 1024);
      expect(
        () =>
            gatewayService.uploadBytes(bytes: largeBytes, filename: 'huge.bin'),
        throwsA(
          isA<AiBadRequestException>().having(
            (e) => e.message,
            'message',
            contains('20MB'),
          ),
        ),
      );
    });

    test(
      'uploadAttachment throws AiBadRequestException when file is missing on disk',
      () async {
        final nonExistent = ChatAttachment(
          id: 'att_missing',
          fileName: 'missing.pdf',
          mimeType: 'application/pdf',
          fileSize: 500,
          localPath: '${tempDir.path}/does_not_exist.pdf',
        );

        expect(
          () => gatewayService.uploadAttachment(nonExistent),
          throwsA(isA<AiBadRequestException>()),
        );
      },
    );
  });

  group('Gateway Multimodal Chat Completions (Stage B.3)', () {
    test(
      'sendMessage uploads attachments and includes GatewayAttachmentReference in request',
      () async {
        final testFile = File('${tempDir.path}/doc.pdf');
        final pdfBytes = utf8.encode('%PDF-1.4 test binary dummy');
        await testFile.writeAsBytes(pdfBytes);

        final attachment = ChatAttachment(
          id: 'att_pdf_1',
          fileName: 'doc.pdf',
          mimeType: 'application/pdf',
          fileSize: pdfBytes.length,
          localPath: testFile.path,
        );

        adapter.handler = (options) async {
          if (options.path == '/v1/files/upload') {
            return ResponseBody.fromString(
              jsonEncode({
                'file_id': 'file_pdf_777',
                'filename': 'doc.pdf',
                'mime_type': 'application/pdf',
                'byte_size': pdfBytes.length,
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }

          if (options.path == '/v1/chat/completions') {
            final data = options.data as Map<String, dynamic>;
            expect(data['provider'], equals('gemini'));
            final messages = data['messages'] as List;
            expect(messages, hasLength(1));

            final userMsg = messages.first as Map<String, dynamic>;
            expect(userMsg['role'], equals('user'));
            expect(userMsg['content'], equals('Summarize this PDF'));

            final attachments = userMsg['attachments'] as List;
            expect(attachments, hasLength(1));
            expect(attachments.first['file_id'], equals('file_pdf_777'));
            expect(attachments.first['filename'], equals('doc.pdf'));
            expect(attachments.first['mime_type'], equals('application/pdf'));

            return ResponseBody.fromString(
              jsonEncode({
                'id': 'gw_resp_pdf',
                'provider': 'gemini',
                'model': 'gemini-2.5-flash',
                'content': 'This PDF discusses multimodal gateway integration.',
                'finish_reason': 'stop',
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }

          return ResponseBody.fromString('{}', 200);
        };

        final response = await gatewayService.sendMessage(
          provider: 'gemini',
          modelId: 'gemini-2.5-flash',
          history: [
            ChatMessage(
              id: 'm1',
              conversationId: 'c1',
              text: 'Summarize this PDF',
              isUser: true,
              timestamp: DateTime.now().toUtc(),
              attachments: [attachment],
            ),
          ],
        );

        expect(
          response,
          equals('This PDF discusses multimodal gateway integration.'),
        );
      },
    );
  });
}
