import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../app_providers.dart';
import '../models/ai_provider_model.dart';

/// Modal bottom sheet widget enabling dynamic model discovery, multi-provider selection,
/// model search across large catalogs, and conversation lock preservation.
class ProviderModelPickerSheet extends ConsumerStatefulWidget {
  const ProviderModelPickerSheet({
    super.key,
    this.initialProviderId = ProviderCatalog.geminiProviderId,
  });

  final String initialProviderId;

  @override
  ConsumerState<ProviderModelPickerSheet> createState() =>
      _ProviderModelPickerSheetState();
}

class _ProviderModelPickerSheetState
    extends ConsumerState<ProviderModelPickerSheet>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  static const List<Map<String, String>> _tabs = [
    {
      'id': ProviderCatalog.geminiProviderId,
      'label': 'Google Gemini',
      'shortLabel': 'Gemini',
    },
    {
      'id': ProviderCatalog.openAiProviderId,
      'label': 'OpenAI',
      'shortLabel': 'OpenAI',
    },
    {
      'id': ProviderCatalog.openRouterId,
      'label': 'OpenRouter',
      'shortLabel': 'OpenRouter',
    },
  ];

  @override
  void initState() {
    super.initState();
    final initialIndex = switch (widget.initialProviderId.toLowerCase()) {
      ProviderCatalog.openAiProviderId => 1,
      ProviderCatalog.openRouterId => 2,
      _ => 0,
    };
    _tabController = TabController(
      length: _tabs.length,
      vsync: this,
      initialIndex: initialIndex,
    );
    _tabController.addListener(_onTabChanged);
    _searchController.addListener(_onSearchChanged);
  }

  void _onTabChanged() {
    if (_tabController.indexIsChanging) return;
    setState(() {
      // Re-trigger rebuild on tab switch so search query applies to the active tab
    });
  }

  void _onSearchChanged() {
    setState(() {
      _searchQuery = _searchController.text.trim().toLowerCase();
    });
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final chatState = ref.watch(chatNotifierProvider);
    final isLocked = chatState.messages.isNotEmpty;

    final screenHeight = MediaQuery.of(context).size.height;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: screenHeight * 0.85),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Sheet Header
              Row(
                children: [
                  Icon(Icons.tune_rounded, color: theme.colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isLocked
                          ? 'Conversation Model'
                          : 'Select AI Provider & Model',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: 'Close',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Locked state banner if messages exist
              if (isLocked) ...[
                _buildLockedConversationView(context, chatState, theme),
              ] else ...[
                // Unlocked model selection flow
                Text(
                  'Choose an AI provider and model for this conversation. You can change this anytime before sending your first message.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),

                // Provider Tabs
                Container(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest.withValues(
                      alpha: 0.5,
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: TabBar(
                    controller: _tabController,
                    indicatorSize: TabBarIndicatorSize.tab,
                    dividerColor: Colors.transparent,
                    labelColor: theme.colorScheme.primary,
                    unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
                    labelStyle: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                    unselectedLabelStyle: const TextStyle(
                      fontWeight: FontWeight.normal,
                      fontSize: 13,
                    ),
                    tabs: [
                      for (final tab in _tabs) Tab(text: tab['shortLabel']),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // Search Bar
                TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'Search models by name or ID...',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () => _searchController.clear(),
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    filled: true,
                    fillColor: theme.colorScheme.surfaceContainerLow,
                  ),
                ),
                const SizedBox(height: 10),

                // TabBarView for provider catalogs
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      for (final tab in _tabs)
                        _buildProviderCatalogTab(
                          context,
                          providerId: tab['id']!,
                          providerName: tab['label']!,
                          chatState: chatState,
                          theme: theme,
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Builds the locked view when an active conversation already contains messages.
  Widget _buildLockedConversationView(
    BuildContext context,
    ChatState chatState,
    ThemeData theme,
  ) {
    final catalog = ref.watch(providerCatalogFamily(chatState.providerId));
    final modelInCatalog = catalog.models.any((m) => m.id == chatState.modelId);
    final providerName = ProviderCatalog.getProviderName(chatState.providerId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          margin: const EdgeInsets.symmetric(vertical: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.lock_outline,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '$providerName (${chatState.modelId})',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Active conversations are bound to their selected provider and model to ensure consistent context formatting and response continuity.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (!modelInCatalog) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.amber.shade700),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.history_toggle_off,
                        size: 16,
                        color: Colors.amber.shade900,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Historical / Unverified in latest catalog (preserved for this conversation)',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: Colors.amber.shade900,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
          icon: const Icon(Icons.add_comment_outlined),
          label: const Text('Start New Chat with Different Model'),
          onPressed: () {
            ref.read(chatNotifierProvider.notifier).newConversation();
          },
        ),
      ],
    );
  }

  /// Builds a tab view containing health status, sync controls, and the selectable model list.
  Widget _buildProviderCatalogTab(
    BuildContext context, {
    required String providerId,
    required String providerName,
    required ChatState chatState,
    required ThemeData theme,
  }) {
    final catalogState = ref.watch(providerCatalogFamily(providerId));
    final healthState = ref.watch(providerHealthFamily(providerId));

    // Filter models by search query without mutating state
    final filteredModels = catalogState.models.where((m) {
      if (_searchQuery.isEmpty) return true;
      final nameMatches = m.name.toLowerCase().contains(_searchQuery);
      final idMatches = m.id.toLowerCase().contains(_searchQuery);
      return nameMatches || idMatches;
    }).toList();

    return Column(
      children: [
        // Provider status & manual refresh bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.3),
            ),
          ),
          child: Row(
            children: [
              _buildHealthBadge(healthState, theme),
              const Spacer(),
              Text(
                catalogState.isDynamic
                    ? 'Discovered (${catalogState.models.length})'
                    : 'Bundled Defaults (${catalogState.models.length})',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 8),
              if (catalogState.isLoading)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                IconButton(
                  icon: const Icon(Icons.refresh, size: 18),
                  tooltip: 'Refresh Models',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  onPressed: () => _handleRefresh(providerId),
                ),
            ],
          ),
        ),

        // Refresh error banner if present
        if (catalogState.errorMessage != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: theme.colorScheme.errorContainer.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 16,
                  color: theme.colorScheme.onErrorContainer,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Refresh failed: ${catalogState.errorMessage}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onErrorContainer,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  onPressed: catalogState.isLoading
                      ? null
                      : () => _handleRefresh(providerId),
                  child: const Text('Retry', style: TextStyle(fontSize: 11)),
                ),
              ],
            ),
          ),

        // Model List / Empty States
        Expanded(
          child: filteredModels.isEmpty
              ? _buildEmptyState(catalogState, providerName, theme)
              : ListView.separated(
                  itemCount: filteredModels.length,
                  separatorBuilder: (context, index) =>
                      const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final model = filteredModels[index];
                    final isSelected =
                        chatState.providerId == providerId &&
                        chatState.modelId == model.id;

                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      selected: isSelected,
                      selectedTileColor: theme.colorScheme.primaryContainer
                          .withValues(alpha: 0.35),
                      leading: Icon(
                        isSelected
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        color: isSelected
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                      title: Row(
                        children: [
                          Expanded(
                            child: Text(
                              model.name,
                              style: TextStyle(
                                fontWeight: isSelected
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                          if (model.isDefault)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              margin: const EdgeInsets.only(left: 6),
                              decoration: BoxDecoration(
                                color:
                                    theme.colorScheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                'Default',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontSize: 10,
                                ),
                              ),
                            ),
                        ],
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Exact Model ID (vendor prefixes preserved)
                          Text(
                            model.id,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          if (model.description.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              model.description,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                          const SizedBox(height: 4),
                          // Metadata chips
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              _buildOriginBadge(model.origin, theme),
                              if (model.contextLength != null)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: theme
                                        .colorScheme
                                        .surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    '${(model.contextLength! / 1000).round()}k context',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      fontSize: 10,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                      onTap: () {
                        ref
                            .read(chatNotifierProvider.notifier)
                            .setProviderAndModel(providerId, model.id);
                        Navigator.of(context).pop();
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }

  void _handleRefresh(String providerId) {
    final notifier = getProviderCatalogNotifier(ref, providerId);
    notifier.refreshModels();
  }

  Widget _buildEmptyState(
    ProviderCatalogState catalogState,
    String providerName,
    ThemeData theme,
  ) {
    if (catalogState.isLoading && catalogState.models.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_searchQuery.isNotEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.search_off,
                size: 40,
                color: theme.colorScheme.outline,
              ),
              const SizedBox(height: 8),
              Text(
                'No models match "$_searchQuery"',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text(
                'Try searching by a different name or model ID keyword.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.inventory_2_outlined,
              size: 40,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 8),
            Text(
              'No models available for $providerName',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Configure an API key in Settings and tap Refresh to discover models.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOriginBadge(ModelOrigin origin, ThemeData theme) {
    final isDynamic = origin == ModelOrigin.dynamicDiscovery;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: isDynamic
            ? Colors.green.withValues(alpha: 0.12)
            : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isDynamic ? Icons.cloud_outlined : Icons.inventory_2_outlined,
            size: 10,
            color: isDynamic
                ? Colors.green.shade800
                : theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 3),
          Text(
            isDynamic ? 'Discovered' : 'Bundled',
            style: theme.textTheme.labelSmall?.copyWith(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: isDynamic
                  ? Colors.green.shade800
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHealthBadge(ProviderHealthState health, ThemeData theme) {
    final (icon, color, label) = switch (health.status) {
      ProviderHealthStatus.connected => (
        Icons.check_circle,
        Colors.green.shade700,
        'Connected',
      ),
      ProviderHealthStatus.testing => (
        Icons.sync,
        theme.colorScheme.primary,
        'Testing...',
      ),
      ProviderHealthStatus.unconfigured => (
        Icons.key_off_outlined,
        Colors.amber.shade900,
        'No Key Saved',
      ),
      ProviderHealthStatus.untested => (
        Icons.radio_button_unchecked,
        Colors.blueGrey,
        'Untested',
      ),
      ProviderHealthStatus.authError => (
        Icons.error_outline,
        theme.colorScheme.error,
        'Auth Failed',
      ),
      ProviderHealthStatus.quotaExceeded => (
        Icons.account_balance_wallet_outlined,
        theme.colorScheme.error,
        'Quota Exhausted',
      ),
      ProviderHealthStatus.rateLimited => (
        Icons.hourglass_empty,
        Colors.amber.shade900,
        'Rate Limited',
      ),
      ProviderHealthStatus.serverUnavailable => (
        Icons.cloud_off,
        theme.colorScheme.error,
        'Server Unavailable',
      ),
      ProviderHealthStatus.networkError => (
        Icons.wifi_off,
        Colors.deepOrange,
        'Network Error',
      ),
      ProviderHealthStatus.unknownError => (
        Icons.warning_amber,
        theme.colorScheme.error,
        'Error',
      ),
    };

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: color,
            fontWeight: FontWeight.w600,
            fontSize: 11,
          ),
        ),
      ],
    );
  }
}
