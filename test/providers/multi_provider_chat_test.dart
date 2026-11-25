import 'dart:async';
import 'package:ai_core/app_providers.dart';
import 'package:ai_core/models/ai_exception.dart';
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
  }) async {
    return 'test-key';
  }
}

class FakeAiProvider implements AiProvider {
  FakeAiProvider({
    required this.id,
    required this.displayName,
    required this.defaultModelId,
    required this.supportedModelIds,
    this.defaultResponse = 'Default AI response',
  });

  @override
  final String id;
  @override
  final String displayName;
  @override
  final String defaultModelId;
  @override
  final List<String> supportedModelIds;

  final String defaultResponse;
  Completer<String>? pendingCompleter;
  Exception? exceptionToThrow;
  final List<List<ChatMessage>> sentHistories = [];
  final List<String?> sentModels = [];

  @override
  Future<bool> isConfigured() async => true;

  @override
  Future<bool> testConnection() async => true;

  @override
  Future<List<AiModelInfo>> fetchAvailableModels() async {
    return supportedModelIds
        .map(
          (mId) => AiModelInfo(
            id: mId,
            name: mId,
            providerId: id,
            description: 'Mock model $mId',
          ),
        )
        .toList();
  }

  @override
  Future<String> sendMessage({
    required List<ChatMessage> history,
    String? modelId,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    void Function(TokenUsage)? onUsageReceived,
  }) async {
    sentHistories.add(List.from(history));
    sentModels.add(modelId);
    if (exceptionToThrow != null) {
      throw exceptionToThrow!;
    }
    if (pendingCompleter != null) {
      return pendingCompleter!.future;
    }
    return defaultResponse;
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
    yield await sendMessage(
      history: history,
      modelId: modelId,
      systemInstruction: systemInstruction,
      onUsageReceived: onUsageReceived,
    );
  }
}

void main() {
  sqfliteFfiInit();

  group('Multi-Provider ChatNotifier Tests (Phase 3)', () {
    late DatabaseService dbService;
    late ConversationRepository repository;
    late FakeAiProvider mockGemini;
    late FakeAiProvider mockOpenAi;
    late AiProviderRegistry registry;
    late ProviderContainer container;

    setUp(() {
      dbService = DatabaseService(
        databaseFactory: databaseFactoryFfi,
        customDbPath: inMemoryDatabasePath,
      );
      repository = ConversationRepository(databaseService: dbService);

      mockGemini = FakeAiProvider(
        id: ProviderCatalog.geminiProviderId,
        displayName: 'Google Gemini',
        defaultModelId: ProviderCatalog.geminiDefaultModel,
        supportedModelIds: ['gemini-3.8-flash', 'gemini-2.5-flash'],
        defaultResponse: 'Hello from Gemini',
      );

      mockOpenAi = FakeAiProvider(
        id: ProviderCatalog.openAiProviderId,
        displayName: 'OpenAI',
        defaultModelId: ProviderCatalog.openAiDefaultModel,
        supportedModelIds: ['gpt-4o-mini', 'gpt-4o'],
        defaultResponse: 'Hello from OpenAI GPT',
      );

      final dummyStorage = ApiKeyStorage(storage: MockStorage());
      final realGemini = GeminiService(apiKeyStorage: dummyStorage);
      final realOpenAi = OpenAiService(apiKeyStorage: dummyStorage);
      registry = AiProviderRegistry(
        geminiService: realGemini,
        openAiService: realOpenAi,
      );
      registry.registerProvider(mockGemini);
      registry.registerProvider(mockOpenAi);
    });

    tearDown(() async {
      container.dispose();
      await dbService.close();
    });

    test('initial state defaults to Gemini gemini-3.8-flash', () {
      container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
          aiProviderRegistryProvider.overrideWithValue(registry),
        ],
      );

      final state = container.read(chatNotifierProvider);
      expect(state.providerId, ProviderCatalog.geminiProviderId);
      expect(state.modelId, ProviderCatalog.geminiDefaultModel);
    });

    test('can switch provider and model via setProviderAndModel', () {
      container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
          aiProviderRegistryProvider.overrideWithValue(registry),
        ],
      );

      final notifier = container.read(chatNotifierProvider.notifier);
      notifier.setProviderAndModel('openai', 'gpt-4o');

      final state = container.read(chatNotifierProvider);
      expect(state.providerId, 'openai');
      expect(state.modelId, 'gpt-4o');
    });

    test(
      'dispatches request to OpenAI when OpenAI provider is selected',
      () async {
        container = ProviderContainer(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            aiProviderRegistryProvider.overrideWithValue(registry),
          ],
        );

        final notifier = container.read(chatNotifierProvider.notifier);
        notifier.setProviderAndModel('openai', 'gpt-4o-mini');

        await notifier.sendMessage('What is Flutter?');

        expect(mockOpenAi.sentHistories.length, 1);
        expect(mockOpenAi.sentModels.last, 'gpt-4o-mini');
        expect(mockGemini.sentHistories.length, 0);

        final state = container.read(chatNotifierProvider);
        expect(state.messages.length, 2);
        expect(state.messages[0].text, 'What is Flutter?');
        expect(state.messages[1].text, 'Hello from OpenAI GPT');

        // Verify stored in SQLite with provider and model
        final convId = state.conversationId!;
        final conv = await repository.getConversationById(convId);
        expect(conv, isNotNull);
        expect(conv!.providerId, 'openai');
        expect(conv.modelId, 'gpt-4o-mini');
      },
    );

    test(
      'restores conversation provider and model upon loadConversation',
      () async {
        container = ProviderContainer(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            aiProviderRegistryProvider.overrideWithValue(registry),
          ],
        );

        // Create an OpenAI conversation
        final notifier = container.read(chatNotifierProvider.notifier);
        notifier.setProviderAndModel('openai', 'gpt-4o');
        await notifier.sendMessage('OpenAI prompt');
        final openAiConvId = container
            .read(chatNotifierProvider)
            .conversationId!;

        // Switch to Gemini and create another chat
        notifier.newConversation();
        notifier.setProviderAndModel('gemini', 'gemini-3.8-flash');
        await notifier.sendMessage('Gemini prompt');
        final geminiConvId = container
            .read(chatNotifierProvider)
            .conversationId!;

        // Load the OpenAI conversation
        await notifier.loadConversation(openAiConvId);
        final loadedState = container.read(chatNotifierProvider);
        expect(loadedState.conversationId, openAiConvId);
        expect(loadedState.providerId, 'openai');
        expect(loadedState.modelId, 'gpt-4o');
        expect(loadedState.messages.first.text, 'OpenAI prompt');

        // Load the Gemini conversation
        await notifier.loadConversation(geminiConvId);
        final geminiLoadedState = container.read(chatNotifierProvider);
        expect(geminiLoadedState.conversationId, geminiConvId);
        expect(geminiLoadedState.providerId, 'gemini');
        expect(geminiLoadedState.modelId, 'gemini-3.8-flash');
      },
    );

    test(
      'OpenAI failure marks message failed and retryMessage succeeds without duplication',
      () async {
        container = ProviderContainer(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            aiProviderRegistryProvider.overrideWithValue(registry),
          ],
        );

        final notifier = container.read(chatNotifierProvider.notifier);
        notifier.setProviderAndModel('openai', 'gpt-4o-mini');

        // Setup OpenAI to fail first
        mockOpenAi.exceptionToThrow = const AiRateLimitException(
          'OpenAI quota exceeded. Please check your plan.',
        );

        await notifier.sendMessage('Prompt that fails');

        final failedState = container.read(chatNotifierProvider);
        expect(failedState.messages.length, 1);
        final failedUserMessage = failedState.messages.first;
        expect(failedUserMessage.status, MessageStatus.failed);
        expect(failedState.errorMessage, contains('quota exceeded'));

        // Now clear exception and retry
        mockOpenAi.exceptionToThrow = null;
        await notifier.retryMessage(failedUserMessage.id);

        final recoveredState = container.read(chatNotifierProvider);
        expect(recoveredState.messages.length, 2);
        expect(recoveredState.messages[0].id, failedUserMessage.id);
        expect(recoveredState.messages[0].status, MessageStatus.completed);
        expect(recoveredState.messages[1].text, 'Hello from OpenAI GPT');
        expect(recoveredState.errorMessage, isNull);
      },
    );

    test(
      'sends message via OpenRouter and persists conversation with openrouter metadata',
      () async {
        final mockOpenRouter = FakeAiProvider(
          id: ProviderCatalog.openRouterId,
          displayName: 'OpenRouter',
          defaultModelId: ProviderCatalog.openRouterDefaultModel,
          supportedModelIds: ['openai/gpt-4o-mini', 'google/gemini-2.5-flash'],
          defaultResponse: 'Hello from OpenRouter routed model!',
        );
        registry.registerProvider(mockOpenRouter);

        container = ProviderContainer(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            aiProviderRegistryProvider.overrideWithValue(registry),
          ],
        );

        final notifier = container.read(chatNotifierProvider.notifier);
        notifier.setProviderAndModel('openrouter', 'openai/gpt-4o-mini');

        await notifier.sendMessage('Hello OpenRouter!');

        final state = container.read(chatNotifierProvider);
        expect(state.messages.length, 2);
        expect(state.messages.last.text, 'Hello from OpenRouter routed model!');
        expect(state.providerId, 'openrouter');
        expect(state.modelId, 'openai/gpt-4o-mini');

        final convId = state.conversationId;
        expect(convId, isNotNull);

        final savedConv = await repository.getConversationById(convId!);
        expect(savedConv, isNotNull);
        expect(savedConv!.providerId, 'openrouter');
        expect(savedConv.modelId, 'openai/gpt-4o-mini');
      },
    );
  });
}
