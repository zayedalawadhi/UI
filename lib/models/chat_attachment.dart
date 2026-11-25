import 'package:flutter/foundation.dart';

/// Represents a persistent or pending file/image attachment associated with a chat message.
@immutable
class ChatAttachment {
  const ChatAttachment({
    required this.id,
    required this.fileName,
    required this.mimeType,
    required this.fileSize,
    required this.localPath,
    this.messageId,
    this.createdAt,
  });

  /// Unique identifier for this attachment.
  final String id;

  /// Foreign key referencing the parent message, or null if pending in the composer.
  final String? messageId;

  /// Sanitized original file name including extension.
  final String fileName;

  /// Verified MIME type of the file.
  final String mimeType;

  /// File size in bytes.
  final int fileSize;

  /// Path to the managed local file on disk.
  final String localPath;

  /// Alias for [localPath] for convenience.
  String get filePath => localPath;

  /// Timestamp when this attachment was saved or added.
  final DateTime? createdAt;

  /// Whether this attachment is a supported raster or vector image.
  bool get isImage => mimeType.startsWith('image/');

  /// Whether this attachment is a PDF document.
  bool get isPdf => mimeType == 'application/pdf';

  /// Whether this attachment is plain text, Markdown, CSV, or JSON.
  bool get isText =>
      mimeType.startsWith('text/') ||
      mimeType == 'application/json' ||
      mimeType == 'application/csv';

  /// Human-readable file size string (e.g. "450 KB", "2.1 MB").
  String get formattedSize {
    if (fileSize < 1024) {
      return '$fileSize B';
    } else if (fileSize < 1024 * 1024) {
      final kb = fileSize / 1024;
      return '${kb.toStringAsFixed(kb >= 10 ? 0 : 1)} KB';
    } else {
      final mb = fileSize / (1024 * 1024);
      return '${mb.toStringAsFixed(1)} MB';
    }
  }

  /// Converts this attachment to a SQLite map for the `message_attachments` table.
  Map<String, dynamic> toSqliteMap(String parentMessageId) {
    return {
      'id': id,
      'message_id': parentMessageId,
      'file_name': fileName,
      'mime_type': mimeType,
      'file_size': fileSize,
      'local_path': localPath,
      'created_at': (createdAt ?? DateTime.now().toUtc()).toIso8601String(),
    };
  }

  /// Constructs a [ChatAttachment] from a SQLite map.
  factory ChatAttachment.fromSqliteMap(Map<String, dynamic> map) {
    return ChatAttachment(
      id: map['id'] as String,
      messageId: map['message_id'] as String?,
      fileName: map['file_name'] as String,
      mimeType: map['mime_type'] as String,
      fileSize: (map['file_size'] as num).toInt(),
      localPath: map['local_path'] as String,
      createdAt: map['created_at'] != null
          ? DateTime.parse(map['created_at'] as String).toUtc()
          : null,
    );
  }

  ChatAttachment copyWith({
    String? id,
    String? messageId,
    String? fileName,
    String? mimeType,
    int? fileSize,
    String? localPath,
    DateTime? createdAt,
  }) {
    return ChatAttachment(
      id: id ?? this.id,
      messageId: messageId ?? this.messageId,
      fileName: fileName ?? this.fileName,
      mimeType: mimeType ?? this.mimeType,
      fileSize: fileSize ?? this.fileSize,
      localPath: localPath ?? this.localPath,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ChatAttachment &&
        other.id == id &&
        other.messageId == messageId &&
        other.fileName == fileName &&
        other.mimeType == mimeType &&
        other.fileSize == fileSize &&
        other.localPath == localPath;
  }

  @override
  int get hashCode =>
      Object.hash(id, messageId, fileName, mimeType, fileSize, localPath);

  @override
  String toString() =>
      'ChatAttachment(id: $id, fileName: $fileName, mimeType: $mimeType, size: $fileSize, path: $localPath)';
}
