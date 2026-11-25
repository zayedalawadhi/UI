import 'package:ai_core/models/conversation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Conversation', () {
    final createdAt = DateTime.utc(2026, 1, 1, 10, 0, 0);
    final updatedAt = DateTime.utc(2026, 1, 1, 10, 30, 0);

    test('instantiates with defaults and custom values', () {
      final conv = Conversation(
        id: 'conv-123',
        title: 'Project Planning',
        createdAt: createdAt,
        updatedAt: updatedAt,
      );

      expect(conv.id, 'conv-123');
      expect(conv.title, 'Project Planning');
      expect(conv.providerId, 'gemini');
      expect(conv.modelId, 'gemini-3.8-flash');
      expect(conv.createdAt, createdAt);
      expect(conv.updatedAt, updatedAt);
      expect(conv.lastMessagePreview, isNull);
    });

    test(
      'toSqliteMap and fromSqliteMap serialize and deserialize correctly',
      () {
        final original = Conversation(
          id: 'conv-456',
          title: 'Flutter Database',
          providerId: 'gemini',
          modelId: 'gemini-3.8-flash',
          createdAt: createdAt,
          updatedAt: updatedAt,
          lastMessagePreview: 'How does sqflite work?',
        );

        final map = original.toSqliteMap();
        expect(map['id'], 'conv-456');
        expect(map['title'], 'Flutter Database');
        expect(map['provider_id'], 'gemini');
        expect(map['model_id'], 'gemini-3.8-flash');
        expect(map['created_at'], '2026-01-01T10:00:00.000Z');
        expect(map['updated_at'], '2026-01-01T10:30:00.000Z');

        final reconstructed = Conversation.fromSqliteMap(
          map,
          lastMessagePreview: 'How does sqflite work?',
        );
        expect(reconstructed, equals(original));
        expect(reconstructed.lastMessagePreview, 'How does sqflite work?');
      },
    );

    test('copyWith works as expected', () {
      final original = Conversation(
        id: 'conv-1',
        title: 'Old Title',
        createdAt: createdAt,
        updatedAt: updatedAt,
      );

      final updated = original.copyWith(
        title: 'New Title',
        lastMessagePreview: 'Latest text',
      );

      expect(updated.id, 'conv-1');
      expect(updated.title, 'New Title');
      expect(updated.lastMessagePreview, 'Latest text');
      expect(updated.createdAt, createdAt);
    });
  });
}
