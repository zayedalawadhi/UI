import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/repositories/conversation_repository.dart';
import 'package:ai_core/services/database_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  group('ConversationRepository', () {
    late DatabaseService dbService;
    late ConversationRepository repository;

    setUp(() {
      dbService = DatabaseService(
        databaseFactory: databaseFactoryFfi,
        customDbPath: inMemoryDatabasePath,
      );
      repository = ConversationRepository(databaseService: dbService);
    });

    tearDown(() async {
      await dbService.close();
    });

    test('creates and retrieves a new conversation', () async {
      final conv = await repository.createConversation(
        title: 'Flutter Architecture',
      );

      expect(conv.id, isNotEmpty);
      expect(conv.title, 'Flutter Architecture');
      expect(conv.providerId, 'gemini');
      expect(conv.modelId, 'gemini-3.8-flash');

      final fetched = await repository.getConversationById(conv.id);
      expect(fetched, isNotNull);
      expect(fetched!.title, 'Flutter Architecture');
    });

    test('persists messages and retrieves in chronological order', () async {
      final conv = await repository.createConversation(title: 'Chat 1');

      final time1 = DateTime.utc(2026, 1, 1, 10, 0, 0);
      final time2 = DateTime.utc(2026, 1, 1, 10, 0, 5);

      final msg1 = ChatMessage(
        id: 'msg-1',
        conversationId: conv.id,
        text: 'Hello Gemini',
        isUser: true,
        timestamp: time1,
      );

      final msg2 = ChatMessage(
        id: 'msg-2',
        conversationId: conv.id,
        text: 'Hello human',
        isUser: false,
        timestamp: time2,
      );

      // Save msg2 before msg1 to verify retrieval orders by created_at ASC
      await repository.saveMessage(msg2);
      await repository.saveMessage(msg1);

      final messages = await repository.getMessages(conv.id);
      expect(messages.length, 2);
      expect(messages[0].id, 'msg-1');
      expect(messages[0].text, 'Hello Gemini');
      expect(messages[1].id, 'msg-2');
      expect(messages[1].text, 'Hello human');
    });

    test('updateMessageStatus updates status column in SQLite', () async {
      final conv = await repository.createConversation(title: 'Status Test');
      final msg = ChatMessage(
        id: 'msg-status-1',
        conversationId: conv.id,
        text: 'Checking status update',
        isUser: true,
        timestamp: DateTime.now().toUtc(),
        status: MessageStatus.pending,
      );
      await repository.saveMessage(msg);

      var fetched = await repository.getMessages(conv.id);
      expect(fetched.first.status, MessageStatus.pending);

      await repository.updateMessageStatus(
        'msg-status-1',
        MessageStatus.completed,
      );
      fetched = await repository.getMessages(conv.id);
      expect(fetched.first.status, MessageStatus.completed);

      await repository.updateMessageStatus(
        'msg-status-1',
        MessageStatus.failed,
      );
      fetched = await repository.getMessages(conv.id);
      expect(fetched.first.status, MessageStatus.failed);
    });

    test('enforces isolation between two independent conversations', () async {
      final convA = await repository.createConversation(title: 'Topic A');
      final convB = await repository.createConversation(title: 'Topic B');

      await repository.saveMessage(
        ChatMessage(
          id: 'msg-a',
          conversationId: convA.id,
          text: 'Exclusive to A',
          isUser: true,
          timestamp: DateTime.now().toUtc(),
        ),
      );

      await repository.saveMessage(
        ChatMessage(
          id: 'msg-b',
          conversationId: convB.id,
          text: 'Exclusive to B',
          isUser: true,
          timestamp: DateTime.now().toUtc(),
        ),
      );

      final messagesA = await repository.getMessages(convA.id);
      final messagesB = await repository.getMessages(convB.id);

      expect(messagesA.length, 1);
      expect(messagesA.first.text, 'Exclusive to A');

      expect(messagesB.length, 1);
      expect(messagesB.first.text, 'Exclusive to B');
    });

    test('renames a conversation successfully', () async {
      final conv = await repository.createConversation(title: 'Initial Title');
      await repository.renameConversation(conv.id, 'Updated Title');

      final fetched = await repository.getConversationById(conv.id);
      expect(fetched!.title, 'Updated Title');
    });

    test('deleting a conversation cascade-deletes all its messages', () async {
      final conv = await repository.createConversation(title: 'To Delete');
      await repository.saveMessage(
        ChatMessage(
          id: 'msg-del',
          conversationId: conv.id,
          text: 'Will be deleted',
          isUser: true,
          timestamp: DateTime.now().toUtc(),
        ),
      );

      expect((await repository.getMessages(conv.id)).length, 1);

      await repository.deleteConversation(conv.id);

      expect(await repository.getConversationById(conv.id), isNull);
      expect((await repository.getMessages(conv.id)).isEmpty, isTrue);
    });

    test(
      'getConversations orders by updated_at DESC and includes preview',
      () async {
        final conv1 = await repository.createConversation(title: 'First Chat');
        await Future.delayed(const Duration(milliseconds: 10));
        final conv2 = await repository.createConversation(title: 'Second Chat');

        // Add a message to conv1 to bump its updated_at
        await repository.saveMessage(
          ChatMessage(
            id: 'msg-recent',
            conversationId: conv1.id,
            text: 'Most recent activity here',
            isUser: true,
            timestamp: DateTime.now().toUtc().add(const Duration(minutes: 5)),
          ),
        );

        final list = await repository.getConversations();
        expect(list.first.id, conv1.id);
        expect(list.first.lastMessagePreview, 'Most recent activity here');
        expect(list[1].id, conv2.id);
      },
    );

    test(
      'throws StateError when saving message to nonexistent conversation',
      () async {
        final orphanMsg = ChatMessage(
          id: 'orphan-1',
          conversationId: 'ghost-conversation',
          text: 'Nowhere to go',
          isUser: true,
          timestamp: DateTime.now().toUtc(),
        );

        expect(
          () => repository.saveMessage(orphanMsg),
          throwsA(isA<StateError>()),
        );
      },
    );

    test('generates useful default titles from first message', () {
      expect(
        repository.generateTitleFromMessage(
          'How do I write unit tests in Flutter?',
        ),
        'How do I write unit tests in...',
      );

      expect(
        repository.generateTitleFromMessage('   Short   message  \n  here  '),
        'Short message here',
      );

      expect(
        repository.generateTitleFromMessage(
          'مرحبا، كيف يمكنك مساعدتي في تطوير تطبيقات فلاتر؟',
        ),
        'مرحبا، كيف يمكنك مساعدتي في تطوير...',
      );

      expect(repository.generateTitleFromMessage('   '), 'New Chat');
    });
  });
}
