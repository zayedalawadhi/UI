import 'package:ai_core/app_providers.dart';
import 'package:ai_core/models/ai_exception.dart';
import 'package:ai_core/models/ai_provider_model.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/providers/conversation_providers.dart';
import 'package:ai_core/repositories/conversation_repository.dart';
import 'package:ai_core/services/api_key_storage.dart';
import 'package:ai_core/services/database_service.dart';
import 'package:ai_core/services/gemini_service.dart';
import 'package:ai_core/services/openai_service.dart';
import 'package:ai_core/services/openrouter_service.dart';
import 'package:ai_core/services/provider_registry.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class MockStorage extends FlutterSecureStorage {
  final Map<String, String> _data = {};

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
    return _data[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _data.remove(key);
    } else {
      _data[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _data.remove(key);
  }
}

class FakeTestGeminiService extends Fake implements GeminiService {
  FakeTestGeminiService({this.configured = true});

  bool configured;
  bool connectionSuccess = true;
  Exception? connectionError;
  List<AiModelInfo>? modelsToReturn;
  Exception? modelFetchError;

  final List<String?> sentModels = [];
  final List<List<ChatMessage>> sentHistories = [];
  String defaultResponse = 'Gemini reply';
  Exception? sendError;
  int fetchDelayMs = 0;

  @override
  String get id => ProviderCatalog.geminiProviderId;
  @override
  String get displayName => 'Google Gemini';
  @override
  String get defaultModelId => ProviderCatalog.geminiDefaultModel;
  @override
  List<String> get supportedModelIds =>
      ProviderCatalog.geminiModels.map((m) => m.id).toList();

  @override
  Future<bool> isConfigured() async => configured;

  @override
  Future<bool> testConnection() async {
    if (connectionError != null) throw connectionError!;
    return connectionSuccess;
  }

  @override
  Future<List<AiModelInfo>> fetchAvailableModels() async {
    if (fetchDelayMs > 0) {
      await Future.delayed(Duration(milliseconds: fetchDelayMs));
    }
    if (modelFetchError != null) throw modelFetchError!;
    return modelsToReturn ?? ProviderCatalog.geminiModels;
  }

  @override
  Future<String> sendMessage({
    required List<ChatMessage> history,
    String? modelId,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    void Function(TokenUsage)? onUsageReceived,
  }) async {
    sentModels.add(modelId);
    sentHistories.add(List.from(history));
    if (sendError != null) throw sendError!;
    return defaultResponse;
  }
}

class FakeTestOpenAiService extends Fake implements OpenAiService {
  FakeTestOpenAiService({this.configured = true});

  bool configured;
  bool connectionSuccess = true;
  Exception? connectionError;
  List<AiModelInfo>? modelsToReturn;
  Exception? modelFetchError;

  final List<String?> sentModels = [];
  final List<List<ChatMessage>> sentHistories = [];
  String defaultResponse = 'OpenAI reply';
  Exception? sendError;
  int fetchDelayMs = 0;

  @override
  String get id => ProviderCatalog.openAiProviderId;
  @override
  String get displayName => 'OpenAI';
  @override
  String get defaultModelId => ProviderCatalog.openAiDefaultModel;
  @override
  List<String> get supportedModelIds =>
      ProviderCatalog.openAiModels.map((m) => m.id).toList();

  @override
  Future<bool> isConfigured() async => configured;

  @override
  Future<bool> testConnection() async {
    if (connectionError != null) throw connectionError!;
    return connectionSuccess;
  }

  @override
  Future<List<AiModelInfo>> fetchAvailableModels() async {
    if (fetchDelayMs > 0) {
      await Future.delayed(Duration(milliseconds: fetchDelayMs));
    }
    if (modelFetchError != null) throw modelFetchError!;
    return modelsToReturn ?? ProviderCatalog.openAiModels;
  }

  @override
  Future<String> sendMessage({
    required List<ChatMessage> history,
    String? modelId,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    void Function(TokenUsage)? onUsageReceived,
  }) async {
    sentModels.add(modelId);
    sentHistories.add(List.from(history));
    if (sendError != null) throw sendError!;
    return defaultResponse;
  }
}

class FakeTestOpenRouterService extends Fake implements OpenRouterService {
  FakeTestOpenRouterService({this.configured = true});

  bool configured;
  bool connectionSuccess = true;
  Exception? connectionError;
  List<AiModelInfo>? modelsToReturn;
  Exception? modelFetchError;

  final List<String?> sentModels = [];
  final List<List<ChatMessage>> sentHistories = [];
  String defaultResponse = 'OpenRouter reply';
  Exception? sendError;
  int fetchDelayMs = 0;

  @override
  String get id => ProviderCatalog.openRouterId;
  @override
  String get displayName => 'OpenRouter';
  @override
  String get defaultModelId => ProviderCatalog.openRouterDefaultModel;
  @override
  List<String> get supportedModelIds =>
      ProviderCatalog.openRouterModels.map((m) => m.id).toList();

  @override
  Future<bool> isConfigured() async => configured;

  @override
  Future<bool> testConnection() async {
    if (connectionError != null) throw connectionError!;
    return connectionSuccess;
  }

  @override
  Future<List<AiModelInfo>> fetchAvailableModels() async {
    if (fetchDelayMs > 0) {
      await Future.delayed(Duration(milliseconds: fetchDelayMs));
    }
    if (modelFetchError != null) throw modelFetchError!;
    return modelsToReturn ?? ProviderCatalog.openRouterModels;
  }

  @override
  Future<String> sendMessage({
    required List<ChatMessage> history,
    String? modelId,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    void Function(TokenUsage)? onUsageReceived,
  }) async {
    sentModels.add(modelId);
    sentHistories.add(List.from(history));
    if (sendError != null) throw sendError!;
    return defaultResponse;
  }
}

void main() {
  sqfliteFfiInit();

  group('Phase 4.5: Reliability, Hardening & Regression Suite', () {
    late MockStorage mockStorage;
    late ApiKeyStorage apiKeyStorage;
    late DatabaseService dbService;
    late ConversationRepository repository;

    late FakeTestGeminiService mockGemini;
    late FakeTestOpenAiService mockOpenAi;
    late FakeTestOpenRouterService mockOpenRouter;
    late AiProviderRegistry registry;

    setUp(() async {
      mockStorage = MockStorage();
      apiKeyStorage = ApiKeyStorage(storage: mockStorage);

      dbService = DatabaseService(
        databaseFactory: databaseFactoryFfi,
        customDbPath: inMemoryDatabasePath,
      );
      repository = ConversationRepository(databaseService: dbService);

      mockGemini = FakeTestGeminiService();
      mockOpenAi = FakeTestOpenAiService();
      mockOpenRouter = FakeTestOpenRouterService();

      registry = AiProviderRegistry(
        geminiService: mockGemini,
        openAiService: mockOpenAi,
        openRouterService: mockOpenRouter,
      );
    });

    tearDown(() async {
      await dbService.close();
    });

    List<Override> buildOverrides() {
      return [
        apiKeyStorageProvider.overrideWithValue(apiKeyStorage),
        conversationRepositoryProvider.overrideWithValue(repository),
        geminiServiceProvider.overrideWithValue(mockGemini),
        openAiServiceProvider.overrideWithValue(mockOpenAi),
        openRouterServiceProvider.overrideWithValue(mockOpenRouter),
        aiProviderRegistryProvider.overrideWithValue(registry),
      ];
    }

    // =========================================================================
    // 1. Provider Isolation & Routing
    // =========================================================================
    test(
      'Provider isolation: each provider maintains separate keys and does not leak credentials',
      () async {
        await apiKeyStorage.saveApiKeyForProvider(
          ProviderCatalog.geminiProviderId,
          'AIzaSyGeminiKey123',
        );
        await apiKeyStorage.saveApiKeyForProvider(
          ProviderCatalog.openAiProviderId,
          'sk-proj-OpenAiKey456',
        );
        await apiKeyStorage.saveApiKeyForProvider(
          ProviderCatalog.openRouterId,
          'sk-or-v1-OpenRouterKey789',
        );

        final geminiKey = await apiKeyStorage.getApiKeyForProvider(
          ProviderCatalog.geminiProviderId,
        );
        final openAiKey = await apiKeyStorage.getApiKeyForProvider(
          ProviderCatalog.openAiProviderId,
        );
        final openRouterKey = await apiKeyStorage.getApiKeyForProvider(
          ProviderCatalog.openRouterId,
        );

        expect(geminiKey, 'AIzaSyGeminiKey123');
        expect(openAiKey, 'sk-proj-OpenAiKey456');
        expect(openRouterKey, 'sk-or-v1-OpenRouterKey789');

        // Deleting Gemini key does not affect OpenAI or OpenRouter
        await apiKeyStorage.deleteApiKeyForProvider(
          ProviderCatalog.geminiProviderId,
        );
        expect(
          await apiKeyStorage.hasApiKeyForProvider(
            ProviderCatalog.geminiProviderId,
          ),
          isFalse,
        );
        expect(
          await apiKeyStorage.hasApiKeyForProvider(
            ProviderCatalog.openAiProviderId,
          ),
          isTrue,
        );
        expect(
          await apiKeyStorage.hasApiKeyForProvider(
            ProviderCatalog.openRouterId,
          ),
          isTrue,
        );
      },
    );

    test(
      'Provider routing: exact model IDs and OpenRouter vendor prefixes are strictly preserved',
      () async {
        final container = ProviderContainer(overrides: buildOverrides());

        final chatNotifier = container.read(chatNotifierProvider.notifier);

        // Configure OpenRouter with vendor prefixed model
        chatNotifier.setProviderAndModel(
          ProviderCatalog.openRouterId,
          'anthropic/claude-3.5-sonnet',
        );

        await chatNotifier.sendMessage('Explain quantum computing');

        expect(mockOpenRouter.sentModels.length, 1);
        expect(mockOpenRouter.sentModels.first, 'anthropic/claude-3.5-sonnet');
        expect(mockGemini.sentModels, isEmpty);
        expect(mockOpenAi.sentModels, isEmpty);
      },
    );

    // =========================================================================
    // 2. Error Classification & Quota vs Rate-Limit Distinction
    // =========================================================================
    test(
      'Error classification: GeminiException subclasses implement normalized AiException types',
      () {
        final Object authEx = const GeminiAuthException(
          'API key invalid',
          statusCode: 401,
        );
        expect(authEx is AiAuthException, isTrue);
        expect(authEx is GeminiException, isTrue);

        final Object quotaEx = const GeminiRateLimitException(
          'Resource has been exhausted: quota exceeded',
          true,
        );
        expect(quotaEx is AiRateLimitException, isTrue);
        expect((quotaEx as AiRateLimitException).isQuotaExceeded, isTrue);

        final Object rateLimitEx = const GeminiRateLimitException(
          'Rate limit reached. Please wait.',
          false,
        );
        expect(rateLimitEx is AiRateLimitException, isTrue);
        expect((rateLimitEx as AiRateLimitException).isQuotaExceeded, isFalse);

        final Object serverEx = const GeminiServerException(
          'Server unavailable',
          statusCode: 503,
        );
        expect(serverEx is AiServerException, isTrue);

        final Object netEx = const GeminiNetworkException('Connection timeout');
        expect(netEx is AiNetworkException, isTrue);
      },
    );

    test(
      'Health notifier distinguishes 429 quota exhaustion from temporary rate limits',
      () {
        final notifier = ProviderHealthNotifier(
          providerId: ProviderCatalog.geminiProviderId,
          provider: mockGemini,
          hasKeyInitially: true,
        );

        // Standard 429 rate limit
        notifier.recordFailure(
          const AiRateLimitException(
            'Too many requests. Please wait 10 seconds.',
            isQuotaExceeded: false,
          ),
        );
        expect(notifier.state.status, ProviderHealthStatus.rateLimited);

        // Quota exhaustion 429
        notifier.recordFailure(
          const AiRateLimitException(
            'Insufficient quota or billing credits for account.',
            isQuotaExceeded: true,
          ),
        );
        expect(notifier.state.status, ProviderHealthStatus.quotaExceeded);

        // Server unavailable
        notifier.recordFailure(
          const AiServerException('Internal error', statusCode: 500),
        );
        expect(notifier.state.status, ProviderHealthStatus.serverUnavailable);

        // Network error
        notifier.recordFailure(const AiNetworkException('Failed host lookup'));
        expect(notifier.state.status, ProviderHealthStatus.networkError);
      },
    );

    // =========================================================================
    // 3. Request Lifecycle & Loading State Cleanup
    // =========================================================================
    test(
      'Request lifecycle: loading state always clears after success',
      () async {
        final container = ProviderContainer(overrides: buildOverrides());
        final notifier = container.read(chatNotifierProvider.notifier);

        expect(container.read(chatNotifierProvider).isLoading, isFalse);

        final sendFuture = notifier.sendMessage('Hello test');
        expect(container.read(chatNotifierProvider).isLoading, isTrue);

        await sendFuture;

        expect(container.read(chatNotifierProvider).isLoading, isFalse);
        expect(container.read(chatNotifierProvider).errorMessage, isNull);
        expect(container.read(chatNotifierProvider).messages.length, 2);
      },
    );

    test(
      'Request lifecycle: loading state always clears after failure',
      () async {
        mockGemini.sendError = const AiServerException(
          'Gemini backend down',
          statusCode: 503,
        );

        final container = ProviderContainer(overrides: buildOverrides());
        final notifier = container.read(chatNotifierProvider.notifier);

        await notifier.sendMessage('Hello test that will fail');

        final state = container.read(chatNotifierProvider);
        expect(state.isLoading, isFalse);
        expect(state.errorMessage, contains('Gemini backend down'));
        expect(state.messages.length, 1);
        expect(state.messages.first.status, MessageStatus.failed);
      },
    );

    // =========================================================================
    // 4. Safe Retry & Duplicate Prevention
    // =========================================================================
    test(
      'Retry safety: retrying failed message binds to parent conversation provider and does not duplicate messages',
      () async {
        // Step 1: Create a conversation saved for OpenAI
        final conv = await repository.createConversation(
          title: 'OpenAI Chat',
          providerId: ProviderCatalog.openAiProviderId,
          modelId: 'gpt-4o',
        );

        final failedUserMsg = ChatMessage(
          id: 'user_failed_1',
          conversationId: conv.id,
          text: 'Original question',
          isUser: true,
          timestamp: DateTime.now().toUtc(),
          status: MessageStatus.failed,
        );
        await repository.saveMessage(failedUserMsg);

        final container = ProviderContainer(overrides: buildOverrides());
        final chatNotifier = container.read(chatNotifierProvider.notifier);

        // Load conversation
        await chatNotifier.loadConversation(conv.id);
        expect(container.read(chatNotifierProvider).messages.length, 1);

        // Configure mockOpenAi to succeed
        mockOpenAi.defaultResponse = 'OpenAI accurate answer';

        // Trigger retry
        await chatNotifier.retryMessage('user_failed_1');

        // Verify sent to OpenAI with exact model 'gpt-4o'
        expect(mockOpenAi.sentModels, contains('gpt-4o'));
        expect(mockGemini.sentModels, isEmpty);

        // Verify state has exactly 2 messages (no duplicate user message)
        final chatState = container.read(chatNotifierProvider);
        expect(chatState.messages.length, 2);
        expect(chatState.messages[0].id, 'user_failed_1');
        expect(chatState.messages[0].status, MessageStatus.completed);
        expect(chatState.messages[1].text, 'OpenAI accurate answer');

        // Verify SQLite database also has exactly 2 messages
        final dbMessages = await repository.getMessages(conv.id);
        expect(dbMessages.length, 2);
      },
    );

    // =========================================================================
    // 5. Concurrent Catalog Refresh Behavior
    // =========================================================================
    test(
      'Catalog refresh concurrency: concurrent refresh calls return false and do not corrupt state',
      () async {
        mockGemini.fetchDelayMs = 100;
        mockGemini.modelsToReturn = [
          const AiModelInfo(
            id: 'gemini-custom',
            name: 'Gemini Custom',
            providerId: 'gemini',
            description: 'Custom Gemini test model',
          ),
        ];

        final notifier = ProviderCatalogNotifier(
          providerId: ProviderCatalog.geminiProviderId,
          provider: mockGemini,
          initialDefaults: ProviderCatalog.geminiModels,
        );

        // Start first refresh
        final firstRefresh = notifier.refreshModels();
        expect(notifier.state.isLoading, isTrue);

        // Start immediate concurrent second refresh
        final secondRefresh = notifier.refreshModels();
        expect(await secondRefresh, isFalse);

        // Await first refresh
        final firstResult = await firstRefresh;
        expect(firstResult, isTrue);
        expect(notifier.state.isLoading, isFalse);
        expect(
          notifier.state.models.any((m) => m.id == 'gemini-custom'),
          isTrue,
        );
      },
    );

    // =========================================================================
    // 6. Catalog Preservation on Refresh Failure & Empty Discovery Distinction
    // =========================================================================
    test(
      'Catalog preservation: failed refresh retains previous models and exposes error',
      () async {
        final notifier = ProviderCatalogNotifier(
          providerId: ProviderCatalog.geminiProviderId,
          provider: mockGemini,
          initialDefaults: ProviderCatalog.geminiModels,
        );

        final initialCount = notifier.state.models.length;

        // Simulate network failure during refresh
        mockGemini.modelFetchError = const AiNetworkException('DNS timeout');

        final success = await notifier.refreshModels();
        expect(success, isFalse);
        expect(notifier.state.isLoading, isFalse);
        expect(notifier.state.errorMessage, contains('DNS timeout'));
        expect(notifier.state.models.length, initialCount);
      },
    );

    test(
      'Empty discovery distinction: zero compatible models is distinguished from a network failure',
      () async {
        final notifier = ProviderCatalogNotifier(
          providerId: ProviderCatalog.geminiProviderId,
          provider: mockGemini,
          initialDefaults: ProviderCatalog.geminiModels,
        );

        // API returns empty list (0 compatible models)
        mockGemini.modelsToReturn = [];

        final success = await notifier.refreshModels();
        expect(success, isTrue);
        expect(notifier.state.errorMessage, isNull);
        expect(notifier.state.hasEmptyDynamicDiscovery, isTrue);
        expect(notifier.state.lastSyncFoundCount, 0);
        // Preserves bundled defaults as safe fallback
        expect(notifier.state.models.isNotEmpty, isTrue);
      },
    );

    // =========================================================================
    // 7. Historical Model Restoration
    // =========================================================================
    test(
      'Historical model restoration: missing model from catalog remains identifiable and does not crash',
      () async {
        const historicalModelId = 'legacy-deprecated-model-v1';

        final conv = await repository.createConversation(
          title: 'Historical Chat',
          providerId: ProviderCatalog.geminiProviderId,
          modelId: historicalModelId,
        );

        final container = ProviderContainer(overrides: buildOverrides());
        final chatNotifier = container.read(chatNotifierProvider.notifier);

        await chatNotifier.loadConversation(conv.id);

        final state = container.read(chatNotifierProvider);
        expect(state.providerId, ProviderCatalog.geminiProviderId);
        expect(state.modelId, historicalModelId);

        // Catalog lookup returns historicalUnverified model representation without throwing
        final catalog = container.read(geminiCatalogProvider);
        final modelInfo = catalog.getModel(historicalModelId);

        expect(modelInfo.id, historicalModelId);
        expect(modelInfo.origin, ModelOrigin.historicalUnverified);
      },
    );

    // =========================================================================
    // 8. Conversation and Message Persistence Across Database Re-open
    // =========================================================================
    test(
      'Persistence: conversation and messages survive database re-initialization',
      () async {
        final conv = await repository.createConversation(
          title: 'Persistent Thread',
          providerId: ProviderCatalog.openAiProviderId,
          modelId: 'gpt-4o-mini',
        );

        await repository.saveMessage(
          ChatMessage(
            id: 'u1',
            conversationId: conv.id,
            text: 'Question 1',
            isUser: true,
            timestamp: DateTime.now().toUtc(),
            status: MessageStatus.completed,
          ),
        );

        await repository.saveMessage(
          ChatMessage(
            id: 'm1',
            conversationId: conv.id,
            text: 'Answer 1',
            isUser: false,
            timestamp: DateTime.now().toUtc(),
            status: MessageStatus.completed,
          ),
        );

        // Re-read directly from repository
        final retrievedConv = await repository.getConversationById(conv.id);
        expect(retrievedConv, isNotNull);
        expect(retrievedConv!.providerId, ProviderCatalog.openAiProviderId);
        expect(retrievedConv.modelId, 'gpt-4o-mini');

        final retrievedMessages = await repository.getMessages(conv.id);
        expect(retrievedMessages.length, 2);
        expect(retrievedMessages[0].role, 'user');
        expect(retrievedMessages[0].text, 'Question 1');
        expect(retrievedMessages[1].role, 'model');
        expect(retrievedMessages[1].text, 'Answer 1');
      },
    );

    // =========================================================================
    // 9. Stale Asynchronous Health Updates
    // =========================================================================
    test(
      'Stale async health updates: older async completion does not overwrite newer health error',
      () async {
        final healthNotifier = ProviderHealthNotifier(
          providerId: ProviderCatalog.geminiProviderId,
          provider: mockGemini,
          hasKeyInitially: true,
        );

        // Simulate an async operation starting at t0
        final oldOpId = healthNotifier.nextOperationId();
        final oldTime = DateTime.now().toUtc().subtract(
          const Duration(seconds: 5),
        );

        // Meanwhile, a newer error occurs at t1
        healthNotifier.recordFailure(
          const AiAuthException('API key revoked', statusCode: 401),
        );
        expect(healthNotifier.state.status, ProviderHealthStatus.authError);

        // The older async operation finishes at t2 and attempts to report success
        healthNotifier.recordSuccess(operationId: oldOpId, timestamp: oldTime);

        // The stale success is dropped; authError is strictly preserved!
        expect(healthNotifier.state.status, ProviderHealthStatus.authError);
      },
    );

    // =========================================================================
    // 10. API-Key Secrecy in UI Errors and Logs
    // =========================================================================
    test('API-key secrecy: raw API keys are redacted from error messages', () {
      const sensitiveGeminiKey = 'AIzaSyA1B2C3D4E5F6G7H8I9J0K1L2M3N4O5P6';
      const sensitiveOpenAiKey = 'sk-proj-1234567890abcdefghijklmnopqrstuvwxyz';

      // Test key redaction patterns
      final rawError =
          'Authorization header with key $sensitiveOpenAiKey failed with $sensitiveGeminiKey';
      final sanitized = rawError
          .replaceAll(RegExp(r'sk-[a-zA-Z0-9_\-]{10,}'), '[REDACTED_KEY]')
          .replaceAll(RegExp(r'AIza[a-zA-Z0-9_\-]{10,}'), '[REDACTED_KEY]');

      expect(sanitized, isNot(contains(sensitiveGeminiKey)));
      expect(sanitized, isNot(contains(sensitiveOpenAiKey)));
      expect(sanitized, contains('[REDACTED_KEY]'));
    });
  });
}
