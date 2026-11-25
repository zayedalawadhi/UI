import 'package:ai_core/models/token_usage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TokenUsage Model Tests', () {
    test(
      'constructs valid TokenUsage with default attempt and active state',
      () {
        final now = DateTime.now();
        final usage = TokenUsage(
          id: 'usage-123',
          messageId: 'msg-456',
          conversationId: 'conv-789',
          providerId: 'openai',
          modelId: 'gpt-4o',
          promptTokens: 120,
          completionTokens: 80,
          totalTokens: 200,
          cachedPromptTokens: 20,
          reasoningTokens: 15,
          status: TokenUsageStatus.reported,
          createdAt: now,
        );

        expect(usage.id, 'usage-123');
        expect(usage.messageId, 'msg-456');
        expect(usage.conversationId, 'conv-789');
        expect(usage.providerId, 'openai');
        expect(usage.modelId, 'gpt-4o');
        expect(usage.attemptNumber, 1);
        expect(usage.isActive, isTrue);
        expect(usage.promptTokens, 120);
        expect(usage.completionTokens, 80);
        expect(usage.totalTokens, 200);
        expect(usage.cachedPromptTokens, 20);
        expect(usage.reasoningTokens, 15);
        expect(usage.status, TokenUsageStatus.reported);
        expect(usage.hasAuthoritativeData, isTrue);
        expect(usage.effectiveTotalTokens, 200);
      },
    );

    test('effectiveTotalTokens computes fallback when totalTokens is null', () {
      final usage = TokenUsage(
        id: 'usage-fallback',
        messageId: 'msg-1',
        conversationId: 'conv-1',
        providerId: 'gemini',
        modelId: 'gemini-2.5-flash',
        promptTokens: 50,
        completionTokens: 25,
        totalTokens: null,
        createdAt: DateTime.now(),
      );

      expect(usage.effectiveTotalTokens, 75);
    });

    test(
      'hasAuthoritativeData is false when status is unavailable or counts are null',
      () {
        final unavailable = TokenUsage(
          id: 'u-1',
          messageId: 'm-1',
          conversationId: 'c-1',
          providerId: 'gemini',
          modelId: 'gemini-pro',
          status: TokenUsageStatus.unavailable,
          createdAt: DateTime.now(),
        );
        expect(unavailable.hasAuthoritativeData, isFalse);

        final reportedNullCounts = TokenUsage(
          id: 'u-2',
          messageId: 'm-2',
          conversationId: 'c-2',
          providerId: 'openai',
          modelId: 'gpt-4o',
          promptTokens: null,
          completionTokens: null,
          totalTokens: null,
          status: TokenUsageStatus.reported,
          createdAt: DateTime.now(),
        );
        expect(reportedNullCounts.hasAuthoritativeData, isFalse);
      },
    );

    test('SQLite serialization roundtrip preserves all fields', () {
      final original = TokenUsage(
        id: 'roundtrip-id',
        messageId: 'm-roundtrip',
        conversationId: 'c-roundtrip',
        providerId: 'openrouter',
        modelId: 'anthropic/claude-3.5-sonnet',
        attemptNumber: 3,
        isActive: false,
        promptTokens: 500,
        completionTokens: 250,
        totalTokens: 750,
        cachedPromptTokens: 100,
        reasoningTokens: 50,
        status: TokenUsageStatus.reported,
        createdAt: DateTime.utc(2026, 10, 23, 12, 0, 0),
      );

      final sqliteMap = original.toSqliteMap();
      expect(sqliteMap['id'], 'roundtrip-id');
      expect(sqliteMap['message_id'], 'm-roundtrip');
      expect(sqliteMap['is_active'], 0);
      expect(sqliteMap['attempt_number'], 3);
      expect(sqliteMap['cached_prompt_tokens'], 100);
      expect(sqliteMap['reasoning_tokens'], 50);

      final restored = TokenUsage.fromSqliteMap(sqliteMap);
      expect(restored, equals(original));
    });

    test('JSON serialization contains expected fields', () {
      final usage = TokenUsage(
        id: 'json-id',
        messageId: 'm-1',
        conversationId: 'c-1',
        providerId: 'openai',
        modelId: 'gpt-4o',
        attemptNumber: 2,
        isActive: true,
        promptTokens: 40,
        completionTokens: 60,
        totalTokens: 100,
        cachedPromptTokens: 10,
        reasoningTokens: 5,
        status: TokenUsageStatus.reported,
        createdAt: DateTime.now(),
      );

      final json = usage.toJson();
      expect(json['attempt_number'], 2);
      expect(json['is_active'], isTrue);
      expect(json['prompt_tokens'], 40);
      expect(json['completion_tokens'], 60);
      expect(json['total_tokens'], 100);
      expect(json['cached_prompt_tokens'], 10);
      expect(json['reasoning_tokens'], 5);
      expect(json['status'], 'reported');
    });

    test(
      'ConversationTokenSummary calculates totals and formats JSON correctly',
      () {
        const summary = ConversationTokenSummary(
          activePromptTokens: 300,
          activeCompletionTokens: 150,
          activeTotalTokens: 450,
          activeReasoningTokens: 30,
          cumulativeTotalTokens: 900,
          activeUsageCount: 3,
          totalAttemptsCount: 5,
        );

        expect(summary.isEmpty, isFalse);
        expect(summary.attemptCount, 5);

        final json = summary.toJson();
        expect(json['active_prompt_tokens'], 300);
        expect(json['active_completion_tokens'], 150);
        expect(json['active_total_tokens'], 450);
        expect(json['active_reasoning_tokens'], 30);
        expect(json['cumulative_total_tokens'], 900);
        expect(json['active_usage_count'], 3);
        expect(json['total_attempts_count'], 5);
      },
    );
  });
}
