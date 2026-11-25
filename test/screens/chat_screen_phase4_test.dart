import 'package:ai_core/app_providers.dart';
import 'package:ai_core/models/ai_exception.dart';
import 'package:ai_core/models/ai_provider_model.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/providers/conversation_providers.dart';
import 'package:ai_core/repositories/conversation_repository.dart';
import 'package:ai_core/screens/chat_screen.dart';
import 'package:ai_core/services/api_key_storage.dart';
import 'package:ai_core/services/database_service.dart';
import 'package:ai_core/services/gemini_service.dart';
import 'package:ai_core/services/openai_service.dart';
import 'package:ai_core/services/openrouter_service.dart';
import 'package:ai_core/services/provider_registry.dart';
import 'package:flutter/material.dart';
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
    if (value != null) {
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

  group('Phase 4.4: Dynamic Model Picker & In-Chat Health Tests', () {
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
    // 1. Picker renders correct catalog & bundled defaults
    // =========================================================================
    testWidgets(
      'picker renders bundled defaults when dynamic discovery has not run',
      (tester) async {
        await apiKeyStorage.saveApiKeyForProvider(
          ProviderCatalog.geminiProviderId,
          'AIzaSyTestKey123',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: buildOverrides(),
            child: const MaterialApp(home: ChatScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Tap the model selector in AppBar
        await tester.tap(find.text('Google Gemini (gemini-3.8-flash)'));
        await tester.pumpAndSettle();

        // Verify bottom sheet title and bundled models
        expect(find.text('Select AI Provider & Model'), findsOneWidget);
        expect(find.text('Bundled Defaults (4)'), findsOneWidget);
        expect(find.text('Gemini 3.8 Flash'), findsOneWidget);
        expect(find.text('gemini-3.8-flash'), findsOneWidget);
        expect(find.text('Bundled'), findsAtLeastNWidgets(1));
      },
    );

    // =========================================================================
    // 2. Dynamically discovered models appear after refresh
    // =========================================================================
    testWidgets(
      'dynamically discovered models appear after tapping Refresh Models',
      (tester) async {
        await mockStorage.write(
          key: 'gemini_api_key',
          value: 'AIzaSyTestKey123',
        );

        mockGemini.modelsToReturn = [
          const AiModelInfo(
            id: 'gemini-exp-custom',
            name: 'Gemini Experimental Custom',
            providerId: ProviderCatalog.geminiProviderId,
            description: 'Custom discovered experimental model',
            origin: ModelOrigin.dynamicDiscovery,
            contextLength: 2000000,
          ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: buildOverrides(),
            child: const MaterialApp(home: ChatScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Open picker
        await tester.tap(find.text('Google Gemini (gemini-3.8-flash)'));
        await tester.pumpAndSettle();

        // Tap Refresh icon
        final refreshButton = find.byTooltip('Refresh Models');
        expect(refreshButton, findsOneWidget);
        await tester.tap(refreshButton);
        await tester.pumpAndSettle();

        // Verify updated dynamic model count and model
        expect(find.text('Discovered (1)'), findsOneWidget);
        expect(find.text('Gemini Experimental Custom'), findsOneWidget);
        expect(find.text('gemini-exp-custom'), findsOneWidget);
        expect(find.text('Discovered'), findsOneWidget);
        expect(find.text('2000k context'), findsOneWidget);
      },
    );

    // =========================================================================
    // 3. Search filters display names and model IDs
    // =========================================================================
    testWidgets('search input filters models by name and by exact model ID', (
      tester,
    ) async {
      await mockStorage.write(key: 'gemini_api_key', value: 'AIzaSyTestKey123');

      await tester.pumpWidget(
        ProviderScope(
          overrides: buildOverrides(),
          child: const MaterialApp(home: ChatScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Google Gemini (gemini-3.8-flash)'));
      await tester.pumpAndSettle();

      // Search by partial display name: 'lite'
      await tester.enterText(
        find.widgetWithText(TextField, 'Search models by name or ID...'),
        'lite',
      );
      await tester.pumpAndSettle();

      expect(find.text('Gemini 3.5 Flash Lite'), findsOneWidget);
      expect(find.text('Gemini 3.8 Flash'), findsNothing);

      // Search by exact ID: 'gemini-2.5-flash'
      await tester.enterText(
        find.widgetWithText(TextField, 'Search models by name or ID...'),
        'gemini-2.5-flash',
      );
      await tester.pumpAndSettle();

      expect(find.text('Gemini 2.5 Flash'), findsOneWidget);
      expect(find.text('Gemini 3.5 Flash Lite'), findsNothing);

      // Search yielding no match
      await tester.enterText(
        find.widgetWithText(TextField, 'Search models by name or ID...'),
        'nonexistent-model-xyz',
      );
      await tester.pumpAndSettle();

      expect(
        find.text('No models match "nonexistent-model-xyz"'),
        findsOneWidget,
      );
    });

    // =========================================================================
    // 4. OpenRouter vendor/model IDs remain unchanged & switching isolates IDs
    // =========================================================================
    testWidgets(
      'OpenRouter tab retains exact vendor prefixes and switches provider cleanly',
      (tester) async {
        await mockStorage.write(
          key: 'openrouter_api_key',
          value: 'sk-or-v1-testkey123',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: buildOverrides(),
            child: const MaterialApp(home: ChatScreen()),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Google Gemini (gemini-3.8-flash)'));
        await tester.pumpAndSettle();

        // Switch to OpenRouter tab in picker
        await tester.tap(find.text('OpenRouter'));
        await tester.pumpAndSettle();

        // Verify exact unstripped vendor model IDs
        expect(find.text('openai/gpt-4o-mini'), findsOneWidget);
        expect(find.text('openai/gpt-4o'), findsOneWidget);

        // Select OpenAI GPT-4o routed via OpenRouter
        await tester.tap(find.text('GPT-4o (OpenRouter)'));
        await tester.pumpAndSettle();

        // Verify AppBar updated to OpenRouter with exact model ID
        expect(find.text('OpenRouter (openai/gpt-4o)'), findsOneWidget);
      },
    );

    // =========================================================================
    // 5. Active conversation is locked and cannot silently switch model
    // =========================================================================
    testWidgets(
      'conversation with messages is locked and preserves historical model',
      (tester) async {
        final container = ProviderContainer(overrides: buildOverrides());

        await tester.runAsync(() async {
          final conv = await repository.createConversation(
            title: 'Historical Chat',
            providerId: ProviderCatalog.openAiProviderId,
            modelId: 'gpt-3.5-turbo-historical',
          );
          await repository.saveMessage(
            ChatMessage(
              id: 'm1',
              conversationId: conv.id,
              text: 'Hello historic AI',
              isUser: true,
              timestamp: DateTime.now().toUtc(),
              status: MessageStatus.completed,
            ),
          );
          await container
              .read(chatNotifierProvider.notifier)
              .loadConversation(conv.id);
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: ChatScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('OpenAI (gpt-3.5-turbo-historical)'), findsOneWidget);

        // Tap the AppBar model indicator
        await tester.tap(find.text('OpenAI (gpt-3.5-turbo-historical)'));
        await tester.pumpAndSettle();

        // Verify locked dialog and unverified historical badge
        expect(find.text('Conversation Model'), findsOneWidget);
        expect(
          find.textContaining('Active conversations are bound'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Historical / Unverified in latest catalog'),
          findsOneWidget,
        );
        expect(
          find.text('Start New Chat with Different Model'),
          findsOneWidget,
        );
      },
    );

    // =========================================================================
    // 6. In-chat health indicators render distinct states without color reliance
    // =========================================================================
    testWidgets(
      'in-chat health indicator renders quotaExceeded and authError',
      (tester) async {
        await apiKeyStorage.saveApiKeyForProvider(
          ProviderCatalog.geminiProviderId,
          'AIzaSyTestKey123',
        );

        final container = ProviderContainer(overrides: buildOverrides());

        // Simulate a quotaExceeded health state
        container
            .read(geminiHealthProvider.notifier)
            .recordFailure(
              const AiRateLimitException(
                'You have exceeded your monthly quota for Gemini.',
                statusCode: 429,
                isQuotaExceeded: true,
              ),
            );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: ChatScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Check compact pill in AppBar and error banner below
        expect(find.text('Quota Exhausted'), findsOneWidget);
        expect(
          find.textContaining('API quota or credits exhausted for Gemini'),
          findsOneWidget,
        );

        // Verify composer remains completely usable
        expect(find.byType(TextField), findsOneWidget);
        final textField = tester.widget<TextField>(find.byType(TextField));
        expect(textField.enabled, isTrue);
      },
    );

    testWidgets('in-chat health indicator renders networkError with retry', (
      tester,
    ) async {
      await apiKeyStorage.saveApiKeyForProvider(
        ProviderCatalog.geminiProviderId,
        'AIzaSyTestKey123',
      );

      final container = ProviderContainer(overrides: buildOverrides());

      container
          .read(geminiHealthProvider.notifier)
          .recordFailure(
            const AiNetworkException('Failed host lookup: google.com'),
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: ChatScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Network Error'), findsOneWidget);
      expect(
        find.textContaining('Network error connecting to Gemini'),
        findsOneWidget,
      );
      expect(find.text('Test Connection'), findsOneWidget);
    });

    // =========================================================================
    // 7. Chat request failure updates health state & routes to correct provider
    // =========================================================================
    testWidgets(
      'sending a message routes to selected provider and records success in health state',
      (tester) async {
        await apiKeyStorage.saveApiKeyForProvider(
          ProviderCatalog.openAiProviderId,
          'sk-proj-testkey123',
        );

        final container = ProviderContainer(overrides: buildOverrides());
        container
            .read(chatNotifierProvider.notifier)
            .setProviderAndModel(
              ProviderCatalog.openAiProviderId,
              'gpt-4o-mini',
            );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: ChatScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Send a message
        await tester.enterText(
          find.byType(TextField),
          'Test question for OpenAI',
        );
        await tester.pump();
        await tester.runAsync(() async {
          await tester.tap(find.byTooltip('Send message'));
          await Future.delayed(const Duration(milliseconds: 200));
        });
        await tester.pumpAndSettle();

        // Verify routed to mockOpenAi with exact modelId
        expect(mockOpenAi.sentModels, contains('gpt-4o-mini'));
        expect(mockOpenAi.sentHistories.isNotEmpty, isTrue);

        // Verify health state recorded success
        final openAiHealth = container.read(openAiHealthProvider);
        expect(openAiHealth.status, ProviderHealthStatus.connected);
      },
    );

    testWidgets(
      'chat request failure updates provider health state with specific classification',
      (tester) async {
        await apiKeyStorage.saveApiKeyForProvider(
          ProviderCatalog.geminiProviderId,
          'AIzaSyTestKey123',
        );

        mockGemini.sendError = const AiAuthException(
          'API key invalid',
          statusCode: 401,
        );

        final container = ProviderContainer(overrides: buildOverrides());

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: ChatScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Send message
        await tester.enterText(find.byType(TextField), 'Trigger auth error');
        await tester.pump();
        await tester.runAsync(() async {
          await tester.tap(find.byTooltip('Send message'));
          await Future.delayed(const Duration(milliseconds: 200));
        });
        await tester.pumpAndSettle();

        // Verify health transitioned to authError
        final health = container.read(geminiHealthProvider);
        expect(health.status, ProviderHealthStatus.authError);

        // Verify in-chat error banner displays
        expect(
          find.textContaining('Authentication failed for Gemini'),
          findsOneWidget,
        );
      },
    );
  });
}
