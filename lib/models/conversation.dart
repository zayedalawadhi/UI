import 'package:flutter/foundation.dart';
import 'generation_config.dart';

/// Represents a persistent conversation session in AI Core.
@immutable
class Conversation {
  const Conversation({
    required this.id,
    required this.title,
    this.providerId = defaultProviderId,
    this.modelId = defaultModelId,
    required this.createdAt,
    required this.updatedAt,
    this.lastMessagePreview,
    this.systemInstruction,
    this.presetId,
    this.temperature,
    this.topP,
    this.maxOutputTokens,
  });

  static const String defaultProviderId = 'gemini';
  static const String defaultModelId = 'gemini-3.8-flash';

  /// Unique UUID identifier for the conversation.
  final String id;

  /// Human-readable title of the conversation.
  final String title;

  /// Provider identifier (e.g. 'gemini').
  final String providerId;

  /// Model identifier (e.g. 'gemini-3.8-flash').
  final String modelId;

  /// Timestamp when the conversation was created (UTC).
  final DateTime createdAt;

  /// Timestamp when the conversation was last updated (UTC).
  final DateTime updatedAt;

  /// Optional snippet of the most recent message in this conversation.
  final String? lastMessagePreview;

  /// Optional custom system instruction for this specific conversation.
  final String? systemInstruction;

  /// Optional referenced persona preset ID (e.g. 'general_assistant').
  final String? presetId;

  /// Optional generation sampling temperature override.
  final double? temperature;

  /// Optional generation nucleus sampling threshold override.
  final double? topP;

  /// Optional generation max tokens limit override.
  final int? maxOutputTokens;

  /// Returns a typed [GenerationConfig] representing the hyperparameter overrides.
  GenerationConfig get generationConfig => GenerationConfig(
    temperature: temperature,
    topP: topP,
    maxOutputTokens: maxOutputTokens,
  );

  /// Converts the conversation into a SQLite-compatible map.
  Map<String, dynamic> toSqliteMap() {
    return {
      'id': id,
      'title': title,
      'provider_id': providerId,
      'model_id': modelId,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'system_instruction': systemInstruction,
      'preset_id': presetId,
      'temperature': temperature,
      'top_p': topP,
      'max_output_tokens': maxOutputTokens,
    };
  }

  /// Creates a [Conversation] from a SQLite map.
  factory Conversation.fromSqliteMap(
    Map<String, dynamic> map, {
    String? lastMessagePreview,
  }) {
    return Conversation(
      id: map['id'] as String,
      title: map['title'] as String,
      providerId: (map['provider_id'] as String?) ?? defaultProviderId,
      modelId: (map['model_id'] as String?) ?? defaultModelId,
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
      updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
      lastMessagePreview:
          lastMessagePreview ?? (map['last_message_preview'] as String?),
      systemInstruction: map['system_instruction'] as String?,
      presetId: map['preset_id'] as String?,
      temperature: (map['temperature'] as num?)?.toDouble(),
      topP: (map['top_p'] as num?)?.toDouble(),
      maxOutputTokens: map['max_output_tokens'] as int?,
    );
  }

  Conversation copyWith({
    String? id,
    String? title,
    String? providerId,
    String? modelId,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? lastMessagePreview,
    bool clearPreview = false,
    String? systemInstruction,
    bool clearSystemInstruction = false,
    String? presetId,
    bool clearPresetId = false,
    double? temperature,
    bool clearTemperature = false,
    double? topP,
    bool clearTopP = false,
    int? maxOutputTokens,
    bool clearMaxOutputTokens = false,
  }) {
    return Conversation(
      id: id ?? this.id,
      title: title ?? this.title,
      providerId: providerId ?? this.providerId,
      modelId: modelId ?? this.modelId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastMessagePreview: clearPreview
          ? null
          : (lastMessagePreview ?? this.lastMessagePreview),
      systemInstruction: clearSystemInstruction
          ? null
          : (systemInstruction ?? this.systemInstruction),
      presetId: clearPresetId ? null : (presetId ?? this.presetId),
      temperature: clearTemperature ? null : (temperature ?? this.temperature),
      topP: clearTopP ? null : (topP ?? this.topP),
      maxOutputTokens: clearMaxOutputTokens
          ? null
          : (maxOutputTokens ?? this.maxOutputTokens),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Conversation &&
        other.id == id &&
        other.title == title &&
        other.providerId == providerId &&
        other.modelId == modelId &&
        other.createdAt == createdAt &&
        other.updatedAt == updatedAt &&
        other.lastMessagePreview == lastMessagePreview &&
        other.systemInstruction == systemInstruction &&
        other.presetId == presetId &&
        other.temperature == temperature &&
        other.topP == topP &&
        other.maxOutputTokens == maxOutputTokens;
  }

  @override
  int get hashCode => Object.hash(
    id,
    title,
    providerId,
    modelId,
    createdAt,
    updatedAt,
    lastMessagePreview,
    systemInstruction,
    presetId,
    temperature,
    topP,
    maxOutputTokens,
  );

  @override
  String toString() =>
      'Conversation(id: $id, title: "$title", provider: $providerId, model: $modelId, presetId: $presetId, temp: $temperature, topP: $topP, maxTokens: $maxOutputTokens, updatedAt: $updatedAt)';
}
