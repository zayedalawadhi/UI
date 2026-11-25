import 'package:ai_core/app_providers.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/providers/conversation_providers.dart';
import 'package:ai_core/repositories/conversation_repository.dart';
import 'package:ai_core/services/database_service.dart';
import 'package:ai_core/services/gemini_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class MockGeminiService extends Fake implements GeminiService {
  MockGeminiService({
    this.response = 'Mock Gemini Response',
    this.throwException,
  });

  final String response;
  final Exception? throwException;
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
    if (throwException != null) {
      throw throwException!;
    }
    return response;
  }
}

void main() {
  sqfliteFfiInit();

  group('ChatNotifier (Phase 2 Persistence)', () {
    late DatabaseService dbService;
    late ConversationRepository repository;
    late ProviderContainer container;

    setUp(() {
      dbService = DatabaseService(
        databaseFactory: databaseFactoryFfi,
        customDbPath: inMemoryDatabasePath,
      );
      repository = ConversationRepository(databaseService: dbService);
    });

    tearDown(() async {
      container.dispose();
      await dbService.close();
    });

    test(
      'automatically creates conversation and persists user and model messages',
      () async {
        final mockGemini = MockGeminiService(
          response: 'Artificial intelligence reply',
        );
        container = ProviderContainer(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            geminiServiceProvider.overrideWithValue(mockGemini),
          ],
        );

        final notifier = container.read(chatNotifierProvider.notifier);
        expect(container.read(chatNotifierProvider).conversationId, isNull);

        await notifier.sendMessage('What is Flutter?');

        final chatState = container.read(chatNotifierProvider);
        expect(chatState.conversationId, isNotNull);
        expect(chatState.messages.length, 2);
        expect(chatState.messages[0].text, 'What is Flutter?');
        expect(chatState.messages[0].isUser, isTrue);
        expect(chatState.messages[1].text, 'Artificial intelligence reply');
        expect(chatState.messages[1].isUser, isFalse);

        // Verify persistence in SQLite
        final dbMessages = await repository.getMessages(
          chatState.conversationId!,
        );
        expect(dbMessages.length, 2);
        expect(dbMessages[0].text, 'What is Flutter?');
        expect(dbMessages[1].text, 'Artificial intelligence reply');

        // Verify conversation record exists with auto title
        final conv = await repository.getConversationById(
          chatState.conversationId!,
        );
        expect(conv, isNotNull);
        expect(conv!.title, 'What is Flutter?');
      },
    );

    test('preserves user message in SQLite if Gemini call fails', () async {
      final mockGemini = MockGeminiService(
        throwException: const GeminiNetworkException('Connection timed out'),
      );
      container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
          geminiServiceProvider.overrideWithValue(mockGemini),
        ],
      );

      final notifier = container.read(chatNotifierProvider.notifier);
      await notifier.sendMessage('Hello despite failure');

      final chatState = container.read(chatNotifierProvider);
      expect(chatState.errorMessage, contains('Connection timed out'));
      expect(chatState.messages.length, 1);
      expect(chatState.messages.first.text, 'Hello despite failure');

      // Verify user message was persisted in database
      final dbMessages = await repository.getMessages(
        chatState.conversationId!,
      );
      expect(dbMessages.length, 1);
      expect(dbMessages.first.text, 'Hello despite failure');
    });

    test('loadConversation restores persisted messages from SQLite', () async {
      final conv = await repository.createConversation(title: 'Restored Chat');
      await repository.saveMessage(
        ChatMessage(
          id: 'user-1',
          conversationId: conv.id,
          text: 'Saved user message',
          isUser: true,
          timestamp: DateTime.utc(2026, 1, 1, 12, 0),
        ),
      );
      await repository.saveMessage(
        ChatMessage(
          id: 'model-1',
          conversationId: conv.id,
          text: 'Saved model answer',
          isUser: false,
          timestamp: DateTime.utc(2026, 1, 1, 12, 1),
        ),
      );

      final mockGemini = MockGeminiService();
      container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
          geminiServiceProvider.overrideWithValue(mockGemini),
        ],
      );

      final notifier = container.read(chatNotifierProvider.notifier);
      await notifier.loadConversation(conv.id);

      final state = container.read(chatNotifierProvider);
      expect(state.conversationId, conv.id);
      expect(state.messages.length, 2);
      expect(state.messages[0].text, 'Saved user message');
      expect(state.messages[1].text, 'Saved model answer');
    });

    test(
      'ignores rapid duplicate submissions while request is in flight',
      () async {
        final mockGemini = MockGeminiService(response: 'Delayed reply');
        container = ProviderContainer(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            geminiServiceProvider.overrideWithValue(mockGemini),
          ],
        );

        final notifier = container.read(chatNotifierProvider.notifier);

        // Trigger first message
        final future1 = notifier.sendMessage('First call');
        // Attempt immediate duplicate send while isLoading is true
        final future2 = notifier.sendMessage('Second call while busy');

        await Future.wait([future1, future2]);

        // Only one Gemini request was dispatched
        expect(mockGemini.sentHistories.length, 1);
      },
    );
  });
}
