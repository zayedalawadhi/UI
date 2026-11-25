import 'package:flutter/material.dart';
import '../models/token_usage.dart';

/// A compact, understated badge that displays token consumption
/// for an assistant message with an informative breakdown tooltip.
class TokenUsageBadge extends StatelessWidget {
  const TokenUsageBadge({super.key, required this.usage});

  final TokenUsage? usage;

  @override
  Widget build(BuildContext context) {
    final tokenUsage = usage;
    if (tokenUsage == null || !tokenUsage.hasAuthoritativeData) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final promptTokens = tokenUsage.promptTokens ?? 0;
    final completionTokens = tokenUsage.completionTokens ?? 0;
    final totalTokens =
        tokenUsage.totalTokens ?? (promptTokens + completionTokens);
    final cached = tokenUsage.cachedPromptTokens ?? 0;
    final reasoning = tokenUsage.reasoningTokens ?? 0;

    final breakdownLines = <String>[
      'Total: $totalTokens tokens',
      'Prompt: $promptTokens',
      'Completion: $completionTokens',
      if (cached > 0) 'Cached Prompt: $cached',
      if (reasoning > 0) 'Reasoning / Thinking: $reasoning',
      if (tokenUsage.attemptNumber > 1)
        'Attempt: ${tokenUsage.attemptNumber}${tokenUsage.isActive ? " (Active)" : " (Historical)"}',
    ];

    final tooltipMessage = breakdownLines.join('\n');

    final labelText = tokenUsage.attemptNumber > 1
        ? 'Att. ${tokenUsage.attemptNumber}: $totalTokens tokens'
        : '$totalTokens tokens';

    return Padding(
      padding: const EdgeInsets.only(top: 4.0),
      child: Tooltip(
        message: tooltipMessage,
        preferBelow: false,
        decoration: BoxDecoration(
          color: colorScheme.inverseSurface,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: theme.textTheme.bodySmall?.copyWith(
          color: colorScheme.onInverseSurface,
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            // Tapping also shows a lightweight SnackBar or details if needed on mobile touch
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Token Usage (${tokenUsage.modelId}): $totalTokens tokens\n'
                  'Prompt: $promptTokens • Completion: $completionTokens'
                  '${cached > 0 ? " • Cached: $cached" : ""}'
                  '${reasoning > 0 ? " • Reasoning: $reasoning" : ""}',
                ),
                duration: const Duration(seconds: 3),
                behavior: SnackBarBehavior.floating,
              ),
            );
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                width: 0.8,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.data_usage,
                  size: 13,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
                ),
                const SizedBox(width: 4),
                Text(
                  labelText,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 11,
                    letterSpacing: 0.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
