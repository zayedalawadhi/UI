import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../models/ai_exception.dart';
import '../models/ai_provider_model.dart';
import '../models/chat_message.dart';
import 'ai_provider.dart';
import 'api_key_storage.dart';
import 'sse_parser.dart';

/// Base exception for OpenAI-specific errors, extending the normalized [AiException].
class OpenAiException extends AiException {
  const OpenAiException(super.message, {super.statusCode});
}

/// Service that communicates with the official OpenAI REST API (Chat Completions).
///
/// Source of truth: https://platform.openai.com/docs/api-reference/chat
/// Endpoint: POST https://api.openai.com/v1/chat/completions
class OpenAiService implements AiProvider {
  /// Official base URL for OpenAI REST API v1.
  static const String baseUrl = 'https://api.openai.com/v1';

  OpenAiService({required ApiKeyStorage apiKeyStorage, Dio? dio, String? model})
    : _apiKeyStorage = apiKeyStorage,
      _dio = _initDio(dio),
      model = model ?? defaultModel;

  final ApiKeyStorage _apiKeyStorage;
  final Dio _dio;

  /// Default OpenAI model ID.
  /// Selected as gpt-4o-mini per official documentation for cost efficiency, speed, and general intelligence.
  static const String defaultModel = 'gpt-4o-mini';

  /// Currently configured default model ID.
  final String model;

  @override
  String get id => ProviderCatalog.openAiProviderId;

  @override
  String get displayName => 'OpenAI';

  @override
  String get defaultModelId => defaultModel;

  @override
  List<String> get supportedModelIds =>
      ProviderCatalog.openAiModels.map((m) => m.id).toList();

  @override
  Future<bool> isConfigured() => _apiKeyStorage.hasOpenAiApiKey();

  static Dio _initDio(Dio? dio) {
    if (dio == null) {
      return _createDefaultDio();
    }
    if (dio.options.baseUrl.isEmpty) {
      dio.options.baseUrl = baseUrl;
    }
    return dio;
  }

  static Dio _createDefaultDio() {
    return Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: const Duration(seconds: 15),
        sendTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 30),
        headers: {'Content-Type': 'application/json'},
      ),
    );
  }

  /// Sends conversation history to OpenAI and returns generated assistant response text.
  List<Map<String, dynamic>> _buildOpenAiMessages(
    List<ChatMessage> history,
    String? systemInstruction,
    String effectiveModel,
  ) {
    final messages = <Map<String, dynamic>>[];
    if (systemInstruction != null && systemInstruction.trim().isNotEmpty) {
      messages.add({'role': 'system', 'content': systemInstruction.trim()});
    }

    final hasAttachments = history.any((m) => m.attachments.isNotEmpty);
    if (hasAttachments) {
      // Validate model capability
      final isTextOnlyModel =
          effectiveModel.startsWith('o1-mini') ||
          effectiveModel.contains('instruct') ||
          effectiveModel == 'gpt-3.5-turbo';
      if (isTextOnlyModel) {
        throw OpenAiException(
          'Model "$effectiveModel" does not support file or image attachments. Please switch to a vision-capable model such as GPT-4o or GPT-4o mini.',
        );
      }
    }

    for (final message in history) {
      if (message.attachments.isEmpty) {
        if (message.text.trim().isNotEmpty) {
          messages.add({
            'role': message.isUser ? 'user' : 'assistant',
            'content': message.text,
          });
        }
      } else {
        final contentParts = <Map<String, dynamic>>[];
        if (message.text.trim().isNotEmpty) {
          contentParts.add({'type': 'text', 'text': message.text});
        }
        for (final att in message.attachments) {
          final file = File(att.localPath);
          if (!file.existsSync()) {
            throw OpenAiException(
              'Attachment file not found: "${att.fileName}". The file may have been moved, deleted, or cannot be accessed on disk.',
            );
          }
          if (att.isImage) {
            try {
              final bytes = file.readAsBytesSync();
              final base64Data = base64Encode(bytes);
              contentParts.add({
                'type': 'image_url',
                'image_url': {'url': 'data:${att.mimeType};base64,$base64Data'},
              });
            } catch (e) {
              throw OpenAiException(
                'Failed to read image attachment "${att.fileName}": $e',
              );
            }
          } else if (att.isText) {
            try {
              final text = file.readAsStringSync();
              contentParts.add({
                'type': 'text',
                'text': 'Attachment [${att.fileName}]:\n```\n$text\n```',
              });
            } catch (e) {
              throw OpenAiException(
                'Failed to read text attachment "${att.fileName}": $e',
              );
            }
          } else if (att.isPdf) {
            throw const OpenAiException(
              'Direct binary PDF input is not supported by standard OpenAI chat completions models. Please convert pages to images or use plain text/Markdown.',
            );
          }
        }
        if (contentParts.isNotEmpty) {
          messages.add({
            'role': message.isUser ? 'user' : 'assistant',
            'content': contentParts,
          });
        }
      }
    }
    return messages;
  }

  /// Injects generation hyperparameters into the OpenAI request body.
  void _applyGenerationConfig(
    Map<String, dynamic> requestBody,
    String model,
    GenerationConfig? config,
  ) {
    if (config == null || config.isUnset) return;
    config.validate();
    final isReasoningModel = model.startsWith('o1') || model.startsWith('o3');
    if (isReasoningModel) {
      if (config.maxOutputTokens != null) {
        requestBody['max_completion_tokens'] = config.maxOutputTokens;
      }
    } else {
      if (config.temperature != null) {
        requestBody['temperature'] = config.temperature;
      }
      if (config.topP != null) {
        requestBody['top_p'] = config.topP;
      }
      if (config.maxOutputTokens != null) {
        requestBody['max_tokens'] = config.maxOutputTokens;
      }
    }
  }

  @override
  Future<String> sendMessage({
    required List<ChatMessage> history,
    String? modelId,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    void Function(TokenUsage)? onUsageReceived,
  }) async {
    generationConfig?.validate();

    if (history.isEmpty) {
      throw ArgumentError('Conversation history cannot be empty.');
    }

    final hasNonEmpty = history.any(
      (m) => m.text.trim().isNotEmpty || m.attachments.isNotEmpty,
    );
    if (!hasNonEmpty) {
      throw ArgumentError(
        'Conversation contains no messages with text or attachments.',
      );
    }

    final apiKey = await _apiKeyStorage.getOpenAiApiKey();
    if (apiKey == null || apiKey.isEmpty) {
      throw const AiApiKeyMissingException('OpenAI');
    }

    if (!ApiKeyStorage.isValidKeyFormat(apiKey)) {
      throw const AiAuthException(
        'The stored OpenAI API key contains invalid characters. Please update your key in Settings.',
      );
    }

    final effectiveModel = (modelId != null && modelId.isNotEmpty)
        ? modelId
        : model;

    final messages = _buildOpenAiMessages(
      history,
      systemInstruction,
      effectiveModel,
    );

    final requestBody = <String, dynamic>{
      'model': effectiveModel,
      'messages': messages,
    };
    _applyGenerationConfig(requestBody, effectiveModel, generationConfig);

    try {
      final response = await _dio.post(
        '/chat/completions',
        data: requestBody,
        options: Options(headers: {'Authorization': 'Bearer $apiKey'}),
      );

      if (response.data is Map<String, dynamic>) {
        final usage = _extractOpenAiUsage(
          data: response.data as Map<String, dynamic>,
          modelId: effectiveModel,
        );
        if (usage != null) {
          onUsageReceived?.call(usage);
        }
      }

      return _parseResponse(response.data);
    } on DioException catch (e) {
      throw _handleDioError(e);
    } catch (e) {
      if (e is AiException) rethrow;
      throw OpenAiException('Unexpected error interacting with OpenAI: $e');
    }
  }

  /// Sends conversation history to OpenAI and yields incremental text response tokens via SSE.
  @override
  Stream<String> sendMessageStream({
    required List<ChatMessage> history,
    String? modelId,
    CancelToken? cancelToken,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    void Function(TokenUsage)? onUsageReceived,
  }) async* {
    generationConfig?.validate();

    if (history.isEmpty) {
      throw ArgumentError('Conversation history cannot be empty.');
    }

    final hasNonEmpty = history.any(
      (m) => m.text.trim().isNotEmpty || m.attachments.isNotEmpty,
    );
    if (!hasNonEmpty) {
      throw ArgumentError(
        'Conversation contains no messages with text or attachments.',
      );
    }

    final apiKey = await _apiKeyStorage.getOpenAiApiKey();
    if (apiKey == null || apiKey.isEmpty) {
      throw const AiApiKeyMissingException('OpenAI');
    }

    if (!ApiKeyStorage.isValidKeyFormat(apiKey)) {
      throw const AiAuthException(
        'The stored OpenAI API key contains invalid characters. Please update your key in Settings.',
      );
    }

    final effectiveModel = (modelId != null && modelId.isNotEmpty)
        ? modelId
        : model;

    final messages = _buildOpenAiMessages(
      history,
      systemInstruction,
      effectiveModel,
    );

    final requestBody = <String, dynamic>{
      'model': effectiveModel,
      'messages': messages,
      'stream': true,
      'stream_options': {'include_usage': true},
    };
    _applyGenerationConfig(requestBody, effectiveModel, generationConfig);

    Response<ResponseBody> response;
    try {
      response = await _dio.post<ResponseBody>(
        '/chat/completions',
        data: requestBody,
        options: Options(
          responseType: ResponseType.stream,
          headers: {
            'Authorization': 'Bearer $apiKey',
            'Accept': 'text/event-stream',
          },
        ),
        cancelToken: cancelToken,
      );
    } on DioException catch (e) {
      if (cancelToken?.isCancelled ?? false) rethrow;
      final extracted = await extractDioStreamingError(e);
      throw _handleDioError(extracted);
    } catch (e) {
      if (e is AiException) rethrow;
      throw OpenAiException('Unexpected error interacting with OpenAI: $e');
    }

    final responseBody = response.data;
    if (responseBody == null) {
      throw const AiEmptyResponseException('OpenAI');
    }

    final sseStream = const SseParser().parseByteStream(responseBody.stream);
    var yieldedAnyText = false;
    TokenUsage? lastReportedUsage;

    try {
      await for (final event in sseStream) {
        if (cancelToken?.isCancelled ?? false) break;

        final rawData = event.data.trim();
        if (rawData.isEmpty) continue;
        if (rawData == '[DONE]') break;

        dynamic decoded;
        try {
          decoded = jsonDecode(rawData);
        } catch (_) {
          continue;
        }

        if (decoded is! Map<String, dynamic>) continue;

        if (decoded.containsKey('usage') &&
            decoded['usage'] is Map<String, dynamic>) {
          final usage = _extractOpenAiUsage(
            data: decoded,
            modelId: effectiveModel,
          );
          if (usage != null) {
            lastReportedUsage = usage;
          }
        }

        if (decoded.containsKey('error')) {
          final errorObj = decoded['error'];
          String errorMsg = '';
          if (errorObj is Map<String, dynamic>) {
            errorMsg = (errorObj['message'] as String?) ?? '';
          } else if (errorObj is String) {
            errorMsg = errorObj;
          }
          final sanitized = _sanitizeErrorMessage(errorMsg);
          throw OpenAiException(
            sanitized.isNotEmpty
                ? 'OpenAI streaming error: $sanitized'
                : 'OpenAI streaming error occurred.',
          );
        }

        final choices = decoded['choices'];
        if (choices == null || choices is! List || choices.isEmpty) {
          continue;
        }

        final firstChoice = choices.first;
        if (firstChoice is! Map<String, dynamic>) continue;

        final finishReason = firstChoice['finish_reason'] as String?;
        if (finishReason == 'content_filter') {
          throw const AiContentBlockedException(
            'OpenAI blocked response due to content safety filters.',
          );
        }

        final delta = firstChoice['delta'];
        if (delta is Map<String, dynamic>) {
          final content = delta['content'];
          if (content is String && content.isNotEmpty) {
            yieldedAnyText = true;
            yield content;
          }
        }
      }

      if (lastReportedUsage != null && !(cancelToken?.isCancelled ?? false)) {
        onUsageReceived?.call(lastReportedUsage);
      }
    } on DioException catch (e) {
      if (cancelToken?.isCancelled ?? false) rethrow;
      final extracted = await extractDioStreamingError(e);
      throw _handleDioError(extracted);
    } catch (e) {
      if (e is AiException) rethrow;
      throw OpenAiException('Unexpected error during OpenAI streaming: $e');
    }

    if (!yieldedAnyText && !(cancelToken?.isCancelled ?? false)) {
      throw const AiEmptyResponseException('OpenAI');
    }
  }

  /// Extracts authoritative [TokenUsage] from OpenAI response data or streaming chunk.
  TokenUsage? _extractOpenAiUsage({
    required Map<String, dynamic> data,
    required String modelId,
    String providerId = ProviderCatalog.openAiProviderId,
  }) {
    final rawUsage = data['usage'];
    if (rawUsage is! Map<String, dynamic>) return null;

    final promptTokens = (rawUsage['prompt_tokens'] as num?)?.toInt();
    final completionTokens = (rawUsage['completion_tokens'] as num?)?.toInt();
    final totalTokens = (rawUsage['total_tokens'] as num?)?.toInt();

    int? cachedTokens;
    final promptDetails = rawUsage['prompt_tokens_details'];
    if (promptDetails is Map<String, dynamic>) {
      cachedTokens = (promptDetails['cached_tokens'] as num?)?.toInt();
    }

    int? reasoningTokens;
    final completionDetails = rawUsage['completion_tokens_details'];
    if (completionDetails is Map<String, dynamic>) {
      reasoningTokens = (completionDetails['reasoning_tokens'] as num?)
          ?.toInt();
    }

    if (promptTokens == null &&
        completionTokens == null &&
        totalTokens == null) {
      return null;
    }

    return TokenUsage(
      id: const Uuid().v4(),
      messageId: '',
      conversationId: '',
      providerId: providerId,
      modelId: modelId,
      promptTokens: promptTokens,
      completionTokens: completionTokens,
      totalTokens: totalTokens,
      cachedPromptTokens: cachedTokens,
      reasoningTokens: reasoningTokens,
      status: TokenUsageStatus.reported,
      createdAt: DateTime.now().toUtc(),
    );
  }

  /// Verifies OpenAI API key connectivity using the free GET /models endpoint.
  @override
  Future<bool> testConnection() async {
    final apiKey = await _apiKeyStorage.getOpenAiApiKey();
    if (apiKey == null || apiKey.isEmpty) {
      throw const AiApiKeyMissingException('OpenAI');
    }

    if (!ApiKeyStorage.isValidKeyFormat(apiKey)) {
      throw const AiAuthException(
        'The stored OpenAI API key contains invalid characters. Please update your key in Settings.',
      );
    }

    try {
      final response = await _dio.get(
        '/models',
        options: Options(headers: {'Authorization': 'Bearer $apiKey'}),
      );
      return response.statusCode == 200;
    } on DioException catch (e) {
      throw _handleDioError(e);
    } catch (e) {
      if (e is AiException) rethrow;
      throw OpenAiException('Unexpected error verifying OpenAI API key: $e');
    }
  }

  /// Dynamically retrieves available models from direct OpenAI API (GET /v1/models).
  ///
  /// **Limitation**: The official OpenAI `/models` REST endpoint returns all models
  /// accessible to the account (including embedding, audio, TTS, and moderation models)
  /// without exposing endpoint capability flags or context lengths.
  ///
  /// To ensure safety and prevent non-chat models from being selected for chat completions,
  /// this method applies conservative, documented filtering:
  /// 1. Excludes explicitly non-chat model families (audio, embeddings, dall-e, moderation, legacy completions, realtime).
  /// 2. Accepts models matching known chat model families (`gpt-`, `o1`, `o3`, `chatgpt-`) and curated catalog models.
  @override
  Future<List<AiModelInfo>> fetchAvailableModels() async {
    final apiKey = await _apiKeyStorage.getOpenAiApiKey();
    if (apiKey == null || apiKey.isEmpty) {
      throw const AiApiKeyMissingException('OpenAI');
    }

    if (!ApiKeyStorage.isValidKeyFormat(apiKey)) {
      throw const AiAuthException(
        'The stored OpenAI API key contains invalid characters. Please update your key in Settings.',
      );
    }

    try {
      final response = await _dio.get(
        '/models',
        options: Options(headers: {'Authorization': 'Bearer $apiKey'}),
      );

      final data = response.data;
      if (data == null || data is! Map<String, dynamic>) {
        throw const AiEmptyResponseException(
          'Invalid response structure received from OpenAI models endpoint.',
        );
      }

      final modelsList = data['data'];
      if (modelsList == null || modelsList is! List) {
        return [];
      }

      final List<AiModelInfo> result = [];
      for (final raw in modelsList) {
        if (raw is! Map<String, dynamic>) continue;

        final modelId = raw['id'] as String?;
        if (modelId == null || modelId.trim().isEmpty) continue;

        final trimmedId = modelId.trim();

        // Check if model is suitable for chat completions
        if (!_isPotentialChatModel(trimmedId)) {
          continue;
        }

        // Look up curated metadata if available
        final curated = ProviderCatalog.openAiModels
            .where((m) => m.id == trimmedId)
            .firstOrNull;

        final name = curated?.name ?? _formatModelName(trimmedId);
        final description =
            curated?.description ?? 'OpenAI $trimmedId foundation model';

        result.add(
          AiModelInfo(
            id: trimmedId,
            name: name,
            providerId: id,
            description: description,
            isDefault: trimmedId == defaultModel,
            origin: ModelOrigin.dynamicDiscovery,
            contextLength: curated?.contextLength,
            isChatSupported: true,
          ),
        );
      }

      return result;
    } on DioException catch (e) {
      throw _handleDioError(e);
    } catch (e) {
      if (e is AiException) rethrow;
      throw OpenAiException('Unexpected error retrieving OpenAI models: $e');
    }
  }

  /// Conservative check for chat capability based on OpenAI naming conventions and exclusions.
  static bool _isPotentialChatModel(String modelId) {
    final lower = modelId.toLowerCase();

    // 1. Curated known chat models are always supported
    if (ProviderCatalog.openAiModels.any((m) => m.id == modelId)) {
      return true;
    }

    // 2. Reject non-chat model families explicitly
    if (lower.startsWith('text-embedding-') ||
        lower.startsWith('embedding-') ||
        lower.startsWith('whisper-') ||
        lower.startsWith('tts-') ||
        lower.startsWith('audio-') ||
        lower.startsWith('dall-e-') ||
        lower.startsWith('text-moderation-') ||
        lower.startsWith('omni-moderation-') ||
        lower.startsWith('davinci-') ||
        lower.startsWith('babbage-') ||
        lower.startsWith('curie-') ||
        lower.startsWith('ada-') ||
        lower.contains('realtime')) {
      return false;
    }

    // 3. Match recognized chat prefixes
    return lower.startsWith('gpt-') ||
        lower.startsWith('o1') ||
        lower.startsWith('o3') ||
        lower.startsWith('chatgpt-');
  }

  static String _formatModelName(String modelId) {
    if (modelId.startsWith('gpt-')) {
      return 'GPT-${modelId.substring(4)}';
    }
    return modelId;
  }

  /// Parses the OpenAI chat completion response payload.
  String _parseResponse(dynamic data) {
    if (data == null || data is! Map<String, dynamic>) {
      throw const AiEmptyResponseException(
        'Invalid response structure received from OpenAI.',
      );
    }

    final choices = data['choices'];
    if (choices == null || choices is! List || choices.isEmpty) {
      throw const AiEmptyResponseException(
        'OpenAI returned no completion choices in the response.',
      );
    }

    final firstChoice = choices.first;
    if (firstChoice is! Map<String, dynamic>) {
      throw const AiEmptyResponseException(
        'Malformed choice object received from OpenAI.',
      );
    }

    final message = firstChoice['message'];
    if (message == null || message is! Map<String, dynamic>) {
      throw const AiEmptyResponseException(
        'No message object found in OpenAI completion choice.',
      );
    }

    final content = message['content'];
    if (content == null || content is! String || content.trim().isEmpty) {
      throw const AiEmptyResponseException(
        'OpenAI returned empty text content.',
      );
    }

    return content.trim();
  }

  /// Maps DioException to normalized AiException subclasses without exposing keys.
  AiException _handleDioError(DioException error) {
    final errorType = error.type;
    final statusCode = error.response?.statusCode;
    final underlyingError = error.error;
    final underlyingMessage = underlyingError != null
        ? underlyingError.toString()
        : (error.message ?? '');

    // Sanitized diagnostic logging
    debugPrint(
      '[OpenAiService Diagnostic] type=$errorType, '
      'status=$statusCode, '
      'underlying=${underlyingError?.runtimeType}: ${_cleanUnderlying(underlyingMessage)}',
    );

    if (errorType == DioExceptionType.badResponse) {
      final responseData = error.response?.data;
      String apiErrorMessage = '';
      String? errorCode;

      if (responseData is Map<String, dynamic>) {
        final errorObj = responseData['error'];
        if (errorObj is Map<String, dynamic>) {
          apiErrorMessage = (errorObj['message'] as String?) ?? '';
          errorCode = errorObj['code'] as String?;
        } else if (errorObj is String) {
          apiErrorMessage = errorObj;
        }
      } else if (responseData is String) {
        apiErrorMessage = responseData;
      }

      final sanitizedMessage = _sanitizeErrorMessage(apiErrorMessage);

      switch (statusCode) {
        case 400:
          return AiBadRequestException(
            sanitizedMessage.isNotEmpty
                ? 'Invalid request (400): $sanitizedMessage'
                : 'Invalid request sent to OpenAI API.',
          );
        case 401:
          return AiAuthException(
            sanitizedMessage.isNotEmpty
                ? 'Authentication error (401): $sanitizedMessage'
                : 'Invalid OpenAI API key. Please check your key in Settings.',
            statusCode: 401,
          );
        case 403:
          return AiAuthException(
            sanitizedMessage.isNotEmpty
                ? 'Access forbidden (403): $sanitizedMessage'
                : 'OpenAI API key does not have permission or region is not supported.',
            statusCode: 403,
          );
        case 404:
          return AiNotFoundException(
            sanitizedMessage.isNotEmpty
                ? 'Model or endpoint not found (404): $sanitizedMessage'
                : 'The requested model ($model) was not found on OpenAI.',
          );
        case 429:
          final isQuota =
              errorCode == 'insufficient_quota' ||
              sanitizedMessage.toLowerCase().contains('quota');
          return AiRateLimitException(
            sanitizedMessage.isNotEmpty
                ? (isQuota
                      ? 'OpenAI quota exceeded: $sanitizedMessage'
                      : 'OpenAI rate limit exceeded (429): $sanitizedMessage')
                : 'Rate limit or quota exceeded. Please check your OpenAI account and billing.',
            isQuotaExceeded: isQuota,
          );
        case 500:
        case 502:
        case 503:
        case 504:
          return AiServerException(
            'OpenAI servers temporarily unavailable (status $statusCode). Please try again shortly.',
            statusCode: statusCode,
          );
        default:
          return OpenAiException(
            sanitizedMessage.isNotEmpty
                ? 'OpenAI error ($statusCode): $sanitizedMessage'
                : 'Server returned error status code: $statusCode',
            statusCode: statusCode,
          );
      }
    }

    if (errorType == DioExceptionType.badCertificate) {
      return const AiNetworkException(
        'TLS/Certificate verification error connecting to OpenAI. Check device date/time settings.',
      );
    }

    if (errorType == DioExceptionType.connectionTimeout) {
      return const AiNetworkException(
        'Connection timeout: Timed out attempting to reach OpenAI servers. Please check your internet connection.',
      );
    }

    if (errorType == DioExceptionType.sendTimeout) {
      return const AiNetworkException(
        'Send timeout: Timed out sending request to OpenAI servers.',
      );
    }

    if (errorType == DioExceptionType.receiveTimeout) {
      return const AiNetworkException(
        'Receive timeout: Timed out waiting for OpenAI response.',
      );
    }

    if (errorType == DioExceptionType.cancel) {
      return const OpenAiException('Request was cancelled.');
    }

    final lowerMsg = underlyingMessage.toLowerCase();

    if (underlyingError is HandshakeException ||
        underlyingError is TlsException ||
        underlyingError is CertificateException ||
        lowerMsg.contains('handshake') ||
        lowerMsg.contains('certificate')) {
      return AiNetworkException(
        'TLS/SSL Handshake failed: Could not establish a secure connection with OpenAI. (${_cleanUnderlying(underlyingMessage)})',
      );
    }

    if (underlyingError is SocketException ||
        lowerMsg.contains('socket') ||
        lowerMsg.contains('host lookup') ||
        lowerMsg.contains('no address associated') ||
        lowerMsg.contains('network is unreachable') ||
        lowerMsg.contains('connection refused')) {
      if (lowerMsg.contains('host lookup') ||
          lowerMsg.contains('no address associated')) {
        return const AiNetworkException(
          'DNS resolution failed: Unable to resolve api.openai.com. Check device network configuration.',
        );
      }
      if (lowerMsg.contains('network is unreachable')) {
        return const AiNetworkException(
          'Network unreachable: Device has no active connection to the internet.',
        );
      }
      return AiNetworkException(
        'Network connection failed: ${_cleanUnderlying(underlyingMessage)}',
      );
    }

    if (underlyingError is HttpException) {
      return AiNetworkException(
        'HTTP protocol error: ${_cleanUnderlying(underlyingMessage)}',
      );
    }

    return OpenAiException(
      'Network request failed: ${_cleanUnderlying(underlyingMessage.isNotEmpty ? underlyingMessage : (error.message ?? errorType.name))}',
    );
  }

  /// Sanitizes messages to prevent OpenAI API keys from leaking into logs or errors.
  String _sanitizeErrorMessage(String message) {
    if (message.isEmpty) return message;
    return message.replaceAll(RegExp(r'sk-[0-9A-Za-z\-_]{20,}'), '[REDACTED]');
  }

  String _cleanUnderlying(String msg) {
    var cleaned = _sanitizeErrorMessage(msg);
    if (cleaned.startsWith('Exception: ')) {
      cleaned = cleaned.substring('Exception: '.length);
    }
    return cleaned;
  }
}
