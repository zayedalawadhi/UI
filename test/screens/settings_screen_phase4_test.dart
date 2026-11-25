import 'package:ai_core/app_providers.dart';
import 'package:ai_core/models/ai_exception.dart';
import 'package:ai_core/models/ai_provider_model.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/screens/settings_screen.dart';
import 'package:ai_core/services/api_key_storage.dart';
import 'package:ai_core/services/gemini_service.dart';
import 'package:ai_core/services/openai_service.dart';
import 'package:ai_core/services/openrouter_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class MockSecureStorage extends FlutterSecureStorage {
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

class FakeGeminiService extends Fake implements GeminiService {
  FakeGeminiService({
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
  bool connectionSuccess = true;
  Exception? connectionError;

  List<AiModelInfo>? modelsToReturn;
  Exception? modelFetchError;

  @override
  Future<bool> isConfigured() async => isKeyConfigured;

  @override
  Future<bool> testConnection() async {
    if (connectionError != null) throw connectionError!;
    return connectionSuccess;
  }

  @override
  Future<List<AiModelInfo>> fetchAvailableModels() async {
    if (modelFetchError != null) throw modelFetchError!;
    return modelsToReturn ?? [];
  }

  @override
  Future<String> sendMessage({
    required List<ChatMessage> history,
    String? modelId,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    void Function(TokenUsage)? onUsageReceived,
  }) async {
    return 'Fake response';
  }
}

class FakeOpenAiService extends Fake implements OpenAiService {
  FakeOpenAiService({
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
  bool connectionSuccess = true;
  Exception? connectionError;

  List<AiModelInfo>? modelsToReturn;
  Exception? modelFetchError;

  @override
  Future<bool> isConfigured() async => isKeyConfigured;

  @override
  Future<bool> testConnection() async {
    if (connectionError != null) throw connectionError!;
    return connectionSuccess;
  }

  @override
  Future<List<AiModelInfo>> fetchAvailableModels() async {
    if (modelFetchError != null) throw modelFetchError!;
    return modelsToReturn ?? [];
  }

  @override
  Future<String> sendMessage({
    required List<ChatMessage> history,
    String? modelId,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    void Function(TokenUsage)? onUsageReceived,
  }) async {
    return 'Fake response';
  }
}

class FakeOpenRouterService extends Fake implements OpenRouterService {
  FakeOpenRouterService({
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
  bool connectionSuccess = true;
  Exception? connectionError;

  List<AiModelInfo>? modelsToReturn;
  Exception? modelFetchError;

  @override
  Future<bool> isConfigured() async => isKeyConfigured;

  @override
  Future<bool> testConnection() async {
    if (connectionError != null) throw connectionError!;
    return connectionSuccess;
  }

  @override
  Future<List<AiModelInfo>> fetchAvailableModels() async {
    if (modelFetchError != null) throw modelFetchError!;
    return modelsToReturn ?? [];
  }

  @override
  Future<String> sendMessage({
    required List<ChatMessage> history,
    String? modelId,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    void Function(TokenUsage)? onUsageReceived,
  }) async {
    return 'Fake response';
  }
}

void main() {
  group('SettingsScreen Phase 4.3 UI & Synchronization Tests', () {
    late MockSecureStorage secureStorage;
    late ApiKeyStorage apiKeyStorage;
    late FakeGeminiService mockGemini;
    late FakeOpenAiService mockOpenAi;
    late FakeOpenRouterService mockOpenRouter;

    setUp(() {
      secureStorage = MockSecureStorage();
      apiKeyStorage = ApiKeyStorage(storage: secureStorage);

      mockGemini = FakeGeminiService(
        id: ProviderCatalog.geminiProviderId,
        displayName: 'Google Gemini',
        defaultModelId: ProviderCatalog.geminiDefaultModel,
        supportedModelIds: ['gemini-3.8-flash', 'gemini-2.5-flash'],
      );

      mockOpenAi = FakeOpenAiService(
        id: ProviderCatalog.openAiProviderId,
        displayName: 'OpenAI',
        defaultModelId: ProviderCatalog.openAiDefaultModel,
        supportedModelIds: ['gpt-4o-mini', 'gpt-4o'],
      );

      mockOpenRouter = FakeOpenRouterService(
        id: ProviderCatalog.openRouterId,
        displayName: 'OpenRouter',
        defaultModelId: ProviderCatalog.openRouterDefaultModel,
        supportedModelIds: ['openai/gpt-4o-mini'],
      );
    });

    Widget createWidget({
      ProviderHealthState? geminiHealth,
      ProviderCatalogState? geminiCatalog,
    }) {
      return ProviderScope(
        overrides: [
          apiKeyStorageProvider.overrideWithValue(apiKeyStorage),
          if (geminiHealth != null)
            geminiHealthProvider.overrideWith(
              (ref) => ProviderHealthNotifier(
                providerId: ProviderCatalog.geminiProviderId,
                provider: mockGemini,
                hasKeyInitially:
                    geminiHealth.status != ProviderHealthStatus.unconfigured,
              )..state = geminiHealth,
            ),
          if (geminiCatalog != null)
            geminiCatalogProvider.overrideWith(
              (ref) => ProviderCatalogNotifier(
                providerId: ProviderCatalog.geminiProviderId,
                provider: mockGemini,
                initialDefaults: ProviderCatalog.geminiModels,
              )..state = geminiCatalog,
            ),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      );
    }

    testWidgets('renders Model Catalog card and Refresh Models button', (
      tester,
    ) async {
      await tester.pumpWidget(createWidget());
      await tester.pumpAndSettle();

      expect(find.text('Model Catalog'), findsOneWidget);
      expect(find.text('Bundled Defaults'), findsOneWidget);
      expect(find.text('Refresh Models'), findsOneWidget);
      expect(find.text('Test Connection'), findsOneWidget);
    });

    testWidgets(
      'displays authError status correctly with distinct badge and advice',
      (tester) async {
        const authErrorState = ProviderHealthState(
          providerId: ProviderCatalog.geminiProviderId,
          status: ProviderHealthStatus.authError,
          message: 'Invalid Gemini API key (401)',
        );

        // Save a key first so keyStatusAsync is true
        await apiKeyStorage.saveApiKey('AIzaSyTestKey12345');

        await tester.pumpWidget(createWidget(geminiHealth: authErrorState));
        await tester.pumpAndSettle();

        expect(find.text('Google Gemini: Invalid Credentials'), findsOneWidget);
        expect(find.text('Auth Failed'), findsOneWidget);
        expect(
          find.textContaining(
            'Check that you copied the complete, active API key',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('displays quotaExceeded status correctly with billing advice', (
      tester,
    ) async {
      const quotaState = ProviderHealthState(
        providerId: ProviderCatalog.geminiProviderId,
        status: ProviderHealthStatus.quotaExceeded,
        message: 'Insufficient credits or quota exhausted',
      );

      await apiKeyStorage.saveApiKey('AIzaSyTestKey12345');

      await tester.pumpWidget(createWidget(geminiHealth: quotaState));
      await tester.pumpAndSettle();

      expect(
        find.text('Google Gemini: Insufficient Credits / Quota'),
        findsOneWidget,
      );
      expect(find.text('Quota / Credits'), findsOneWidget);
      expect(
        find.textContaining('Check your billing page to add credits'),
        findsOneWidget,
      );
    });

    testWidgets('displays rateLimited status correctly with wait advice', (
      tester,
    ) async {
      const rateLimitState = ProviderHealthState(
        providerId: ProviderCatalog.geminiProviderId,
        status: ProviderHealthStatus.rateLimited,
        message: 'Rate limit exceeded (HTTP 429)',
      );

      await apiKeyStorage.saveApiKey('AIzaSyTestKey12345');

      await tester.pumpWidget(createWidget(geminiHealth: rateLimitState));
      await tester.pumpAndSettle();

      expect(find.text('Google Gemini: Rate Limited'), findsOneWidget);
      expect(find.text('Rate Limited'), findsOneWidget);
      expect(
        find.textContaining(
          'Please wait a moment before sending more requests',
        ),
        findsOneWidget,
      );
    });

    testWidgets('displays serverUnavailable status correctly', (tester) async {
      const serverDownState = ProviderHealthState(
        providerId: ProviderCatalog.geminiProviderId,
        status: ProviderHealthStatus.serverUnavailable,
        message: 'Google servers 503 unavailable',
      );

      await apiKeyStorage.saveApiKey('AIzaSyTestKey12345');

      await tester.pumpWidget(createWidget(geminiHealth: serverDownState));
      await tester.pumpAndSettle();

      expect(find.text('Google Gemini: Server Unavailable'), findsOneWidget);
      expect(find.text('Server Down'), findsOneWidget);
    });

    testWidgets('displays networkError status correctly', (tester) async {
      const netErrorState = ProviderHealthState(
        providerId: ProviderCatalog.geminiProviderId,
        status: ProviderHealthStatus.networkError,
        message: 'Connection timed out',
      );

      await apiKeyStorage.saveApiKey('AIzaSyTestKey12345');

      await tester.pumpWidget(createWidget(geminiHealth: netErrorState));
      await tester.pumpAndSettle();

      expect(find.text('Google Gemini: Network Error'), findsOneWidget);
      expect(find.text('Network Error'), findsOneWidget);
    });

    testWidgets(
      'triggers Refresh Models and displays discovery count on success',
      (tester) async {
        await apiKeyStorage.saveApiKey('AIzaSyTestKey12345');

        mockGemini.modelsToReturn = [
          const AiModelInfo(
            id: 'gemini-2.5-flash',
            name: 'Gemini 2.5 Flash',
            providerId: ProviderCatalog.geminiProviderId,
            description: 'Dynamic 1',
            origin: ModelOrigin.dynamicDiscovery,
          ),
          const AiModelInfo(
            id: 'gemini-3.8-flash',
            name: 'Gemini 3.8 Flash',
            providerId: ProviderCatalog.geminiProviderId,
            description: 'Dynamic 2',
            origin: ModelOrigin.dynamicDiscovery,
          ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              apiKeyStorageProvider.overrideWithValue(apiKeyStorage),
              geminiServiceProvider.overrideWithValue(mockGemini),
            ],
            child: const MaterialApp(home: SettingsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Tap Refresh Models
        final refreshButton = find.text('Refresh Models');
        expect(refreshButton, findsOneWidget);
        await tester.tap(refreshButton);
        await tester.pumpAndSettle();

        // Verify success SnackBar
        expect(
          find.text('Successfully discovered 2 models from Google Gemini.'),
          findsOneWidget,
        );
        // Verify dynamic badge in catalog card
        expect(find.text('Dynamically Synced'), findsOneWidget);
        expect(
          find.textContaining('2 models available (verified via API)'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'failed refresh preserves previous catalog and displays error notice',
      (tester) async {
        await apiKeyStorage.saveApiKey('AIzaSyTestKey12345');

        mockGemini.modelFetchError = const AiNetworkException(
          'Network unreachable',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              apiKeyStorageProvider.overrideWithValue(apiKeyStorage),
              geminiServiceProvider.overrideWithValue(mockGemini),
            ],
            child: const MaterialApp(home: SettingsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Tap Refresh Models
        await tester.tap(find.text('Refresh Models'));
        await tester.pumpAndSettle();

        // Verify error SnackBar
        expect(
          find.textContaining('Failed to refresh models: Network unreachable'),
          findsOneWidget,
        );
        // Bundled defaults still preserved
        expect(find.text('Bundled Defaults'), findsOneWidget);
        expect(
          find.textContaining('4 models available (offline defaults)'),
          findsOneWidget,
        );
      },
    );

    testWidgets('test connection button executes and displays success dialog', (
      tester,
    ) async {
      await apiKeyStorage.saveApiKey('AIzaSyTestKey12345');
      mockGemini.connectionSuccess = true;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiKeyStorageProvider.overrideWithValue(apiKeyStorage),
            geminiServiceProvider.overrideWithValue(mockGemini),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Tap Test Connection
      await tester.tap(find.text('Test Connection'));
      await tester.pumpAndSettle();

      expect(find.text('Google Gemini Connected'), findsOneWidget);
      expect(find.text('OK'), findsOneWidget);
    });

    testWidgets('OpenAI tab maintains independent catalog and model refresh', (
      tester,
    ) async {
      await apiKeyStorage.saveOpenAiApiKey('sk-proj-testOpenAiKey12345');
      mockOpenAi.modelsToReturn = [
        const AiModelInfo(
          id: 'gpt-4o-mini',
          name: 'GPT-4o mini',
          providerId: ProviderCatalog.openAiProviderId,
          description: 'Small smart model',
          origin: ModelOrigin.dynamicDiscovery,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiKeyStorageProvider.overrideWithValue(apiKeyStorage),
            openAiServiceProvider.overrideWithValue(mockOpenAi),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to OpenAI tab
      await tester.tap(find.text('OpenAI'));
      await tester.pumpAndSettle();

      expect(find.text('OpenAI is Configured'), findsOneWidget);
      final refreshButtons = find.text('Refresh Models');
      await tester.tap(refreshButtons.first);
      await tester.pumpAndSettle();

      expect(
        find.text('Successfully discovered 1 models from OpenAI.'),
        findsOneWidget,
      );
    });

    testWidgets(
      'OpenRouter tab maintains independent catalog and model refresh',
      (tester) async {
        await apiKeyStorage.saveOpenRouterApiKey(
          'sk-or-v1-testOpenRouterKey12345',
        );
        mockOpenRouter.modelsToReturn = [
          const AiModelInfo(
            id: 'openai/gpt-4o-mini',
            name: 'OpenAI: GPT-4o-mini',
            providerId: ProviderCatalog.openRouterId,
            description: 'Routed model',
            origin: ModelOrigin.dynamicDiscovery,
          ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              apiKeyStorageProvider.overrideWithValue(apiKeyStorage),
              openRouterServiceProvider.overrideWithValue(mockOpenRouter),
            ],
            child: const MaterialApp(home: SettingsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Switch to OpenRouter tab
        await tester.tap(find.text('OpenRouter'));
        await tester.pumpAndSettle();

        expect(find.text('OpenRouter is Configured'), findsOneWidget);
        final refreshButtons = find.text('Refresh Models');
        await tester.tap(refreshButtons.first);
        await tester.pumpAndSettle();

        expect(
          find.text('Successfully discovered 1 models from OpenRouter.'),
          findsOneWidget,
        );
      },
    );
  });
}
