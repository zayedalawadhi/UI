import 'package:flutter/foundation.dart';
import 'generation_config.dart';

/// Reference to an uploaded attachment file in the backend gateway.
@immutable
class GatewayAttachmentReference {
  const GatewayAttachmentReference({
    required this.fileId,
    required this.filename,
    this.mimeType,
  });

  /// Unique file ID returned by the gateway upload endpoint.
  final String fileId;

  /// Original or display filename.
  final String filename;

  /// Verified MIME type.
  final String? mimeType;

  Map<String, dynamic> toJson() => {
    'file_id': fileId,
    'filename': filename,
    if (mimeType != null) 'mime_type': mimeType,
  };

  factory GatewayAttachmentReference.fromJson(Map<String, dynamic> json) =>
      GatewayAttachmentReference(
        fileId: json['file_id'] as String,
        filename: json['filename'] as String? ?? 'attachment',
        mimeType: json['mime_type'] as String?,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GatewayAttachmentReference &&
          runtimeType == other.runtimeType &&
          fileId == other.fileId &&
          filename == other.filename &&
          mimeType == other.mimeType;

  @override
  int get hashCode => Object.hash(fileId, filename, mimeType);
}

/// Metadata returned upon uploading an attachment to the gateway.
@immutable
class FileUploadResult {
  const FileUploadResult({
    required this.fileId,
    required this.filename,
    required this.mimeType,
    required this.byteSize,
  });

  final String fileId;
  final String filename;
  final String mimeType;
  final int byteSize;

  factory FileUploadResult.fromJson(Map<String, dynamic> json) =>
      FileUploadResult(
        fileId: json['file_id'] as String,
        filename: json['filename'] as String? ?? 'attachment',
        mimeType: json['mime_type'] as String? ?? 'application/octet-stream',
        byteSize: (json['byte_size'] as num?)?.toInt() ?? 0,
      );
}

/// Single normalized chat message payload for the backend gateway.
@immutable
class GatewayChatMessage {
  const GatewayChatMessage({
    required this.role,
    this.content = '',
    this.attachments = const [],
  });

  /// Message role: 'system', 'user', or 'assistant'.
  final String role;

  /// Text content of the message.
  final String content;

  /// Uploaded file attachment references.
  final List<GatewayAttachmentReference> attachments;

  Map<String, dynamic> toJson() => {
    'role': role,
    'content': content,
    if (attachments.isNotEmpty)
      'attachments': attachments.map((a) => a.toJson()).toList(),
  };

  factory GatewayChatMessage.fromJson(Map<String, dynamic> json) =>
      GatewayChatMessage(
        role: json['role'] as String,
        content: json['content'] as String? ?? '',
        attachments:
            (json['attachments'] as List?)
                ?.map(
                  (a) => GatewayAttachmentReference.fromJson(
                    a as Map<String, dynamic>,
                  ),
                )
                .toList() ??
            const [],
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GatewayChatMessage &&
          runtimeType == other.runtimeType &&
          role == other.role &&
          content == other.content &&
          listEquals(attachments, other.attachments);

  @override
  int get hashCode => Object.hash(role, content, Object.hashAll(attachments));
}

/// Model generation hyperparameters payload for the backend gateway.
@immutable
class GatewayHyperparameters {
  const GatewayHyperparameters({
    this.temperature,
    this.topP,
    this.maxOutputTokens,
  });

  final double? temperature;
  final double? topP;
  final int? maxOutputTokens;

  /// Converts a Flutter [GenerationConfig] into gateway hyperparameters.
  factory GatewayHyperparameters.fromGenerationConfig(GenerationConfig config) {
    return GatewayHyperparameters(
      temperature: config.temperature,
      topP: config.topP,
      maxOutputTokens: config.maxOutputTokens,
    );
  }

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{};
    if (temperature != null) map['temperature'] = temperature;
    if (topP != null) map['top_p'] = topP;
    if (maxOutputTokens != null) map['max_output_tokens'] = maxOutputTokens;
    return map;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GatewayHyperparameters &&
          runtimeType == other.runtimeType &&
          temperature == other.temperature &&
          topP == other.topP &&
          maxOutputTokens == other.maxOutputTokens;

  @override
  int get hashCode => Object.hash(temperature, topP, maxOutputTokens);
}

/// Chat completions request payload sent to `POST /v1/chat/completions`.
@immutable
class GatewayChatRequest {
  const GatewayChatRequest({
    required this.provider,
    required this.model,
    required this.messages,
    this.stream = false,
    this.hyperparameters,
  });

  /// Target provider identifier ('gemini' or 'openai').
  final String provider;

  /// Target model identifier (e.g. 'gemini-2.5-flash', 'gpt-4o-mini').
  final String model;

  /// Chronological list of conversation messages.
  final List<GatewayChatMessage> messages;

  /// Whether to stream responses via Server-Sent Events.
  final bool stream;

  /// Optional generation hyperparameters.
  final GatewayHyperparameters? hyperparameters;

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'provider': provider.toLowerCase(),
      'model': model,
      'messages': messages.map((m) => m.toJson()).toList(),
      'stream': stream,
    };
    if (hyperparameters != null) {
      final hpJson = hyperparameters!.toJson();
      if (hpJson.isNotEmpty) {
        map['hyperparameters'] = hpJson;
      }
    }
    return map;
  }
}

/// Standardized non-streaming response returned by `POST /v1/chat/completions`.
@immutable
class GatewayChatResponse {
  const GatewayChatResponse({
    required this.id,
    required this.provider,
    required this.model,
    required this.content,
    required this.finishReason,
    this.usage,
  });

  final String id;
  final String provider;
  final String model;
  final String content;
  final String finishReason;
  final Map<String, dynamic>? usage;

  factory GatewayChatResponse.fromJson(Map<String, dynamic> json) {
    return GatewayChatResponse(
      id: json['id'] as String? ?? '',
      provider: json['provider'] as String? ?? '',
      model: json['model'] as String? ?? '',
      content: json['content'] as String? ?? '',
      finishReason: json['finish_reason'] as String? ?? 'stop',
      usage: json['usage'] as Map<String, dynamic>?,
    );
  }
}

/// Individual provider readiness details reported by the gateway.
@immutable
class ProviderReadiness {
  const ProviderReadiness({
    required this.provider,
    required this.isSupported,
    required this.hasCredentials,
    required this.isReady,
    required this.status,
    required this.message,
  });

  final String provider;
  final bool isSupported;
  final bool hasCredentials;
  final bool isReady;
  final String status;
  final String message;

  factory ProviderReadiness.fromJson(Map<String, dynamic> json) =>
      ProviderReadiness(
        provider: json['provider'] as String? ?? '',
        isSupported: json['is_supported'] as bool? ?? false,
        hasCredentials: json['has_credentials'] as bool? ?? false,
        isReady: json['is_ready'] as bool? ?? false,
        status: json['status'] as String? ?? 'unknown',
        message: json['message'] as String? ?? '',
      );
}

/// Gateway-level readiness response from `GET /v1/readiness`.
@immutable
class GatewayReadiness {
  const GatewayReadiness({
    required this.status,
    required this.gatewayConnected,
    required this.providers,
  });

  final String status;
  final bool gatewayConnected;
  final Map<String, ProviderReadiness> providers;

  factory GatewayReadiness.fromJson(Map<String, dynamic> json) {
    final rawProviders = json['providers'] as Map<String, dynamic>? ?? {};
    final providersMap = <String, ProviderReadiness>{};
    for (final entry in rawProviders.entries) {
      if (entry.value is Map<String, dynamic>) {
        providersMap[entry.key] = ProviderReadiness.fromJson(
          entry.value as Map<String, dynamic>,
        );
      }
    }

    return GatewayReadiness(
      status: json['status'] as String? ?? 'unknown',
      gatewayConnected: json['gateway_connected'] as bool? ?? false,
      providers: providersMap,
    );
  }
}
