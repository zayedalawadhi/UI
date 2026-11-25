import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/repositories/conversation_repository.dart';
import 'package:ai_core/services/database_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  group('Streaming Persistence Tests', () {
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

    test(
      'persists completed assistant message after streaming completes',
      () async {
        final conv = await repository.createConversation(
          id: 'conv-stream-1',
          title: 'Streaming Test',
        );

        final userMsg = ChatMessage(
          id: 'msg-u-1',
          conversationId: conv.id,
          text: 'Hello AI',
          isUser: true,
          timestamp: DateTime.now().toUtc(),
          status: MessageStatus.completed,
        );
        await repository.saveMessage(userMsg);

        // Assistant message saved upon final stream completion
        final assistantMsg = ChatMessage(
          id: 'msg-a-1',
          conversationId: conv.id,
          text:
              'This is the complete streamed response generated token by token.',
          isUser: false,
          timestamp: DateTime.now().toUtc(),
          status: MessageStatus.completed,
        );
        await repository.saveMessage(assistantMsg);

        final loaded = await repository.getMessages(conv.id);
        expect(loaded.length, 2);
        expect(loaded.first.isUser, isTrue);
        expect(loaded.last.isUser, isFalse);
        expect(
          loaded.last.text,
          'This is the complete streamed response generated token by token.',
        );
        expect(loaded.last.status, MessageStatus.completed);
      },
    );

    test(
      'persists partial assistant message with completed status on user cancellation',
      () async {
        final conv = await repository.createConversation(
          id: 'conv-stream-cancel',
          title: 'Cancellation Test',
        );

        final userMsg = ChatMessage(
          id: 'msg-u-2',
          conversationId: conv.id,
          text: 'Tell me a long story',
          isUser: true,
          timestamp: DateTime.now().toUtc(),
          status: MessageStatus.completed,
        );
        await repository.saveMessage(userMsg);

        // User stopped generation midway; partial text is persisted as completed
        final cancelledAssistantMsg = ChatMessage(
          id: 'msg-a-2',
          conversationId: conv.id,
          text: 'Once upon a time in a far away kingdom, there lived a...',
          isUser: false,
          timestamp: DateTime.now().toUtc(),
          status: MessageStatus.completed,
        );
        await repository.saveMessage(cancelledAssistantMsg);

        final loaded = await repository.getMessages(conv.id);
        expect(loaded.length, 2);
        expect(
          loaded.last.text,
          'Once upon a time in a far away kingdom, there lived a...',
        );
        expect(loaded.last.status, MessageStatus.completed);
      },
    );

    test(
      'persists partial assistant message with error status on stream failure',
      () async {
        final conv = await repository.createConversation(
          id: 'conv-stream-error',
          title: 'Error Test',
        );

        final userMsg = ChatMessage(
          id: 'msg-u-3',
          conversationId: conv.id,
          text: 'Calculate primes',
          isUser: true,
          timestamp: DateTime.now().toUtc(),
          status: MessageStatus.completed,
        );
        await repository.saveMessage(userMsg);

        // Stream broke midway due to network or server error; partial text is preserved as error
        final failedAssistantMsg = ChatMessage(
          id: 'msg-a-3',
          conversationId: conv.id,
          text: 'Calculating prime numbers: 2, 3, 5, 7, 11...',
          isUser: false,
          timestamp: DateTime.now().toUtc(),
          status: MessageStatus.error,
        );
        await repository.saveMessage(failedAssistantMsg);

        final loaded = await repository.getMessages(conv.id);
        expect(loaded.length, 2);
        expect(
          loaded.last.text,
          'Calculating prime numbers: 2, 3, 5, 7, 11...',
        );
        expect(loaded.last.status, MessageStatus.error);
        expect(loaded.last.isFailed, isTrue);
      },
    );
  });
}
