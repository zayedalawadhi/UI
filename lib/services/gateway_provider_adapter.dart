import 'package:dio/dio.dart';
import '../models/ai_exception.dart';
import '../models/ai_provider_model.dart';
import '../models/chat_message.dart';
import 'ai_provider.dart';
import 'backend_gateway_service.dart';

/// Adapter implementing [AiProvider] that routes chat requests through [BackendGatewayService].
///
/// Enables seamless integration with existing ChatNotifier, ModelCatalogProviders,
/// and UI state management without requiring direct provider API keys in the Flutter app.
class GatewayProviderAdapter implements AiProvider {
  GatewayProviderAdapter({
    required this.id,
    required this.displayName,
    required this.defaultModelId,
    required this.supportedModelIds,
    required BackendGatewayService gatewayService,
  }) : _gatewayService = gatewayService;

  @override
  final String id;

  @override
  final String displayName;

  @override
  final String defaultModelId;

  @override
  final List<String> supportedModelIds;

  final BackendGatewayService _gatewayService;

  /// In gateway mode, the provider is configured if the backend gateway reports
  /// that credentials for this provider are configured and ready on the server.
  @override
  Future<bool> isConfigured() async {
    try {
      final readiness = await _gatewayService.checkProviderReadiness(id);
      if (readiness.status != 'unknown') {
        return readiness.isReady;
      }
      return _gatewayService.checkHealth();
    } catch (_) {
      return _gatewayService.checkHealth();
    }
  }

  @override
  Future<String> sendMessage({
    required List<ChatMessage> history,
    String? modelId,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    CancelToken? cancelToken,
    void Function(TokenUsage)? onUsageReceived,
  }) {
    return _gatewayService.sendMessage(
      provider: id,
      modelId: modelId ?? defaultModelId,
      history: history,
      systemInstruction: systemInstruction,
      generationConfig: generationConfig,
      cancelToken: cancelToken,
      onUsageReceived: onUsageReceived,
    );
  }

  @override
  Stream<String> sendMessageStream({
    required List<ChatMessage> history,
    String? modelId,
    CancelToken? cancelToken,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    void Function(TokenUsage)? onUsageReceived,
  }) {
    return _gatewayService.sendMessageStream(
      provider: id,
      modelId: modelId ?? defaultModelId,
      history: history,
      systemInstruction: systemInstruction,
      generationConfig: generationConfig,
      cancelToken: cancelToken,
      onUsageReceived: onUsageReceived,
    );
  }

  @override
  Future<bool> testConnection() async {
    try {
      final healthy = await _gatewayService.testProviderConnection(id);
      if (!healthy) {
        throw AiNetworkException(
          'Provider "$id" is not ready on backend gateway at ${_gatewayService.config.baseUrl}.',
        );
      }
      return true;
    } on AiNetworkException {
      rethrow;
    } catch (e) {
      throw AiNetworkException(
        'Backend gateway at ${_gatewayService.config.baseUrl} is not reachable: $e',
      );
    }
  }

  @override
  Future<List<AiModelInfo>> fetchAvailableModels() {
    return _gatewayService.fetchAvailableModels(providerId: id);
  }
}
