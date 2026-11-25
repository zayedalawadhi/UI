import 'dart:io';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/models/token_usage.dart';
import 'package:ai_core/repositories/conversation_repository.dart';
import 'package:ai_core/services/database_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('Phase 6.1: Database Migration v5 & Token Usage Persistence Tests', () {
    test(
      'non-destructive migration from v4 to v5 preserves existing data and adds message_token_usages table',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('v5_migration_');
        final tempDbPath = p.join(tempDir.path, 'migration_v5.db');
        final db = await databaseFactoryFfi.openDatabase(tempDbPath);

        // 1. Manually setup Schema v4
        await db.execute('''
        CREATE TABLE conversations (
          id TEXT PRIMARY KEY,
          title TEXT NOT NULL,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL,
          provider_id TEXT NOT NULL DEFAULT 'gemini',
          model_id TEXT NOT NULL DEFAULT 'gemini-3.8-flash',
          system_instruction TEXT,
          preset_id TEXT,
          temperature REAL,
          top_p REAL,
          max_output_tokens INTEGER
        )
      ''');

        await db.execute('''
        CREATE TABLE messages (
          id TEXT PRIMARY KEY,
          conversation_id TEXT NOT NULL,
          role TEXT NOT NULL,
          text TEXT NOT NULL,
          timestamp TEXT NOT NULL,
          status TEXT NOT NULL,
          FOREIGN KEY (conversation_id) REFERENCES conversations (id) ON DELETE CASCADE
        )
      ''');

        await db.execute('''
        CREATE TABLE message_attachments (
          id TEXT PRIMARY KEY,
          message_id TEXT NOT NULL,
          file_name TEXT NOT NULL,
          file_path TEXT NOT NULL,
          mime_type TEXT NOT NULL,
          file_size INTEGER NOT NULL,
          created_at TEXT NOT NULL,
          FOREIGN KEY (message_id) REFERENCES messages (id) ON DELETE CASCADE
        )
      ''');

        await db.setVersion(4);

        // Insert pre-existing v4 data
        await db.insert('conversations', {
          'id': 'conv-existing',
          'title': 'Existing Chat',
          'created_at': DateTime.now().toUtc().toIso8601String(),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
          'provider_id': 'gemini',
          'model_id': 'gemini-3.8-flash',
          'temperature': 0.7,
        });

        await db.insert('messages', {
          'id': 'msg-existing',
          'conversation_id': 'conv-existing',
          'role': 'user',
          'text': 'Hello before migration',
          'timestamp': DateTime.now().toUtc().toIso8601String(),
          'status': 'sent',
        });

        await db.insert('message_attachments', {
          'id': 'att-existing',
          'message_id': 'msg-existing',
          'file_name': 'test.png',
          'file_path': '/dummy/test.png',
          'mime_type': 'image/png',
          'file_size': 1024,
          'created_at': DateTime.now().toUtc().toIso8601String(),
        });

        await db.close();

        // 2. Open via DatabaseService which triggers _onUpgrade to v5
        final databaseService = DatabaseService(
          databaseFactory: databaseFactoryFfi,
          customDbPath: tempDbPath,
        );

        final upgradedDb = await databaseService.database;
        final version = await upgradedDb.getVersion();
        expect(version, 5);

        // Verify pre-existing data survived untouched
        final convRows = await upgradedDb.query('conversations');
        expect(convRows.length, 1);
        expect(convRows.first['id'], 'conv-existing');
        expect(convRows.first['temperature'], 0.7);

        final msgRows = await upgradedDb.query('messages');
        expect(msgRows.length, 1);
        expect(msgRows.first['id'], 'msg-existing');

        final attRows = await upgradedDb.query('message_attachments');
        expect(attRows.length, 1);
        expect(attRows.first['file_name'], 'test.png');

        // Verify message_token_usages table and indexes exist
        final tableInfo = await upgradedDb.rawQuery(
          "PRAGMA table_info('message_token_usages')",
        );
        final colNames = tableInfo.map((r) => r['name'] as String).toSet();
        expect(colNames.contains('id'), isTrue);
        expect(colNames.contains('message_id'), isTrue);
        expect(colNames.contains('conversation_id'), isTrue);
        expect(colNames.contains('attempt_number'), isTrue);
        expect(colNames.contains('is_active'), isTrue);
        expect(colNames.contains('prompt_tokens'), isTrue);
        expect(colNames.contains('completion_tokens'), isTrue);
        expect(colNames.contains('total_tokens'), isTrue);
        expect(colNames.contains('cached_prompt_tokens'), isTrue);
        expect(colNames.contains('reasoning_tokens'), isTrue);
        expect(colNames.contains('status'), isTrue);

        await databaseService.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      },
    );

    test(
      'ConversationRepository saves and retrieves token usage with attempt history',
      () async {
        final databaseService = DatabaseService(
          databaseFactory: databaseFactoryFfi,
          customDbPath: inMemoryDatabasePath,
        );
        final repo = ConversationRepository(databaseService: databaseService);

        final conv = await repo.createConversation(
          id: 'conv-tokens',
          title: 'Token Accounting Conversation',
          providerId: 'openai',
          modelId: 'gpt-4o',
        );

        final userMsg = ChatMessage(
          id: 'user-turn-1',
          conversationId: conv.id,
          isUser: true,
          text: 'Explain quantum entanglement',
          timestamp: DateTime.now(),
          status: MessageStatus.completed,
        );
        await repo.saveMessage(userMsg);

        // 1. Initial assistant response attempt #1
        final attempt1Usage = TokenUsage(
          id: 'usage-att-1',
          messageId: 'assistant-turn-1',
          conversationId: conv.id,
          providerId: 'openai',
          modelId: 'gpt-4o',
          attemptNumber: 1,
          isActive: true,
          promptTokens: 100,
          completionTokens: 200,
          totalTokens: 300,
          reasoningTokens: 0,
          status: TokenUsageStatus.reported,
          createdAt: DateTime.now(),
        );

        final assistantMsg = ChatMessage(
          id: 'assistant-turn-1',
          conversationId: conv.id,
          isUser: false,
          text: 'Quantum entanglement is a phenomenon...',
          timestamp: DateTime.now(),
          status: MessageStatus.completed,
          tokenUsage: attempt1Usage,
        );
        await repo.saveMessage(assistantMsg);

        // Verify active token usage attached to retrieved message
        var messages = await repo.getMessages(conv.id);
        expect(messages.length, 2);
        expect(messages[1].tokenUsage, isNotNull);
        expect(messages[1].tokenUsage!.attemptNumber, 1);
        expect(messages[1].tokenUsage!.totalTokens, 300);
        expect(messages[1].tokenUsage!.isActive, isTrue);

        // Verify summary
        var summary = await repo.getConversationTokenSummary(conv.id);
        expect(summary.activePromptTokens, 100);
        expect(summary.activeCompletionTokens, 200);
        expect(summary.activeTotalTokens, 300);
        expect(summary.cumulativeTotalTokens, 300);
        expect(summary.activeUsageCount, 1);
        expect(summary.totalAttemptsCount, 1);

        // 2. Retry: Attempt #2
        final nextAttempt = await repo.getNextAttemptNumber('assistant-turn-1');
        expect(nextAttempt, 2);

        final attempt2Usage = TokenUsage(
          id: 'usage-att-2',
          messageId: 'assistant-turn-1',
          conversationId: conv.id,
          providerId: 'openai',
          modelId: 'gpt-4o',
          attemptNumber: 2,
          isActive: true,
          promptTokens: 110,
          completionTokens: 250,
          totalTokens: 360,
          reasoningTokens: 0,
          status: TokenUsageStatus.reported,
          createdAt: DateTime.now(),
        );

        await repo.saveTokenUsage(attempt2Usage);

        // Verify all attempts are preserved
        final allUsages = await repo.getTokenUsagesForMessage(
          'assistant-turn-1',
        );
        expect(allUsages.length, 2);
        expect(allUsages[0].attemptNumber, 1);
        expect(allUsages[0].isActive, isFalse); // superseded
        expect(allUsages[0].totalTokens, 300);
        expect(allUsages[1].attemptNumber, 2);
        expect(allUsages[1].isActive, isTrue); // current
        expect(allUsages[1].totalTokens, 360);

        // Verify getMessages loads only the active attempt
        messages = await repo.getMessages(conv.id);
        expect(messages[1].tokenUsage!.attemptNumber, 2);
        expect(messages[1].tokenUsage!.totalTokens, 360);

        // Verify summary distinguishes active vs cumulative totals
        summary = await repo.getConversationTokenSummary(conv.id);
        expect(summary.activePromptTokens, 110);
        expect(summary.activeCompletionTokens, 250);
        expect(summary.activeTotalTokens, 360);
        // Cumulative must include BOTH attempt 1 (300) and attempt 2 (360) = 660!
        expect(summary.cumulativeTotalTokens, 660);
        expect(summary.activeUsageCount, 1);
        expect(summary.totalAttemptsCount, 2);

        await databaseService.close();
      },
    );
  });
}
