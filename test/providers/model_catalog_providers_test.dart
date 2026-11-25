import 'package:ai_core/app_providers.dart';
import 'package:ai_core/models/ai_exception.dart';
import 'package:ai_core/models/ai_provider_model.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/services/ai_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class MockAiProvider implements AiProvider {
  MockAiProvider({
    required this.id,
    required this.displayName,
    required this.defaultModelId,
    required this.supportedModelIds,
    this.isKeyConfigured = true,
  });

  @override
  final String id;
  @override
  final String displayName;
  @override
  final String defaultModelId;
  @override
  final List<String> supportedModelIds;

  bool isKeyConfigured;
  List<AiModelInfo>? dynamicModelsToReturn;
  Exception? errorToThrow;
  bool testConnectionResult = true;

  @override
  Future<bool> isConfigured() async => isKeyConfigured;

  @override
  Future<bool> testConnection() async {
    if (errorToThrow != null) throw errorToThrow!;
    return testConnectionResult;
  }

  @override
  Future<List<AiModelInfo>> fetchAvailableModels() async {
    if (errorToThrow != null) throw errorToThrow!;
    return dynamicModelsToReturn ?? [];
  }

  @override
  Future<String> sendMessage({
    required List<ChatMessage> history,
    String? modelId,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    void Function(TokenUsage)? onUsageReceived,
  }) async {
    return 'Mock response';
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
  group('Phase 4.2: ProviderCatalogNotifier & ProviderHealthNotifier Tests', () {
    late MockAiProvider mockGemini;
    late MockAiProvider mockOpenAi;
    late MockAiProvider mockOpenRouter;

    setUp(() {
      mockGemini = MockAiProvider(
        id: ProviderCatalog.geminiProviderId,
        displayName: 'Google Gemini',
        defaultModelId: ProviderCatalog.geminiDefaultModel,
        supportedModelIds: ['gemini-3.8-flash', 'gemini-2.5-flash'],
      );

      mockOpenAi = MockAiProvider(
        id: ProviderCatalog.openAiProviderId,
        displayName: 'OpenAI',
        defaultModelId: ProviderCatalog.openAiDefaultModel,
        supportedModelIds: ['gpt-4o-mini', 'gpt-4o'],
      );

      mockOpenRouter = MockAiProvider(
        id: ProviderCatalog.openRouterId,
        displayName: 'OpenRouter',
        defaultModelId: ProviderCatalog.openRouterDefaultModel,
        supportedModelIds: [
          'openai/gpt-4o-mini',
          'anthropic/claude-3.5-sonnet',
        ],
      );
    });

    // =========================================================================
    // 1. Initial fallback to bundled defaults
    // =========================================================================
    test(
      'initial state contains bundled defaults and marks isDynamic as false',
      () {
        final notifier = ProviderCatalogNotifier(
          providerId: ProviderCatalog.geminiProviderId,
          provider: mockGemini,
          initialDefaults: ProviderCatalog.geminiModels,
        );

        final state = notifier.state;
        expect(state.providerId, ProviderCatalog.geminiProviderId);
        expect(state.models.length, ProviderCatalog.geminiModels.length);
        expect(state.isDynamic, isFalse);
        expect(state.isLoading, isFalse);
        expect(state.errorMessage, isNull);
        expect(state.lastSyncedAt, isNull);

        for (final m in state.models) {
          expect(m.origin, ModelOrigin.bundledDefault);
        }
      },
    );

    // =========================================================================
    // 2. Successful catalog refresh & deduplication
    // =========================================================================
    test(
      'successful refresh updates models, marks isDynamic, and deduplicates',
      () async {
        final notifier = ProviderCatalogNotifier(
          providerId: ProviderCatalog.geminiProviderId,
          provider: mockGemini,
          initialDefaults: ProviderCatalog.geminiModels,
        );

        mockGemini.dynamicModelsToReturn = [
          const AiModelInfo(
            id: 'gemini-2.5-flash',
            name: 'Gemini 2.5 Flash',
            providerId: ProviderCatalog.geminiProviderId,
            description: 'Dynamic model 1',
            origin: ModelOrigin.dynamicDiscovery,
          ),
          const AiModelInfo(
            id: 'gemini-3.8-flash',
            name: 'Gemini 3.8 Flash',
            providerId: ProviderCatalog.geminiProviderId,
            description: 'Dynamic model 2',
            origin: ModelOrigin.dynamicDiscovery,
          ),
          // Duplicate entry to verify deduplication
          const AiModelInfo(
            id: 'gemini-2.5-flash',
            name: 'Gemini 2.5 Flash Duplicate',
            providerId: ProviderCatalog.geminiProviderId,
            description: 'Duplicate',
            origin: ModelOrigin.dynamicDiscovery,
          ),
        ];

        final success = await notifier.refreshModels();
        expect(success, isTrue);

        final state = notifier.state;
        expect(state.isDynamic, isTrue);
        expect(state.isLoading, isFalse);
        expect(state.errorMessage, isNull);
        expect(state.lastSyncedAt, isNotNull);
        // Duplicate should be stripped
        expect(state.models.length, 2);
        expect(state.models.map((m) => m.id), [
          'gemini-2.5-flash',
          'gemini-3.8-flash',
        ]);
      },
    );

    // =========================================================================
    // 3. Refresh failure preserves last successful catalog
    // =========================================================================
    test(
      'refresh failure preserves previous models and exposes error',
      () async {
        final notifier = ProviderCatalogNotifier(
          providerId: ProviderCatalog.openAiProviderId,
          provider: mockOpenAi,
          initialDefaults: ProviderCatalog.openAiModels,
        );

        // Step 1: Successful initial sync
        mockOpenAi.dynamicModelsToReturn = [
          const AiModelInfo(
            id: 'gpt-4o-mini',
            name: 'GPT-4o mini Dynamic',
            providerId: ProviderCatalog.openAiProviderId,
            description: 'Dynamic',
            origin: ModelOrigin.dynamicDiscovery,
          ),
        ];
        await notifier.refreshModels();
        expect(notifier.state.models.length, 1);
        expect(notifier.state.isDynamic, isTrue);

        // Step 2: Failed subsequent sync
        mockOpenAi.errorToThrow = const AiNetworkException(
          'Connection dropped',
        );
        final secondSuccess = await notifier.refreshModels();

        expect(secondSuccess, isFalse);
        final state = notifier.state;
        expect(state.isLoading, isFalse);
        // Must preserve the last successfully fetched catalog!
        expect(state.models.length, 1);
        expect(state.models.first.id, 'gpt-4o-mini');
        expect(state.errorMessage, contains('Connection dropped'));
      },
    );

    test(
      'refresh failure when unconfigured preserves bundled defaults',
      () async {
        mockGemini.isKeyConfigured = false;

        final notifier = ProviderCatalogNotifier(
          providerId: ProviderCatalog.geminiProviderId,
          provider: mockGemini,
          initialDefaults: ProviderCatalog.geminiModels,
        );

        final success = await notifier.refreshModels();
        expect(success, isFalse);

        final state = notifier.state;
        expect(state.isLoading, isFalse);
        expect(state.models.length, ProviderCatalog.geminiModels.length);
        expect(state.errorMessage, contains('API key is not configured'));
      },
    );

    // =========================================================================
    // 4. Separate catalogs for all providers
    // =========================================================================
    test(
      'maintains independent catalog state across different providers',
      () async {
        final geminiNotifier = ProviderCatalogNotifier(
          providerId: ProviderCatalog.geminiProviderId,
          provider: mockGemini,
          initialDefaults: ProviderCatalog.geminiModels,
        );
        final openAiNotifier = ProviderCatalogNotifier(
          providerId: ProviderCatalog.openAiProviderId,
          provider: mockOpenAi,
          initialDefaults: ProviderCatalog.openAiModels,
        );

        mockGemini.dynamicModelsToReturn = [
          const AiModelInfo(
            id: 'gemini-custom',
            name: 'Gemini Custom',
            providerId: ProviderCatalog.geminiProviderId,
            description: 'Custom',
            origin: ModelOrigin.dynamicDiscovery,
          ),
        ];

        await geminiNotifier.refreshModels();

        // Gemini updated to dynamic
        expect(geminiNotifier.state.models.length, 1);
        expect(geminiNotifier.state.models.first.id, 'gemini-custom');
        expect(geminiNotifier.state.isDynamic, isTrue);

        // OpenAI remains untouched with bundled defaults
        expect(
          openAiNotifier.state.models.length,
          ProviderCatalog.openAiModels.length,
        );
        expect(openAiNotifier.state.isDynamic, isFalse);
      },
    );

    // =========================================================================
    // 5. Preserving historical model IDs
    // =========================================================================
    test('getModel returns safe historicalUnverified model for unknown ID', () {
      final state = ProviderCatalogState(
        providerId: ProviderCatalog.geminiProviderId,
        models: ProviderCatalog.geminiModels,
      );

      // Known model
      final known = state.getModel('gemini-3.8-flash');
      expect(known.id, 'gemini-3.8-flash');
      expect(known.origin, ModelOrigin.bundledDefault);

      // Historical unknown model from old SQLite session
      final historical = state.getModel('gemini-1.0-pro-legacy');
      expect(historical.id, 'gemini-1.0-pro-legacy');
      expect(historical.name, 'gemini-1.0-pro-legacy');
      expect(historical.providerId, ProviderCatalog.geminiProviderId);
      expect(historical.origin, ModelOrigin.historicalUnverified);
      expect(historical.isChatSupported, isTrue);
    });

    // =========================================================================
    // 6. Provider Health State Classification Tests
    // =========================================================================
    group('ProviderHealthNotifier Error Classification', () {
      test('classifies success as connected', () async {
        final health = ProviderHealthNotifier(
          providerId: ProviderCatalog.openRouterId,
          provider: mockOpenRouter,
          hasKeyInitially: true,
        );

        expect(health.state.status, ProviderHealthStatus.untested);

        final result = await health.testConnection();
        expect(result, isTrue);
        expect(health.state.status, ProviderHealthStatus.connected);
        expect(health.state.isConnected, isTrue);
        expect(health.state.lastTestedAt, isNotNull);
        expect(health.state.message, isNull);
      });

      test('classifies AiAuthException as authError', () async {
        mockOpenAi.errorToThrow = const AiAuthException(
          'Invalid API Key',
          statusCode: 401,
        );

        final health = ProviderHealthNotifier(
          providerId: ProviderCatalog.openAiProviderId,
          provider: mockOpenAi,
          hasKeyInitially: true,
        );

        final result = await health.testConnection();
        expect(result, isFalse);
        expect(health.state.status, ProviderHealthStatus.authError);
        expect(health.state.hasError, isTrue);
        expect(health.state.message, contains('Invalid API Key'));
      });

      test(
        'distinguishes quotaExceeded (402 or isQuotaExceeded) from rateLimited (429)',
        () async {
          // Case A: 402 Insufficient credits -> quotaExceeded
          mockOpenRouter.errorToThrow = const AiRateLimitException(
            'Insufficient OpenRouter credits',
            statusCode: 402,
          );

          final healthRouter = ProviderHealthNotifier(
            providerId: ProviderCatalog.openRouterId,
            provider: mockOpenRouter,
            hasKeyInitially: true,
          );

          await healthRouter.testConnection();
          expect(healthRouter.state.status, ProviderHealthStatus.quotaExceeded);

          // Case B: 429 Short-term rate limit -> rateLimited
          mockOpenAi.errorToThrow = const AiRateLimitException(
            'Too many requests. Please wait.',
            statusCode: 429,
          );

          final healthAi = ProviderHealthNotifier(
            providerId: ProviderCatalog.openAiProviderId,
            provider: mockOpenAi,
            hasKeyInitially: true,
          );

          await healthAi.testConnection();
          expect(healthAi.state.status, ProviderHealthStatus.rateLimited);

          // Case C: 429 with isQuotaExceeded -> quotaExceeded
          mockOpenAi.errorToThrow = const AiRateLimitException(
            'OpenAI quota exceeded',
            statusCode: 429,
            isQuotaExceeded: true,
          );

          await healthAi.testConnection();
          expect(healthAi.state.status, ProviderHealthStatus.quotaExceeded);
        },
      );

      test('classifies AiServerException as serverUnavailable', () async {
        mockGemini.errorToThrow = const AiServerException(
          'Google 503 Service Unavailable',
          statusCode: 503,
        );

        final health = ProviderHealthNotifier(
          providerId: ProviderCatalog.geminiProviderId,
          provider: mockGemini,
          hasKeyInitially: true,
        );

        await health.testConnection();
        expect(health.state.status, ProviderHealthStatus.serverUnavailable);
      });

      test('classifies AiNetworkException as networkError', () async {
        mockGemini.errorToThrow = const AiNetworkException(
          'DNS resolution failed',
        );

        final health = ProviderHealthNotifier(
          providerId: ProviderCatalog.geminiProviderId,
          provider: mockGemini,
          hasKeyInitially: true,
        );

        await health.testConnection();
        expect(health.state.status, ProviderHealthStatus.networkError);
      });

      test('invalidates health status when API key changes or is deleted', () {
        final health = ProviderHealthNotifier(
          providerId: ProviderCatalog.geminiProviderId,
          provider: mockGemini,
          hasKeyInitially: true,
        );

        health.recordSuccess();
        expect(health.state.status, ProviderHealthStatus.connected);

        // Key is modified
        health.invalidateOnKeyChange(true);
        expect(health.state.status, ProviderHealthStatus.untested);

        // Key is deleted
        health.invalidateOnKeyChange(false);
        expect(health.state.status, ProviderHealthStatus.unconfigured);
      });
    });

    // =========================================================================
    // 7. Riverpod Provider Family Resolution
    // =========================================================================
    test('family providers resolve correct state for each provider ID', () {
      final container = ProviderContainer(
        overrides: [
          geminiCatalogProvider.overrideWith(
            (ref) => ProviderCatalogNotifier(
              providerId: ProviderCatalog.geminiProviderId,
              provider: mockGemini,
              initialDefaults: ProviderCatalog.geminiModels,
            ),
          ),
          openAiCatalogProvider.overrideWith(
            (ref) => ProviderCatalogNotifier(
              providerId: ProviderCatalog.openAiProviderId,
              provider: mockOpenAi,
              initialDefaults: ProviderCatalog.openAiModels,
            ),
          ),
          openRouterCatalogProvider.overrideWith(
            (ref) => ProviderCatalogNotifier(
              providerId: ProviderCatalog.openRouterId,
              provider: mockOpenRouter,
              initialDefaults: ProviderCatalog.openRouterModels,
            ),
          ),
        ],
      );

      final geminiState = container.read(
        providerCatalogFamily(ProviderCatalog.geminiProviderId),
      );
      expect(geminiState.providerId, ProviderCatalog.geminiProviderId);
      expect(geminiState.models.length, ProviderCatalog.geminiModels.length);

      final openAiState = container.read(
        providerCatalogFamily(ProviderCatalog.openAiProviderId),
      );
      expect(openAiState.providerId, ProviderCatalog.openAiProviderId);
      expect(openAiState.models.length, ProviderCatalog.openAiModels.length);

      final openRouterState = container.read(
        providerCatalogFamily(ProviderCatalog.openRouterId),
      );
      expect(openRouterState.providerId, ProviderCatalog.openRouterId);
      expect(
        openRouterState.models.length,
        ProviderCatalog.openRouterModels.length,
      );
    });
  });
}
