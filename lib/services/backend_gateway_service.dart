import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import '../models/ai_exception.dart';
import '../models/ai_provider_model.dart';
import '../models/chat_attachment.dart';
import '../models/chat_message.dart';
import '../models/gateway_config.dart';
import '../models/gateway_models.dart';
import '../models/generation_config.dart';
import '../models/token_usage.dart';
import 'sse_parser.dart';

/// Client service communicating with the FastAPI Unified Model Gateway.
///
/// Implements provider-neutral chat completions, SSE streaming, model catalog retrieval,
/// and health checks over standard HTTP/REST contracts without needing direct third-party
/// provider credentials in the Flutter client.
class BackendGatewayService {
  BackendGatewayService({required Dio dio, GatewayConfig? config})
    : _dio = dio,
      _config = config ?? const GatewayConfig();

  final Dio _dio;
  GatewayConfig _config;

  /// Uploaded file ID cache to avoid re-uploading identical attachments across multiple turns.
  final Map<String, String> _uploadedFileIdCache = {};

  GatewayReadiness? _cachedReadiness;
  DateTime? _lastReadinessCheck;
  static const Duration _readinessCacheDuration = Duration(seconds: 5);

  /// Current gateway configuration.
  GatewayConfig get config => _config;

  /// Updates gateway configuration dynamically.
  void updateConfig(GatewayConfig config) {
    _config = config;
    _dio.options.baseUrl = config.baseUrl;
    _dio.options.connectTimeout = config.connectTimeout;
    _dio.options.receiveTimeout = config.receiveTimeout;
  }

  /// Checks whether the backend gateway is healthy and reachable.
  Future<bool> checkHealth({CancelToken? cancelToken}) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/health',
        cancelToken: cancelToken,
        options: Options(
          headers: {'Accept': 'application/json'},
          responseType: ResponseType.json,
        ),
      );
      if (response.statusCode == 200 && response.data != null) {
        return response.data!['status'] == 'ok';
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Retrieves gateway readiness details and provider connectivity states.
  Future<GatewayReadiness> checkReadiness({
    bool forceRefresh = false,
    CancelToken? cancelToken,
  }) async {
    final now = DateTime.now();
    if (!forceRefresh &&
        _cachedReadiness != null &&
        _lastReadinessCheck != null &&
        now.difference(_lastReadinessCheck!) < _readinessCacheDuration) {
      return _cachedReadiness!;
    }

    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/v1/readiness',
        cancelToken: cancelToken,
        options: Options(
          headers: {'Accept': 'application/json'},
          responseType: ResponseType.json,
        ),
      );

      final data = response.data;
      if (data == null) {
        throw const AiEmptyResponseException(
          'Empty response from gateway readiness endpoint.',
        );
      }

      final readiness = GatewayReadiness.fromJson(data);
      _cachedReadiness = readiness;
      _lastReadinessCheck = now;
      return readiness;
    } on DioException catch (e) {
      throw _mapDioException(e);
    } catch (e) {
      if (e is AiException) rethrow;
      throw AiServerException('Failed to check gateway readiness: $e');
    }
  }

  /// Checks readiness for an individual model provider ('gemini' or 'openai').
  Future<ProviderReadiness> checkProviderReadiness(
    String providerId, {
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/v1/providers/$providerId/readiness',
        cancelToken: cancelToken,
        options: Options(
          headers: {'Accept': 'application/json'},
          responseType: ResponseType.json,
        ),
      );

      final data = response.data;
      if (data == null) {
        throw const AiEmptyResponseException(
          'Empty response from provider readiness endpoint.',
        );
      }

      return ProviderReadiness.fromJson(data);
    } on DioException catch (e) {
      throw _mapDioException(e);
    } catch (e) {
      if (e is AiException) rethrow;
      throw AiServerException(
        'Failed to check readiness for provider "$providerId": $e',
      );
    }
  }

  /// Tests live API connectivity and authorization for a specific provider via the gateway.
  Future<bool> testProviderConnection(
    String providerId, {
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/v1/providers/$providerId/test',
        cancelToken: cancelToken,
        options: Options(
          headers: {'Accept': 'application/json'},
          responseType: ResponseType.json,
        ),
      );

      final data = response.data;
      if (data != null && data['status'] == 'ok') {
        return true;
      }
      return false;
    } on DioException catch (e) {
      throw _mapDioException(e);
    } catch (e) {
      if (e is AiException) rethrow;
      throw AiServerException(
        'Provider connection test failed for "$providerId": $e',
      );
    }
  }

  /// Uploads raw file bytes to the gateway for multimodal inference.
  Future<FileUploadResult> uploadBytes({
    required List<int> bytes,
    required String filename,
    String? mimeType,
    CancelToken? cancelToken,
  }) async {
    if (bytes.length > 20 * 1024 * 1024) {
      throw const AiBadRequestException(
        'Attachment exceeds maximum allowed upload size of 20MB.',
      );
    }

    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/v1/files/upload',
        data: bytes,
        cancelToken: cancelToken,
        options: Options(
          headers: {
            'Content-Type': mimeType ?? 'application/octet-stream',
            'X-Filename': Uri.encodeComponent(filename),
            'Accept': 'application/json',
          },
          responseType: ResponseType.json,
        ),
      );

      final data = response.data;
      if (data == null) {
        throw const AiEmptyResponseException(
          'Empty response from file upload endpoint.',
        );
      }

      return FileUploadResult.fromJson(data);
    } on DioException catch (e) {
      throw _mapDioException(e);
    } catch (e) {
      if (e is AiException) rethrow;
      throw AiServerException('Failed to upload file bytes: $e');
    }
  }

  /// Uploads a managed [ChatAttachment] to the gateway.
  Future<FileUploadResult> uploadAttachment(
    ChatAttachment attachment, {
    CancelToken? cancelToken,
  }) async {
    // Check in-memory cache first
    final cachedId =
        _uploadedFileIdCache[attachment.id] ??
        _uploadedFileIdCache[attachment.localPath];
    if (cachedId != null) {
      return FileUploadResult(
        fileId: cachedId,
        filename: attachment.fileName,
        mimeType: attachment.mimeType,
        byteSize: attachment.fileSize,
      );
    }

    final file = File(attachment.localPath);
    if (!await file.exists()) {
      throw AiBadRequestException(
        'Attachment file not found at local path: ${attachment.localPath}',
      );
    }

    final bytes = await file.readAsBytes();
    final result = await uploadBytes(
      bytes: bytes,
      filename: attachment.fileName,
      mimeType: attachment.mimeType.isNotEmpty ? attachment.mimeType : null,
      cancelToken: cancelToken,
    );

    _uploadedFileIdCache[attachment.id] = result.fileId;
    _uploadedFileIdCache[attachment.localPath] = result.fileId;
    return result;
  }

  /// Fetches verified model catalog from `GET /v1/models`.
  ///
  /// Optionally filters by [providerId] ('gemini' or 'openai').
  Future<List<AiModelInfo>> fetchAvailableModels({
    String? providerId,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/v1/models',
        cancelToken: cancelToken,
        options: Options(
          headers: {'Accept': 'application/json'},
          responseType: ResponseType.json,
        ),
      );

      final rawModels = response.data?['models'];
      if (rawModels is! List) {
        return const [];
      }

      final models = <AiModelInfo>[];
      for (final item in rawModels) {
        if (item is Map<String, dynamic>) {
          final pId = item['provider'] as String? ?? '';
          if (providerId != null &&
              pId.toLowerCase() != providerId.toLowerCase()) {
            continue;
          }

          models.add(
            AiModelInfo(
              id: item['id'] as String,
              name: item['display_name'] as String? ?? item['id'] as String,
              providerId: pId,
              description: 'Gateway verified model ($pId)',
              isDefault: item['is_default'] as bool? ?? false,
              origin: ModelOrigin.dynamicDiscovery,
              contextLength: item['context_window'] as int?,
              isChatSupported: true,
            ),
          );
        }
      }
      return models;
    } on DioException catch (e) {
      throw _mapDioException(e);
    } catch (e) {
      if (e is AiException) rethrow;
      throw AiServerException('Failed to fetch models from gateway: $e');
    }
  }

  /// Sends a non-streaming chat request to the backend gateway.
  Future<String> sendMessage({
    required String provider,
    required String modelId,
    required List<ChatMessage> history,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    CancelToken? cancelToken,
    void Function(TokenUsage)? onUsageReceived,
  }) async {
    final request = await _buildChatRequest(
      provider: provider,
      modelId: modelId,
      history: history,
      systemInstruction: systemInstruction,
      generationConfig: generationConfig,
      stream: false,
      cancelToken: cancelToken,
    );

    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/v1/chat/completions',
        data: request.toJson(),
        cancelToken: cancelToken,
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          responseType: ResponseType.json,
        ),
      );

      final data = response.data;
      if (data == null) {
        throw const AiEmptyResponseException(
          'Empty response received from gateway.',
        );
      }

      final chatResponse = GatewayChatResponse.fromJson(data);

      if (chatResponse.usage != null && onUsageReceived != null) {
        final usage = _parseTokenUsage(
          usageMap: chatResponse.usage!,
          providerId: provider,
          modelId: modelId,
        );
        onUsageReceived(usage);
      }

      if (chatResponse.content.isEmpty) {
        throw const AiEmptyResponseException(
          'Gateway returned an empty response.',
        );
      }

      return chatResponse.content;
    } on DioException catch (e) {
      throw _mapDioException(e);
    } catch (e) {
      if (e is AiException) rethrow;
      throw AiServerException('Gateway request failed: $e');
    }
  }

  /// Sends a streaming chat request to the backend gateway and yields tokens as they arrive.
  Stream<String> sendMessageStream({
    required String provider,
    required String modelId,
    required List<ChatMessage> history,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    CancelToken? cancelToken,
    void Function(TokenUsage)? onUsageReceived,
  }) async* {
    final request = await _buildChatRequest(
      provider: provider,
      modelId: modelId,
      history: history,
      systemInstruction: systemInstruction,
      generationConfig: generationConfig,
      stream: true,
      cancelToken: cancelToken,
    );

    Response<ResponseBody> response;
    try {
      response = await _dio.post<ResponseBody>(
        '/v1/chat/completions',
        data: request.toJson(),
        cancelToken: cancelToken,
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'text/event-stream',
          },
          responseType: ResponseType.stream,
        ),
      );
    } on DioException catch (e) {
      throw _mapDioException(e);
    } catch (e) {
      if (e is AiException) rethrow;
      throw AiServerException('Gateway streaming request failed: $e');
    }

    final responseBody = response.data;
    if (responseBody == null) {
      throw const AiEmptyResponseException(
        'No response body received from gateway.',
      );
    }

    final sseStream = SseParser.parse(responseBody.stream);

    try {
      await for (final sseEvent in sseStream) {
        if (cancelToken?.isCancelled ?? false) {
          break;
        }

        final rawData = sseEvent.data.trim();
        if (rawData.isEmpty) continue;

        Map<String, dynamic> eventJson;
        try {
          final decoded = jsonDecode(rawData);
          if (decoded is! Map<String, dynamic>) continue;
          eventJson = decoded;
        } catch (_) {
          // Not a JSON payload, check if it's [DONE]
          if (rawData == '[DONE]') break;
          continue;
        }

        final eventType = sseEvent.event ?? eventJson['type'] as String?;

        switch (eventType) {
          case 'text_delta':
            final text = eventJson['text'] as String?;
            if (text != null && text.isNotEmpty) {
              yield text;
            }
            break;

          case 'usage':
            if (onUsageReceived != null) {
              final usage = _parseTokenUsage(
                usageMap: eventJson,
                providerId: provider,
                modelId: modelId,
              );
              onUsageReceived(usage);
            }
            break;

          case 'done':
            return;

          case 'error':
            final message =
                eventJson['message'] as String? ?? 'Streaming error';
            final code = eventJson['code'] as int? ?? 500;
            throw _mapStatusCodeToException(code, message);

          default:
            // Check if payload contains text directly
            if (eventJson.containsKey('text')) {
              final text = eventJson['text'] as String?;
              if (text != null && text.isNotEmpty) yield text;
            }
            break;
        }
      }
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel ||
          (cancelToken?.isCancelled ?? false)) {
        return;
      }
      throw _mapDioException(e);
    }
  }

  /// Builds a validated [GatewayChatRequest] conforming to the backend schema.
  Future<GatewayChatRequest> _buildChatRequest({
    required String provider,
    required String modelId,
    required List<ChatMessage> history,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    required bool stream,
    CancelToken? cancelToken,
  }) async {
    final messages = <GatewayChatMessage>[];

    // 1. Add system instruction if provided
    if (systemInstruction != null && systemInstruction.trim().isNotEmpty) {
      messages.add(
        GatewayChatMessage(role: 'system', content: systemInstruction.trim()),
      );
    }

    // 2. Add history messages
    for (final msg in history) {
      var content = msg.text.trim();
      final gatewayAttachments = <GatewayAttachmentReference>[];

      if (msg.attachments.isNotEmpty) {
        for (final attachment in msg.attachments) {
          final file = File(attachment.localPath);
          final isCached =
              _uploadedFileIdCache.containsKey(attachment.id) ||
              _uploadedFileIdCache.containsKey(attachment.localPath);
          if (isCached || await file.exists()) {
            try {
              final uploadResult = await uploadAttachment(
                attachment,
                cancelToken: cancelToken,
              );
              gatewayAttachments.add(
                GatewayAttachmentReference(
                  fileId: uploadResult.fileId,
                  filename: uploadResult.filename,
                  mimeType: uploadResult.mimeType,
                ),
              );
            } catch (e) {
              if (e is AiException) rethrow;
              throw AiServerException(
                'Failed to upload attachment "${attachment.fileName}": $e',
              );
            }
          } else {
            // Local file is no longer present on disk (e.g. purged temp directory).
            // Retain graceful text indicator so multi-turn context remains intact.
            final placeholder = '[Attached file(s): ${attachment.fileName}]';
            if (content.isEmpty) {
              content = placeholder;
            } else {
              content = '$content\n\n$placeholder';
            }
          }
        }
      }

      if (content.isEmpty && gatewayAttachments.isEmpty) {
        // Ensure message is never completely empty
        content = '(empty message)';
      }

      messages.add(
        GatewayChatMessage(
          role: msg.isUser ? 'user' : 'assistant',
          content: content,
          attachments: gatewayAttachments,
        ),
      );
    }

    if (messages.isEmpty) {
      throw const AiBadRequestException(
        'Chat request must contain at least one message.',
      );
    }

    // 3. Build hyperparameters
    GatewayHyperparameters? hyperparameters;
    if (generationConfig != null && !generationConfig.isUnset) {
      hyperparameters = GatewayHyperparameters.fromGenerationConfig(
        generationConfig,
      );
    }

    return GatewayChatRequest(
      provider: provider,
      model: modelId,
      messages: messages,
      stream: stream,
      hyperparameters: hyperparameters,
    );
  }

  /// Constructs a normalized Flutter [TokenUsage] from gateway usage JSON.
  TokenUsage _parseTokenUsage({
    required Map<String, dynamic> usageMap,
    required String providerId,
    required String modelId,
  }) {
    return TokenUsage(
      id: const Uuid().v4(),
      messageId: '',
      conversationId: '',
      providerId: providerId,
      modelId: modelId,
      promptTokens: usageMap['prompt_tokens'] as int?,
      completionTokens: usageMap['completion_tokens'] as int?,
      totalTokens: usageMap['total_tokens'] as int?,
      cachedPromptTokens: usageMap['cached_tokens'] as int?,
      reasoningTokens: usageMap['reasoning_tokens'] as int?,
      status: TokenUsageStatus.reported,
      createdAt: DateTime.now().toUtc(),
    );
  }

  /// Maps Dio exceptions into normalized AI Core domain exceptions.
  AiException _mapDioException(DioException e) {
    if (e.type == DioExceptionType.cancel) {
      // Re-throw raw cancellation for upstream cancel token handling
      throw e;
    }

    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.sendTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.connectionError) {
      return AiNetworkException(
        'Unable to connect to the backend gateway at ${_config.baseUrl}. Please check if the gateway server is running.',
      );
    }

    final statusCode = e.response?.statusCode;
    String? message;

    final data = e.response?.data;
    if (data is Map<String, dynamic>) {
      final error = data['error'];
      if (error is Map<String, dynamic>) {
        message = error['message'] as String?;
      } else if (error is String) {
        message = error;
      } else if (data.containsKey('detail')) {
        final detail = data['detail'];
        if (detail is String) {
          message = detail;
        } else if (detail is List) {
          message = detail.join('; ');
        }
      }
    }

    message ??= e.message ?? 'Unknown gateway error';
    return _mapStatusCodeToException(statusCode ?? 500, message);
  }

  /// Maps an HTTP status code and message into normalized [AiException].
  AiException _mapStatusCodeToException(int statusCode, String message) {
    switch (statusCode) {
      case 401:
      case 403:
        return AiAuthException(message, statusCode: statusCode);
      case 404:
        return AiNotFoundException(message);
      case 400:
      case 422:
        return AiBadRequestException(message);
      case 429:
        return AiRateLimitException(message);
      case 500:
      case 502:
      case 503:
      case 504:
        return AiServerException(message, statusCode: statusCode);
      default:
        return AiServerException(message, statusCode: statusCode);
    }
  }
}
