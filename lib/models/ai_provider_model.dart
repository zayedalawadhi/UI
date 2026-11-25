import 'package:flutter/foundation.dart';

/// Origin and discovery status of an AI model metadata object.
enum ModelOrigin {
  /// Bundled as an offline default fallback in the app codebase.
  bundledDefault,

  /// Discovered and verified dynamically from the provider REST API.
  dynamicDiscovery,

  /// Stored in historical conversation or unverified against current API.
  historicalUnverified,
}

/// Metadata describing a specific AI model supported by a provider.
@immutable
class AiModelInfo {
  const AiModelInfo({
    required this.id,
    required this.name,
    required this.providerId,
    required this.description,
    this.isDefault = false,
    this.origin = ModelOrigin.bundledDefault,
    this.contextLength,
    this.isChatSupported = true,
    this.supportedGenerationMethods,
  });

  /// Unique model identifier sent to the provider REST API.
  final String id;

  /// User-friendly display name.
  final String name;

  /// Provider identifier this model belongs to (e.g. 'gemini', 'openai', 'openrouter').
  final String providerId;

  /// Brief description of the model capabilities and cost profile.
  final String description;

  /// Whether this model is the initial default for its provider.
  final bool isDefault;

  /// Origin of this model metadata (bundled default, dynamically discovered, or historical).
  final ModelOrigin origin;

  /// Optional context token limit, if reported by the provider.
  final int? contextLength;

  /// Whether this model is confirmed or candidate for chat completions.
  final bool isChatSupported;

  /// Optional list of generation methods reported by the provider (e.g. Gemini).
  final List<String>? supportedGenerationMethods;

  AiModelInfo copyWith({
    String? id,
    String? name,
    String? providerId,
    String? description,
    bool? isDefault,
    ModelOrigin? origin,
    int? contextLength,
    bool? isChatSupported,
    List<String>? supportedGenerationMethods,
  }) {
    return AiModelInfo(
      id: id ?? this.id,
      name: name ?? this.name,
      providerId: providerId ?? this.providerId,
      description: description ?? this.description,
      isDefault: isDefault ?? this.isDefault,
      origin: origin ?? this.origin,
      contextLength: contextLength ?? this.contextLength,
      isChatSupported: isChatSupported ?? this.isChatSupported,
      supportedGenerationMethods:
          supportedGenerationMethods ?? this.supportedGenerationMethods,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AiModelInfo &&
        other.id == id &&
        other.name == name &&
        other.providerId == providerId &&
        other.description == description &&
        other.isDefault == isDefault &&
        other.origin == origin &&
        other.contextLength == contextLength &&
        other.isChatSupported == isChatSupported;
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    providerId,
    description,
    isDefault,
    origin,
    contextLength,
    isChatSupported,
  );

  @override
  String toString() =>
      'AiModelInfo(id: $id, name: "$name", provider: $providerId, origin: $origin)';
}

/// Metadata describing an AI provider supported by the application.
@immutable
class AiProviderInfo {
  const AiProviderInfo({
    required this.id,
    required this.name,
    required this.defaultModelId,
    required this.supportedModels,
  });

  /// Provider identifier (e.g. 'gemini', 'openai').
  final String id;

  /// User-friendly display name.
  final String name;

  /// Initial default model identifier.
  final String defaultModelId;

  /// List of supported models for this provider.
  final List<AiModelInfo> supportedModels;
}

/// Centralized catalog of supported AI providers and models.
class ProviderCatalog {
  static const String geminiProviderId = 'gemini';
  static const String openAiProviderId = 'openai';
  static const String openRouterId = 'openrouter';

  static const String geminiDefaultModel = 'gemini-3.8-flash';
  static const String openAiDefaultModel = 'gpt-4o-mini';
  static const String openRouterDefaultModel = 'openai/gpt-4o-mini';

  static const List<AiModelInfo> geminiModels = [
    AiModelInfo(
      id: 'gemini-3.8-flash',
      name: 'Gemini 3.8 Flash',
      providerId: geminiProviderId,
      description:
          'Flagship Flash model: High-speed, multimodal, high-intelligence',
      isDefault: true,
    ),
    AiModelInfo(
      id: 'gemini-3.5-flash',
      name: 'Gemini 3.5 Flash',
      providerId: geminiProviderId,
      description: 'Production-grade balanced speed and reasoning',
    ),
    AiModelInfo(
      id: 'gemini-3.5-flash-lite',
      name: 'Gemini 3.5 Flash Lite',
      providerId: geminiProviderId,
      description:
          'Ultra-fast, lowest latency and cost-optimized foundation model',
    ),
    AiModelInfo(
      id: 'gemini-2.5-flash',
      name: 'Gemini 2.5 Flash',
      providerId: geminiProviderId,
      description: 'Hybrid reasoning and high-speed generative model',
    ),
  ];

  static const List<AiModelInfo> openAiModels = [
    AiModelInfo(
      id: 'gpt-4o-mini',
      name: 'GPT-4o mini',
      providerId: openAiProviderId,
      description: 'Cost-conscious, fast, and intelligent small model',
      isDefault: true,
    ),
    AiModelInfo(
      id: 'gpt-4o',
      name: 'GPT-4o',
      providerId: openAiProviderId,
      description: 'High-intelligence flagship multimodal model',
    ),
    AiModelInfo(
      id: 'gpt-3.5-turbo',
      name: 'GPT-3.5 Turbo',
      providerId: openAiProviderId,
      description: 'Legacy high-speed text generation model',
    ),
  ];

  static const List<AiModelInfo> openRouterModels = [
    AiModelInfo(
      id: 'openai/gpt-4o-mini',
      name: 'GPT-4o mini (OpenRouter)',
      providerId: openRouterId,
      description: 'OpenAI GPT-4o mini routed via OpenRouter',
      isDefault: true,
    ),
    AiModelInfo(
      id: 'openai/gpt-4o',
      name: 'GPT-4o (OpenRouter)',
      providerId: openRouterId,
      description: 'OpenAI flagship GPT-4o routed via OpenRouter',
    ),
    AiModelInfo(
      id: 'openai/gpt-3.5-turbo',
      name: 'GPT-3.5 Turbo (OpenRouter)',
      providerId: openRouterId,
      description: 'OpenAI GPT-3.5 Turbo routed via OpenRouter',
    ),
    AiModelInfo(
      id: 'google/gemini-2.5-flash',
      name: 'Gemini 2.5 Flash (OpenRouter)',
      providerId: openRouterId,
      description: 'Google Gemini 2.5 Flash routed via OpenRouter',
    ),
  ];

  static const List<AiProviderInfo> providers = [
    AiProviderInfo(
      id: geminiProviderId,
      name: 'Google Gemini',
      defaultModelId: geminiDefaultModel,
      supportedModels: geminiModels,
    ),
    AiProviderInfo(
      id: openAiProviderId,
      name: 'OpenAI',
      defaultModelId: openAiDefaultModel,
      supportedModels: openAiModels,
    ),
    AiProviderInfo(
      id: openRouterId,
      name: 'OpenRouter',
      defaultModelId: openRouterDefaultModel,
      supportedModels: openRouterModels,
    ),
  ];

  /// Retrieves provider info by its [providerId], or null if unsupported.
  static AiProviderInfo? getProvider(String providerId) {
    try {
      return providers.firstWhere((p) => p.id == providerId);
    } catch (_) {
      return null;
    }
  }

  /// Returns user-friendly provider display name.
  static String getProviderName(String providerId) {
    return getProvider(providerId)?.name ?? providerId;
  }

  /// Returns user-friendly model display name.
  static String getModelName(String providerId, String modelId) {
    final provider = getProvider(providerId);
    if (provider == null) return modelId;
    try {
      return provider.supportedModels.firstWhere((m) => m.id == modelId).name;
    } catch (_) {
      return modelId;
    }
  }

  /// Returns whether a given [modelId] is registered for [providerId].
  static bool isValidModel(String providerId, String modelId) {
    final provider = getProvider(providerId);
    if (provider == null) return false;
    return provider.supportedModels.any((m) => m.id == modelId);
  }
}
