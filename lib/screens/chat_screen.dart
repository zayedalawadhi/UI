import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../app_providers.dart';
import '../models/ai_provider_model.dart';
import '../models/chat_message.dart';
import '../models/conversation.dart';
import '../providers/conversation_providers.dart';
import 'conversations_screen.dart';
import 'settings_screen.dart';
import '../widgets/markdown/markdown_message_view.dart';
import '../widgets/provider_model_picker_sheet.dart';
import '../widgets/system_instruction_sheet.dart';
import '../widgets/attachment_preview_bubble.dart';
import '../widgets/attachment_tray.dart';
import '../widgets/export_conversation_dialog.dart';
import '../widgets/generation_settings_sheet.dart';
import '../widgets/token_usage_badge.dart';

/// Main chat interface for AI Core supporting Google Gemini.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key});

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _textController = TextEditingController();
  final _scrollController = ScrollController();
  final _focusNode = FocusNode();
  bool _canSend = false;

  @override
  void initState() {
    super.initState();
    _textController.addListener(_onTextChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _runStartupOrphanCleanup();
    });
  }

  Future<void> _runStartupOrphanCleanup() async {
    // In widget tests, avoid scheduling un-awaited background maintenance
    if (WidgetsBinding.instance is! WidgetsFlutterBinding) {
      return;
    }
    try {
      final convRepo = ref.read(conversationRepositoryProvider);
      final storageService = ref.read(attachmentStorageServiceProvider);
      final referencedPaths = await convRepo.getAllReferencedAttachmentPaths();
      final pendingPaths = ref
          .read(chatNotifierProvider)
          .pendingAttachments
          .map((a) => a.filePath);
      final activePaths = {...referencedPaths, ...pendingPaths};
      await storageService.cleanupOrphanFiles(activePaths);
    } catch (_) {
      // Safe non-blocking startup maintenance guard
    }
  }

  void _onTextChanged() {
    final canSend =
        _textController.text.trim().isNotEmpty ||
        ref.read(chatNotifierProvider).pendingAttachments.isNotEmpty;
    if (canSend != _canSend) {
      setState(() {
        _canSend = canSend;
      });
    }
  }

  @override
  void dispose() {
    _textController.removeListener(_onTextChanged);
    _textController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage() async {
    final text = _textController.text.trim();
    final chatState = ref.read(chatNotifierProvider);
    if (text.isEmpty && chatState.pendingAttachments.isEmpty) return;
    if (chatState.isLoading) return;

    _textController.clear();
    setState(() => _canSend = false);

    _scrollToBottom();
    await ref.read(chatNotifierProvider.notifier).sendMessage(text);
    _scrollToBottom();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final chatState = ref.watch(chatNotifierProvider);
    final gatewayConfig = ref.watch(gatewayConfigProvider);
    final isGatewayActive =
        gatewayConfig.isEnabled &&
        GatewayConfig.isProviderSupported(chatState.providerId);
    final keyStatusAsync = switch (chatState.providerId) {
      ProviderCatalog.openRouterId => ref.watch(openRouterKeyStatusProvider),
      ProviderCatalog.openAiProviderId => ref.watch(openAiKeyStatusProvider),
      _ => ref.watch(apiKeyStatusProvider),
    };
    final hasKey = isGatewayActive
        ? (ref.watch(gatewayHealthProvider).value ?? true)
        : (keyStatusAsync.value ?? false);
    final providerName = ProviderCatalog.getProviderName(chatState.providerId);
    final providerLabel = switch (chatState.providerId) {
      ProviderCatalog.openRouterId => 'OpenRouter',
      ProviderCatalog.openAiProviderId => 'OpenAI',
      _ => 'Gemini',
    };
    final modelName = chatState.modelId;

    // Listen to chat errors and display SnackBar
    ref.listen<ChatState>(chatNotifierProvider, (previous, next) {
      if (next.errorMessage != null &&
          next.errorMessage != previous?.errorMessage) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(next.errorMessage!),
            backgroundColor: theme.colorScheme.error,
            behavior: SnackBarBehavior.floating,
            action: SnackBarAction(
              label: 'Dismiss',
              textColor: Colors.white,
              onPressed: () {
                ref.read(chatNotifierProvider.notifier).clearError();
              },
            ),
          ),
        );
      }

      // Auto-scroll on new messages or when streaming text grows
      if (next.messages.length != (previous?.messages.length ?? 0) ||
          (next.isStreaming &&
              next.messages.isNotEmpty &&
              next.messages.last.text.length !=
                  (previous?.messages.lastOrNull?.text.length ?? 0))) {
        _scrollToBottom();
      }
    });

    final activeConv = ref.watch(activeConversationProvider);
    final displayTitle = activeConv?.title ?? 'AI Core';

    final healthState = ref.watch(providerHealthFamily(chatState.providerId));

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              displayTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
            InkWell(
              onTap: () => _showProviderModelPicker(context),
              borderRadius: BorderRadius.circular(4),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildHealthIcon(healthState.status, hasKey),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        '$providerName ($modelName)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.arrow_drop_down,
                      size: 16,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    if (healthState.hasError) ...[
                      const SizedBox(width: 4),
                      _buildCompactHealthPill(healthState.status, theme),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.tune_outlined),
                if (chatState.generationConfig != null &&
                    !chatState.generationConfig!.isUnset)
                  Positioned(
                    top: -1,
                    right: -1,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
            tooltip: 'Generation settings',
            onPressed: () => _showGenerationSettingsSheet(context),
          ),
          IconButton(
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.psychology_outlined),
                if (chatState.systemInstruction != null ||
                    chatState.presetId != null)
                  Positioned(
                    top: -1,
                    right: -1,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
            tooltip: 'System instructions & persona',
            onPressed: () => _showSystemInstructionSheet(context),
          ),
          IconButton(
            icon: const Icon(Icons.forum_outlined),
            tooltip: 'Conversations',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ConversationsScreen()),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.add_comment_outlined),
            tooltip: 'New Chat',
            onPressed: () {
              ref.read(chatNotifierProvider.notifier).newConversation();
            },
          ),
          if (chatState.messages.isNotEmpty) ...[
            IconButton(
              icon: const Icon(Icons.ios_share_outlined),
              tooltip: 'Export Conversation',
              onPressed: () async {
                final convRepo = ref.read(conversationRepositoryProvider);
                final convId = chatState.conversationId;
                Conversation? conv;
                if (convId != null) {
                  conv = await convRepo.getConversationById(convId);
                }
                final firstUserMsg = chatState.messages
                    .cast<ChatMessage?>()
                    .firstWhere(
                      (m) => m != null && m.isUser && m.text.isNotEmpty,
                      orElse: () => null,
                    );
                final title =
                    firstUserMsg?.text.trim() ??
                    (chatState.messages.isNotEmpty
                        ? 'Conversation'
                        : 'New Chat');
                conv ??= Conversation(
                  id: convId ?? 'current_chat',
                  title: title.length > 36
                      ? '${title.substring(0, 36)}...'
                      : title,
                  providerId: chatState.providerId,
                  modelId: chatState.modelId,
                  createdAt: chatState.messages.first.timestamp,
                  updatedAt: chatState.messages.last.timestamp,
                  systemInstruction: chatState.systemInstruction,
                  presetId: chatState.presetId,
                  temperature: chatState.generationConfig?.temperature,
                  topP: chatState.generationConfig?.topP,
                  maxOutputTokens: chatState.generationConfig?.maxOutputTokens,
                );
                if (!context.mounted) return;
                await ExportConversationDialog.show(
                  context,
                  conversation: conv,
                  messages: chatState.messages,
                );
              },
            ),
            IconButton(
              icon: const Icon(Icons.delete_sweep_outlined),
              tooltip: 'Delete Chat',
              onPressed: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (dialogCtx) => AlertDialog(
                    title: const Text('Delete Conversation?'),
                    content: const Text(
                      'This will delete the current conversation and all its messages.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(dialogCtx).pop(false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: theme.colorScheme.error,
                          foregroundColor: theme.colorScheme.onError,
                        ),
                        onPressed: () => Navigator.of(dialogCtx).pop(true),
                        child: const Text('Delete'),
                      ),
                    ],
                  ),
                );
                if (confirmed == true) {
                  await ref
                      .read(chatNotifierProvider.notifier)
                      .deleteActiveConversation();
                }
              },
            ),
          ],
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: () {
              Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Warning banner when API key is missing
            if (!hasKey && !keyStatusAsync.isLoading)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                color: theme.colorScheme.errorContainer,
                child: Row(
                  children: [
                    Icon(
                      Icons.vpn_key_outlined,
                      size: 20,
                      color: theme.colorScheme.onErrorContainer,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'API Key required to chat with $providerLabel.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onErrorContainer,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: theme.colorScheme.onErrorContainer,
                      ),
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const SettingsScreen(),
                          ),
                        );
                      },
                      child: const Text('Configure'),
                    ),
                  ],
                ),
              )
            else if (healthState.hasError)
              _buildHealthErrorBanner(
                context,
                healthState,
                providerLabel,
                theme,
              ),

            // Chat Messages / Empty State
            Expanded(
              child: chatState.messages.isEmpty
                  ? _buildEmptyState(context, hasKey, providerLabel, modelName)
                  : () {
                      final hasPendingAssistant =
                          chatState.messages.isNotEmpty &&
                          !chatState.messages.last.isUser &&
                          chatState.messages.last.isPending;
                      final showExtraLoading =
                          chatState.isLoading && !hasPendingAssistant;

                      return ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        itemCount:
                            chatState.messages.length +
                            (showExtraLoading ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index == chatState.messages.length) {
                            return _buildLoadingBubble(
                              context,
                              chatState.providerId,
                            );
                          }
                          final message = chatState.messages[index];
                          return _buildMessageBubble(
                            context,
                            message,
                            chatState.providerId,
                          );
                        },
                      );
                    }(),
            ),

            // Attachment tray
            AttachmentTray(
              attachments: chatState.pendingAttachments,
              onRemove: (id) => ref
                  .read(chatNotifierProvider.notifier)
                  .removePendingAttachment(id),
              onAddMore: () => ref
                  .read(chatNotifierProvider.notifier)
                  .pickAndAddAttachments(),
            ),

            // Input bar
            _buildInputBar(
              context,
              chatState.isLoading,
              _canSend || chatState.pendingAttachments.isNotEmpty,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(
    BuildContext context,
    bool hasKey,
    String providerLabel,
    String modelName,
  ) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              hasKey ? Icons.auto_awesome_rounded : Icons.key_outlined,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              hasKey ? 'Start chatting with AI Core' : 'API Key Not Configured',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 10),
            Text(
              hasKey
                  ? 'Send a message in English or Arabic (العربية). Multi-turn conversation context is retained during your session.'
                  : 'To start using AI Core with $providerLabel, obtain an API key and configure it in Settings.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ActionChip(
              avatar: const Icon(Icons.tune, size: 16),
              label: Text('Model: $modelName'),
              onPressed: () => _showProviderModelPicker(context),
            ),
            const SizedBox(height: 20),
            if (!hasKey)
              FilledButton.icon(
                icon: const Icon(Icons.settings),
                label: const Text('Open Settings'),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SettingsScreen()),
                  );
                },
              )
            else
              OutlinedButton.icon(
                icon: const Icon(Icons.forum_outlined),
                label: const Text('Saved Conversations'),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const ConversationsScreen(),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageBubble(
    BuildContext context,
    ChatMessage message,
    String providerId,
  ) {
    final theme = Theme.of(context);
    final isUser = message.isUser;
    final isFailed = message.isFailed;
    final isPending = message.isPending;
    final modelLabel = ProviderCatalog.getProviderName(providerId);

    // If it's a pending assistant message with no text yet, display thinking bubble
    if (!isUser && isPending && message.text.isEmpty) {
      return _buildLoadingBubble(context, providerId);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Align(
        alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.82,
          ),
          child: Column(
            crossAxisAlignment: isUser
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              Container(
                decoration: BoxDecoration(
                  color: isUser
                      ? (isFailed
                            ? theme.colorScheme.errorContainer
                            : theme.colorScheme.primary)
                      : theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(16),
                    topRight: const Radius.circular(16),
                    bottomLeft: Radius.circular(isUser ? 16 : 4),
                    bottomRight: Radius.circular(isUser ? 4 : 16),
                  ),
                  border: (isUser && isFailed)
                      ? Border.all(
                          color: theme.colorScheme.error.withValues(alpha: 0.5),
                        )
                      : null,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Label
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isUser
                              ? (isFailed ? Icons.error_outline : Icons.person)
                              : Icons.smart_toy_outlined,
                          size: 14,
                          color: isUser
                              ? (isFailed
                                    ? theme.colorScheme.error
                                    : theme.colorScheme.onPrimary.withValues(
                                        alpha: 0.8,
                                      ))
                              : theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          isUser ? 'You' : modelLabel,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: isUser
                                ? (isFailed
                                      ? theme.colorScheme.error
                                      : theme.colorScheme.onPrimary.withValues(
                                          alpha: 0.8,
                                        ))
                                : theme.colorScheme.primary,
                          ),
                        ),
                        if (isPending) ...[
                          const SizedBox(width: 6),
                          SizedBox(
                            width: 10,
                            height: 10,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.5,
                              color: isUser
                                  ? theme.colorScheme.onPrimary
                                  : theme.colorScheme.primary,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (message.attachments.isNotEmpty)
                      AttachmentPreviewBubble(
                        attachments: message.attachments,
                        isUser: isUser,
                      ),
                    // Message content with text selection & natural bidirectional rendering
                    if (isUser && message.text.isNotEmpty)
                      SelectableText(
                        message.text,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: isFailed
                              ? theme.colorScheme.onErrorContainer
                              : theme.colorScheme.onPrimary,
                          height: 1.4,
                        ),
                      )
                    else if (!isUser)
                      MarkdownMessageView(
                        data: message.text,
                        baseStyle: theme.textTheme.bodyMedium,
                      ),
                  ],
                ),
              ),
              if (!isUser && message.tokenUsage != null)
                TokenUsageBadge(usage: message.tokenUsage),
              if (isUser && isFailed)
                Padding(
                  padding: const EdgeInsets.only(top: 4, right: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.error_outline,
                        size: 14,
                        color: theme.colorScheme.error,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Failed to send',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.error,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        onTap: () {
                          ref
                              .read(chatNotifierProvider.notifier)
                              .retryMessage(message.id);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          child: Text(
                            'Retry',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.bold,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLoadingBubble(BuildContext context, String providerId) {
    final theme = Theme.of(context);
    final modelLabel = ProviderCatalog.getProviderName(providerId);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(16),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '$modelLabel is thinking...',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showGenerationSettingsSheet(BuildContext context) {
    GenerationSettingsSheet.show(context);
  }

  void _showSystemInstructionSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (bottomSheetContext) => const SystemInstructionSheet(),
    );
  }

  void _showProviderModelPicker(BuildContext context) {
    final chatState = ref.read(chatNotifierProvider);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (bottomSheetContext) =>
          ProviderModelPickerSheet(initialProviderId: chatState.providerId),
    );
  }

  Widget _buildHealthIcon(ProviderHealthStatus status, bool hasKey) {
    if (!hasKey) {
      return const Icon(Icons.key_off_outlined, size: 14, color: Colors.amber);
    }
    return switch (status) {
      ProviderHealthStatus.connected => const Icon(
        Icons.check_circle,
        size: 14,
        color: Colors.green,
      ),
      ProviderHealthStatus.testing => const SizedBox(
        width: 12,
        height: 12,
        child: CircularProgressIndicator(strokeWidth: 1.5),
      ),
      ProviderHealthStatus.unconfigured => const Icon(
        Icons.key_off_outlined,
        size: 14,
        color: Colors.amber,
      ),
      ProviderHealthStatus.untested => const Icon(
        Icons.radio_button_unchecked,
        size: 14,
        color: Colors.blueGrey,
      ),
      ProviderHealthStatus.authError => const Icon(
        Icons.error_outline,
        size: 14,
        color: Colors.red,
      ),
      ProviderHealthStatus.quotaExceeded => const Icon(
        Icons.account_balance_wallet_outlined,
        size: 14,
        color: Colors.red,
      ),
      ProviderHealthStatus.rateLimited => const Icon(
        Icons.hourglass_empty,
        size: 14,
        color: Colors.amber,
      ),
      ProviderHealthStatus.serverUnavailable => const Icon(
        Icons.cloud_off,
        size: 14,
        color: Colors.red,
      ),
      ProviderHealthStatus.networkError => const Icon(
        Icons.wifi_off,
        size: 14,
        color: Colors.deepOrange,
      ),
      ProviderHealthStatus.unknownError => const Icon(
        Icons.warning_amber,
        size: 14,
        color: Colors.red,
      ),
    };
  }

  Widget _buildCompactHealthPill(ProviderHealthStatus status, ThemeData theme) {
    final label = switch (status) {
      ProviderHealthStatus.authError => 'Auth Failed',
      ProviderHealthStatus.quotaExceeded => 'Quota Exhausted',
      ProviderHealthStatus.rateLimited => 'Rate Limited',
      ProviderHealthStatus.serverUnavailable => 'Server Down',
      ProviderHealthStatus.networkError => 'Network Error',
      _ => 'Error',
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          fontSize: 9,
          fontWeight: FontWeight.bold,
          color: theme.colorScheme.onErrorContainer,
        ),
      ),
    );
  }

  Widget _buildHealthErrorBanner(
    BuildContext context,
    ProviderHealthState health,
    String providerLabel,
    ThemeData theme,
  ) {
    final (icon, message, actionLabel, action) = switch (health.status) {
      ProviderHealthStatus.authError => (
        Icons.lock_clock_outlined,
        'Authentication failed for $providerLabel: Check your API key in Settings.',
        'Settings',
        () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
      ),
      ProviderHealthStatus.quotaExceeded => (
        Icons.account_balance_wallet_outlined,
        'API quota or credits exhausted for $providerLabel. Check billing in Settings.',
        'Settings',
        () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
      ),
      ProviderHealthStatus.rateLimited => (
        Icons.hourglass_empty,
        'Rate limit reached for $providerLabel. Please wait a moment before sending more messages.',
        null,
        null,
      ),
      ProviderHealthStatus.serverUnavailable => (
        Icons.cloud_off,
        '$providerLabel server is currently unavailable. Please try again later.',
        null,
        null,
      ),
      ProviderHealthStatus.networkError => (
        Icons.wifi_off,
        'Network error connecting to $providerLabel. Check your internet connection.',
        'Test Connection',
        () => getProviderHealthNotifier(
          ref,
          ref.read(chatNotifierProvider).providerId,
        ).testConnection(),
      ),
      _ => (
        Icons.warning_amber_rounded,
        health.message ?? 'An error occurred with $providerLabel.',
        null,
        null,
      ),
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: theme.colorScheme.errorContainer.withValues(alpha: 0.7),
      child: Row(
        children: [
          Icon(icon, size: 20, color: theme.colorScheme.onErrorContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onErrorContainer,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (actionLabel != null && action != null)
            TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: theme.colorScheme.onErrorContainer,
              ),
              onPressed: action,
              child: Text(actionLabel),
            ),
        ],
      ),
    );
  }

  Widget _buildInputBar(BuildContext context, bool isLoading, bool canSend) {
    final theme = Theme.of(context);

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          IconButton(
            icon: const Icon(Icons.attach_file_rounded),
            tooltip: 'Attach file or image',
            onPressed: isLoading
                ? null
                : () => ref
                      .read(chatNotifierProvider.notifier)
                      .pickAndAddAttachments(),
          ),
          Expanded(
            child: TextField(
              controller: _textController,
              focusNode: _focusNode,
              enabled: !isLoading,
              textCapitalization: TextCapitalization.sentences,
              minLines: 1,
              maxLines: 5,
              keyboardType: TextInputType.multiline,
              decoration: InputDecoration(
                hintText: 'Type a message (Arabic or English)...',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide(
                    color: theme.colorScheme.outlineVariant,
                  ),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                filled: true,
                fillColor: theme.colorScheme.surfaceContainerLow,
              ),
              onSubmitted: (_) {
                if (canSend && !isLoading) {
                  _sendMessage();
                }
              },
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            style: isLoading
                ? IconButton.styleFrom(
                    backgroundColor: theme.colorScheme.error,
                    foregroundColor: theme.colorScheme.onError,
                  )
                : null,
            onPressed: isLoading
                ? () =>
                      ref.read(chatNotifierProvider.notifier).cancelGeneration()
                : (canSend ? _sendMessage : null),
            icon: isLoading
                ? const Icon(Icons.stop_rounded)
                : const Icon(Icons.send_rounded),
            tooltip: isLoading ? 'Stop generation' : 'Send message',
          ),
        ],
      ),
    );
  }
}
