import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../models/chat_attachment.dart';
import '../models/chat_message.dart';
import '../models/conversation.dart';
import '../models/token_usage.dart';
import '../services/attachment_storage_service.dart';
import '../services/database_service.dart';

/// Repository handling persistent conversations, messages, and attachments in SQLite.
class ConversationRepository {
  ConversationRepository({
    DatabaseService? databaseService,
    Uuid? uuid,
    AttachmentStorageService? storageService,
  }) : _databaseService = databaseService ?? DatabaseService.instance,
       _uuid = uuid ?? const Uuid(),
       _storageService = storageService ?? AttachmentStorageService();

  final DatabaseService _databaseService;
  final Uuid _uuid;
  final AttachmentStorageService _storageService;

  /// Creates and persists a new [Conversation].
  Future<Conversation> createConversation({
    String? id,
    String? title,
    String providerId = Conversation.defaultProviderId,
    String modelId = Conversation.defaultModelId,
    String? systemInstruction,
    String? presetId,
    double? temperature,
    double? topP,
    int? maxOutputTokens,
  }) async {
    final now = DateTime.now().toUtc();
    final conversationId = id ?? _uuid.v4();
    final effectiveTitle = (title != null && title.trim().isNotEmpty)
        ? title.trim()
        : 'New Chat';

    final conversation = Conversation(
      id: conversationId,
      title: effectiveTitle,
      providerId: providerId,
      modelId: modelId,
      createdAt: now,
      updatedAt: now,
      systemInstruction: systemInstruction,
      presetId: presetId,
      temperature: temperature,
      topP: topP,
      maxOutputTokens: maxOutputTokens,
    );

    final db = await _databaseService.database;
    await db.insert(
      'conversations',
      conversation.toSqliteMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    return conversation;
  }

  /// Retrieves all conversations ordered by most recently updated first.
  Future<List<Conversation>> getConversations() async {
    final db = await _databaseService.database;
    final results = await db.rawQuery('''
      SELECT 
        c.*,
        (SELECT content FROM messages WHERE conversation_id = c.id ORDER BY created_at DESC LIMIT 1) as last_message_preview,
        (SELECT COUNT(*) FROM messages WHERE conversation_id = c.id) as message_count
      FROM conversations c
      ORDER BY c.updated_at DESC
    ''');

    return results
        .map(
          (row) => Conversation.fromSqliteMap(
            row,
            lastMessagePreview: row['last_message_preview'] as String?,
          ),
        )
        .toList();
  }

  /// Retrieves a single conversation by its [id], returning null if not found.
  Future<Conversation?> getConversationById(String id) async {
    final db = await _databaseService.database;
    final results = await db.rawQuery(
      '''
      SELECT 
        c.*,
        (SELECT content FROM messages WHERE conversation_id = c.id ORDER BY created_at DESC LIMIT 1) as last_message_preview,
        (SELECT COUNT(*) FROM messages WHERE conversation_id = c.id) as message_count
      FROM conversations c
      WHERE c.id = ?
      LIMIT 1
    ''',
      [id],
    );

    if (results.isEmpty) return null;
    return Conversation.fromSqliteMap(
      results.first,
      lastMessagePreview: results.first['last_message_preview'] as String?,
    );
  }

  /// Retrieves all messages belonging to [conversationId] in chronological order,
  /// including any associated multimodal attachments.
  Future<List<ChatMessage>> getMessages(String conversationId) async {
    final db = await _databaseService.database;
    final messageRows = await db.query(
      'messages',
      where: 'conversation_id = ?',
      whereArgs: [conversationId],
      orderBy: 'created_at ASC',
    );

    // Load attachments belonging to this conversation's messages
    final attachmentsByMsgId = <String, List<ChatAttachment>>{};
    try {
      final attachmentRows = await db.rawQuery(
        '''
        SELECT a.* FROM message_attachments a
        JOIN messages m ON a.message_id = m.id
        WHERE m.conversation_id = ?
        ORDER BY a.created_at ASC
        ''',
        [conversationId],
      );

      for (final row in attachmentRows) {
        final msgId = row['message_id'] as String;
        final att = ChatAttachment.fromSqliteMap(row);
        (attachmentsByMsgId[msgId] ??= []).add(att);
      }
    } catch (_) {
      // Gracefully handle legacy v1/v2 databases where message_attachments does not exist yet
    }

    // Load active token usage belonging to this conversation's messages
    final tokenUsageByMsgId = <String, TokenUsage>{};
    try {
      final usageRows = await db.rawQuery(
        '''
        SELECT * FROM message_token_usages
        WHERE conversation_id = ? AND is_active = 1
        ORDER BY created_at ASC
        ''',
        [conversationId],
      );

      for (final row in usageRows) {
        final msgId = row['message_id'] as String;
        tokenUsageByMsgId[msgId] = TokenUsage.fromSqliteMap(row);
      }
    } catch (_) {
      // Gracefully handle legacy v1-v4 databases where message_token_usages does not exist yet
    }

    return messageRows.map((row) {
      final msgId = row['id'] as String;
      return ChatMessage.fromSqliteMap(
        row,
        attachments: attachmentsByMsgId[msgId] ?? const [],
        tokenUsage: tokenUsageByMsgId[msgId],
      );
    }).toList();
  }

  /// Persists a [ChatMessage] and updates the parent conversation's timestamp atomically.
  /// Also persists any associated attachments and token usages.
  Future<ChatMessage> saveMessage(ChatMessage message) async {
    final conversationId = message.conversationId;
    if (conversationId == null || conversationId.isEmpty) {
      throw ArgumentError(
        'Cannot save a message without a valid conversationId.',
      );
    }

    final messageId = message.id.isEmpty ? _uuid.v4() : message.id;
    final preparedMessage = message.copyWith(id: messageId);

    return await _databaseService.transaction<ChatMessage>((txn) async {
      // Verify parent conversation exists
      final convRows = await txn.query(
        'conversations',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [conversationId],
        limit: 1,
      );

      if (convRows.isEmpty) {
        throw StateError(
          'Cannot save message: conversation "$conversationId" does not exist.',
        );
      }

      // Insert or update message without triggering CASCADE delete on related tables
      final existingMsg = await txn.query(
        'messages',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [preparedMessage.id],
        limit: 1,
      );

      if (existingMsg.isNotEmpty) {
        await txn.update(
          'messages',
          preparedMessage.toSqliteMap(),
          where: 'id = ?',
          whereArgs: [preparedMessage.id],
        );
      } else {
        await txn.insert('messages', preparedMessage.toSqliteMap());
      }

      // Persist attachments
      for (final att in preparedMessage.attachments) {
        await txn.insert(
          'message_attachments',
          att.toSqliteMap(preparedMessage.id),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      // Persist token usage if present
      if (preparedMessage.tokenUsage != null) {
        final usage = preparedMessage.tokenUsage!;
        if (usage.isActive) {
          await txn.update(
            'message_token_usages',
            {'is_active': 0},
            where: 'message_id = ? AND id != ?',
            whereArgs: [preparedMessage.id, usage.id],
          );
        }
        await txn.insert(
          'message_token_usages',
          usage.copyWith(messageId: preparedMessage.id).toSqliteMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      // Update parent conversation timestamp
      await txn.update(
        'conversations',
        {'updated_at': preparedMessage.timestamp.toUtc().toIso8601String()},
        where: 'id = ?',
        whereArgs: [conversationId],
      );

      return preparedMessage;
    });
  }

  /// Updates the status of an existing message in SQLite.
  Future<void> updateMessageStatus(String messageId, String newStatus) async {
    final db = await _databaseService.database;
    await db.update(
      'messages',
      {'status': newStatus},
      where: 'id = ?',
      whereArgs: [messageId],
    );
  }

  /// Renames an existing conversation.
  Future<void> renameConversation(String id, String newTitle) async {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) return;

    final db = await _databaseService.database;
    final now = DateTime.now().toUtc().toIso8601String();
    final count = await db.update(
      'conversations',
      {'title': trimmed, 'updated_at': now},
      where: 'id = ?',
      whereArgs: [id],
    );

    if (count == 0) {
      throw StateError(
        'Cannot rename: conversation "$id" was not found in database.',
      );
    }
  }

  /// Updates the system instruction and/or persona preset ID for a conversation.
  Future<void> updateSystemInstruction(
    String id, {
    String? systemInstruction,
    String? presetId,
  }) async {
    final db = await _databaseService.database;
    final now = DateTime.now().toUtc().toIso8601String();
    final count = await db.update(
      'conversations',
      {
        'system_instruction': systemInstruction,
        'preset_id': presetId,
        'updated_at': now,
      },
      where: 'id = ?',
      whereArgs: [id],
    );

    if (count == 0) {
      throw StateError(
        'Cannot update system instruction: conversation "$id" not found.',
      );
    }
  }

  /// Updates the generation hyperparameters for a conversation.
  Future<void> updateGenerationConfig(
    String id, {
    double? temperature,
    bool clearTemperature = false,
    double? topP,
    bool clearTopP = false,
    int? maxOutputTokens,
    bool clearMaxOutputTokens = false,
  }) async {
    final db = await _databaseService.database;
    final now = DateTime.now().toUtc().toIso8601String();

    final current = await getConversationById(id);
    if (current == null) {
      throw StateError(
        'Cannot update generation config: conversation "$id" not found.',
      );
    }

    final newTemp = clearTemperature
        ? null
        : (temperature ?? current.temperature);
    final newTopP = clearTopP ? null : (topP ?? current.topP);
    final newMaxTokens = clearMaxOutputTokens
        ? null
        : (maxOutputTokens ?? current.maxOutputTokens);

    await db.update(
      'conversations',
      {
        'temperature': newTemp,
        'top_p': newTopP,
        'max_output_tokens': newMaxTokens,
        'updated_at': now,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Deletes a conversation and its messages (via SQLite CASCADE delete),
  /// and cleans up any physical files associated with its attachments.
  Future<void> deleteConversation(String id) async {
    final db = await _databaseService.database;

    // Find any local attachment paths to delete from disk
    final attRows = await db.rawQuery(
      '''
      SELECT a.local_path FROM message_attachments a
      JOIN messages m ON a.message_id = m.id
      WHERE m.conversation_id = ?
      ''',
      [id],
    );

    await db.delete('conversations', where: 'id = ?', whereArgs: [id]);

    for (final row in attRows) {
      final path = row['local_path'] as String?;
      if (path != null) {
        await _storageService.deleteAttachmentFile(path);
      }
    }
  }

  /// Retrieves all distinct local attachment paths actively referenced across all saved messages.
  Future<Set<String>> getAllReferencedAttachmentPaths() async {
    final db = await _databaseService.database;
    try {
      final rows = await db.rawQuery(
        "SELECT DISTINCT local_path FROM message_attachments WHERE local_path IS NOT NULL AND local_path != ''",
      );
      return rows
          .map((r) => r['local_path'] as String?)
          .whereType<String>()
          .toSet();
    } catch (_) {
      return const <String>{};
    }
  }

  /// Updates a conversation's timestamp directly.
  Future<void> updateConversationTimestamp(
    String id,
    DateTime updatedAt,
  ) async {
    final db = await _databaseService.database;
    await db.update(
      'conversations',
      {'updated_at': updatedAt.toUtc().toIso8601String()},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Generates a readable, length-limited title from the user's initial message.
  String generateTitleFromMessage(String messageText) {
    final cleaned = messageText.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) {
      return 'New Chat';
    }

    const maxLength = 36;
    if (cleaned.length <= maxLength) {
      return cleaned;
    }

    // Attempt clean break at space
    final truncated = cleaned.substring(0, maxLength);
    final lastSpace = truncated.lastIndexOf(' ');
    if (lastSpace > 18) {
      return '${truncated.substring(0, lastSpace)}...';
    }
    return '$truncated...';
  }

  /// Persists a token usage record for a message attempt.
  /// If [usage.isActive] is true, sets any existing attempts for this message to inactive.
  Future<void> saveTokenUsage(TokenUsage usage) async {
    final db = await _databaseService.database;
    await db.transaction((txn) async {
      if (usage.isActive) {
        await txn.update(
          'message_token_usages',
          {'is_active': 0},
          where: 'message_id = ? AND id != ?',
          whereArgs: [usage.messageId, usage.id],
        );
      }
      await txn.insert(
        'message_token_usages',
        usage.toSqliteMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  /// Retrieves all token usage attempts for [messageId] ordered by attempt_number ASC.
  Future<List<TokenUsage>> getTokenUsagesForMessage(String messageId) async {
    final db = await _databaseService.database;
    try {
      final rows = await db.query(
        'message_token_usages',
        where: 'message_id = ?',
        whereArgs: [messageId],
        orderBy: 'attempt_number ASC',
      );
      return rows.map((r) => TokenUsage.fromSqliteMap(r)).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Calculates the next attempt number for a message.
  Future<int> getNextAttemptNumber(String messageId) async {
    final db = await _databaseService.database;
    try {
      final rows = await db.rawQuery(
        'SELECT MAX(attempt_number) as max_attempt FROM message_token_usages WHERE message_id = ?',
        [messageId],
      );
      if (rows.isEmpty || rows.first['max_attempt'] == null) {
        return 1;
      }
      return ((rows.first['max_attempt'] as num).toInt()) + 1;
    } catch (_) {
      return 1;
    }
  }

  /// Computes the active thread and cumulative token summary for a conversation.
  Future<ConversationTokenSummary> getConversationTokenSummary(
    String conversationId,
  ) async {
    final db = await _databaseService.database;
    try {
      final rows = await db.rawQuery(
        '''
        SELECT 
          COALESCE(SUM(CASE WHEN is_active = 1 THEN prompt_tokens ELSE 0 END), 0) as active_prompt_tokens,
          COALESCE(SUM(CASE WHEN is_active = 1 THEN completion_tokens ELSE 0 END), 0) as active_completion_tokens,
          COALESCE(SUM(CASE WHEN is_active = 1 THEN total_tokens ELSE 0 END), 0) as active_total_tokens,
          COALESCE(SUM(CASE WHEN is_active = 1 THEN reasoning_tokens ELSE 0 END), 0) as active_reasoning_tokens,
          COALESCE(SUM(total_tokens), 0) as cumulative_total_tokens,
          COUNT(CASE WHEN is_active = 1 THEN 1 END) as active_usage_count,
          COUNT(*) as total_attempts_count
        FROM message_token_usages
        WHERE conversation_id = ? AND status = 'reported'
        ''',
        [conversationId],
      );

      if (rows.isEmpty) return const ConversationTokenSummary.empty();
      final row = rows.first;
      return ConversationTokenSummary(
        activePromptTokens: (row['active_prompt_tokens'] as num?)?.toInt() ?? 0,
        activeCompletionTokens:
            (row['active_completion_tokens'] as num?)?.toInt() ?? 0,
        activeTotalTokens: (row['active_total_tokens'] as num?)?.toInt() ?? 0,
        activeReasoningTokens:
            (row['active_reasoning_tokens'] as num?)?.toInt() ?? 0,
        cumulativeTotalTokens:
            (row['cumulative_total_tokens'] as num?)?.toInt() ?? 0,
        activeUsageCount: (row['active_usage_count'] as num?)?.toInt() ?? 0,
        totalAttemptsCount: (row['total_attempts_count'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return const ConversationTokenSummary.empty();
    }
  }
}
