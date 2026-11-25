import 'package:flutter/foundation.dart';
import 'chat_attachment.dart';
import 'token_usage.dart';

/// Status of a persisted or in-flight chat message.
class MessageStatus {
  static const String completed = 'completed';
  static const String pending = 'pending';
  static const String error = 'error';
  static const String failed = 'failed';
  static const String cancelled = 'cancelled';
}

/// Represents a single message in the chat conversation.
@immutable
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.text,
    required this.isUser,
    required this.timestamp,
    this.conversationId,
    this.status = MessageStatus.completed,
    this.attachments = const [],
    this.tokenUsage,
  });

  /// Unique identifier for the message.
  final String id;

  /// The text content of the message.
  final String text;

  /// True if the message was sent by the human user; false if from the AI model.
  final bool isUser;

  /// Timestamp when the message was created.
  final DateTime timestamp;

  /// Optional foreign-key ID referencing the parent conversation.
  final String? conversationId;

  /// Status of message delivery or processing (e.g. 'completed', 'pending', 'failed', 'error').
  final String status;

  /// Multimodal file or image attachments associated with this message.
  final List<ChatAttachment> attachments;

  /// Authoritative token usage for the active/displayed attempt of this message.
  final TokenUsage? tokenUsage;

  /// Convenience getters for message delivery status.
  bool get isPending => status == MessageStatus.pending;
  bool get isCompleted => status == MessageStatus.completed;
  bool get isFailed =>
      status == MessageStatus.failed || status == MessageStatus.error;
  bool get isCancelled => status == MessageStatus.cancelled;

  /// Role string according to the Gemini REST API specification.
  String get role => isUser ? 'user' : 'model';

  /// Converts the message into the content structure expected by the Gemini REST API (text only fallback).
  Map<String, dynamic> toGeminiContent() {
    return {
      'role': role,
      'parts': [
        {'text': text},
      ],
    };
  }

  /// Converts the message to a serializable map (Phase 1 compatibility).
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'text': text,
      'isUser': isUser,
      'timestamp': timestamp.toIso8601String(),
      if (conversationId != null) 'conversationId': conversationId,
      'status': status,
      if (attachments.isNotEmpty)
        'attachments': attachments.map((a) => a.toSqliteMap(id)).toList(),
      if (tokenUsage != null) 'tokenUsage': tokenUsage!.toJson(),
    };
  }

  /// Creates a [ChatMessage] from a serialized map (Phase 1 compatibility).
  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    return ChatMessage(
      id: json['id'] as String,
      text: json['text'] as String,
      isUser: json['isUser'] as bool,
      timestamp: DateTime.parse(json['timestamp'] as String),
      conversationId: json['conversationId'] as String?,
      status: (json['status'] as String?) ?? MessageStatus.completed,
      attachments: json['attachments'] != null
          ? (json['attachments'] as List)
                .map(
                  (a) =>
                      ChatAttachment.fromSqliteMap(a as Map<String, dynamic>),
                )
                .toList()
          : const [],
      tokenUsage: json['tokenUsage'] != null
          ? TokenUsage.fromSqliteMap(json['tokenUsage'] as Map<String, dynamic>)
          : null,
    );
  }

  /// Converts the message into a SQLite-compatible map.
  Map<String, dynamic> toSqliteMap() {
    return {
      'id': id,
      'conversation_id': conversationId,
      'role': role,
      'content': text,
      'created_at': timestamp.toUtc().toIso8601String(),
      'status': status,
    };
  }

  /// Creates a [ChatMessage] from a SQLite map.
  factory ChatMessage.fromSqliteMap(
    Map<String, dynamic> map, {
    List<ChatAttachment> attachments = const [],
    TokenUsage? tokenUsage,
  }) {
    return ChatMessage(
      id: map['id'] as String,
      text: map['content'] as String,
      isUser: (map['role'] as String) == 'user',
      timestamp: DateTime.parse(map['created_at'] as String).toUtc(),
      conversationId: map['conversation_id'] as String?,
      status: (map['status'] as String?) ?? MessageStatus.completed,
      attachments: attachments,
      tokenUsage: tokenUsage,
    );
  }

  ChatMessage copyWith({
    String? id,
    String? text,
    bool? isUser,
    DateTime? timestamp,
    String? conversationId,
    String? status,
    List<ChatAttachment>? attachments,
    TokenUsage? tokenUsage,
    bool clearTokenUsage = false,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      text: text ?? this.text,
      isUser: isUser ?? this.isUser,
      timestamp: timestamp ?? this.timestamp,
      conversationId: conversationId ?? this.conversationId,
      status: status ?? this.status,
      attachments: attachments ?? this.attachments,
      tokenUsage: clearTokenUsage ? null : (tokenUsage ?? this.tokenUsage),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ChatMessage &&
        other.id == id &&
        other.text == text &&
        other.isUser == isUser &&
        other.timestamp == timestamp &&
        other.conversationId == conversationId &&
        other.status == status &&
        other.tokenUsage == tokenUsage &&
        listEquals(other.attachments, attachments);
  }

  @override
  int get hashCode => Object.hash(
    id,
    text,
    isUser,
    timestamp,
    conversationId,
    status,
    tokenUsage,
    Object.hashAll(attachments),
  );

  @override
  String toString() =>
      'ChatMessage(id: $id, role: $role, conversationId: $conversationId, status: $status, text: $text, attachments: ${attachments.length}, timestamp: $timestamp)';
}
