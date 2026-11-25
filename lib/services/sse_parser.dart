import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';

/// Represents a single parsed Server-Sent Event (SSE).
class SseEvent {
  const SseEvent({required this.data, this.event, this.id, this.retry});

  /// The event payload. If multiple data lines were present in the event,
  /// they are concatenated with a newline character.
  final String data;

  /// The event type, if specified (e.g. 'message', 'error', 'ping').
  final String? event;

  /// The event ID, if specified.
  final String? id;

  /// Reconnection retry time in milliseconds, if specified.
  final int? retry;

  /// True if this event matches the standard OpenAI/OpenRouter termination marker `[DONE]`.
  bool get isDone => data.trim() == '[DONE]';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SseEvent &&
          runtimeType == other.runtimeType &&
          data == other.data &&
          event == other.event &&
          id == other.id &&
          retry == other.retry;

  @override
  int get hashCode => Object.hash(data, event, id, retry);

  @override
  String toString() =>
      'SseEvent(event: $event, data: $data, id: $id, retry: $retry)';
}

/// Robust Server-Sent Events (SSE) stream transformer.
///
/// Complies with the W3C / HTML5 Server-Sent Events specification:
/// - Handles single events split across multiple network byte chunks.
/// - Handles multiple events contained in a single chunk.
/// - Handles UTF-8 characters split across byte chunk boundaries.
/// - Supports both LF (`\n`) and CRLF (`\r\n`) line terminators.
/// - Ignores comments (lines starting with `:`).
/// - Concatentates multiple `data:` fields within the same event with newlines.
/// - Dispatches events on blank lines or graceful stream completion.
class SseParser {
  const SseParser();

  /// Static convenience method to parse a byte stream into [SseEvent]s.
  static Stream<SseEvent> parse(Stream<List<int>> byteStream) =>
      const SseParser().parseByteStream(byteStream);

  /// Transforms an arbitrary byte stream (e.g. from Dio or HTTP connection)
  /// into a stream of parsed [SseEvent] instances.
  Stream<SseEvent> parseByteStream(Stream<List<int>> byteStream) {
    // utf8.decoder maintains internal state for incomplete multi-byte sequences.
    final charStream = utf8.decoder.bind(byteStream.cast<List<int>>());
    return parseTextStream(charStream);
  }

  /// Transforms an arbitrary text chunk stream into a stream of parsed [SseEvent] instances.
  Stream<SseEvent> parseTextStream(Stream<String> textStream) async* {
    var buffer = '';
    String? currentEvent;
    String? currentId;
    int? currentRetry;
    final dataLines = <String>[];

    await for (final chunk in textStream) {
      buffer += chunk;

      while (true) {
        final lfIndex = buffer.indexOf('\n');
        if (lfIndex == -1) {
          // No complete line in buffer yet; await next chunk
          break;
        }

        // Extract line and strip optional trailing \r
        var line = buffer.substring(0, lfIndex);
        buffer = buffer.substring(lfIndex + 1);
        if (line.endsWith('\r')) {
          line = line.substring(0, line.length - 1);
        }

        // Blank line marks the end of an SSE event
        if (line.isEmpty) {
          if (dataLines.isNotEmpty ||
              currentEvent != null ||
              currentId != null) {
            yield SseEvent(
              data: dataLines.join('\n'),
              event: currentEvent,
              id: currentId,
              retry: currentRetry,
            );
            dataLines.clear();
            currentEvent = null;
            currentId = null;
            currentRetry = null;
          }
          continue;
        }

        // Comment or keep-alive line
        if (line.startsWith(':')) {
          continue;
        }

        final colonIndex = line.indexOf(':');
        if (colonIndex == -1) {
          // Field without value
          final field = line;
          if (field == 'data') {
            dataLines.add('');
          }
        } else {
          final field = line.substring(0, colonIndex);
          var value = line.substring(colonIndex + 1);
          // Strip single leading space if present per SSE spec
          if (value.startsWith(' ')) {
            value = value.substring(1);
          }

          switch (field) {
            case 'data':
              dataLines.add(value);
              break;
            case 'event':
              currentEvent = value;
              break;
            case 'id':
              currentId = value;
              break;
            case 'retry':
              currentRetry = int.tryParse(value);
              break;
          }
        }
      }
    }

    // Flush any pending event at end of stream if buffer had trailing content
    if (buffer.isNotEmpty) {
      var line = buffer;
      if (line.endsWith('\r')) {
        line = line.substring(0, line.length - 1);
      }
      if (!line.startsWith(':')) {
        final colonIndex = line.indexOf(':');
        if (colonIndex != -1) {
          final field = line.substring(0, colonIndex);
          var value = line.substring(colonIndex + 1);
          if (value.startsWith(' ')) {
            value = value.substring(1);
          }
          if (field == 'data') {
            dataLines.add(value);
          }
        }
      }
    }

    if (dataLines.isNotEmpty || currentEvent != null || currentId != null) {
      yield SseEvent(
        data: dataLines.join('\n'),
        event: currentEvent,
        id: currentId,
        retry: currentRetry,
      );
    }
  }
}

/// Helper to read and decode a streaming Dio error response into a normal DioException
/// with parsed JSON or string response data, allowing standard error handlers to parse it.
Future<DioException> extractDioStreamingError(DioException e) async {
  final responseData = e.response?.data;
  if (responseData is ResponseBody) {
    try {
      final body = await responseData.stream
          .cast<List<int>>()
          .transform(utf8.decoder)
          .join();

      dynamic decoded;
      try {
        decoded = jsonDecode(body);
      } catch (_) {
        decoded = body;
      }

      return DioException(
        requestOptions: e.requestOptions,
        response: Response(
          requestOptions: e.requestOptions,
          statusCode: e.response?.statusCode,
          data: decoded,
          headers: e.response?.headers,
        ),
        type: e.type,
        error: e.error,
      );
    } catch (_) {
      return e;
    }
  }
  return e;
}
