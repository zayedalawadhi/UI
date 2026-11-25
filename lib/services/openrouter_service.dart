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

/// Base exception for OpenRouter-specific errors, extending normalized [AiException].
class OpenRouterException extends AiException {
  const OpenRouterException(super.message, {super.statusCode});
}

/// Service that communicates with the official OpenRouter REST API.
///
/// Source of truth: https://openrouter.ai/docs
/// Base URL: https://openrouter.ai/api/v1
/// Chat completions: POST https://openrouter.ai/api/v1/chat/completions
/// Models list: GET https://openrouter.ai/api/v1/models
class OpenRouterService implements AiProvider {
  /// Official base URL for OpenRouter REST API v1.
  static const String baseUrl = 'https://openrouter.ai/api/v1';

  OpenRouterService({
    required ApiKeyStorage apiKeyStorage,
    Dio? dio,
    String? model,
  }) : _apiKeyStorage = apiKeyStorage,
       _dio = _initDio(dio),
       model = model ?? defaultModel;

  final ApiKeyStorage _apiKeyStorage;
  final Dio _dio;

  /// Default model ID for OpenRouter routing.
  static const String defaultModel = 'openai/gpt-4o-mini';

  /// Currently configured default model ID.
  final String model;

  @override
  String get id => ProviderCatalog.openRouterId;

  @override
  String get displayName => 'OpenRouter';

  @override
  String get defaultModelId => defaultModel;

  @override
  List<String> get supportedModelIds =>
      ProviderCatalog.openRouterModels.map((m) => m.id).toList();

  @override
  Future<bool> isConfigured() => _apiKeyStorage.hasOpenRouterApiKey();

  static Dio _initDio(Dio? dio) {
    if (dio == null) {
      return _createDefaultDio();
    }
    if (dio.options.baseUrl.isEmpty) {
      dio.options.baseUrl = baseUrl;
    }
    if (!dio.options.headers.containsKey('HTTP-Referer')) {
      dio.options.headers['HTTP-Referer'] = 'https://github.com/aicore';
    }
    if (!dio.options.headers.containsKey('X-Title')) {
      dio.options.headers['X-Title'] = 'AI Core';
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
        headers: {
          'Content-Type': 'application/json',
          'HTTP-Referer': 'https://github.com/aicore',
          'X-Title': 'AI Core',
        },
      ),
    );
  }

  /// Validates whether [modelId] supports vision/multimodal attachments.
  /// Rejects known text-only model families and models without vision indicators.
  static bool isModelVisionCapable(String modelId) {
    final lower = modelId.toLowerCase();

    // Explicit known text-only model families that do not support attachments
    final isExplicitlyTextOnly =
        lower.contains('o1-mini') ||
        lower.contains('o1-preview') ||
        lower.contains('gpt-3.5') ||
        lower.contains('claude-2') ||
        lower.contains('claude-instant') ||
        lower.contains('deepseek-chat') ||
        lower.contains('deepseek-coder') ||
        (lower.contains('llama-3') && !lower.contains('vision')) ||
        (lower.contains('mistral') && !lower.contains('pixtral'));

    if (isExplicitlyTextOnly) {
      return false;
    }

    // Supported multimodal/vision model families and keywords
    return lower.contains('gpt-4o') ||
        lower.contains('gpt-4-turbo') ||
        lower.contains('claude-3') ||
        lower.contains('gemini') ||
        lower.contains('vision') ||
        lower.contains('pixtral') ||
        lower.contains('qwen-vl') ||
        lower.contains('llava') ||
        lower.contains('minicpm-v') ||
        lower.contains('omni');
  }

  /// Sends conversation history to OpenRouter and returns generated assistant response text.
  List<Map<String, dynamic>> _buildOpenRouterMessages(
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
      if (!isModelVisionCapable(effectiveModel)) {
        throw OpenRouterException(
          'Model "$effectiveModel" does not support image or file attachments. Please select a multimodal model such as GPT-4o, Claude 3.5 Sonnet, or Gemini.',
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
            throw OpenRouterException(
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
              throw OpenRouterException(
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
              throw OpenRouterException(
                'Failed to read text attachment "${att.fileName}": $e',
              );
            }
          } else if (att.isPdf) {
            throw const OpenRouterException(
              'Direct binary PDF input is not supported by standard OpenRouter chat completions models. Please convert pages to images or use plain text/Markdown.',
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

  /// Injects generation hyperparameters into the OpenRouter request body.
  void _applyGenerationConfig(
    Map<String, dynamic> requestBody,
    GenerationConfig? config,
  ) {
    if (config == null || config.isUnset) return;
    config.validate();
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

    final apiKey = await _apiKeyStorage.getOpenRouterApiKey();
    if (apiKey == null || apiKey.isEmpty) {
      throw const AiApiKeyMissingException('OpenRouter');
    }

    if (!ApiKeyStorage.isValidKeyFormat(apiKey)) {
      throw const AiAuthException(
        'The stored OpenRouter API key contains invalid characters. Please update your key in Settings.',
      );
    }

    final effectiveModel = (modelId != null && modelId.isNotEmpty)
        ? modelId
        : model;

    final messages = _buildOpenRouterMessages(
      history,
      systemInstruction,
      effectiveModel,
    );

    final requestBody = <String, dynamic>{
      'model': effectiveModel,
      'messages': messages,
    };
    _applyGenerationConfig(requestBody, generationConfig);

    try {
      final response = await _dio.post(
        '/chat/completions',
        data: requestBody,
        options: Options(
          headers: {
            'Authorization': 'Bearer $apiKey',
            'HTTP-Referer': 'https://github.com/aicore',
            'X-Title': 'AI Core',
          },
        ),
      );

      if (response.data is Map<String, dynamic>) {
        final usage = _extractOpenRouterUsage(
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
      throw OpenRouterException(
        'Unexpected error interacting with OpenRouter: $e',
      );
    }
  }

  /// Sends conversation history to OpenRouter and yields incremental text response tokens via SSE.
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

    final apiKey = await _apiKeyStorage.getOpenRouterApiKey();
    if (apiKey == null || apiKey.isEmpty) {
      throw const AiApiKeyMissingException('OpenRouter');
    }

    if (!ApiKeyStorage.isValidKeyFormat(apiKey)) {
      throw const AiAuthException(
        'The stored OpenRouter API key contains invalid characters. Please update your key in Settings.',
      );
    }

    final effectiveModel = (modelId != null && modelId.isNotEmpty)
        ? modelId
        : model;

    final messages = _buildOpenRouterMessages(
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
    _applyGenerationConfig(requestBody, generationConfig);

    Response<ResponseBody> response;
    try {
      response = await _dio.post<ResponseBody>(
        '/chat/completions',
        data: requestBody,
        options: Options(
          responseType: ResponseType.stream,
          headers: {
            'Authorization': 'Bearer $apiKey',
            'HTTP-Referer': 'https://github.com/aicore',
            'X-Title': 'AI Core',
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
      throw OpenRouterException(
        'Unexpected error interacting with OpenRouter: $e',
      );
    }

    final responseBody = response.data;
    if (responseBody == null) {
      throw const AiEmptyResponseException('OpenRouter');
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
          final usage = _extractOpenRouterUsage(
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
          int? errorCode;
          if (errorObj is Map<String, dynamic>) {
            errorMsg = (errorObj['message'] as String?) ?? '';
            errorCode = errorObj['code'] as int?;
          } else if (errorObj is String) {
            errorMsg = errorObj;
          }
          final sanitized = _sanitizeMessage(errorMsg);
          if (errorCode == 402 || sanitized.toLowerCase().contains('credit')) {
            throw AiRateLimitException(
              sanitized.isNotEmpty
                  ? 'OpenRouter payment/quota required: $sanitized'
                  : 'Insufficient OpenRouter credits.',
              isQuotaExceeded: true,
            );
          }
          throw OpenRouterException(
            sanitized.isNotEmpty
                ? 'OpenRouter streaming error: $sanitized'
                : 'OpenRouter streaming error occurred.',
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
            'OpenRouter blocked response due to content safety filters.',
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
      throw OpenRouterException(
        'Unexpected error during OpenRouter streaming: $e',
      );
    }

    if (!yieldedAnyText && !(cancelToken?.isCancelled ?? false)) {
      throw const AiEmptyResponseException('OpenRouter');
    }
  }

  /// Extracts authoritative [TokenUsage] from OpenRouter response data or streaming chunk.
  TokenUsage? _extractOpenRouterUsage({
    required Map<String, dynamic> data,
    required String modelId,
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
      providerId: ProviderCatalog.openRouterId,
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

  /// Verifies OpenRouter API key connectivity using the free GET /models endpoint.
  @override
  Future<bool> testConnection() async {
    final apiKey = await _apiKeyStorage.getOpenRouterApiKey();
    if (apiKey == null || apiKey.isEmpty) {
      throw const AiApiKeyMissingException('OpenRouter');
    }

    if (!ApiKeyStorage.isValidKeyFormat(apiKey)) {
      throw const AiAuthException(
        'The stored OpenRouter API key contains invalid characters. Please update your key in Settings.',
      );
    }

    try {
      final response = await _dio.get(
        '/models',
        options: Options(
          headers: {
            'Authorization': 'Bearer $apiKey',
            'HTTP-Referer': 'https://github.com/aicore',
            'X-Title': 'AI Core',
          },
        ),
      );
      return response.statusCode == 200;
    } on DioException catch (e) {
      throw _handleDioError(e);
    } catch (e) {
      if (e is AiException) rethrow;
      throw OpenRouterException(
        'Unexpected error verifying OpenRouter API key: $e',
      );
    }
  }

  /// Dynamically retrieves available models from OpenRouter API (GET /api/v1/models).
  ///
  /// Preserves the full vendor-prefixed model ID (e.g. 'openai/gpt-4o-mini',
  /// 'google/gemini-2.5-flash', 'anthropic/claude-3.5-sonnet') and parses
  /// display names and context lengths without making per-model requests.
  @override
  Future<List<AiModelInfo>> fetchAvailableModels() async {
    final apiKey = await _apiKeyStorage.getOpenRouterApiKey();
    if (apiKey == null || apiKey.isEmpty) {
      throw const AiApiKeyMissingException('OpenRouter');
    }

    if (!ApiKeyStorage.isValidKeyFormat(apiKey)) {
      throw const AiAuthException(
        'The stored OpenRouter API key contains invalid characters. Please update your key in Settings.',
      );
    }

    try {
      final response = await _dio.get(
        '/models',
        options: Options(
          headers: {
            'Authorization': 'Bearer $apiKey',
            'HTTP-Referer': 'https://github.com/aicore',
            'X-Title': 'AI Core',
          },
        ),
      );

      final data = response.data;
      if (data == null || data is! Map<String, dynamic>) {
        throw const AiEmptyResponseException(
          'Invalid response structure received from OpenRouter models endpoint.',
        );
      }

      final modelsList = data['data'];
      if (modelsList == null || modelsList is! List) {
        return [];
      }

      final List<AiModelInfo> result = [];
      for (final raw in modelsList) {
        if (raw is! Map<String, dynamic>) continue;

        final rawId = raw['id'] as String?;
        if (rawId == null || rawId.trim().isEmpty) continue;

        final trimmedId = rawId.trim();
        final rawName = (raw['name'] as String?)?.trim();
        final displayName = (rawName != null && rawName.isNotEmpty)
            ? rawName
            : trimmedId;

        final description = (raw['description'] as String?)?.trim() ?? '';
        final contextLength = (raw['context_length'] as num?)?.toInt();

        result.add(
          AiModelInfo(
            id: trimmedId,
            name: displayName,
            providerId: id,
            description: description,
            isDefault: trimmedId == defaultModel,
            origin: ModelOrigin.dynamicDiscovery,
            contextLength: contextLength,
            isChatSupported: true,
          ),
        );
      }

      return result;
    } on DioException catch (e) {
      throw _handleDioError(e);
    } catch (e) {
      if (e is AiException) rethrow;
      throw OpenRouterException(
        'Unexpected error retrieving OpenRouter models: $e',
      );
    }
  }

  /// Parses the OpenRouter chat completion response payload.
  String _parseResponse(dynamic data) {
    if (data == null || data is! Map<String, dynamic>) {
      throw const AiEmptyResponseException(
        'Invalid response structure received from OpenRouter.',
      );
    }

    final choices = data['choices'];
    if (choices == null || choices is! List || choices.isEmpty) {
      throw const AiEmptyResponseException(
        'OpenRouter returned no completion choices in the response.',
      );
    }

    final firstChoice = choices.first;
    if (firstChoice is! Map<String, dynamic>) {
      throw const AiEmptyResponseException(
        'Malformed choice object received from OpenRouter.',
      );
    }

    final message = firstChoice['message'];
    if (message == null || message is! Map<String, dynamic>) {
      throw const AiEmptyResponseException(
        'No message object found in OpenRouter completion choice.',
      );
    }

    final content = message['content'];
    if (content == null || content is! String || content.trim().isEmpty) {
      throw const AiEmptyResponseException(
        'OpenRouter returned empty text content.',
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
      '[OpenRouterService Diagnostic] type=$errorType, '
      'status=$statusCode, '
      'underlying=${underlyingError?.runtimeType}',
    );

    // Timeout errors
    if (errorType == DioExceptionType.connectionTimeout ||
        errorType == DioExceptionType.sendTimeout ||
        errorType == DioExceptionType.receiveTimeout) {
      return const AiNetworkException(
        'OpenRouter connection timed out. Please check your internet connection and try again.',
      );
    }

    // DNS or socket connection failure
    if (errorType == DioExceptionType.connectionError ||
        underlyingError is SocketException) {
      return const AiNetworkException(
        'Unable to connect to OpenRouter. Please check your device network connection.',
      );
    }

    // HTTP Response errors
    if (statusCode != null) {
      final sanitizedMessage = _extractErrorMessage(error.response?.data);

      switch (statusCode) {
        case 401:
          return const AiAuthException(
            'Invalid or expired OpenRouter API key. Please check your key in Settings.',
            statusCode: 401,
          );
        case 402:
          return const AiRateLimitException(
            'Insufficient OpenRouter credits. Please add credits to your OpenRouter account to continue.',
            statusCode: 402,
            isQuotaExceeded: true,
          );
        case 403:
          return const AiAuthException(
            'Access forbidden by OpenRouter. Ensure your account is in good standing and your key is valid.',
            statusCode: 403,
          );
        case 404:
          return AiNotFoundException(
            sanitizedMessage.isNotEmpty
                ? sanitizedMessage
                : 'The requested model was not found on OpenRouter.',
          );
        case 429:
          final lower = sanitizedMessage.toLowerCase();
          final isQuota =
              lower.contains('quota') ||
              lower.contains('insufficient') ||
              lower.contains('credit');
          return AiRateLimitException(
            sanitizedMessage.isNotEmpty
                ? (isQuota
                      ? 'OpenRouter credit/quota exhausted: $sanitizedMessage'
                      : 'OpenRouter rate limit exceeded (429): $sanitizedMessage')
                : 'OpenRouter rate limit exceeded. Please wait a moment before trying again.',
            statusCode: 429,
            isQuotaExceeded: isQuota,
          );
        case 500:
        case 502:
        case 503:
          return AiServerException(
            'OpenRouter encountered a temporary server issue (HTTP $statusCode). Please try again shortly.',
            statusCode: statusCode,
          );
        default:
          if (sanitizedMessage.isNotEmpty) {
            return OpenRouterException(
              sanitizedMessage,
              statusCode: statusCode,
            );
          }
          return OpenRouterException(
            'OpenRouter request failed with HTTP $statusCode.',
            statusCode: statusCode,
          );
      }
    }

    return OpenRouterException(
      'An unexpected error occurred while contacting OpenRouter: $underlyingMessage',
    );
  }

  /// Extracts sanitized error message from response body.
  String _extractErrorMessage(dynamic responseData) {
    if (responseData == null) return '';
    try {
      if (responseData is Map<String, dynamic>) {
        final errorObj = responseData['error'];
        if (errorObj is Map<String, dynamic>) {
          final message = errorObj['message'];
          if (message is String && message.trim().isNotEmpty) {
            return _sanitizeMessage(message.trim());
          }
        } else if (errorObj is String && errorObj.trim().isNotEmpty) {
          return _sanitizeMessage(errorObj.trim());
        }
      }
    } catch (_) {}
    return '';
  }

  /// Strips potential key leaks from error strings.
  String _sanitizeMessage(String raw) {
    return raw
        .replaceAll(RegExp(r'sk-[a-zA-Z0-9_\-]{10,}'), '[REDACTED_KEY]')
        .replaceAll(RegExp(r'AIza[a-zA-Z0-9_\-]{10,}'), '[REDACTED_KEY]');
  }
}
