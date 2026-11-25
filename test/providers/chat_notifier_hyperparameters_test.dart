import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ai_core/app_providers.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/providers/conversation_providers.dart';
import 'package:ai_core/repositories/conversation_repository.dart';
import 'package:ai_core/services/database_service.dart';
import 'package:ai_core/services/gemini_service.dart';

class CapturingMockGeminiService extends Fake implements GeminiService {
  final List<GenerationConfig?> capturedConfigs = [];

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
    capturedConfigs.add(generationConfig);
    yield 'Response token';
  }

  @override
  Future<String> sendMessage({
    required List<ChatMessage> history,
    String? modelId,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    void Function(TokenUsage)? onUsageReceived,
  }) async {
    capturedConfigs.add(generationConfig);
    return 'Full response';
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('ChatNotifier Generation Hyperparameter Integration', () {
    late Directory tempDir;
    late DatabaseService dbService;
    late ConversationRepository convRepo;
    late CapturingMockGeminiService mockGemini;
    late ProviderContainer container;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp(
        'chat_notifier_hyperparams_',
      );
      dbService = DatabaseService(
        databaseFactory: databaseFactoryFfi,
        customDbPath: inMemoryDatabasePath,
      );
      convRepo = ConversationRepository(databaseService: dbService);
      mockGemini = CapturingMockGeminiService();

      container = ProviderContainer(
        overrides: [
          databaseServiceProvider.overrideWithValue(dbService),
          conversationRepositoryProvider.overrideWithValue(convRepo),
          geminiServiceProvider.overrideWithValue(mockGemini),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await dbService.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'updateGenerationConfig updates ChatState and persists to active conversation',
      () async {
        final notifier = container.read(chatNotifierProvider.notifier);

        // Create conversation via first message
        await notifier.sendMessage('Hello');
        final convId = container.read(chatNotifierProvider).conversationId!;

        const config = GenerationConfig(
          temperature: 0.65,
          topP: 0.92,
          maxOutputTokens: 1500,
        );

        await notifier.updateGenerationConfig(config);

        // Verify in-memory state
        final state = container.read(chatNotifierProvider);
        expect(state.generationConfig, equals(config));

        // Verify persisted state in SQLite
        final persisted = await convRepo.getConversationById(convId);
        expect(persisted!.temperature, 0.65);
        expect(persisted.topP, 0.92);
        expect(persisted.maxOutputTokens, 1500);
      },
    );

    test(
      'loadConversation restores saved generation hyperparameters into ChatState',
      () async {
        final conv = await convRepo.createConversation(
          title: 'Saved Params',
          temperature: 1.4,
          topP: 0.88,
          maxOutputTokens: 3000,
        );

        final notifier = container.read(chatNotifierProvider.notifier);
        await notifier.loadConversation(conv.id);

        final state = container.read(chatNotifierProvider);
        expect(state.conversationId, conv.id);
        expect(state.generationConfig?.temperature, 1.4);
        expect(state.generationConfig?.topP, 0.88);
        expect(state.generationConfig?.maxOutputTokens, 3000);
      },
    );

    test(
      'newConversation resets generation hyperparameters to null (provider defaults)',
      () async {
        final notifier = container.read(chatNotifierProvider.notifier);
        await notifier.updateGenerationConfig(
          const GenerationConfig(temperature: 0.2),
        );
        expect(
          container.read(chatNotifierProvider).generationConfig?.temperature,
          0.2,
        );

        notifier.newConversation();
        expect(container.read(chatNotifierProvider).generationConfig, isNull);
      },
    );

    test(
      'sendMessage passes immutable generationConfig snapshot to provider',
      () async {
        final notifier = container.read(chatNotifierProvider.notifier);

        const targetConfig = GenerationConfig(
          temperature: 0.75,
          topP: 0.85,
          maxOutputTokens: 2048,
        );
        await notifier.updateGenerationConfig(targetConfig);

        await notifier.sendMessage('Generate creative story');

        expect(mockGemini.capturedConfigs, isNotEmpty);
        expect(mockGemini.capturedConfigs.last?.temperature, 0.75);
        expect(mockGemini.capturedConfigs.last?.topP, 0.85);
        expect(mockGemini.capturedConfigs.last?.maxOutputTokens, 2048);
      },
    );

    test(
      'retryMessage uses original saved conversation configuration snapshot',
      () async {
        // 1. Create a conversation in SQLite with specific config
        final conv = await convRepo.createConversation(
          title: 'Original Conv',
          temperature: 0.22,
          topP: 0.44,
          maxOutputTokens: 800,
        );

        // Save a failed user message
        final userMsg = await convRepo.saveMessage(
          ChatMessage(
            id: 'failed_msg_1',
            conversationId: conv.id,
            text: 'Compute hash',
            isUser: true,
            timestamp: DateTime.now().toUtc(),
            status: MessageStatus.error,
          ),
        );

        final notifier = container.read(chatNotifierProvider.notifier);
        await notifier.loadConversation(conv.id);

        // 2. Clear captured configs and simulate transient active in-memory state differing from saved snapshot
        mockGemini.capturedConfigs.clear();
        notifier.state = notifier.state.copyWith(
          generationConfig: const GenerationConfig(
            temperature: 1.95,
            topP: 0.1,
          ),
        );

        // 3. Retry the message
        await notifier.retryMessage(userMsg.id);

        expect(mockGemini.capturedConfigs, isNotEmpty);
        expect(mockGemini.capturedConfigs.last?.temperature, 0.22);
        expect(mockGemini.capturedConfigs.last?.topP, 0.44);
        expect(mockGemini.capturedConfigs.last?.maxOutputTokens, 800);
      },
    );
  });
}
