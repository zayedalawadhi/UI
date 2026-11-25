import 'package:dio/dio.dart';
import '../models/ai_provider_model.dart';
import '../models/chat_message.dart';
import '../models/generation_config.dart';
import '../models/token_usage.dart';

export '../models/generation_config.dart';
export '../models/token_usage.dart';

/// Contract that all AI model providers (Gemini, OpenAI, OpenRouter, etc.) must implement.
abstract class AiProvider {
  /// Unique provider identifier (e.g. 'gemini', 'openai', 'openrouter').
  String get id;

  /// Human-readable display name for the provider.
  String get displayName;

  /// Default model identifier.
  String get defaultModelId;

  /// List of supported model identifiers.
  List<String> get supportedModelIds;

  /// Checks whether an API key is configured and present in secure storage.
  Future<bool> isConfigured();

  /// Sends the conversation history to the provider and returns the generated text.
  Future<String> sendMessage({
    required List<ChatMessage> history,
    String? modelId,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    void Function(TokenUsage)? onUsageReceived,
  });

  /// Sends the conversation history to the provider and yields incremental response chunks.
  ///
  /// Providers that support streaming override this method to yield tokens as they arrive via SSE.
  /// The default implementation safely falls back to calling [sendMessage] and yielding the full response.
  Stream<String> sendMessageStream({
    required List<ChatMessage> history,
    String? modelId,
    CancelToken? cancelToken,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    void Function(TokenUsage)? onUsageReceived,
  }) async* {
    final response = await sendMessage(
      history: history,
      modelId: modelId,
      systemInstruction: systemInstruction,
      generationConfig: generationConfig,
      onUsageReceived: onUsageReceived,
    );
    yield response;
  }

  /// Tests connectivity and API key validity using a lightweight, non-generation request.
  /// Returns true on success, or throws an [AiException] subclass on failure.
  Future<bool> testConnection();

  /// Dynamically retrieves available models from the provider REST API.
  ///
  /// Returns a list of [AiModelInfo] representing models available under the configured credentials.
  /// Filters for chat/generation capabilities where reliable capability information exists.
  ///
  /// Throws:
  /// - [AiApiKeyMissingException] if no key is configured.
  /// - [AiAuthException] on HTTP 401 / 403 authentication failures.
  /// - [AiRateLimitException] on HTTP 429 / 402 quota or rate limit failures.
  /// - [AiNetworkException] on connection drops, DNS failures, or timeouts.
  /// - [AiServerException] on 5xx server issues.
  Future<List<AiModelInfo>> fetchAvailableModels();
}
