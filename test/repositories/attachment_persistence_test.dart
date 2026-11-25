import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ai_core/models/chat_attachment.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/repositories/conversation_repository.dart';
import 'package:ai_core/services/database_service.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('Attachment Persistence & SQLite Migration v3', () {
    late DatabaseService databaseService;
    late ConversationRepository repository;
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp(
        'attachment_persistence_test_',
      );
      final dbPath = '${tempDir.path}/test_app.db';

      databaseService = DatabaseService(
        customDbPath: dbPath,
        databaseFactory: databaseFactoryFfi,
      );
      repository = ConversationRepository(databaseService: databaseService);
    });

    tearDown(() async {
      final db = await databaseService.database;
      await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'persists message attachments and loads them with conversation messages',
      () async {
        final conv = await repository.createConversation(
          title: 'Multimodal Attachment Chat',
        );

        final dummyImage = File('${tempDir.path}/photo.png');
        await dummyImage.writeAsBytes([
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
        ]);

        final dummyDoc = File('${tempDir.path}/notes.txt');
        await dummyDoc.writeAsString('Test document content');

        final att1 = ChatAttachment(
          id: 'att-image-1',
          fileName: 'photo.png',
          mimeType: 'image/png',
          fileSize: 8,
          localPath: dummyImage.path,
        );

        final att2 = ChatAttachment(
          id: 'att-doc-2',
          fileName: 'notes.txt',
          mimeType: 'text/plain',
          fileSize: 21,
          localPath: dummyDoc.path,
        );

        final message = ChatMessage(
          id: 'msg-with-attachments',
          conversationId: conv.id,
          text: 'Look at these files!',
          isUser: true,
          timestamp: DateTime.now().toUtc(),
          attachments: [att1, att2],
        );

        await repository.saveMessage(message);

        final messages = await repository.getMessages(conv.id);
        expect(messages.length, 1);
        final retrievedMsg = messages.first;
        expect(retrievedMsg.text, 'Look at these files!');
        expect(retrievedMsg.attachments.length, 2);

        final retrievedAtt1 = retrievedMsg.attachments.firstWhere(
          (a) => a.id == 'att-image-1',
        );
        expect(retrievedAtt1.fileName, 'photo.png');
        expect(retrievedAtt1.mimeType, 'image/png');
        expect(retrievedAtt1.fileSize, 8);
        expect(retrievedAtt1.isImage, isTrue);

        final retrievedAtt2 = retrievedMsg.attachments.firstWhere(
          (a) => a.id == 'att-doc-2',
        );
        expect(retrievedAtt2.fileName, 'notes.txt');
        expect(retrievedAtt2.mimeType, 'text/plain');
        expect(retrievedAtt2.isPdf, isFalse);
      },
    );

    test(
      'foreign key CASCADE deletes attachments when parent conversation is deleted',
      () async {
        final conv = await repository.createConversation(
          title: 'Cascade Test Chat',
        );

        final dummyFile = File('${tempDir.path}/cascade_file.png');
        await dummyFile.writeAsBytes([0x89, 0x50, 0x4E, 0x47]);

        final att = ChatAttachment(
          id: 'cascade-att-1',
          fileName: 'cascade_file.png',
          mimeType: 'image/png',
          fileSize: 4,
          localPath: dummyFile.path,
        );

        final message = ChatMessage(
          id: 'cascade-msg-1',
          conversationId: conv.id,
          text: 'Testing cascade',
          isUser: true,
          timestamp: DateTime.now().toUtc(),
          attachments: [att],
        );

        await repository.saveMessage(message);

        final db = await databaseService.database;
        final beforeRows = await db.query(
          'message_attachments',
          where: 'id = ?',
          whereArgs: ['cascade-att-1'],
        );
        expect(beforeRows.length, 1);

        // Delete the conversation
        await repository.deleteConversation(conv.id);

        final afterRows = await db.query(
          'message_attachments',
          where: 'id = ?',
          whereArgs: ['cascade-att-1'],
        );
        expect(afterRows.isEmpty, isTrue);
      },
    );

    test(
      'migration from v2 to v3 adds message_attachments table seamlessly',
      () async {
        final factory = databaseFactoryFfi;
        final migrationDbPath = '${tempDir.path}/migration_test.db';

        // 1. Setup a v2 database
        var db = await factory.openDatabase(
          migrationDbPath,
          options: OpenDatabaseOptions(
            version: 2,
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
                status TEXT NOT NULL
              );
            ''');
            },
          ),
        );

        await db.insert('conversations', {
          'id': 'v2_conv',
          'title': 'v2 Conversation',
          'provider_id': 'gemini',
          'model_id': 'gemini-3.8-flash',
          'created_at': DateTime.now().toIso8601String(),
          'updated_at': DateTime.now().toIso8601String(),
        });
        await db.close();

        // 2. Open via DatabaseService which targets schemaVersion 3
        final upgradedService = DatabaseService(
          customDbPath: migrationDbPath,
          databaseFactory: factory,
        );
        final upgradedDb = await upgradedService.database;

        // Verify message_attachments exists
        final tableCheck = await upgradedDb.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name='message_attachments';",
        );
        expect(tableCheck.isNotEmpty, isTrue);

        // Verify existing data remains
        final convRows = await upgradedDb.query('conversations');
        expect(convRows.length, 1);
        expect(convRows.first['id'], 'v2_conv');

        await upgradedDb.close();
      },
    );

    test(
      'getAllReferencedAttachmentPaths retrieves all active paths across messages',
      () async {
        final conv = await repository.createConversation(
          title: 'Active paths test',
        );
        final dummy = File('${tempDir.path}/ref_test.png');
        await dummy.writeAsBytes([0x89, 0x50, 0x4E, 0x47]);

        final att = ChatAttachment(
          id: 'ref-1',
          fileName: 'ref_test.png',
          mimeType: 'image/png',
          fileSize: 4,
          localPath: dummy.path,
        );

        final msg = ChatMessage(
          id: 'ref-msg',
          conversationId: conv.id,
          text: 'hello',
          isUser: true,
          timestamp: DateTime.now().toUtc(),
          attachments: [att],
        );

        await repository.saveMessage(msg);

        final activePaths = await repository.getAllReferencedAttachmentPaths();
        expect(activePaths.contains(dummy.path), isTrue);
      },
    );
  });
}
