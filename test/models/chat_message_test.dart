import 'package:ai_core/models/chat_message.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ChatMessage', () {
    final now = DateTime(2026, 1, 1, 12, 0, 0);

    test('correctly assigns user and model roles', () {
      final userMsg = ChatMessage(
        id: '1',
        text: 'Hello Gemini',
        isUser: true,
        timestamp: now,
      );
      expect(userMsg.role, 'user');

      final modelMsg = ChatMessage(
        id: '2',
        text: 'Hello human',
        isUser: false,
        timestamp: now,
      );
      expect(modelMsg.role, 'model');
    });

    test('toGeminiContent produces valid Gemini contents format', () {
      final userMsg = ChatMessage(
        id: '1',
        text: 'What is the capital of France?',
        isUser: true,
        timestamp: now,
      );

      final content = userMsg.toGeminiContent();
      expect(content, {
        'role': 'user',
        'parts': [
          {'text': 'What is the capital of France?'},
        ],
      });

      final modelMsg = ChatMessage(
        id: '2',
        text: 'The capital of France is Paris.',
        isUser: false,
        timestamp: now,
      );

      final modelContent = modelMsg.toGeminiContent();
      expect(modelContent, {
        'role': 'model',
        'parts': [
          {'text': 'The capital of France is Paris.'},
        ],
      });
    });

    test('toJson and fromJson serialize and deserialize correctly', () {
      final original = ChatMessage(
        id: 'test_msg_42',
        text: 'Testing serialization',
        isUser: true,
        timestamp: now,
      );

      final json = original.toJson();
      expect(json['id'], 'test_msg_42');
      expect(json['text'], 'Testing serialization');
      expect(json['isUser'], true);
      expect(json['timestamp'], now.toIso8601String());

      final deserialized = ChatMessage.fromJson(json);
      expect(deserialized, equals(original));
      expect(deserialized.id, original.id);
      expect(deserialized.text, original.text);
      expect(deserialized.isUser, original.isUser);
      expect(deserialized.timestamp, original.timestamp);
    });

    test('equality and copyWith work properly', () {
      final msg1 = ChatMessage(
        id: '1',
        text: 'Text',
        isUser: true,
        timestamp: now,
      );
      final msg2 = ChatMessage(
        id: '1',
        text: 'Text',
        isUser: true,
        timestamp: now,
      );
      expect(msg1, equals(msg2));
      expect(msg1.hashCode, equals(msg2.hashCode));

      final updated = msg1.copyWith(text: 'Updated Text');
      expect(updated.text, 'Updated Text');
      expect(updated.id, msg1.id);
      expect(updated, isNot(equals(msg1)));
    });

    test(
      'toSqliteMap and fromSqliteMap serialize and deserialize correctly',
      () {
        final original = ChatMessage(
          id: 'msg-sqlite-1',
          conversationId: 'conv-100',
          text: 'Persisted text',
          isUser: true,
          timestamp: DateTime.utc(2026, 1, 1, 15, 0, 0),
          status: MessageStatus.completed,
        );

        final map = original.toSqliteMap();
        expect(map['id'], 'msg-sqlite-1');
        expect(map['conversation_id'], 'conv-100');
        expect(map['role'], 'user');
        expect(map['content'], 'Persisted text');
        expect(map['created_at'], '2026-01-01T15:00:00.000Z');
        expect(map['status'], 'completed');

        final deserialized = ChatMessage.fromSqliteMap(map);
        expect(deserialized, equals(original));
        expect(deserialized.conversationId, 'conv-100');
        expect(deserialized.status, 'completed');
      },
    );

    test(
      'status getters evaluate correctly for pending, completed, failed, and error',
      () {
        final pendingMsg = ChatMessage(
          id: 'p1',
          text: 'test',
          isUser: true,
          timestamp: now,
          status: MessageStatus.pending,
        );
        expect(pendingMsg.isPending, isTrue);
        expect(pendingMsg.isCompleted, isFalse);
        expect(pendingMsg.isFailed, isFalse);

        final completedMsg = ChatMessage(
          id: 'c1',
          text: 'test',
          isUser: true,
          timestamp: now,
          status: MessageStatus.completed,
        );
        expect(completedMsg.isPending, isFalse);
        expect(completedMsg.isCompleted, isTrue);
        expect(completedMsg.isFailed, isFalse);

        final failedMsg = ChatMessage(
          id: 'f1',
          text: 'test',
          isUser: true,
          timestamp: now,
          status: MessageStatus.failed,
        );
        expect(failedMsg.isPending, isFalse);
        expect(failedMsg.isCompleted, isFalse);
        expect(failedMsg.isFailed, isTrue);

        final errorMsg = ChatMessage(
          id: 'e1',
          text: 'test',
          isUser: true,
          timestamp: now,
          status: MessageStatus.error,
        );
        expect(errorMsg.isFailed, isTrue);
      },
    );
  });
}
