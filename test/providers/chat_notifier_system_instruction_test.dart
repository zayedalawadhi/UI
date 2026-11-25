import 'package:ai_core/app_providers.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/providers/conversation_providers.dart';
import 'package:ai_core/repositories/conversation_repository.dart';
import 'package:ai_core/repositories/preset_repository.dart';
import 'package:ai_core/services/database_service.dart';
import 'package:ai_core/services/gemini_service.dart';
import 'package:ai_core/services/openai_service.dart';
import 'package:ai_core/services/openrouter_service.dart';
import 'package:ai_core/services/provider_registry.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class DummyOpenAiService extends Fake implements OpenAiService {}

class DummyOpenRouterService extends Fake implements OpenRouterService {}

class CapturingMockGeminiService extends Fake implements GeminiService {
  CapturingMockGeminiService({this.response = 'Assistant reply'});

  final String response;
  final List<String?> capturedSystemInstructions = [];
  final List<List<ChatMessage>> capturedHistories = [];

  @override
  String get id => 'gemini';

  @override
  String get displayName => 'Google Gemini';

  @override
  String get defaultModelId => 'gemini-3.8-flash';

  @override
  List<String> get supportedModelIds => ['gemini-3.8-flash'];

  @override
  Future<bool> isConfigured() async => true;

  @override
  Stream<String> sendMessageStream({
    required List<ChatMessage> history,
    String? modelId,
    CancelToken? cancelToken,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    void Function(TokenUsage)? onUsageReceived,
  }) async* {
    capturedHistories.add(List.from(history));
    capturedSystemInstructions.add(systemInstruction);
    yield response;
  }

  @override
  Future<String> sendMessage({
    required List<ChatMessage> history,
    String? modelId,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    void Function(TokenUsage)? onUsageReceived,
  }) async {
    capturedHistories.add(List.from(history));
    capturedSystemInstructions.add(systemInstruction);
    return response;
  }
}

void main() {
  sqfliteFfiInit();

  group('ChatNotifier System Instructions & Presets', () {
    late DatabaseService dbService;
    late ConversationRepository convRepo;
    late PresetRepository presetRepo;
    late CapturingMockGeminiService mockGemini;
    late ProviderContainer container;

    setUp(() {
      dbService = DatabaseService(
        databaseFactory: databaseFactoryFfi,
        customDbPath: inMemoryDatabasePath,
      );
      convRepo = ConversationRepository(databaseService: dbService);
      presetRepo = PresetRepository(databaseService: dbService);
      mockGemini = CapturingMockGeminiService();

      container = ProviderContainer(
        overrides: [
          databaseServiceProvider.overrideWithValue(dbService),
          conversationRepositoryProvider.overrideWithValue(convRepo),
          presetRepositoryProvider.overrideWithValue(presetRepo),
          geminiServiceProvider.overrideWithValue(mockGemini),
          aiProviderRegistryProvider.overrideWithValue(
            AiProviderRegistry(
              geminiService: mockGemini,
              openAiService: DummyOpenAiService(),
              openRouterService: DummyOpenRouterService(),
            ),
          ),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await dbService.close();
    });

    test('initial chat state has null systemInstruction and presetId', () {
      final state = container.read(chatNotifierProvider);
      expect(state.systemInstruction, isNull);
      expect(state.presetId, isNull);
    });

    test(
      'updateConversationInstruction updates state and persists if conversation exists',
      () async {
        final conv = await convRepo.createConversation(title: 'Chat 1');
        await container
            .read(chatNotifierProvider.notifier)
            .loadConversation(conv.id);

        await container
            .read(chatNotifierProvider.notifier)
            .updateConversationInstruction(
              systemInstruction: 'Respond like Yoda',
              presetId: 'general_assistant',
            );

        final state = container.read(chatNotifierProvider);
        expect(state.systemInstruction, 'Respond like Yoda');
        expect(state.presetId, 'general_assistant');

        // Verify persisted to SQLite
        final persisted = await convRepo.getConversationById(conv.id);
        expect(persisted!.systemInstruction, 'Respond like Yoda');
        expect(persisted.presetId, 'general_assistant');
      },
    );

    test(
      'sendMessage passes composed system instruction to provider',
      () async {
        final notifier = container.read(chatNotifierProvider.notifier);

        await notifier.updateConversationInstruction(
          systemInstruction: 'Keep responses under 20 words.',
          presetId: 'general_assistant',
        );

        await notifier.sendMessage('Hello');

        expect(mockGemini.capturedSystemInstructions, isNotEmpty);
        final sentInstruction = mockGemini.capturedSystemInstructions.first;

        expect(sentInstruction, isNotNull);
        expect(
          sentInstruction,
          contains('helpful, respectful, and honest assistant'),
        );
        expect(
          sentInstruction,
          contains('Additional Guidelines:\nKeep responses under 20 words.'),
        );
      },
    );

    test(
      'newConversation resets instruction, loadConversation restores instruction',
      () async {
        final conv = await convRepo.createConversation(
          title: 'Custom Persona Chat',
          systemInstruction: 'Only code in Rust',
          presetId: 'programming_expert',
        );

        final notifier = container.read(chatNotifierProvider.notifier);
        await notifier.loadConversation(conv.id);

        var state = container.read(chatNotifierProvider);
        expect(state.conversationId, conv.id);
        expect(state.systemInstruction, 'Only code in Rust');
        expect(state.presetId, 'programming_expert');

        // Reset to new conversation
        notifier.newConversation();
        state = container.read(chatNotifierProvider);
        expect(state.conversationId, isNull);
        expect(state.systemInstruction, isNull);
        expect(state.presetId, isNull);
      },
    );

    test(
      'retryMessage reconstructs the correct instruction for that conversation',
      () async {
        final conv = await convRepo.createConversation(
          title: 'Retry Chat',
          systemInstruction: 'Analyze data carefully',
          presetId: 'research_analyst',
        );

        final failedUserMsg = ChatMessage(
          id: 'msg_fail_1',
          conversationId: conv.id,
          text: 'Analyze 2026 data',
          isUser: true,
          timestamp: DateTime.now().toUtc(),
          status: MessageStatus.failed,
        );
        await convRepo.saveMessage(failedUserMsg);

        final notifier = container.read(chatNotifierProvider.notifier);
        await notifier.loadConversation(conv.id);

        await notifier.retryMessage('msg_fail_1');

        expect(mockGemini.capturedSystemInstructions, isNotEmpty);
        final sentInstruction = mockGemini.capturedSystemInstructions.last;
        expect(sentInstruction, contains('meticulous research analyst'));
        expect(
          sentInstruction,
          contains('Additional Guidelines:\nAnalyze data carefully'),
        );
      },
    );
  });
}
