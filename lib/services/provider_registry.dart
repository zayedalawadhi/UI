import '../models/ai_provider_model.dart';
import 'ai_provider.dart';
import 'backend_gateway_service.dart';
import 'gateway_provider_adapter.dart';
import 'gemini_service.dart';
import 'openai_service.dart';
import 'openrouter_service.dart';

/// Central registry mapping provider identifiers to their active [AiProvider] instances.
class AiProviderRegistry {
  AiProviderRegistry({
    required GeminiService geminiService,
    required OpenAiService openAiService,
    OpenRouterService? openRouterService,
  }) : _providers = {
         ProviderCatalog.geminiProviderId: geminiService,
         ProviderCatalog.openAiProviderId: openAiService,
         ProviderCatalog.openRouterId: ?openRouterService,
       };

  AiProviderRegistry.custom(Map<String, AiProvider> providers)
    : _providers = Map.of(providers);

  /// Factory creating a registry backed by the unified backend gateway for Gemini and OpenAI,
  /// while keeping OpenRouter direct (or optional direct fallbacks).
  factory AiProviderRegistry.withGateway({
    required BackendGatewayService gatewayService,
    OpenRouterService? openRouterService,
  }) {
    return AiProviderRegistry.custom({
      ProviderCatalog.geminiProviderId: GatewayProviderAdapter(
        id: ProviderCatalog.geminiProviderId,
        displayName: 'Google Gemini',
        defaultModelId: ProviderCatalog.geminiDefaultModel,
        supportedModelIds: ProviderCatalog.geminiModels
            .map((m) => m.id)
            .toList(),
        gatewayService: gatewayService,
      ),
      ProviderCatalog.openAiProviderId: GatewayProviderAdapter(
        id: ProviderCatalog.openAiProviderId,
        displayName: 'OpenAI',
        defaultModelId: ProviderCatalog.openAiDefaultModel,
        supportedModelIds: ProviderCatalog.openAiModels
            .map((m) => m.id)
            .toList(),
        gatewayService: gatewayService,
      ),
      ProviderCatalog.openRouterId: ?openRouterService,
    });
  }

  final Map<String, AiProvider> _providers;

  /// Retrieves the [AiProvider] instance for [providerId].
  /// Throws [ArgumentError] if the provider ID is unsupported.
  AiProvider getProvider(String providerId) {
    final provider = _providers[providerId.toLowerCase()];
    if (provider == null) {
      throw ArgumentError(
        'Unsupported AI provider "$providerId". Available providers: ${_providers.keys.join(', ')}',
      );
    }
    return provider;
  }

  /// Returns whether a provider is registered for [providerId].
  bool hasProvider(String providerId) {
    return _providers.containsKey(providerId.toLowerCase());
  }

  /// Registers or overrides a provider in the registry.
  void registerProvider(AiProvider provider) {
    _providers[provider.id.toLowerCase()] = provider;
  }

  /// List of all registered provider instances.
  List<AiProvider> get allProviders => _providers.values.toList();

  /// Alias for [allProviders].
  List<AiProvider> get providers => allProviders;
}
