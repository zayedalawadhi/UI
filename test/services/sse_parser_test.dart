import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_core/services/sse_parser.dart';

void main() {
  group('SseParser', () {
    test('parses simple single SSE event', () async {
      final input = Stream.fromIterable([utf8.encode('data: hello world\n\n')]);

      final events = await SseParser.parse(input).toList();
      expect(events.length, 1);
      expect(events.first.data, 'hello world');
      expect(events.first.isDone, isFalse);
    });

    test('concatenates multiple data lines with newline', () async {
      final input = Stream.fromIterable([
        utf8.encode('data: first line\ndata: second line\n\n'),
      ]);

      final events = await SseParser.parse(input).toList();
      expect(events.length, 1);
      expect(events.first.data, 'first line\nsecond line');
    });

    test('handles event types and id fields', () async {
      final input = Stream.fromIterable([
        utf8.encode('id: 42\nevent: custom_event\ndata: payload\n\n'),
      ]);

      final events = await SseParser.parse(input).toList();
      expect(events.length, 1);
      expect(events.first.id, '42');
      expect(events.first.event, 'custom_event');
      expect(events.first.data, 'payload');
    });

    test('handles [DONE] sentinel', () async {
      final input = Stream.fromIterable([utf8.encode('data: [DONE]\n\n')]);

      final events = await SseParser.parse(input).toList();
      expect(events.length, 1);
      expect(events.first.isDone, isTrue);
    });

    test('ignores comments starting with colon', () async {
      final input = Stream.fromIterable([
        utf8.encode(': keep-alive comment\ndata: active data\n\n'),
      ]);

      final events = await SseParser.parse(input).toList();
      expect(events.length, 1);
      expect(events.first.data, 'active data');
    });

    test('handles CRLF line endings', () async {
      final input = Stream.fromIterable([
        utf8.encode("data: line one\r\ndata: line two\r\n\r\n"),
      ]);

      final events = await SseParser.parse(input).toList();
      expect(events.length, 1);
      expect(events.first.data, 'line one\nline two');
    });

    test('handles chunk splits across lines and fields', () async {
      final input = Stream.fromIterable([
        utf8.encode('da'),
        utf8.encode('ta: par'),
        utf8.encode('tial content\n'),
        utf8.encode('\n'),
      ]);

      final events = await SseParser.parse(input).toList();
      expect(events.length, 1);
      expect(events.first.data, 'partial content');
    });

    test(
      'handles multi-byte UTF-8 split across byte chunks (Arabic & Emoji)',
      () async {
        // "مرحبا بالعالم 🌍"
        final fullBytes = utf8.encode('data: مرحبا بالعالم 🌍\n\n');

        // Split in the middle of a multi-byte sequence
        final part1 = fullBytes.sublist(0, 10);
        final part2 = fullBytes.sublist(10);

        final input = Stream.fromIterable([part1, part2]);
        final events = await SseParser.parse(input).toList();

        expect(events.length, 1);
        expect(events.first.data, 'مرحبا بالعالم 🌍');
      },
    );

    test(
      'flushes trailing event on stream end without double newline',
      () async {
        final input = Stream.fromIterable([
          utf8.encode('data: trailing without double newline'),
        ]);

        final events = await SseParser.parse(input).toList();
        expect(events.length, 1);
        expect(events.first.data, 'trailing without double newline');
      },
    );
  });

  group('extractDioStreamingError', () {
    test('extracts error from stream response body', () async {
      final errorJson = jsonEncode({
        'error': {'message': 'Quota exceeded for model', 'code': 429},
      });

      final streamController = StreamController<Uint8List>();
      streamController.add(Uint8List.fromList(utf8.encode(errorJson)));
      unawaited(streamController.close());

      final responseBody = ResponseBody(
        streamController.stream,
        429,
        headers: {
          'content-type': ['application/json'],
        },
      );

      final dioError = DioException(
        requestOptions: RequestOptions(path: '/test'),
        response: Response(
          requestOptions: RequestOptions(path: '/test'),
          statusCode: 429,
          data: responseBody,
        ),
      );

      final extracted = await extractDioStreamingError(dioError);
      expect(extracted.response?.data, isA<Map<String, dynamic>>());
      final map = extracted.response!.data as Map<String, dynamic>;
      expect(map['error']['message'], 'Quota exceeded for model');
    });

    test('returns original error if data is already a Map', () async {
      final dioError = DioException(
        requestOptions: RequestOptions(path: '/test'),
        response: Response(
          requestOptions: RequestOptions(path: '/test'),
          statusCode: 400,
          data: {'error': 'already a map'},
        ),
      );

      final extracted = await extractDioStreamingError(dioError);
      expect(extracted, same(dioError));
    });
  });
}
