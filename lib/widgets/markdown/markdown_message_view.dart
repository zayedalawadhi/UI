import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';
import 'math_syntax.dart';

/// Renders assistant chat messages with rich formatting:
/// - Headings (H1–H6)
/// - Bold, italic, strikethrough
/// - Ordered and unordered lists
/// - Blockquotes
/// - Tables with styled borders
/// - Links with safe scheme validation (`http`, `https`, `mailto`)
/// - Inline code badges
/// - Fenced code blocks with language indicators, syntax highlighting, and copy button
/// - Inline (`$...$`) and block (`$$...$$`) LaTeX math notation
/// - Graceful handling of incremental streaming tokens
class MarkdownMessageView extends StatelessWidget {
  final String data;
  final TextStyle? baseStyle;

  const MarkdownMessageView({super.key, required this.data, this.baseStyle});

  Future<void> _handleLinkTap(BuildContext context, String? href) async {
    if (href == null || href.trim().isEmpty) return;

    final uri = Uri.tryParse(href.trim());
    if (uri == null) return;

    // Security check: Only permit safe schemes
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https' && scheme != 'mailto') {
      return;
    }

    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // Launcher failure fallback (e.g. invalid external handler)
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final textColor = theme.colorScheme.onSurface;
    final secondaryTextColor = theme.colorScheme.onSurfaceVariant;
    final codeInlineBg = isDark
        ? const Color(0xFF21262D)
        : const Color(0xFFEFF2F5);
    final blockquoteBorder = theme.colorScheme.primary.withValues(alpha: 0.6);
    final blockquoteBg = isDark
        ? theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3)
        : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4);
    final tableBorder = isDark
        ? const Color(0xFF30363D)
        : const Color(0xFFD0D7DE);

    final styleSheet = MarkdownStyleSheet.fromTheme(theme).copyWith(
      p: (baseStyle ?? theme.textTheme.bodyMedium)?.copyWith(
        color: textColor,
        fontSize: 14.5,
        height: 1.55,
      ),
      h1: theme.textTheme.headlineMedium?.copyWith(
        color: textColor,
        fontWeight: FontWeight.bold,
        fontSize: 22,
      ),
      h2: theme.textTheme.headlineSmall?.copyWith(
        color: textColor,
        fontWeight: FontWeight.bold,
        fontSize: 19,
      ),
      h3: theme.textTheme.titleLarge?.copyWith(
        color: textColor,
        fontWeight: FontWeight.w600,
        fontSize: 17,
      ),
      h4: theme.textTheme.titleMedium?.copyWith(
        color: textColor,
        fontWeight: FontWeight.w600,
        fontSize: 15.5,
      ),
      h5: theme.textTheme.titleSmall?.copyWith(
        color: textColor,
        fontWeight: FontWeight.w600,
        fontSize: 14.5,
      ),
      h6: theme.textTheme.bodyMedium?.copyWith(
        color: secondaryTextColor,
        fontWeight: FontWeight.w600,
        fontSize: 13.5,
      ),
      strong: const TextStyle(fontWeight: FontWeight.bold),
      em: const TextStyle(fontStyle: FontStyle.italic),
      code: TextStyle(
        fontFamily: 'monospace',
        fontSize: 13,
        backgroundColor: codeInlineBg,
        color: isDark ? const Color(0xFFFF7B72) : const Color(0xFFCF222E),
      ),
      codeblockDecoration: const BoxDecoration(color: Colors.transparent),
      blockquote: TextStyle(
        color: secondaryTextColor,
        fontStyle: FontStyle.italic,
        height: 1.45,
      ),
      blockquoteDecoration: BoxDecoration(
        color: blockquoteBg,
        borderRadius: const BorderRadius.horizontal(right: Radius.circular(6)),
        border: Border(left: BorderSide(color: blockquoteBorder, width: 4)),
      ),
      blockquotePadding: const EdgeInsets.symmetric(
        horizontal: 14,
        vertical: 8,
      ),
      tableBorder: TableBorder.all(
        color: tableBorder,
        width: 1,
        borderRadius: BorderRadius.circular(6),
      ),
      tableHead: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
      tableBody: const TextStyle(fontSize: 13.5),
      tableCellsPadding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 6,
      ),
      a: TextStyle(
        color: theme.colorScheme.primary,
        decoration: TextDecoration.underline,
      ),
      listBullet: TextStyle(
        color: theme.colorScheme.primary,
        fontSize: 14,
        fontWeight: FontWeight.bold,
      ),
    );

    return SelectionArea(
      child: MarkdownBody(
        data: data,
        selectable: false,
        styleSheet: styleSheet,
        extensionSet: md.ExtensionSet.gitHubWeb,
        inlineSyntaxes: [InlineMathSyntax()],
        blockSyntaxes: [const BlockMathSyntax()],
        builders: {
          'latex-inline': LatexInlineBuilder(),
          'latex-block': LatexBlockBuilder(),
          'pre': CodeBlockBuilder(),
        },
        onTapLink: (text, href, title) {
          _handleLinkTap(context, href);
        },
      ),
    );
  }
}
