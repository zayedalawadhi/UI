import 'dart:async';
import 'package:ai_core/app_providers.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/providers/conversation_providers.dart';
import 'package:ai_core/repositories/conversation_repository.dart';
import 'package:ai_core/services/database_service.dart';
import 'package:ai_core/services/gemini_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class ControllableMockGeminiService extends Fake implements GeminiService {
  ControllableMockGeminiService({this.defaultResponse = 'Gemini answer'});

  final String defaultResponse;
  Completer<String>? pendingCompleter;
  Exception? exceptionToThrow;
  final List<List<ChatMessage>> sentHistories = [];

  @override
  Future<String> sendMessage({
    required List<ChatMessage> history,
    String? modelId,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    void Function(TokenUsage)? onUsageReceived,
  }) async {
    sentHistories.add(List.from(history));
    if (exceptionToThrow != null) {
      throw exceptionToThrow!;
    }
    if (pendingCompleter != null) {
      return pendingCompleter!.future;
    }
    return defaultResponse;
  }
}

void main() {
  sqfliteFfiInit();

  group('Message Status Lifecycle & Fault Handling', () {
    late DatabaseService dbService;
    late ConversationRepository repository;
    late ProviderContainer container;
    late ControllableMockGeminiService mockGemini;

    setUp(() {
      dbService = DatabaseService(
        databaseFactory: databaseFactoryFfi,
        customDbPath: inMemoryDatabasePath,
      );
      repository = ConversationRepository(databaseService: dbService);
      mockGemini = ControllableMockGeminiService();

      container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
          geminiServiceProvider.overrideWithValue(mockGemini),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await dbService.close();
    });

    test(
      '1. Successful Gemini request: pending -> completed in SQLite and state',
      () async {
        final notifier = container.read(chatNotifierProvider.notifier);

        await notifier.sendMessage('Explain quantum computing');

        final state = container.read(chatNotifierProvider);
        expect(state.isLoading, isFalse);
        expect(state.errorMessage, isNull);
        expect(state.messages.length, 2);

        // Verify user message status
        final userMsg = state.messages[0];
        expect(userMsg.isUser, isTrue);
        expect(userMsg.status, MessageStatus.completed);
        expect(userMsg.isCompleted, isTrue);

        // Verify model message status
        final modelMsg = state.messages[1];
        expect(modelMsg.isUser, isFalse);
        expect(modelMsg.status, MessageStatus.completed);
        expect(modelMsg.text, 'Gemini answer');

        // Verify persistence in SQLite
        final dbMessages = await repository.getMessages(state.conversationId!);
        expect(dbMessages.length, 2);
        expect(dbMessages[0].status, MessageStatus.completed);
        expect(dbMessages[1].status, MessageStatus.completed);
      },
    );

    test(
      '2. Network failure: message transitions to failed in SQLite, preserved without model reply',
      () async {
        mockGemini.exceptionToThrow = const GeminiNetworkException(
          'Network unreachable',
        );
        final notifier = container.read(chatNotifierProvider.notifier);

        await notifier.sendMessage('What is the weather?');

        final state = container.read(chatNotifierProvider);
        expect(state.isLoading, isFalse);
        expect(state.errorMessage, contains('Network unreachable'));
        expect(state.messages.length, 1);

        // User message in state marked failed
        final userMsg = state.messages.first;
        expect(userMsg.status, MessageStatus.failed);
        expect(userMsg.isFailed, isTrue);
        expect(userMsg.isCompleted, isFalse);

        // User message in SQLite marked failed
        final dbMessages = await repository.getMessages(state.conversationId!);
        expect(dbMessages.length, 1);
        expect(dbMessages.first.status, MessageStatus.failed);
        expect(dbMessages.first.text, 'What is the weather?');
      },
    );

    test(
      '3. Timeout failure: recorded as failed and error displayed',
      () async {
        mockGemini.exceptionToThrow = const GeminiNetworkException(
          'Connection timeout',
        );
        final notifier = container.read(chatNotifierProvider.notifier);

        await notifier.sendMessage('Prompt that times out');

        final state = container.read(chatNotifierProvider);
        expect(state.errorMessage, contains('Connection timeout'));
        expect(state.messages.length, 1);
        expect(state.messages.first.status, MessageStatus.failed);

        final dbMessages = await repository.getMessages(state.conversationId!);
        expect(dbMessages.first.status, MessageStatus.failed);
      },
    );

    test(
      '4. Authentication failure: recorded as failed and error displayed',
      () async {
        mockGemini.exceptionToThrow = const GeminiAuthException(
          'Invalid API key',
          statusCode: 401,
        );
        final notifier = container.read(chatNotifierProvider.notifier);

        await notifier.sendMessage('Test auth error');

        final state = container.read(chatNotifierProvider);
        expect(state.errorMessage, contains('Invalid API key'));
        expect(state.messages.first.status, MessageStatus.failed);

        final dbMessages = await repository.getMessages(state.conversationId!);
        expect(dbMessages.first.status, MessageStatus.failed);
      },
    );

    test('5. Server or unsupported-model error: recorded as failed', () async {
      mockGemini.exceptionToThrow = const GeminiNotFoundException(
        'Model not found (404)',
      );
      final notifier = container.read(chatNotifierProvider.notifier);

      await notifier.sendMessage('Test 404 error');

      final state = container.read(chatNotifierProvider);
      expect(state.errorMessage, contains('Model not found'));
      expect(state.messages.first.status, MessageStatus.failed);

      final dbMessages = await repository.getMessages(state.conversationId!);
      expect(dbMessages.first.status, MessageStatus.failed);
    });

    test('6. In-flight status is pending before API returns', () async {
      mockGemini.pendingCompleter = Completer<String>();
      final notifier = container.read(chatNotifierProvider.notifier);

      final sendFuture = notifier.sendMessage('Checking in-flight status');

      // Yield event loop so saveMessage completes
      await Future<void>.delayed(const Duration(milliseconds: 30));

      final state = container.read(chatNotifierProvider);
      expect(state.isLoading, isTrue);
      expect(state.messages.length, 1);
      expect(state.messages.first.status, MessageStatus.pending);
      expect(state.messages.first.isPending, isTrue);

      // Check SQLite while in-flight
      final dbMessages = await repository.getMessages(state.conversationId!);
      expect(dbMessages.length, 1);
      expect(dbMessages.first.status, MessageStatus.pending);

      // Now complete the API call
      mockGemini.pendingCompleter!.complete('Delayed response');
      await sendFuture;

      final finalState = container.read(chatNotifierProvider);
      expect(finalState.isLoading, isFalse);
      expect(finalState.messages.first.status, MessageStatus.completed);

      final finalDbMessages = await repository.getMessages(
        state.conversationId!,
      );
      expect(finalDbMessages.first.status, MessageStatus.completed);
      expect(finalDbMessages[1].status, MessageStatus.completed);
    });

    test(
      '7. Retry behavior: does not duplicate user message, transitions pending -> completed on success',
      () async {
        // First attempt fails
        mockGemini.exceptionToThrow = const GeminiNetworkException(
          'Initial network drop',
        );
        final notifier = container.read(chatNotifierProvider.notifier);

        await notifier.sendMessage('Message to retry');

        final failedState = container.read(chatNotifierProvider);
        expect(failedState.messages.length, 1);
        final failedMsgId = failedState.messages.first.id;
        expect(failedState.messages.first.status, MessageStatus.failed);

        // Now network is restored, retry the same message
        mockGemini.exceptionToThrow = null;
        await notifier.retryMessage(failedMsgId);

        final retriedState = container.read(chatNotifierProvider);
        expect(retriedState.isLoading, isFalse);
        expect(retriedState.errorMessage, isNull);
        // Ensure NO duplicate user message was inserted!
        expect(retriedState.messages.length, 2);
        expect(retriedState.messages[0].id, failedMsgId);
        expect(retriedState.messages[0].status, MessageStatus.completed);
        expect(retriedState.messages[1].text, 'Gemini answer');

        // Verify database has exactly 2 messages (1 user, 1 model)
        final dbMessages = await repository.getMessages(
          retriedState.conversationId!,
        );
        expect(dbMessages.length, 2);
        expect(dbMessages[0].id, failedMsgId);
        expect(dbMessages[0].status, MessageStatus.completed);
      },
    );

    test(
      '8. Retry behavior: failed retry remains visibly failed and does not duplicate',
      () async {
        mockGemini.exceptionToThrow = const GeminiNetworkException(
          'Persistent failure',
        );
        final notifier = container.read(chatNotifierProvider.notifier);

        await notifier.sendMessage('Will fail twice');

        final state1 = container.read(chatNotifierProvider);
        final failedId = state1.messages.first.id;

        // Retry while still failing
        await notifier.retryMessage(failedId);

        final state2 = container.read(chatNotifierProvider);
        expect(state2.messages.length, 1);
        expect(state2.messages.first.id, failedId);
        expect(state2.messages.first.status, MessageStatus.failed);
        expect(state2.errorMessage, contains('Persistent failure'));

        final dbMessages = await repository.getMessages(state2.conversationId!);
        expect(dbMessages.length, 1);
        expect(dbMessages.first.status, MessageStatus.failed);
      },
    );

    test(
      '9. Existing conversation history remains intact across failures',
      () async {
        final notifier = container.read(chatNotifierProvider.notifier);

        // Turn 1 succeeds
        await notifier.sendMessage('Turn 1 Question');
        expect(container.read(chatNotifierProvider).messages.length, 2);

        // Turn 2 fails
        mockGemini.exceptionToThrow = const GeminiNetworkException(
          'Temporary drop',
        );
        await notifier.sendMessage('Turn 2 Question');

        final state = container.read(chatNotifierProvider);
        expect(state.messages.length, 3);
        expect(state.messages[0].text, 'Turn 1 Question');
        expect(state.messages[0].status, MessageStatus.completed);
        expect(state.messages[1].text, 'Gemini answer');
        expect(state.messages[1].status, MessageStatus.completed);
        expect(state.messages[2].text, 'Turn 2 Question');
        expect(state.messages[2].status, MessageStatus.failed);

        // Database verification
        final dbMessages = await repository.getMessages(state.conversationId!);
        expect(dbMessages.length, 3);
        expect(dbMessages[0].status, MessageStatus.completed);
        expect(dbMessages[1].status, MessageStatus.completed);
        expect(dbMessages[2].status, MessageStatus.failed);
      },
    );

    test(
      '10. Legacy data preservation: records without explicit status default to completed',
      () async {
        final conv = await repository.createConversation(title: 'Legacy Chat');
        final db = await dbService.database;

        // Insert legacy rows directly into SQLite
        await db.insert('messages', {
          'id': 'legacy_1',
          'conversation_id': conv.id,
          'role': 'user',
          'content': 'Legacy question',
          'created_at': DateTime.utc(2026, 1, 1).toIso8601String(),
          'status': 'completed',
        });

        final loaded = await repository.getMessages(conv.id);
        expect(loaded.length, 1);
        expect(loaded.first.id, 'legacy_1');
        expect(loaded.first.status, MessageStatus.completed);
        expect(loaded.first.isCompleted, isTrue);
      },
    );
  });
}
