import 'package:flutter/material.dart';
import 'package:highlight/highlight.dart' as hl;

/// Provides theme-aware syntax highlighting color styles for programming code.
class SyntaxHighlighterTheme {
  const SyntaxHighlighterTheme._();

  /// Converts code into a [TextSpan] with syntax highlighting.
  ///
  /// If [language] is unrecognized or empty, code is rendered with default monospace styling.
  static TextSpan buildSpan({
    required String code,
    required ThemeData theme,
    String? language,
  }) {
    final isDark = theme.brightness == Brightness.dark;
    final defaultStyle = TextStyle(
      fontFamily: 'monospace',
      fontSize: 13.5,
      height: 1.45,
      color: isDark ? const Color(0xFFE6EDF3) : const Color(0xFF1F2328),
    );

    if (code.isEmpty) {
      return TextSpan(text: '', style: defaultStyle);
    }

    hl.Result? result;
    if (language != null && language.trim().isNotEmpty) {
      final normalizedLang = _normalizeLanguage(language.trim());
      try {
        result = hl.highlight.parse(code, language: normalizedLang);
      } catch (_) {
        // Fallback for unparseable or unrecognized syntax
        result = null;
      }
    }

    if (result == null || result.nodes == null || result.nodes!.isEmpty) {
      return TextSpan(text: code, style: defaultStyle);
    }

    final children = <TextSpan>[];
    for (final node in result.nodes!) {
      children.add(_convertNode(node, isDark, defaultStyle));
    }

    return TextSpan(style: defaultStyle, children: children);
  }

  static TextSpan _convertNode(hl.Node node, bool isDark, TextStyle baseStyle) {
    final style = _styleForClass(node.className, isDark, baseStyle);

    if (node.value != null) {
      return TextSpan(text: node.value, style: style);
    }

    if (node.children != null && node.children!.isNotEmpty) {
      return TextSpan(
        style: style,
        children: node.children!
            .map((child) => _convertNode(child, isDark, style ?? baseStyle))
            .toList(),
      );
    }

    return const TextSpan();
  }

  static TextStyle? _styleForClass(
    String? className,
    bool isDark,
    TextStyle baseStyle,
  ) {
    if (className == null) return null;

    if (isDark) {
      // Dark Mode palette (GitHub Dark / Material 3 Dark inspired)
      switch (className) {
        case 'keyword':
        case 'built_in':
        case 'type':
        case 'selector-tag':
          return const TextStyle(
            color: Color(0xFFFF7B72), // Red/coral
            fontWeight: FontWeight.w600,
          );
        case 'string':
        case 'regexp':
        case 'meta-string':
          return const TextStyle(color: Color(0xFFA5D6FF)); // Light blue
        case 'number':
        case 'literal':
          return const TextStyle(color: Color(0xFF79C0FF)); // Sky blue
        case 'comment':
        case 'quote':
        case 'doctag':
          return const TextStyle(
            color: Color(0xFF8B949E), // Muted gray
            fontStyle: FontStyle.italic,
          );
        case 'title':
        case 'title.function':
        case 'title.class':
        case 'section':
          return const TextStyle(
            color: Color(0xFFD2A8FF), // Lavender/purple
            fontWeight: FontWeight.w600,
          );
        case 'params':
        case 'variable':
        case 'template-variable':
          return const TextStyle(color: Color(0xFFFFA657)); // Orange
        case 'attr':
        case 'attribute':
          return const TextStyle(color: Color(0xFF7EE787)); // Green
        case 'meta':
        case 'meta-keyword':
          return const TextStyle(color: Color(0xFFD2A8FF)); // Purple
        case 'symbol':
        case 'bullet':
          return const TextStyle(color: Color(0xFF79C0FF));
        default:
          return null;
      }
    } else {
      // Light Mode palette (GitHub Light / Material 3 Light inspired)
      switch (className) {
        case 'keyword':
        case 'built_in':
        case 'type':
        case 'selector-tag':
          return const TextStyle(
            color: Color(0xFFCF222E), // Crimson
            fontWeight: FontWeight.w600,
          );
        case 'string':
        case 'regexp':
        case 'meta-string':
          return const TextStyle(color: Color(0xFF0A3069)); // Deep blue
        case 'number':
        case 'literal':
          return const TextStyle(color: Color(0xFF0550AE)); // Blue
        case 'comment':
        case 'quote':
        case 'doctag':
          return const TextStyle(
            color: Color(0xFF6E7781), // Neutral gray
            fontStyle: FontStyle.italic,
          );
        case 'title':
        case 'title.function':
        case 'title.class':
        case 'section':
          return const TextStyle(
            color: Color(0xFF8250DF), // Purple
            fontWeight: FontWeight.w600,
          );
        case 'params':
        case 'variable':
        case 'template-variable':
          return const TextStyle(color: Color(0xFF953800)); // Brown/orange
        case 'attr':
        case 'attribute':
          return const TextStyle(color: Color(0xFF116329)); // Dark green
        case 'meta':
        case 'meta-keyword':
          return const TextStyle(color: Color(0xFF8250DF)); // Purple
        case 'symbol':
        case 'bullet':
          return const TextStyle(color: Color(0xFF0550AE));
        default:
          return null;
      }
    }
  }

  /// Normalizes common language aliases (e.g. 'js' -> 'javascript', 'ts' -> 'typescript', 'py' -> 'python').
  static String _normalizeLanguage(String raw) {
    final lower = raw.toLowerCase().trim();
    return switch (lower) {
      'js' => 'javascript',
      'ts' => 'typescript',
      'py' => 'python',
      'rb' => 'ruby',
      'sh' || 'shell' || 'zsh' => 'bash',
      'yml' => 'yaml',
      'golang' => 'go',
      'csharp' || 'c#' => 'cs',
      'c++' => 'cpp',
      _ => lower,
    };
  }
}
