import 'package:ai_core/models/token_usage.dart';
import 'package:ai_core/widgets/token_usage_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TokenUsageBadge Widget Tests', () {
    testWidgets('renders SizedBox.shrink when usage is null', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: TokenUsageBadge(usage: null))),
      );

      expect(find.byType(TokenUsageBadge), findsOneWidget);
      expect(find.textContaining('tokens'), findsNothing);
      expect(find.byIcon(Icons.data_usage), findsNothing);
    });

    testWidgets(
      'renders SizedBox.shrink when usage is unavailable without authoritative data',
      (tester) async {
        final usage = TokenUsage(
          id: 'u1',
          messageId: 'm1',
          conversationId: 'c1',
          providerId: 'gemini',
          modelId: 'gemini-3.8-flash',
          status: TokenUsageStatus.unavailable,
          createdAt: DateTime.now(),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: TokenUsageBadge(usage: usage)),
          ),
        );

        expect(find.textContaining('tokens'), findsNothing);
        expect(find.byIcon(Icons.data_usage), findsNothing);
      },
    );

    testWidgets(
      'renders compact pill with total tokens when authoritative data is present',
      (tester) async {
        final usage = TokenUsage(
          id: 'u2',
          messageId: 'm2',
          conversationId: 'c2',
          providerId: 'openai',
          modelId: 'gpt-4o',
          attemptNumber: 1,
          isActive: true,
          promptTokens: 100,
          completionTokens: 45,
          totalTokens: 145,
          cachedPromptTokens: 20,
          reasoningTokens: 15,
          status: TokenUsageStatus.reported,
          createdAt: DateTime.now(),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: TokenUsageBadge(usage: usage)),
          ),
        );

        expect(find.text('145 tokens'), findsOneWidget);
        expect(find.byIcon(Icons.data_usage), findsOneWidget);

        final tooltip = tester.widget<Tooltip>(find.byType(Tooltip));
        expect(tooltip.message, contains('Total: 145 tokens'));
        expect(tooltip.message, contains('Prompt: 100'));
        expect(tooltip.message, contains('Completion: 45'));
        expect(tooltip.message, contains('Cached Prompt: 20'));
        expect(tooltip.message, contains('Reasoning / Thinking: 15'));
      },
    );

    testWidgets('renders attempt prefix when attemptNumber > 1', (
      tester,
    ) async {
      final usage = TokenUsage(
        id: 'u3',
        messageId: 'm3',
        conversationId: 'c3',
        providerId: 'openrouter',
        modelId: 'claude-3.5',
        attemptNumber: 3,
        isActive: true,
        promptTokens: 200,
        completionTokens: 80,
        totalTokens: 280,
        status: TokenUsageStatus.reported,
        createdAt: DateTime.now(),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TokenUsageBadge(usage: usage)),
        ),
      );

      expect(find.text('Att. 3: 280 tokens'), findsOneWidget);
    });
  });
}
