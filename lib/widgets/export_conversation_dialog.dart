import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../app_providers.dart';
import '../models/chat_message.dart';
import '../models/conversation.dart';
import '../providers/conversation_providers.dart';

/// Modal dialog allowing the user to choose an export format (Markdown or JSON)
/// and trigger the native platform share sheet.
class ExportConversationDialog extends ConsumerStatefulWidget {
  const ExportConversationDialog({
    super.key,
    required this.conversation,
    required this.messages,
  });

  final Conversation conversation;
  final List<ChatMessage> messages;

  /// Helper to show this dialog directly.
  static Future<bool?> show(
    BuildContext context, {
    required Conversation conversation,
    required List<ChatMessage> messages,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (_) => ExportConversationDialog(
        conversation: conversation,
        messages: messages,
      ),
    );
  }

  @override
  ConsumerState<ExportConversationDialog> createState() =>
      _ExportConversationDialogState();
}

class _ExportConversationDialogState
    extends ConsumerState<ExportConversationDialog> {
  ExportFormat _selectedFormat = ExportFormat.markdown;
  bool _isExporting = false;
  String? _errorMessage;

  Future<void> _handleExportAndShare() async {
    setState(() {
      _isExporting = true;
      _errorMessage = null;
    });

    try {
      final exportService = ref.read(conversationExportServiceProvider);
      final shareService = ref.read(shareServiceProvider);
      ConversationTokenSummary? tokenSummary;
      try {
        final repo = ref.read(conversationRepositoryProvider);
        tokenSummary = await repo.getConversationTokenSummary(
          widget.conversation.id,
        );
      } catch (_) {
        // Fallback gracefully if repository or database is unconfigured
      }

      final exportedFile = await exportService.writeExportToFile(
        conversation: widget.conversation,
        messages: widget.messages,
        format: _selectedFormat,
        tokenSummary: tokenSummary,
      );

      if (!mounted) return;

      // Calculate share origin rect for iPad / desktop popover positioning
      Rect? origin;
      try {
        final box = context.findRenderObject() as RenderBox?;
        if (box != null && box.hasSize) {
          origin = box.localToGlobal(Offset.zero) & box.size;
        }
      } catch (_) {}

      final success = await shareService.shareFile(
        filePath: exportedFile.path,
        mimeType: _selectedFormat.mimeType,
        subject: 'Conversation Export: ${widget.conversation.title}',
        text: 'Export of "${widget.conversation.title}" from AI Core',
        sharePositionOrigin: origin,
      );

      if (mounted) {
        Navigator.of(context).pop(success);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isExporting = false;
          _errorMessage = 'Export failed: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasAttachments = widget.messages.any((m) => m.attachments.isNotEmpty);

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.ios_share_rounded, color: theme.colorScheme.primary),
          const SizedBox(width: 10),
          const Expanded(child: Text('Export Conversation')),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Select export format for "${widget.conversation.title}":',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),

            // Format Selection Tiles
            _buildFormatOption(
              format: ExportFormat.markdown,
              title: 'Markdown (.md)',
              subtitle:
                  'Clean human-readable document with formatting, timestamps, and code blocks.',
              icon: Icons.description_outlined,
            ),
            const SizedBox(height: 8),
            _buildFormatOption(
              format: ExportFormat.json,
              title: 'Structured JSON (.json)',
              subtitle:
                  'Machine-readable data with full conversation metadata and message hierarchy.',
              icon: Icons.code_rounded,
            ),

            if (hasAttachments) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withAlpha(
                    120,
                  ),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant.withAlpha(120),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Attachment metadata will be included. Local binary files remain stored on device and are not embedded.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            if (_errorMessage != null) ...[
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isExporting
              ? null
              : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _isExporting ? null : _handleExportAndShare,
          icon: _isExporting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.share, size: 18),
          label: Text(_isExporting ? 'Exporting...' : 'Export & Share'),
        ),
      ],
    );
  }

  Widget _buildFormatOption({
    required ExportFormat format,
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    final theme = Theme.of(context);
    final isSelected = _selectedFormat == format;

    return InkWell(
      onTap: _isExporting
          ? null
          : () {
              setState(() => _selectedFormat = format);
            },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected
                ? theme.colorScheme.primary
                : theme.colorScheme.outlineVariant,
            width: isSelected ? 2 : 1,
          ),
          color: isSelected
              ? theme.colorScheme.primaryContainer.withAlpha(40)
              : null,
        ),
        child: Row(
          children: [
            Icon(
              icon,
              color: isSelected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.w500,
                      color: isSelected
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                  width: 2,
                ),
              ),
              child: isSelected
                  ? Center(
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
