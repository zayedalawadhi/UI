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

/// Base class for all Gemini-related errors.
class GeminiException extends AiException {
  const GeminiException(super.message, {super.statusCode});
}

/// Thrown when no API key has been configured in local secure storage.
class GeminiApiKeyMissingException extends GeminiException
    implements AiApiKeyMissingException {
  const GeminiApiKeyMissingException()
    : super(
        'Gemini API key is not configured. Please open Settings and add your API key.',
      );
}

/// Thrown when an authentication or permission error occurs (HTTP 401 or 403).
class GeminiAuthException extends GeminiException implements AiAuthException {
  const GeminiAuthException(super.message, {super.statusCode});
}

/// Thrown when API quota or rate limits are exceeded (HTTP 429).
class GeminiRateLimitException extends GeminiException
    implements AiRateLimitException {
  const GeminiRateLimitException([
    super.message =
        'Rate limit or quota exceeded. Please wait a moment before trying again.',
    this.isQuotaExceeded = false,
  ]) : super(statusCode: 429);

  @override
  final bool isQuotaExceeded;
}

/// Thrown when an invalid argument or malformed request is sent (HTTP 400).
class GeminiBadRequestException extends GeminiException
    implements AiBadRequestException {
  const GeminiBadRequestException(super.message) : super(statusCode: 400);
}

/// Thrown when the requested model is not found (HTTP 404).
class GeminiNotFoundException extends GeminiException
    implements AiNotFoundException {
  const GeminiNotFoundException(super.message) : super(statusCode: 404);
}

/// Thrown when Gemini servers encounter an internal error (HTTP 500/503).
class GeminiServerException extends GeminiException
    implements AiServerException {
  const GeminiServerException(super.message, {super.statusCode});
}

/// Thrown when a network timeout or connection failure occurs.
class GeminiNetworkException extends GeminiException
    implements AiNetworkException {
  const GeminiNetworkException(super.message);
}

/// Thrown when the model response or prompt is blocked due to safety policies.
class GeminiContentBlockedException extends GeminiException
    implements AiContentBlockedException {
  const GeminiContentBlockedException([
    super.message = 'The response was blocked by Gemini safety filters.',
  ]);
}

/// Thrown when the model returns a response without any usable text parts.
class GeminiEmptyResponseException extends GeminiException
    implements AiEmptyResponseException {
  const GeminiEmptyResponseException([
    super.message = 'Gemini returned an empty response with no text.',
  ]);
}

/// Service that communicates with the official Google Gemini REST API.
///
/// Source of truth: https://ai.google.dev/gemini-api/docs
class GeminiService implements AiProvider {
  /// Official base URL for Google Generative Language REST API v1beta.
  static const String baseUrl =
      'https://generativelanguage.googleapis.com/v1beta';

  GeminiService({required ApiKeyStorage apiKeyStorage, Dio? dio, String? model})
    : _apiKeyStorage = apiKeyStorage,
      _dio = _initDio(dio),
      model = model ?? defaultModel;

  final ApiKeyStorage _apiKeyStorage;
  final Dio _dio;

  /// Default Gemini model ID.
  /// To change the model (e.g. to 'gemini-3.8-flash' or 'gemini-2.5-flash'),
  /// update this value or supply a different [model] to the constructor.
  static const String defaultModel = 'gemini-3.8-flash';

  /// Currently configured Gemini model ID.
  final String model;

  @override
  String get id => ProviderCatalog.geminiProviderId;

  @override
  String get displayName => 'Google Gemini';

  @override
  String get defaultModelId => defaultModel;

  @override
  List<String> get supportedModelIds =>
      ProviderCatalog.geminiModels.map((m) => m.id).toList();

  @override
  Future<bool> isConfigured() => _apiKeyStorage.hasApiKey();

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

  /// Sends the conversation history to Gemini and returns the generated text response.
  ///
  /// The request includes all [history] messages so Gemini can use previous context.
  ///
  /// Throws:
  /// - [GeminiApiKeyMissingException] if no key is configured in [ApiKeyStorage].
  /// - [ArgumentError] if [history] is empty or has no valid text.
  /// - [GeminiException] subclasses for various API, safety, and network failure modes.
  List<Map<String, dynamic>> _buildGeminiContents(List<ChatMessage> history) {
    final contents = <Map<String, dynamic>>[];
    for (final message in history) {
      final parts = <Map<String, dynamic>>[];
      if (message.text.trim().isNotEmpty) {
        parts.add({'text': message.text});
      }
      for (final att in message.attachments) {
        final file = File(att.localPath);
        if (!file.existsSync()) {
          throw GeminiBadRequestException(
            'Attachment file not found: "${att.fileName}". The file may have been moved, deleted, or cannot be accessed on disk.',
          );
        }
        try {
          final bytes = file.readAsBytesSync();
          final base64Data = base64Encode(bytes);
          parts.add({
            'inlineData': {'mimeType': att.mimeType, 'data': base64Data},
          });
        } catch (e) {
          throw GeminiException(
            'Failed to read attachment file "${att.fileName}": $e',
          );
        }
      }
      if (parts.isNotEmpty) {
        contents.add({'role': message.role, 'parts': parts});
      }
    }
    return contents;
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

    // Retrieve API key from secure storage.
    final apiKey = await _apiKeyStorage.getApiKey();
    if (apiKey == null || apiKey.isEmpty) {
      throw const GeminiApiKeyMissingException();
    }

    if (!ApiKeyStorage.isValidKeyFormat(apiKey)) {
      throw const GeminiAuthException(
        'The stored Gemini API key contains invalid characters (non-ASCII characters or spaces). Please update your key in Settings.',
      );
    }

    // Prepare Gemini payload contents.
    final contents = _buildGeminiContents(history);

    final requestBody = <String, dynamic>{'contents': contents};
    if (systemInstruction != null && systemInstruction.trim().isNotEmpty) {
      requestBody['systemInstruction'] = {
        'parts': [
          {'text': systemInstruction.trim()},
        ],
      };
    }

    if (generationConfig != null && !generationConfig.isUnset) {
      final genMap = <String, dynamic>{};
      if (generationConfig.temperature != null) {
        genMap['temperature'] = generationConfig.temperature;
      }
      if (generationConfig.topP != null) {
        genMap['topP'] = generationConfig.topP;
      }
      if (generationConfig.maxOutputTokens != null) {
        genMap['maxOutputTokens'] = generationConfig.maxOutputTokens;
      }
      if (genMap.isNotEmpty) {
        requestBody['generationConfig'] = genMap;
      }
    }

    final effectiveModel = (modelId != null && modelId.isNotEmpty)
        ? modelId
        : model;
    final endpoint = '/models/$effectiveModel:generateContent';

    try {
      final response = await _dio.post(
        endpoint,
        data: requestBody,
        options: Options(headers: {'x-goog-api-key': apiKey}),
      );

      if (response.data is Map<String, dynamic>) {
        final usage = _extractGeminiUsage(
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
      if (e is GeminiException) rethrow;
      throw GeminiException('Unexpected error interacting with Gemini: $e');
    }
  }

  /// Sends conversation history to Gemini and yields incremental text response tokens via SSE.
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

    final apiKey = await _apiKeyStorage.getApiKey();
    if (apiKey == null || apiKey.isEmpty) {
      throw const GeminiApiKeyMissingException();
    }

    if (!ApiKeyStorage.isValidKeyFormat(apiKey)) {
      throw const GeminiAuthException(
        'The stored Gemini API key contains invalid characters (non-ASCII characters or spaces). Please update your key in Settings.',
      );
    }

    final contents = _buildGeminiContents(history);

    final requestBody = <String, dynamic>{'contents': contents};
    if (systemInstruction != null && systemInstruction.trim().isNotEmpty) {
      requestBody['systemInstruction'] = {
        'parts': [
          {'text': systemInstruction.trim()},
        ],
      };
    }

    if (generationConfig != null && !generationConfig.isUnset) {
      final genMap = <String, dynamic>{};
      if (generationConfig.temperature != null) {
        genMap['temperature'] = generationConfig.temperature;
      }
      if (generationConfig.topP != null) {
        genMap['topP'] = generationConfig.topP;
      }
      if (generationConfig.maxOutputTokens != null) {
        genMap['maxOutputTokens'] = generationConfig.maxOutputTokens;
      }
      if (genMap.isNotEmpty) {
        requestBody['generationConfig'] = genMap;
      }
    }

    final effectiveModel = (modelId != null && modelId.isNotEmpty)
        ? modelId
        : model;
    final endpoint = '/models/$effectiveModel:streamGenerateContent?alt=sse';

    Response<ResponseBody> response;
    try {
      response = await _dio.post<ResponseBody>(
        endpoint,
        data: requestBody,
        options: Options(
          responseType: ResponseType.stream,
          headers: {'x-goog-api-key': apiKey, 'Accept': 'text/event-stream'},
        ),
        cancelToken: cancelToken,
      );
    } on DioException catch (e) {
      if (cancelToken?.isCancelled ?? false) rethrow;
      final extracted = await extractDioStreamingError(e);
      throw _handleDioError(extracted);
    } catch (e) {
      if (e is GeminiException) rethrow;
      throw GeminiException('Unexpected error interacting with Gemini: $e');
    }

    final responseBody = response.data;
    if (responseBody == null) {
      throw const GeminiEmptyResponseException(
        'Gemini returned an empty response stream.',
      );
    }

    final sseStream = const SseParser().parseByteStream(responseBody.stream);
    var yieldedAnyText = false;
    TokenUsage? lastReportedUsage;

    try {
      await for (final event in sseStream) {
        if (cancelToken?.isCancelled ?? false) break;

        final rawData = event.data.trim();
        if (rawData.isEmpty || rawData == '[DONE]') continue;

        dynamic decoded;
        try {
          decoded = jsonDecode(rawData);
        } catch (_) {
          continue;
        }

        if (decoded is! Map<String, dynamic>) continue;

        if (decoded.containsKey('usageMetadata')) {
          final usage = _extractGeminiUsage(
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
          throw GeminiException(
            sanitized.isNotEmpty
                ? 'Gemini streaming error: $sanitized'
                : 'Gemini streaming error occurred.',
          );
        }

        final promptFeedback = decoded['promptFeedback'];
        if (promptFeedback is Map<String, dynamic>) {
          final blockReason = promptFeedback['blockReason'];
          if (blockReason != null) {
            throw GeminiContentBlockedException(
              'Prompt blocked by Gemini: $blockReason',
            );
          }
        }

        final candidates = decoded['candidates'];
        if (candidates == null || candidates is! List || candidates.isEmpty) {
          continue;
        }

        final firstCandidate = candidates.first;
        if (firstCandidate is! Map<String, dynamic>) continue;

        final finishReason = firstCandidate['finishReason'];
        if (finishReason != null &&
            finishReason != 'STOP' &&
            finishReason != 'MAX_TOKENS') {
          if (finishReason == 'SAFETY') {
            throw const GeminiContentBlockedException(
              'Response blocked by Gemini due to safety policies.',
            );
          }
          if (finishReason == 'RECITATION') {
            throw const GeminiContentBlockedException(
              'Response blocked by Gemini due to recitation check.',
            );
          }
        }

        final content = firstCandidate['content'];
        if (content is! Map<String, dynamic>) continue;

        final parts = content['parts'];
        if (parts is! List) continue;

        for (final part in parts) {
          if (part is Map<String, dynamic>) {
            if (part['thought'] == true) continue;
            final text = part['text'];
            if (text is String && text.isNotEmpty) {
              yieldedAnyText = true;
              yield text;
            }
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
      if (e is GeminiException) rethrow;
      throw GeminiException('Unexpected error during Gemini streaming: $e');
    }

    if (!yieldedAnyText && !(cancelToken?.isCancelled ?? false)) {
      throw const GeminiEmptyResponseException(
        'Gemini completed streaming without returning any text.',
      );
    }
  }

  /// Extracts authoritative [TokenUsage] from Gemini response data or streaming chunk.
  TokenUsage? _extractGeminiUsage({
    required Map<String, dynamic> data,
    required String modelId,
  }) {
    final meta = data['usageMetadata'];
    if (meta is! Map<String, dynamic>) return null;

    final promptTokens = (meta['promptTokenCount'] as num?)?.toInt();
    final completionTokens = (meta['candidatesTokenCount'] as num?)?.toInt();
    final totalTokens = (meta['totalTokenCount'] as num?)?.toInt();
    final cachedTokens = (meta['cachedContentTokenCount'] as num?)?.toInt();
    final reasoningTokens = (meta['thoughtsTokenCount'] as num?)?.toInt();

    if (promptTokens == null &&
        completionTokens == null &&
        totalTokens == null) {
      return null;
    }

    return TokenUsage(
      id: const Uuid().v4(),
      messageId: '',
      conversationId: '',
      providerId: ProviderCatalog.geminiProviderId,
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

  /// Verifies Gemini API key connectivity without generating content.
  @override
  Future<bool> testConnection() async {
    final apiKey = await _apiKeyStorage.getApiKey();
    if (apiKey == null || apiKey.isEmpty) {
      throw const GeminiApiKeyMissingException();
    }

    if (!ApiKeyStorage.isValidKeyFormat(apiKey)) {
      throw const GeminiAuthException(
        'The stored Gemini API key contains invalid characters. Please update your key in Settings.',
      );
    }

    try {
      final response = await _dio.get(
        '/models',
        options: Options(headers: {'x-goog-api-key': apiKey}),
      );
      return response.statusCode == 200;
    } on DioException catch (e) {
      throw _handleDioError(e);
    } catch (e) {
      if (e is GeminiException) rethrow;
      throw GeminiException('Unexpected error verifying Gemini API key: $e');
    }
  }

  /// Dynamically retrieves available models from Google Gemini API.
  ///
  /// Filters for models supporting the 'generateContent' method to ensure
  /// compatibility with chat completions and excludes non-chat models (e.g. embeddings).
  @override
  Future<List<AiModelInfo>> fetchAvailableModels() async {
    final apiKey = await _apiKeyStorage.getApiKey();
    if (apiKey == null || apiKey.isEmpty) {
      throw const GeminiApiKeyMissingException();
    }

    if (!ApiKeyStorage.isValidKeyFormat(apiKey)) {
      throw const GeminiAuthException(
        'The stored Gemini API key contains invalid characters. Please update your key in Settings.',
      );
    }

    try {
      final response = await _dio.get(
        '/models',
        options: Options(headers: {'x-goog-api-key': apiKey}),
      );

      final data = response.data;
      if (data == null || data is! Map<String, dynamic>) {
        throw const GeminiEmptyResponseException(
          'Invalid response structure received from Gemini models endpoint.',
        );
      }

      final modelsList = data['models'];
      if (modelsList == null || modelsList is! List) {
        return [];
      }

      final List<AiModelInfo> result = [];
      for (final raw in modelsList) {
        if (raw is! Map<String, dynamic>) continue;

        final rawName = raw['name'] as String?;
        if (rawName == null || rawName.trim().isEmpty) continue;

        // Strip 'models/' prefix if present
        final modelId = rawName.startsWith('models/')
            ? rawName.substring('models/'.length)
            : rawName;

        // Parse supported generation methods
        final rawMethods = raw['supportedGenerationMethods'];
        final supportedMethods = rawMethods is List
            ? rawMethods.map((e) => e.toString()).toList()
            : <String>[];

        // Filter: Must support 'generateContent'
        if (!supportedMethods.contains('generateContent')) {
          continue;
        }

        final displayName = (raw['displayName'] as String?)?.trim();
        final effectiveName = (displayName != null && displayName.isNotEmpty)
            ? displayName
            : modelId;

        final description = (raw['description'] as String?)?.trim() ?? '';
        final inputTokenLimit = raw['inputTokenLimit'] as int?;

        result.add(
          AiModelInfo(
            id: modelId,
            name: effectiveName,
            providerId: id,
            description: description,
            isDefault: modelId == defaultModel,
            origin: ModelOrigin.dynamicDiscovery,
            contextLength: inputTokenLimit,
            isChatSupported: true,
            supportedGenerationMethods: supportedMethods,
          ),
        );
      }

      return result;
    } on DioException catch (e) {
      throw _handleDioError(e);
    } catch (e) {
      if (e is GeminiException) rethrow;
      throw GeminiException('Unexpected error retrieving Gemini models: $e');
    }
  }

  /// Parses the Gemini generateContent JSON response.
  String _parseResponse(dynamic data) {
    if (data == null || data is! Map<String, dynamic>) {
      throw const GeminiEmptyResponseException(
        'Invalid response structure received from Gemini.',
      );
    }

    // Check prompt feedback for blocking.
    final promptFeedback = data['promptFeedback'];
    if (promptFeedback is Map<String, dynamic>) {
      final blockReason = promptFeedback['blockReason'];
      if (blockReason != null) {
        throw GeminiContentBlockedException(
          'Prompt blocked by Gemini: $blockReason',
        );
      }
    }

    final candidates = data['candidates'];
    if (candidates == null || candidates is! List || candidates.isEmpty) {
      throw const GeminiEmptyResponseException(
        'Gemini returned no candidates in the response.',
      );
    }

    final firstCandidate = candidates.first;
    if (firstCandidate is! Map<String, dynamic>) {
      throw const GeminiEmptyResponseException(
        'Malformed candidate format received from Gemini.',
      );
    }

    final finishReason = firstCandidate['finishReason'];
    if (finishReason != null &&
        finishReason != 'STOP' &&
        finishReason != 'MAX_TOKENS') {
      if (finishReason == 'SAFETY') {
        throw const GeminiContentBlockedException(
          'Response blocked by Gemini due to safety policies.',
        );
      }
      if (finishReason == 'RECITATION') {
        throw const GeminiContentBlockedException(
          'Response blocked by Gemini due to recitation check.',
        );
      }
    }

    final content = firstCandidate['content'];
    if (content == null || content is! Map<String, dynamic>) {
      throw const GeminiEmptyResponseException(
        'No content found in candidate response.',
      );
    }

    final parts = content['parts'];
    if (parts == null || parts is! List || parts.isEmpty) {
      throw const GeminiEmptyResponseException(
        'No text parts found in candidate content.',
      );
    }

    final buffer = StringBuffer();
    for (final part in parts) {
      if (part is Map<String, dynamic>) {
        final text = part['text'];
        if (text is String) {
          buffer.write(text);
        }
      }
    }

    final resultText = buffer.toString().trim();
    if (resultText.isEmpty) {
      throw const GeminiEmptyResponseException(
        'Gemini returned empty text content.',
      );
    }

    return resultText;
  }

  /// Maps DioException to appropriate GeminiException without exposing sensitive headers.
  GeminiException _handleDioError(DioException error) {
    final errorType = error.type;
    final statusCode = error.response?.statusCode;
    final underlyingError = error.error;
    final underlyingMessage = underlyingError != null
        ? underlyingError.toString()
        : (error.message ?? '');

    // Safe diagnostic logging (never prints keys or request contents)
    debugPrint(
      '[GeminiService Diagnostic] type=$errorType, '
      'status=$statusCode, '
      'underlying=${underlyingError?.runtimeType}: $underlyingMessage',
    );

    if (errorType == DioExceptionType.badResponse) {
      final responseData = error.response?.data;
      String apiErrorMessage = '';

      if (responseData is Map<String, dynamic>) {
        final errorObj = responseData['error'];
        if (errorObj is Map<String, dynamic>) {
          apiErrorMessage = (errorObj['message'] as String?) ?? '';
        } else if (errorObj is String) {
          apiErrorMessage = errorObj;
        }
      } else if (responseData is String) {
        apiErrorMessage = responseData;
      }

      final sanitizedMessage = _sanitizeErrorMessage(apiErrorMessage);

      switch (statusCode) {
        case 400:
          return GeminiBadRequestException(
            sanitizedMessage.isNotEmpty
                ? 'Invalid request (400): $sanitizedMessage'
                : 'Invalid request sent to Gemini API.',
          );
        case 401:
          return GeminiAuthException(
            sanitizedMessage.isNotEmpty
                ? 'Authentication error (401): $sanitizedMessage'
                : 'Invalid Gemini API key. Please check your key in Settings.',
            statusCode: 401,
          );
        case 403:
          return GeminiAuthException(
            sanitizedMessage.isNotEmpty
                ? 'Permission denied (403): $sanitizedMessage'
                : 'Gemini API key does not have permission or billing is required. Verify your key permissions in Google AI Studio.',
            statusCode: 403,
          );
        case 404:
          return GeminiNotFoundException(
            sanitizedMessage.isNotEmpty
                ? 'Model or endpoint not found (404): $sanitizedMessage'
                : 'The requested model ($model) was not found.',
          );
        case 429:
          final lower = sanitizedMessage.toLowerCase();
          final isQuota =
              lower.contains('quota') ||
              lower.contains('resource_exhausted') ||
              lower.contains('exceeded your current quota') ||
              lower.contains('billing');
          return GeminiRateLimitException(
            sanitizedMessage.isNotEmpty
                ? (isQuota
                      ? 'Gemini quota exceeded: $sanitizedMessage'
                      : 'Gemini rate limit exceeded (429): $sanitizedMessage')
                : 'Rate limit or quota exceeded. Please wait a moment before sending another message.',
            isQuota,
          );
        case 500:
        case 502:
        case 503:
        case 504:
          return GeminiServerException(
            'Google Gemini service temporarily unavailable (status $statusCode). Please try again shortly.',
            statusCode: statusCode,
          );
        default:
          return GeminiException(
            sanitizedMessage.isNotEmpty
                ? 'Gemini error ($statusCode): $sanitizedMessage'
                : 'Server returned error status code: $statusCode',
            statusCode: statusCode,
          );
      }
    }

    if (errorType == DioExceptionType.badCertificate) {
      return const GeminiNetworkException(
        'TLS/Certificate verification error: Secure handshake failed. Check device date/time settings or network security.',
      );
    }

    if (errorType == DioExceptionType.connectionTimeout) {
      return const GeminiNetworkException(
        'Connection timeout: Timed out attempting to reach Google Gemini servers. Please check your internet connection.',
      );
    }

    if (errorType == DioExceptionType.sendTimeout) {
      return const GeminiNetworkException(
        'Send timeout: Timed out sending request to Google Gemini servers.',
      );
    }

    if (errorType == DioExceptionType.receiveTimeout) {
      return const GeminiNetworkException(
        'Receive timeout: Timed out waiting for Gemini response.',
      );
    }

    if (errorType == DioExceptionType.cancel) {
      return const GeminiException('Request was cancelled.');
    }

    // Handle connectionError or unknown with underlying socket/TLS/DNS details
    final lowerMsg = underlyingMessage.toLowerCase();

    if (underlyingError is HandshakeException ||
        underlyingError is TlsException ||
        underlyingError is CertificateException ||
        lowerMsg.contains('handshake') ||
        lowerMsg.contains('certificate')) {
      return GeminiNetworkException(
        'TLS/SSL Handshake failed: Could not establish a secure connection with Google Gemini. (${_cleanUnderlying(underlyingMessage)})',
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
        return const GeminiNetworkException(
          'DNS resolution failed: Unable to resolve generativelanguage.googleapis.com. Check device network or DNS configuration.',
        );
      }
      if (lowerMsg.contains('network is unreachable')) {
        return const GeminiNetworkException(
          'Network unreachable: Device has no active connection or route to the internet.',
        );
      }
      if (lowerMsg.contains('connection refused')) {
        return const GeminiNetworkException(
          'Connection refused by Gemini server or network gateway.',
        );
      }
      return GeminiNetworkException(
        'Network connection failed: ${_cleanUnderlying(underlyingMessage)}',
      );
    }

    if (underlyingError is HttpException) {
      return GeminiNetworkException(
        'HTTP protocol error: ${_cleanUnderlying(underlyingMessage)}',
      );
    }

    if (underlyingError is FormatException) {
      if (underlyingMessage.toLowerCase().contains('header')) {
        return const GeminiAuthException(
          'Invalid characters in API key or request headers. Please re-enter your key in Settings.',
        );
      }
      return const GeminiEmptyResponseException(
        'Malformed response received from server.',
      );
    }

    return GeminiException(
      'Network request failed: ${_cleanUnderlying(underlyingMessage.isNotEmpty ? underlyingMessage : (error.message ?? errorType.name))}',
    );
  }

  /// Sanitizes any raw error message to ensure no sensitive key patterns leak.
  String _sanitizeErrorMessage(String message) {
    if (message.isEmpty) return message;
    return message
        .replaceAll(RegExp(r'AIza[0-9A-Za-z\-_]{20,}'), '[REDACTED_KEY]')
        .replaceAll(RegExp(r'sk-[0-9A-Za-z\-_]{20,}'), '[REDACTED_KEY]');
  }

  /// Extracts a clean, concise description of an underlying network exception.
  String _cleanUnderlying(String msg) {
    var cleaned = _sanitizeErrorMessage(msg);
    if (cleaned.startsWith('Exception: ')) {
      cleaned = cleaned.substring('Exception: '.length);
    }
    return cleaned;
  }
}
