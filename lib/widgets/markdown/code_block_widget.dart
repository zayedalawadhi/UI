import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'syntax_highlighter_theme.dart';

/// A fenced code block widget with language indicator, syntax highlighting,
/// horizontal scrolling, and a one-tap copy button with visual feedback.
class CodeBlockWidget extends StatefulWidget {
  final String code;
  final String? language;

  const CodeBlockWidget({super.key, required this.code, this.language});

  @override
  State<CodeBlockWidget> createState() => _CodeBlockWidgetState();
}

class _CodeBlockWidgetState extends State<CodeBlockWidget> {
  bool _copied = false;
  Timer? _copiedTimer;

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  Future<void> _copyCode() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;

    setState(() {
      _copied = true;
    });

    _copiedTimer?.cancel();
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() {
          _copied = false;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final headerBg = isDark ? const Color(0xFF21262D) : const Color(0xFFEAEFF5);
    final bodyBg = isDark ? const Color(0xFF0D1117) : const Color(0xFFF6F8FA);
    final borderColor = isDark
        ? const Color(0xFF30363D)
        : const Color(0xFFD0D7DE);

    final displayLanguage =
        (widget.language != null && widget.language!.trim().isNotEmpty)
        ? widget.language!.trim().toLowerCase()
        : 'code';

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: bodyBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header bar with language label and copy action
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            color: headerBg,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.code_rounded,
                      size: 15,
                      color: isDark
                          ? const Color(0xFF8B949E)
                          : const Color(0xFF57606A),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      displayLanguage,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? const Color(0xFF8B949E)
                            : const Color(0xFF57606A),
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
                InkWell(
                  onTap: _copyCode,
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: Row(
                        key: ValueKey<bool>(_copied),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _copied ? Icons.check_rounded : Icons.copy_rounded,
                            size: 14,
                            color: _copied
                                ? (isDark
                                      ? const Color(0xFF3FB950)
                                      : const Color(0xFF1A7F37))
                                : (isDark
                                      ? const Color(0xFF8B949E)
                                      : const Color(0xFF57606A)),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _copied ? 'Copied!' : 'Copy',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: _copied
                                  ? (isDark
                                        ? const Color(0xFF3FB950)
                                        : const Color(0xFF1A7F37))
                                  : (isDark
                                        ? const Color(0xFF8B949E)
                                        : const Color(0xFF57606A)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Code body with horizontal scrolling
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(12),
            child: SelectableText.rich(
              SyntaxHighlighterTheme.buildSpan(
                code: widget.code,
                theme: theme,
                language: widget.language,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
