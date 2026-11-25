import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:path/path.dart' as p;
import 'package:ai_core/repositories/conversation_repository.dart';
import 'package:ai_core/services/database_service.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('Database Schema v4 Migration & Persistence Tests', () {
    late Directory tempDir;
    late String dbPath;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('db_v4_test_');
      dbPath = p.join(tempDir.path, 'ai_core_test.db');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'Fresh installation initializes schema version 4 with hyperparameter columns',
      () async {
        final dbService = DatabaseService(
          databaseFactory: databaseFactoryFfi,
          customDbPath: dbPath,
        );

        final db = await dbService.database;
        final version = await db.getVersion();
        expect(version, DatabaseService.schemaVersion);

        // Verify columns in conversations table
        final columns = await db.rawQuery('PRAGMA table_info(conversations);');
        final columnNames = columns.map((c) => c['name'] as String).toSet();

        expect(columnNames.contains('temperature'), isTrue);
        expect(columnNames.contains('top_p'), isTrue);
        expect(columnNames.contains('max_output_tokens'), isTrue);
        expect(columnNames.contains('system_instruction'), isTrue);
        expect(columnNames.contains('preset_id'), isTrue);

        await dbService.close();
      },
    );

    test(
      'Migration from genuine v3 database to v4 preserves legacy data with null overrides',
      () async {
        final factory = databaseFactoryFfi;

        // 1. Create a genuine v3 database instance
        final v3Db = await factory.openDatabase(
          dbPath,
          options: OpenDatabaseOptions(
            version: 3,
            onCreate: (db, version) async {
              await db.execute('''
              CREATE TABLE conversations (
                id TEXT PRIMARY KEY,
                title TEXT NOT NULL,
                provider_id TEXT NOT NULL,
                model_id TEXT NOT NULL,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL,
                system_instruction TEXT,
                preset_id TEXT
              );
            ''');
              await db.execute('''
              CREATE TABLE messages (
                id TEXT PRIMARY KEY,
                conversation_id TEXT NOT NULL,
                role TEXT NOT NULL,
                content TEXT NOT NULL,
                created_at TEXT NOT NULL,
                status TEXT NOT NULL,
                FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
              );
            ''');
              await db.execute('''
              CREATE TABLE message_attachments (
                id TEXT PRIMARY KEY,
                message_id TEXT NOT NULL,
                file_name TEXT NOT NULL,
                mime_type TEXT NOT NULL,
                file_size INTEGER NOT NULL,
                local_path TEXT NOT NULL,
                created_at TEXT NOT NULL,
                FOREIGN KEY (message_id) REFERENCES messages(id) ON DELETE CASCADE
              );
            ''');
            },
          ),
        );

        // Seed legacy v3 conversation and message with attachment
        await v3Db.insert('conversations', {
          'id': 'legacy_v3_conv',
          'title': 'Legacy v3 Conversation',
          'provider_id': 'gemini',
          'model_id': 'gemini-3.8-flash',
          'created_at': DateTime.utc(2026, 10, 20).toIso8601String(),
          'updated_at': DateTime.utc(2026, 10, 20).toIso8601String(),
          'system_instruction': 'Be precise.',
          'preset_id': 'general_assistant',
        });

        await v3Db.insert('messages', {
          'id': 'legacy_v3_msg',
          'conversation_id': 'legacy_v3_conv',
          'role': 'user',
          'content': 'Check diagram',
          'created_at': DateTime.utc(2026, 10, 20).toIso8601String(),
          'status': 'completed',
        });

        await v3Db.insert('message_attachments', {
          'id': 'legacy_v3_att',
          'message_id': 'legacy_v3_msg',
          'file_name': 'diagram.png',
          'mime_type': 'image/png',
          'file_size': 12345,
          'local_path': '/storage/diagram.png',
          'created_at': DateTime.utc(2026, 10, 20).toIso8601String(),
        });

        await v3Db.close();

        // 2. Open via DatabaseService which triggers onUpgrade to v4
        final dbService = DatabaseService(
          databaseFactory: databaseFactoryFfi,
          customDbPath: dbPath,
        );

        final upgradedDb = await dbService.database;
        expect(await upgradedDb.getVersion(), DatabaseService.schemaVersion);

        // Verify columns exist now
        final columns = await upgradedDb.rawQuery(
          'PRAGMA table_info(conversations);',
        );
        final columnNames = columns.map((c) => c['name'] as String).toSet();
        expect(columnNames.contains('temperature'), isTrue);
        expect(columnNames.contains('top_p'), isTrue);
        expect(columnNames.contains('max_output_tokens'), isTrue);

        // 3. Verify legacy data using ConversationRepository
        final repo = ConversationRepository(databaseService: dbService);
        final conv = await repo.getConversationById('legacy_v3_conv');

        expect(conv, isNotNull);
        expect(conv!.title, 'Legacy v3 Conversation');
        expect(conv.systemInstruction, 'Be precise.');
        expect(conv.presetId, 'general_assistant');
        expect(conv.temperature, isNull);
        expect(conv.topP, isNull);
        expect(conv.maxOutputTokens, isNull);
        expect(conv.generationConfig.isUnset, isTrue);

        final messages = await repo.getMessages('legacy_v3_conv');
        expect(messages.length, 1);
        expect(messages.first.attachments.length, 1);
        expect(messages.first.attachments.first.fileName, 'diagram.png');

        // 4. Update hyperparameters on the upgraded legacy conversation
        await repo.updateGenerationConfig(
          'legacy_v3_conv',
          temperature: 0.7,
          topP: 0.9,
          maxOutputTokens: 2048,
        );

        final updatedConv = await repo.getConversationById('legacy_v3_conv');
        expect(updatedConv!.temperature, 0.7);
        expect(updatedConv.topP, 0.9);
        expect(updatedConv.maxOutputTokens, 2048);

        // 5. Reopen database and verify persisted values survive reload
        await dbService.close();

        final reopenedDbService = DatabaseService(
          databaseFactory: databaseFactoryFfi,
          customDbPath: dbPath,
        );
        final reopenedRepo = ConversationRepository(
          databaseService: reopenedDbService,
        );
        final reloadedConv = await reopenedRepo.getConversationById(
          'legacy_v3_conv',
        );

        expect(reloadedConv!.temperature, 0.7);
        expect(reloadedConv.topP, 0.9);
        expect(reloadedConv.maxOutputTokens, 2048);

        // 6. Clear overrides
        await reopenedRepo.updateGenerationConfig(
          'legacy_v3_conv',
          clearTemperature: true,
          clearTopP: true,
          clearMaxOutputTokens: true,
        );
        final clearedConv = await reopenedRepo.getConversationById(
          'legacy_v3_conv',
        );
        expect(clearedConv!.temperature, isNull);
        expect(clearedConv.topP, isNull);
        expect(clearedConv.maxOutputTokens, isNull);
        expect(clearedConv.generationConfig.isUnset, isTrue);

        await reopenedDbService.close();
      },
    );
  });
}
