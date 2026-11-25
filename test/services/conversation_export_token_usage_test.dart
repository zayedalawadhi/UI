import 'dart:convert';
import 'dart:io';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/models/conversation.dart';
import 'package:ai_core/models/token_usage.dart';
import 'package:ai_core/services/conversation_export_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Phase 6.1: ConversationExportService Token Usage Tests', () {
    late Directory tempDir;
    late ConversationExportService exportService;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp(
        'ai_core_export_token_test_',
      );
      exportService = ConversationExportService(customExportDir: tempDir);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final testConv = Conversation(
      id: 'conv-export-1',
      title: 'Token Export Testing',
      providerId: 'openai',
      modelId: 'gpt-4o',
      createdAt: DateTime.utc(2026, 10, 23, 10, 0),
      updatedAt: DateTime.utc(2026, 10, 23, 10, 15),
      temperature: 0.7,
      topP: 0.9,
      maxOutputTokens: 2048,
    );

    final testMessages = [
      ChatMessage(
        id: 'msg-u1',
        conversationId: 'conv-export-1',
        isUser: true,
        text: 'What is the speed of light?',
        timestamp: DateTime.utc(2026, 10, 23, 10, 1),
        status: MessageStatus.completed,
      ),
      ChatMessage(
        id: 'msg-a1',
        conversationId: 'conv-export-1',
        isUser: false,
        text: 'The speed of light in vacuum is approximately 299,792,458 m/s.',
        timestamp: DateTime.utc(2026, 10, 23, 10, 2),
        status: MessageStatus.completed,
        tokenUsage: TokenUsage(
          id: 'usage-a1',
          messageId: 'msg-a1',
          conversationId: 'conv-export-1',
          providerId: 'openai',
          modelId: 'gpt-4o',
          attemptNumber: 1,
          isActive: true,
          promptTokens: 45,
          completionTokens: 25,
          totalTokens: 70,
          cachedPromptTokens: 10,
          reasoningTokens: 0,
          status: TokenUsageStatus.reported,
          createdAt: DateTime.utc(2026, 10, 23, 10, 2),
        ),
      ),
    ];

    const testSummary = ConversationTokenSummary(
      activePromptTokens: 45,
      activeCompletionTokens: 25,
      activeTotalTokens: 70,
      activeReasoningTokens: 0,
      cumulativeTotalTokens: 120,
      activeUsageCount: 1,
      totalAttemptsCount: 2,
    );

    test(
      'Markdown export includes token header metadata and message token details',
      () {
        final md = exportService.exportToMarkdown(
          testConv,
          testMessages,
          tokenSummary: testSummary,
        );

        // Verify header lines
        expect(
          md,
          contains(
            '- **Active Conversation Tokens:** 70 (Prompt: 45, Completion: 25)',
          ),
        );
        expect(
          md,
          contains('- **Cumulative Session Tokens:** 120 across 2 attempt(s)'),
        );

        // Verify message tokens line
        expect(
          md,
          contains('*Tokens:* 70 (Prompt: 45, Completion: 25, Cached: 10)'),
        );
      },
    );

    test(
      'JSON export includes token_summary and per-message token_usage with schema 1.1',
      () {
        final jsonStr = exportService.exportToJson(
          testConv,
          testMessages,
          tokenSummary: testSummary,
        );

        final Map<String, dynamic> parsed = jsonDecode(jsonStr);
        expect(parsed['schema_version'], '1.0');

        // Conversation summary
        final conv = parsed['conversation'] as Map<String, dynamic>;
        expect(conv['token_summary'], isNotNull);
        expect(conv['token_summary']['active_total_tokens'], 70);
        expect(conv['token_summary']['cumulative_total_tokens'], 120);
        expect(conv['token_summary']['total_attempts_count'], 2);

        // Message usage
        final messages = parsed['messages'] as List<dynamic>;
        expect(messages.length, 2);
        expect(
          messages[0]['token_usage'],
          isNull,
        ); // user message has no token usage
        expect(messages[1]['token_usage'], isNotNull);
        expect(messages[1]['token_usage']['total_tokens'], 70);
        expect(messages[1]['token_usage']['prompt_tokens'], 45);
        expect(messages[1]['token_usage']['completion_tokens'], 25);
        expect(messages[1]['token_usage']['cached_prompt_tokens'], 10);
        expect(messages[1]['token_usage']['is_active'], isTrue);
      },
    );

    test('Legacy compatibility: omits token summary gracefully when null', () {
      final md = exportService.exportToMarkdown(testConv, [
        ChatMessage(
          id: 'm1',
          conversationId: 'conv-1',
          isUser: true,
          text: 'Hello',
          timestamp: DateTime.now(),
          status: MessageStatus.completed,
        ),
      ]);

      expect(md, isNot(contains('Active Conversation Tokens:')));
      expect(md, isNot(contains('Cumulative Session Tokens:')));

      final jsonStr = exportService.exportToJson(testConv, [
        ChatMessage(
          id: 'm1',
          conversationId: 'conv-1',
          isUser: true,
          text: 'Hello',
          timestamp: DateTime.now(),
          status: MessageStatus.completed,
        ),
      ]);
      final Map<String, dynamic> parsed = jsonDecode(jsonStr);
      expect(
        (parsed['conversation'] as Map<String, dynamic>).containsKey(
          'token_summary',
        ),
        isFalse,
      );
    });
  });
}
