import 'dart:io';
import 'package:flutter/material.dart';
import '../models/chat_attachment.dart';

/// Renders a collection of attachments inside a message bubble.
class AttachmentPreviewBubble extends StatelessWidget {
  const AttachmentPreviewBubble({
    super.key,
    required this.attachments,
    required this.isUser,
  });

  final List<ChatAttachment> attachments;
  final bool isUser;

  @override
  Widget build(BuildContext context) {
    if (attachments.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: attachments.map((attachment) {
          if (attachment.isImage) {
            return _ImageAttachmentItem(attachment: attachment, isUser: isUser);
          } else {
            return _DocumentAttachmentItem(
              attachment: attachment,
              isUser: isUser,
            );
          }
        }).toList(),
      ),
    );
  }
}

class _ImageAttachmentItem extends StatelessWidget {
  const _ImageAttachmentItem({required this.attachment, required this.isUser});

  final ChatAttachment attachment;
  final bool isUser;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final file = File(attachment.filePath);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _openImageDialog(context),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Container(
          constraints: const BoxConstraints(
            minWidth: 80,
            minHeight: 80,
            maxWidth: 220,
            maxHeight: 180,
          ),
          color: isUser
              ? Colors.black.withValues(alpha: 0.15)
              : theme.colorScheme.surfaceContainerHighest,
          child: Image.file(
            file,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Container(
              padding: const EdgeInsets.all(12),
              color: isUser
                  ? Colors.black.withValues(alpha: 0.2)
                  : theme.colorScheme.errorContainer,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.broken_image_outlined,
                    size: 20,
                    color: isUser
                        ? theme.colorScheme.onPrimary
                        : theme.colorScheme.error,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      attachment.fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: isUser
                            ? theme.colorScheme.onPrimary
                            : theme.colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openImageDialog(BuildContext context) {
    final file = File(attachment.filePath);
    if (!file.existsSync()) return;

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          alignment: Alignment.center,
          children: [
            InteractiveViewer(child: Image.file(file, fit: BoxFit.contain)),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ),
            Positioned(
              bottom: 8,
              left: 16,
              right: 16,
              child: Text(
                '${attachment.fileName} (${attachment.formattedSize})',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  backgroundColor: Colors.black54,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DocumentAttachmentItem extends StatelessWidget {
  const _DocumentAttachmentItem({
    required this.attachment,
    required this.isUser,
  });

  final ChatAttachment attachment;
  final bool isUser;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final cardBg = isUser
        ? Colors.black.withValues(alpha: 0.2)
        : theme.colorScheme.surfaceContainerHighest;
    final textColor = isUser
        ? theme.colorScheme.onPrimary
        : theme.colorScheme.onSurface;
    final subtextColor = isUser
        ? theme.colorScheme.onPrimary.withValues(alpha: 0.8)
        : theme.colorScheme.onSurfaceVariant;
    final iconColor = attachment.isPdf
        ? (isUser ? Colors.orangeAccent : Colors.red)
        : (isUser ? theme.colorScheme.onPrimary : theme.colorScheme.primary);

    return Container(
      constraints: const BoxConstraints(maxWidth: 240),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isUser
              ? Colors.white.withValues(alpha: 0.2)
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            attachment.isPdf
                ? Icons.picture_as_pdf_outlined
                : Icons.description_outlined,
            size: 24,
            color: iconColor,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  attachment.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
                Text(
                  attachment.formattedSize,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 10,
                    color: subtextColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
