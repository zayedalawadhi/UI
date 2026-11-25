import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../models/chat_attachment.dart';

/// Exception thrown when file attachment validation fails.
class AttachmentValidationException implements Exception {
  const AttachmentValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Service managing file validation, MIME type detection by magic bytes,
/// secure managed local storage, and orphan file cleanup.
class AttachmentStorageService {
  static const int maxAttachmentsPerMessage = 5;
  static const int defaultMaxFileSizeBytes = 20 * 1024 * 1024; // 20 MB limit
  static const List<String> supportedExtensions = [
    'jpg',
    'jpeg',
    'png',
    'webp',
    'gif',
    'pdf',
    'txt',
    'csv',
    'json',
    'md',
    'dart',
    'py',
    'js',
    'ts',
    'html',
    'xml',
    'yaml',
    'yml',
  ];

  AttachmentStorageService({
    Directory? customStorageDir,
    int? maxFileSizeBytes,
    int? maxAttachmentsLimit,
    Uuid? uuid,
  }) : _customStorageDir = customStorageDir,
       maxFileSizeBytes = maxFileSizeBytes ?? defaultMaxFileSizeBytes,
       maxAttachmentsLimit = maxAttachmentsLimit ?? maxAttachmentsPerMessage,
       _uuid = uuid ?? const Uuid();

  final Directory? _customStorageDir;
  final int maxFileSizeBytes;
  final int maxAttachmentsLimit;
  final Uuid _uuid;

  /// Helper to import and validate a file from a file path.
  Future<ChatAttachment> importAndValidateFile({
    required String sourcePath,
    String? originalName,
  }) async {
    final file = File(sourcePath);
    return storeAttachment(file, originalName: originalName);
  }

  /// Returns the managed attachments directory on disk.
  Future<Directory> getAttachmentsDirectory() async {
    if (_customStorageDir != null) {
      if (!await _customStorageDir.exists()) {
        await _customStorageDir.create(recursive: true);
      }
      return _customStorageDir;
    }

    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      final attachmentsDir = Directory(
        p.join(Directory.systemTemp.path, 'ai_core_attachments'),
      );
      if (!await attachmentsDir.exists()) {
        await attachmentsDir.create(recursive: true);
      }
      return attachmentsDir;
    }

    try {
      final docsDir = await getApplicationDocumentsDirectory();
      final attachmentsDir = Directory(
        p.join(docsDir.path, 'ai_core_attachments'),
      );
      if (!await attachmentsDir.exists()) {
        await attachmentsDir.create(recursive: true);
      }
      return attachmentsDir;
    } catch (_) {
      final attachmentsDir = Directory(
        p.join(Directory.systemTemp.path, 'ai_core_attachments'),
      );
      if (!await attachmentsDir.exists()) {
        await attachmentsDir.create(recursive: true);
      }
      return attachmentsDir;
    }
  }

  /// Sanitizes [rawName] to prevent directory traversal and remove unsafe characters.
  static String sanitizeFileName(String rawName) {
    var sanitized = p.basename(rawName).trim();
    // Strip control characters, quotes, and dangerous shell symbols
    sanitized = sanitized.replaceAll(RegExp(r'[^\w\.\-\s_]'), '_');
    if (sanitized.isEmpty) {
      return 'attachment_${DateTime.now().millisecondsSinceEpoch}';
    }
    return sanitized;
  }

  /// Detects the verified MIME type of [file] by inspecting its header magic bytes.
  /// Falls back to text validation if header does not match known binary formats.
  static Future<String> detectMimeType(File file) async {
    if (!await file.exists()) {
      throw const AttachmentValidationException(
        'Selected file does not exist on disk.',
      );
    }

    final length = await file.length();
    if (length == 0) {
      throw const AttachmentValidationException('File is empty (0 bytes).');
    }

    // Read initial 32 bytes for magic number identification
    List<int> headerBytes = [];
    try {
      headerBytes = await file.openRead(0, 32).first;
    } catch (e) {
      throw AttachmentValidationException('Unable to read file: $e');
    }

    if (headerBytes.length >= 8 &&
        headerBytes[0] == 0x89 &&
        headerBytes[1] == 0x50 &&
        headerBytes[2] == 0x4E &&
        headerBytes[3] == 0x47 &&
        headerBytes[4] == 0x0D &&
        headerBytes[5] == 0x0A &&
        headerBytes[6] == 0x1A &&
        headerBytes[7] == 0x0A) {
      return 'image/png';
    }

    if (headerBytes.length >= 3 &&
        headerBytes[0] == 0xFF &&
        headerBytes[1] == 0xD8 &&
        headerBytes[2] == 0xFF) {
      return 'image/jpeg';
    }

    if (headerBytes.length >= 6 &&
        headerBytes[0] == 0x47 &&
        headerBytes[1] == 0x49 &&
        headerBytes[2] == 0x46 &&
        headerBytes[3] == 0x38 &&
        (headerBytes[4] == 0x37 || headerBytes[4] == 0x39) &&
        headerBytes[5] == 0x61) {
      return 'image/gif';
    }

    if (headerBytes.length >= 12 &&
        headerBytes[0] == 0x52 &&
        headerBytes[1] == 0x49 &&
        headerBytes[2] == 0x46 &&
        headerBytes[3] == 0x46 &&
        headerBytes[8] == 0x57 &&
        headerBytes[9] == 0x45 &&
        headerBytes[10] == 0x42 &&
        headerBytes[11] == 0x50) {
      return 'image/webp';
    }

    if (headerBytes.length >= 4 &&
        headerBytes[0] == 0x25 &&
        headerBytes[1] == 0x50 &&
        headerBytes[2] == 0x44 &&
        headerBytes[3] == 0x46) {
      return 'application/pdf';
    }

    // Check extension and text readability for document/code files
    final ext = p.extension(file.path).toLowerCase();
    final textExtensions = {
      '.txt': 'text/plain',
      '.csv': 'text/csv',
      '.json': 'application/json',
      '.md': 'text/markdown',
      '.dart': 'text/plain',
      '.py': 'text/plain',
      '.js': 'text/plain',
      '.ts': 'text/plain',
      '.html': 'text/html',
      '.xml': 'text/xml',
      '.yaml': 'text/yaml',
      '.yml': 'text/yaml',
      '.log': 'text/plain',
    };

    if (textExtensions.containsKey(ext)) {
      // Validate that content is valid UTF-8
      try {
        final sample = await file.openRead(0, 4096).first;
        utf8.decode(sample, allowMalformed: false);
        return textExtensions[ext]!;
      } catch (_) {
        throw AttachmentValidationException(
          'File with extension $ext contains binary or invalid characters.',
        );
      }
    }

    throw AttachmentValidationException(
      'Unsupported file type ($ext). Supported types are JPEG, PNG, GIF, WebP, PDF, and text/code documents.',
    );
  }

  /// Validates [file] against size limits, readability, and MIME compatibility.
  Future<String> validateFile(File file) async {
    if (!await file.exists()) {
      throw const AttachmentValidationException(
        'Selected file does not exist on disk.',
      );
    }

    final size = await file.length();
    if (size == 0) {
      throw const AttachmentValidationException(
        'Selected file is empty (0 bytes).',
      );
    }

    if (size > maxFileSizeBytes) {
      final mb = (maxFileSizeBytes / (1024 * 1024)).toStringAsFixed(0);
      throw AttachmentValidationException(
        'File size exceeds the allowed limit of $mb MB.',
      );
    }

    return await detectMimeType(file);
  }

  /// Copies a validated [sourceFile] into managed application storage, returning a [ChatAttachment].
  Future<ChatAttachment> storeAttachment(
    File sourceFile, {
    String? originalName,
  }) async {
    final mimeType = await validateFile(sourceFile);
    final size = await sourceFile.length();
    final sanitized = sanitizeFileName(
      originalName ?? p.basename(sourceFile.path),
    );
    final id = _uuid.v4();

    final dir = await getAttachmentsDirectory();
    final targetPath = p.join(dir.path, '${id}_$sanitized');
    final copiedFile = await sourceFile.copy(targetPath);

    return ChatAttachment(
      id: id,
      fileName: sanitized,
      mimeType: mimeType,
      fileSize: size,
      localPath: copiedFile.path,
      createdAt: DateTime.now().toUtc(),
    );
  }

  /// Safely deletes a managed attachment file from disk.
  Future<void> deleteAttachmentFile(String localPath) async {
    try {
      final file = File(localPath);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      debugPrint('Warning: Could not delete attachment file "$localPath": $e');
    }
  }

  /// Cleans up any files in the managed attachments directory that are not in [activeReferencedPaths].
  ///
  /// Uses [p.canonicalize] to normalize paths across operating systems and prevent false-positive deletions
  /// caused by slash differences or casing (particularly on Windows).
  /// Strictly verifies that only files residing directly within the managed attachments directory are deleted.
  Future<int> cleanupOrphanFiles(Set<String> activeReferencedPaths) async {
    try {
      final dir = await getAttachmentsDirectory();
      if (!await dir.exists()) return 0;

      final canonicalDir = p.canonicalize(dir.path);
      final canonicalReferencedPaths = activeReferencedPaths
          .map((path) => p.canonicalize(path))
          .toSet();

      var deletedCount = 0;
      await for (final entity in dir.list()) {
        if (entity is File) {
          final canonicalEntityPath = p.canonicalize(entity.path);
          // Safety guard 1: Ensure the file strictly resides within the managed attachments directory
          if (!p.isWithin(canonicalDir, canonicalEntityPath)) {
            continue;
          }
          // Safety guard 2: Check if this canonical path is actively referenced
          if (!canonicalReferencedPaths.contains(canonicalEntityPath)) {
            try {
              await entity.delete();
              deletedCount++;
            } catch (e) {
              debugPrint(
                'Warning: Could not delete orphan file "$canonicalEntityPath": $e',
              );
            }
          }
        }
      }
      return deletedCount;
    } catch (e) {
      debugPrint('Warning: Orphan file cleanup failed: $e');
      return 0;
    }
  }
}
