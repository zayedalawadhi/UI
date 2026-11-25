import 'dart:convert';
import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../models/chat_message.dart';
import '../models/conversation.dart';
import '../models/token_usage.dart';

/// Supported export formats for conversations.
enum ExportFormat {
  markdown('md', 'text/markdown', 'Markdown (.md)'),
  json('json', 'application/json', 'Structured JSON (.json)');

  const ExportFormat(this.extension, this.mimeType, this.label);

  final String extension;
  final String mimeType;
  final String label;
}

/// Service that serializes conversations and messages into readable Markdown
/// or structured JSON files for external export and sharing.
class ConversationExportService {
  ConversationExportService({Directory? customExportDir})
    : _customExportDir = customExportDir;

  final Directory? _customExportDir;

  /// Schema version for structured JSON export.
  static const String jsonExportSchemaVersion = '1.0';

  /// Converts a [conversation] and its [messages] into a clean, human-readable Markdown string.
  String exportToMarkdown(
    Conversation conversation,
    List<ChatMessage> messages, {
    ConversationTokenSummary? tokenSummary,
  }) {
    final buffer = StringBuffer();

    // 1. Header & Metadata
    buffer.writeln('# ${conversation.title}');
    buffer.writeln();
    buffer.writeln(
      '- **Exported:** ${DateTime.now().toUtc().toIso8601String()}',
    );
    buffer.writeln('- **Conversation ID:** `${conversation.id}`');
    buffer.writeln('- **Provider:** `${conversation.providerId}`');
    buffer.writeln('- **Model:** `${conversation.modelId}`');
    buffer.writeln(
      '- **Created:** ${conversation.createdAt.toUtc().toIso8601String()}',
    );
    buffer.writeln(
      '- **Last Updated:** ${conversation.updatedAt.toUtc().toIso8601String()}',
    );
    if (conversation.presetId != null && conversation.presetId!.isNotEmpty) {
      buffer.writeln('- **Persona Preset:** `${conversation.presetId}`');
    }
    if (conversation.temperature != null) {
      buffer.writeln('- **Temperature:** `${conversation.temperature}`');
    }
    if (conversation.topP != null) {
      buffer.writeln('- **Top-P:** `${conversation.topP}`');
    }
    if (conversation.maxOutputTokens != null) {
      buffer.writeln('- **Max Tokens:** `${conversation.maxOutputTokens}`');
    }
    if (tokenSummary != null) {
      buffer.writeln(
        '- **Active Conversation Tokens:** ${tokenSummary.activeTotalTokens} '
        '(Prompt: ${tokenSummary.activePromptTokens}, '
        'Completion: ${tokenSummary.activeCompletionTokens}'
        '${tokenSummary.activeReasoningTokens > 0 ? ", Reasoning: ${tokenSummary.activeReasoningTokens}" : ""})',
      );
      buffer.writeln(
        '- **Cumulative Session Tokens:** ${tokenSummary.cumulativeTotalTokens} '
        'across ${tokenSummary.attemptCount} attempt(s)',
      );
    }
    if (conversation.systemInstruction != null &&
        conversation.systemInstruction!.trim().isNotEmpty) {
      buffer.writeln();
      buffer.writeln('### System Instruction');
      buffer.writeln();
      buffer.writeln('> ${conversation.systemInstruction!.trim()}');
    }
    buffer.writeln();
    buffer.writeln('---');
    buffer.writeln();

    // 2. Messages
    if (messages.isEmpty) {
      buffer.writeln('*(No messages in this conversation)*');
      buffer.writeln();
      return buffer.toString();
    }

    for (var i = 0; i < messages.length; i++) {
      final msg = messages[i];
      final speaker = msg.isUser ? 'User' : 'Assistant';
      final timestampStr = msg.timestamp.toUtc().toIso8601String();

      buffer.writeln('### $speaker');
      buffer.writeln('*Time:* $timestampStr');
      if (msg.tokenUsage != null && msg.tokenUsage!.hasAuthoritativeData) {
        final u = msg.tokenUsage!;
        final reasoningStr =
            (u.reasoningTokens != null && u.reasoningTokens! > 0)
            ? ', Reasoning: ${u.reasoningTokens}'
            : '';
        final cachedStr =
            (u.cachedPromptTokens != null && u.cachedPromptTokens! > 0)
            ? ', Cached: ${u.cachedPromptTokens}'
            : '';
        final attemptStr = u.attemptNumber > 1
            ? ', Attempt: ${u.attemptNumber}'
            : '';
        buffer.writeln(
          '*Tokens:* ${u.totalTokens} (Prompt: ${u.promptTokens}, Completion: ${u.completionTokens}$cachedStr$reasoningStr$attemptStr)',
        );
      }
      buffer.writeln();

      // Render attachments if present (metadata only, no private local paths)
      if (msg.attachments.isNotEmpty) {
        buffer.writeln('> **Attachments (${msg.attachments.length}):**');
        for (final att in msg.attachments) {
          buffer.writeln(
            '> - `${att.fileName}` (${att.mimeType}, ${att.formattedSize})',
          );
        }
        buffer.writeln(
          '> *(Attachment files are stored locally on device and not embedded)*',
        );
        buffer.writeln();
      }

      // Preserve exact multiline formatting, code fences, and text
      buffer.writeln(msg.text.trim());
      buffer.writeln();

      if (i < messages.length - 1) {
        buffer.writeln('---');
        buffer.writeln();
      }
    }

    return buffer.toString();
  }

  /// Converts a [conversation] and its [messages] into a structured, validated JSON string.
  String exportToJson(
    Conversation conversation,
    List<ChatMessage> messages, {
    ConversationTokenSummary? tokenSummary,
    bool prettyPrint = true,
  }) {
    final exportMap = <String, dynamic>{
      'schema_version': jsonExportSchemaVersion,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'attachment_binaries_included': false,
      'notes':
          'Attachment metadata included. Binary files are stored locally on-device and omitted from export.',
      'conversation': {
        'id': conversation.id,
        'title': conversation.title,
        'provider_id': conversation.providerId,
        'model_id': conversation.modelId,
        'created_at': conversation.createdAt.toUtc().toIso8601String(),
        'updated_at': conversation.updatedAt.toUtc().toIso8601String(),
        'system_instruction': conversation.systemInstruction,
        'preset_id': conversation.presetId,
        'temperature': conversation.temperature,
        'top_p': conversation.topP,
        'max_output_tokens': conversation.maxOutputTokens,
        if (tokenSummary != null) 'token_summary': tokenSummary.toJson(),
      },
      'messages': messages.map((m) {
        return {
          'id': m.id,
          'role': m.role,
          'is_user': m.isUser,
          'timestamp': m.timestamp.toUtc().toIso8601String(),
          'status': m.status,
          'text': m.text,
          if (m.tokenUsage != null) 'token_usage': m.tokenUsage!.toJson(),
          'attachments': m.attachments.map((a) {
            return {
              'id': a.id,
              'file_name': a.fileName,
              'mime_type': a.mimeType,
              'file_size': a.fileSize,
              'formatted_size': a.formattedSize,
            };
          }).toList(),
        };
      }).toList(),
    };

    if (prettyPrint) {
      const encoder = JsonEncoder.withIndent('  ');
      return encoder.convert(exportMap);
    }
    return jsonEncode(exportMap);
  }

  /// Writes the conversation export to a temporary file on disk and returns the [File].
  Future<File> writeExportToFile({
    required Conversation conversation,
    required List<ChatMessage> messages,
    required ExportFormat format,
    ConversationTokenSummary? tokenSummary,
  }) async {
    final directory = await _getExportDirectory();
    final sanitizedTitle = sanitizeFileName(conversation.title);
    final timestampSlug = DateTime.now().toUtc().millisecondsSinceEpoch;
    final fileName =
        'ai_core_${sanitizedTitle}_$timestampSlug.${format.extension}';
    final file = File(p.join(directory.path, fileName));

    final content = switch (format) {
      ExportFormat.markdown => exportToMarkdown(
        conversation,
        messages,
        tokenSummary: tokenSummary,
      ),
      ExportFormat.json => exportToJson(
        conversation,
        messages,
        tokenSummary: tokenSummary,
      ),
    };

    return await file.writeAsString(content, encoding: utf8);
  }

  /// Sanitizes a file title for cross-platform filesystem safety.
  static String sanitizeFileName(String title) {
    var sanitized = title
        .replaceAll(RegExp(r'[^\w\s\-]'), '')
        .trim()
        .replaceAll(RegExp(r'\s+'), '_')
        .toLowerCase();

    if (sanitized.isEmpty) {
      return 'chat';
    }
    if (sanitized.length > 32) {
      return sanitized.substring(0, 32);
    }
    return sanitized;
  }

  Future<Directory> _getExportDirectory() async {
    if (_customExportDir != null) {
      if (!await _customExportDir.exists()) {
        await _customExportDir.create(recursive: true);
      }
      return _customExportDir;
    }

    if (Platform.environment.containsKey('FLUTTER_TEST') ||
        WidgetsBinding.instance is! WidgetsFlutterBinding) {
      final testDir = Directory(
        p.join(Directory.systemTemp.path, 'ai_core_exports'),
      );
      if (!await testDir.exists()) {
        await testDir.create(recursive: true);
      }
      return testDir;
    }

    try {
      final tempDir = await getTemporaryDirectory();
      final exportDir = Directory(p.join(tempDir.path, 'ai_core_exports'));
      if (!await exportDir.exists()) {
        await exportDir.create(recursive: true);
      }
      return exportDir;
    } catch (_) {
      final fallbackDir = Directory(
        p.join(Directory.systemTemp.path, 'ai_core_exports'),
      );
      if (!await fallbackDir.exists()) {
        await fallbackDir.create(recursive: true);
      }
      return fallbackDir;
    }
  }
}
