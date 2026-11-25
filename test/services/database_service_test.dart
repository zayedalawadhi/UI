import 'package:ai_core/services/database_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  group('DatabaseService', () {
    late DatabaseService dbService;

    setUp(() {
      // Use in-memory SQLite database factory for clean isolation
      dbService = DatabaseService(
        databaseFactory: databaseFactoryFfi,
        customDbPath: inMemoryDatabasePath,
      );
    });

    tearDown(() async {
      await dbService.close();
    });

    test('initializes and creates conversations and messages tables', () async {
      final db = await dbService.database;
      expect(db.isOpen, isTrue);

      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('conversations', 'messages');",
      );
      final tableNames = tables.map((t) => t['name'] as String).toSet();
      expect(tableNames, contains('conversations'));
      expect(tableNames, contains('messages'));
    });

    test('enforces foreign key constraints', () async {
      final db = await dbService.database;

      final pragma = await db.rawQuery('PRAGMA foreign_keys;');
      expect(pragma.first['foreign_keys'], 1);

      // Inserting a message with nonexistent conversation_id must fail
      expect(
        () => db.insert('messages', {
          'id': 'msg-1',
          'conversation_id': 'nonexistent-conv',
          'role': 'user',
          'content': 'hello',
          'created_at': DateTime.now().toUtc().toIso8601String(),
          'status': 'completed',
        }),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('creates expected performance indexes', () async {
      final db = await dbService.database;
      final indexes = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='index';",
      );
      final indexNames = indexes.map((i) => i['name'] as String).toSet();
      expect(indexNames, contains('idx_messages_conversation_id'));
      expect(indexNames, contains('idx_messages_conversation_created'));
      expect(indexNames, contains('idx_conversations_updated_at'));
    });
  });
}
