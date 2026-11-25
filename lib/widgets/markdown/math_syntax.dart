import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:markdown/markdown.dart' as md;
import 'code_block_widget.dart';

/// Markdown inline syntax for inline LaTeX expressions like `$E=mc^2$`.
///
/// Ignores escaped dollars (`\$100`) and double dollar delimiters (`$$`).
class InlineMathSyntax extends md.InlineSyntax {
  InlineMathSyntax() : super(r'(?<![\$\\])\$(?!\$)([^\$\n]+?)(?<!\\)\$');

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final latex = match[1]!;
    final el = md.Element.text('latex-inline', latex);
    parser.addNode(el);
    return true;
  }
}

/// Markdown block syntax for display LaTeX expressions like:
/// ```
/// $$
/// \int_{-\infty}^\infty e^{-x^2} dx = \sqrt{\pi}
/// $$
/// ```
class BlockMathSyntax extends md.BlockSyntax {
  const BlockMathSyntax();

  @override
  RegExp get pattern => RegExp(r'^\s*\$\$');

  @override
  bool canParse(md.BlockParser parser) {
    final line = parser.current.content.trim();
    return line == r'$$' || line.startsWith(r'$$');
  }

  @override
  md.Node? parse(md.BlockParser parser) {
    final firstLine = parser.current.content.trim();
    parser.advance();

    // Check if it's single line $$...$$
    if (firstLine.startsWith(r'$$') &&
        firstLine.length > 2 &&
        firstLine.endsWith(r'$$')) {
      final content = firstLine.substring(2, firstLine.length - 2).trim();
      return md.Element.text('latex-block', content);
    }

    final buffer = StringBuffer();
    if (firstLine != r'$$' && firstLine.startsWith(r'$$')) {
      buffer.writeln(firstLine.substring(2).trim());
    }

    while (!parser.isDone) {
      final line = parser.current.content;
      final trimmed = line.trim();
      if (trimmed == r'$$' || trimmed.endsWith(r'$$')) {
        if (trimmed != r'$$') {
          buffer.write(trimmed.substring(0, trimmed.length - 2).trim());
        }
        parser.advance();
        break;
      }
      buffer.writeln(line);
      parser.advance();
    }

    return md.Element.text('latex-block', buffer.toString().trim());
  }
}

/// Builder for inline LaTeX math nodes.
class LatexInlineBuilder extends MarkdownElementBuilder {
  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final text = element.textContent;
    return Math.tex(
      text,
      mathStyle: MathStyle.text,
      textStyle: preferredStyle ?? parentStyle,
      onErrorFallback: (err) => Text(
        '\$$text\$',
        style: (preferredStyle ?? parentStyle)?.copyWith(
          fontFamily: 'monospace',
          color: Theme.of(context).colorScheme.error,
        ),
      ),
    );
  }
}

/// Builder for display block LaTeX math nodes with horizontal scrolling.
class LatexBlockBuilder extends MarkdownElementBuilder {
  @override
  bool isBlockElement() => true;

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final text = element.textContent;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161B22) : const Color(0xFFF6F8FA),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? const Color(0xFF30363D) : const Color(0xFFD0D7DE),
          width: 1,
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Math.tex(
          text,
          mathStyle: MathStyle.display,
          textStyle: preferredStyle ?? parentStyle,
          onErrorFallback: (err) => Text(
            '\$\$\n$text\n\$\$',
            style: (preferredStyle ?? parentStyle)?.copyWith(
              fontFamily: 'monospace',
              color: theme.colorScheme.error,
            ),
          ),
        ),
      ),
    );
  }
}

/// Builder for `<pre>` elements that creates a stylized [CodeBlockWidget].
class CodeBlockBuilder extends MarkdownElementBuilder {
  @override
  bool isBlockElement() => true;

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    String? language;
    String code = element.textContent;

    // Check children for <code> tag with language class
    if (element.children != null && element.children!.isNotEmpty) {
      final child = element.children!.first;
      if (child is md.Element && child.tag == 'code') {
        final className = child.attributes['class'];
        if (className != null && className.startsWith('language-')) {
          language = className.substring('language-'.length);
        }
        code = child.textContent;
      }
    }

    // Strip single trailing newline commonly added by markdown parsers
    if (code.endsWith('\n')) {
      code = code.substring(0, code.length - 1);
    }

    return CodeBlockWidget(code: code, language: language);
  }
}
