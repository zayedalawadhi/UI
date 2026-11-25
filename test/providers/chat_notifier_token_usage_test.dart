import 'dart:async';
import 'package:ai_core/app_providers.dart';
import 'package:ai_core/models/ai_provider_model.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/providers/conversation_providers.dart';
import 'package:ai_core/repositories/conversation_repository.dart';
import 'package:ai_core/services/ai_provider.dart';
import 'package:ai_core/services/api_key_storage.dart';
import 'package:ai_core/services/database_service.dart';
import 'package:ai_core/services/gemini_service.dart';
import 'package:ai_core/services/openai_service.dart';
import 'package:ai_core/services/provider_registry.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class MockStorage extends FlutterSecureStorage {
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => 'test-key';
}

class FakeTokenUsageProvider implements AiProvider {
  FakeTokenUsageProvider({
    required this.id,
    required this.displayName,
    required this.defaultModelId,
    required this.supportedModelIds,
  });

  @override
  final String id;
  @override
  final String displayName;
  @override
  final String defaultModelId;
  @override
  final List<String> supportedModelIds;

  int sendCount = 0;
  bool shouldHang = false;

  @override
  Future<bool> isConfigured() async => true;

  @override
  Future<bool> testConnection() async => true;

  @override
  Future<List<AiModelInfo>> fetchAvailableModels() async => [];

  @override
  Future<String> sendMessage({
    required List<ChatMessage> history,
    String? modelId,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    void Function(TokenUsage)? onUsageReceived,
  }) async {
    sendCount++;
    onUsageReceived?.call(
      TokenUsage(
        id: 'usage-$sendCount',
        messageId: '',
        conversationId: '',
        providerId: id,
        modelId: defaultModelId,
        attemptNumber: sendCount,
        isActive: true,
        promptTokens: 100 * sendCount,
        completionTokens: 50 * sendCount,
        totalTokens: 150 * sendCount,
        status: TokenUsageStatus.reported,
        createdAt: DateTime.now(),
      ),
    );
    return 'Unary response $sendCount';
  }

  @override
  Stream<String> sendMessageStream({
    required List<ChatMessage> history,
    String? modelId,
    String? systemInstruction,
    CancelToken? cancelToken,
    GenerationConfig? generationConfig,
    void Function(TokenUsage)? onUsageReceived,
  }) async* {
    sendCount++;
    if (shouldHang) {
      final completer = Completer<void>();
      cancelToken?.whenCancel.then((_) => completer.complete());
      yield 'Partial streamed content before hang';
      await completer.future;
      return;
    }

    yield 'Streamed chunk for attempt $sendCount';
    onUsageReceived?.call(
      TokenUsage(
        id: 'usage-$sendCount',
        messageId: '',
        conversationId: '',
        providerId: id,
        modelId: defaultModelId,
        attemptNumber: sendCount,
        isActive: true,
        promptTokens: 100 * sendCount,
        completionTokens: 50 * sendCount,
        totalTokens: 150 * sendCount,
        status: TokenUsageStatus.reported,
        createdAt: DateTime.now(),
      ),
    );
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('ChatNotifier Token Usage Integration Tests', () {
    late DatabaseService dbService;
    late ConversationRepository repository;
    late FakeTokenUsageProvider provider;
    late AiProviderRegistry registry;
    late ProviderContainer container;

    setUp(() {
      dbService = DatabaseService(
        databaseFactory: databaseFactoryFfi,
        customDbPath: inMemoryDatabasePath,
      );
      repository = ConversationRepository(databaseService: dbService);

      provider = FakeTokenUsageProvider(
        id: ProviderCatalog.geminiProviderId,
        displayName: 'Google Gemini',
        defaultModelId: ProviderCatalog.geminiDefaultModel,
        supportedModelIds: ['gemini-3.8-flash'],
      );

      final dummyStorage = ApiKeyStorage(storage: MockStorage());
      final realGemini = GeminiService(apiKeyStorage: dummyStorage);
      final realOpenAi = OpenAiService(apiKeyStorage: dummyStorage);
      registry = AiProviderRegistry(
        geminiService: realGemini,
        openAiService: realOpenAi,
      );
      registry.registerProvider(provider);

      container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
          aiProviderRegistryProvider.overrideWithValue(registry),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await dbService.close();
    });

    test(
      'Initial streaming turn captures TokenUsage with attempt 1 and isActive true',
      () async {
        final notifier = container.read(chatNotifierProvider.notifier);

        await notifier.sendMessage('Hello AI');

        final state = container.read(chatNotifierProvider);
        expect(state.messages.length, 2);

        final assistantMsg = state.messages.last;
        expect(assistantMsg.isUser, isFalse);
        expect(assistantMsg.tokenUsage, isNotNull);
        expect(assistantMsg.tokenUsage!.attemptNumber, 1);
        expect(assistantMsg.tokenUsage!.isActive, isTrue);
        expect(assistantMsg.tokenUsage!.totalTokens, 150);
        expect(assistantMsg.tokenUsage!.promptTokens, 100);
        expect(assistantMsg.tokenUsage!.completionTokens, 50);

        // Verify SQLite persistence
        final usages = await repository.getTokenUsagesForMessage(
          assistantMsg.id,
        );
        expect(usages.length, 1);
        expect(usages.first.attemptNumber, 1);
        expect(usages.first.isActive, isTrue);
        expect(usages.first.totalTokens, 150);
      },
    );

    test(
      'Retrying assistant message preserves attempt 1, assigns attempt 2, and distinguishes session totals',
      () async {
        final notifier = container.read(chatNotifierProvider.notifier);

        // 1. Initial message turn
        await notifier.sendMessage('Generate a story');

        var state = container.read(chatNotifierProvider);
        final userMsgId = state.messages.first.id;
        final assistantMsgId = state.messages.last.id;

        expect(state.messages.last.tokenUsage!.attemptNumber, 1);
        expect(state.messages.last.tokenUsage!.totalTokens, 150);

        // 2. Retry the user prompt
        await notifier.retryMessage(userMsgId);

        state = container.read(chatNotifierProvider);
        expect(state.messages.length, 2);

        final retriedAssistant = state.messages.last;
        expect(retriedAssistant.id, assistantMsgId);
        expect(retriedAssistant.tokenUsage, isNotNull);
        expect(retriedAssistant.tokenUsage!.attemptNumber, 2);
        expect(retriedAssistant.tokenUsage!.isActive, isTrue);
        expect(retriedAssistant.tokenUsage!.totalTokens, 300);

        // 3. Inspect all recorded attempts for this message
        final allUsages = await repository.getTokenUsagesForMessage(
          assistantMsgId,
        );
        expect(allUsages.length, 2);

        final attempt1 = allUsages.firstWhere((u) => u.attemptNumber == 1);
        final attempt2 = allUsages.firstWhere((u) => u.attemptNumber == 2);

        expect(
          attempt1.isActive,
          isFalse,
          reason: 'Previous attempt must be superseded',
        );
        expect(
          attempt1.totalTokens,
          150,
          reason: 'Previous attempt tokens must NOT be deleted',
        );
        expect(
          attempt2.isActive,
          isTrue,
          reason: 'New retry attempt must be marked active',
        );
        expect(attempt2.totalTokens, 300);

        // 4. Conversation totals check
        final convId = state.conversationId!;
        final summary = await repository.getConversationTokenSummary(convId);

        expect(summary.activeTotalTokens, 300);
        expect(summary.cumulativeTotalTokens, 450); // 150 + 300
        expect(summary.totalAttemptsCount, 2);
      },
    );

    test(
      'Cancellation records usage record with unavailable status without crash',
      () async {
        provider.shouldHang = true;
        final notifier = container.read(chatNotifierProvider.notifier);

        final future = notifier.sendMessage('Long task');
        await Future<void>.delayed(const Duration(milliseconds: 50));

        notifier.cancelGeneration();
        await future;

        final state = container.read(chatNotifierProvider);
        expect(state.isStreaming, isFalse);

        final assistantMsg = state.messages.last;
        expect(assistantMsg.status, MessageStatus.cancelled);
        expect(assistantMsg.tokenUsage, isNotNull);
        expect(assistantMsg.tokenUsage!.status, TokenUsageStatus.unavailable);
      },
    );
  });
}
