import 'package:ai_core/models/ai_provider_model.dart';
import 'package:ai_core/services/api_key_storage.dart';
import 'package:ai_core/services/gemini_service.dart';
import 'package:ai_core/services/openai_service.dart';
import 'package:ai_core/services/openrouter_service.dart';
import 'package:ai_core/services/provider_registry.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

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
    return null;
  }
}

void main() {
  group('AiProviderRegistry', () {
    late GeminiService geminiService;
    late OpenAiService openAiService;
    late OpenRouterService openRouterService;
    late AiProviderRegistry registry;

    setUp(() {
      final storage = ApiKeyStorage(storage: MockStorage());
      geminiService = GeminiService(apiKeyStorage: storage);
      openAiService = OpenAiService(apiKeyStorage: storage);
      openRouterService = OpenRouterService(apiKeyStorage: storage);
      registry = AiProviderRegistry(
        geminiService: geminiService,
        openAiService: openAiService,
        openRouterService: openRouterService,
      );
    });

    test('registers gemini, openai, and openrouter providers', () {
      expect(registry.hasProvider(ProviderCatalog.geminiProviderId), isTrue);
      expect(registry.hasProvider(ProviderCatalog.openAiProviderId), isTrue);
      expect(registry.hasProvider(ProviderCatalog.openRouterId), isTrue);
      expect(registry.hasProvider('anthropic'), isFalse);
    });

    test('resolves gemini provider instance', () {
      final provider = registry.getProvider(ProviderCatalog.geminiProviderId);
      expect(provider, same(geminiService));
      expect(provider.id, 'gemini');
      expect(provider.displayName, 'Google Gemini');
    });

    test('resolves openai provider instance', () {
      final provider = registry.getProvider(ProviderCatalog.openAiProviderId);
      expect(provider, same(openAiService));
      expect(provider.id, 'openai');
      expect(provider.displayName, 'OpenAI');
    });

    test('resolves openrouter provider instance', () {
      final provider = registry.getProvider(ProviderCatalog.openRouterId);
      expect(provider, same(openRouterService));
      expect(provider.id, 'openrouter');
      expect(provider.displayName, 'OpenRouter');
    });

    test('throws ArgumentError on unknown provider ID', () {
      expect(
        () => registry.getProvider('claude-unsupported'),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('Unsupported AI provider'),
          ),
        ),
      );
    });

    test('exposes all registered providers in list', () {
      final all = registry.providers;
      expect(all.length, 3);
      expect(
        all.map((p) => p.id),
        containsAll(['gemini', 'openai', 'openrouter']),
      );
    });

    test(
      'supports backward-compatible construction without openRouterService',
      () {
        final legacyRegistry = AiProviderRegistry(
          geminiService: geminiService,
          openAiService: openAiService,
        );
        expect(
          legacyRegistry.hasProvider(ProviderCatalog.geminiProviderId),
          isTrue,
        );
        expect(
          legacyRegistry.hasProvider(ProviderCatalog.openAiProviderId),
          isTrue,
        );
        expect(
          legacyRegistry.hasProvider(ProviderCatalog.openRouterId),
          isFalse,
        );
        expect(legacyRegistry.providers.length, 2);
      },
    );
  });
}
