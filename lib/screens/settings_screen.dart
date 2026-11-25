import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../app_providers.dart';
import '../models/ai_provider_model.dart';
import '../services/api_key_storage.dart';
import '../widgets/gateway_settings_sheet.dart';

/// Screen allowing the user to configure and manage their personal API keys,
/// verify connectivity, and inspect/refresh dynamic models for Google Gemini,
/// direct OpenAI, and OpenRouter.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  final _geminiKeyController = TextEditingController();
  final _openAiKeyController = TextEditingController();
  final _openRouterKeyController = TextEditingController();

  bool _obscureGeminiKey = true;
  bool _obscureOpenAiKey = true;
  bool _obscureOpenRouterKey = true;

  bool _isSavingGemini = false;
  bool _isSavingOpenAi = false;
  bool _isSavingOpenRouter = false;

  bool _isTestingGemini = false;
  bool _isTestingOpenAi = false;
  bool _isTestingOpenRouter = false;

  bool _isRefreshingGemini = false;
  bool _isRefreshingOpenAi = false;
  bool _isRefreshingOpenRouter = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _geminiKeyController.dispose();
    _openAiKeyController.dispose();
    _openRouterKeyController.dispose();
    super.dispose();
  }

  String _formatTimestamp(DateTime dt) {
    final local = dt.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final min = local.minute.toString().padLeft(2, '0');
    final sec = local.second.toString().padLeft(2, '0');
    return '$hour:$min:$sec';
  }

  Future<void> _saveKey(String providerId) async {
    final TextEditingController controller;
    final String providerName;

    switch (providerId) {
      case ProviderCatalog.geminiProviderId:
        controller = _geminiKeyController;
        providerName = 'Google Gemini';
        break;
      case ProviderCatalog.openRouterId:
        controller = _openRouterKeyController;
        providerName = 'OpenRouter';
        break;
      case ProviderCatalog.openAiProviderId:
      default:
        controller = _openAiKeyController;
        providerName = 'OpenAI';
        break;
    }

    final text = controller.text.trim();

    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Please enter a valid $providerName API key.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    if (!ApiKeyStorage.isValidKeyFormat(text)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Invalid API key format. Ensure you copied an actual API key (ASCII characters only, no spaces or line breaks).',
          ),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    setState(() {
      if (providerId == ProviderCatalog.geminiProviderId) {
        _isSavingGemini = true;
      } else if (providerId == ProviderCatalog.openAiProviderId) {
        _isSavingOpenAi = true;
      } else if (providerId == ProviderCatalog.openRouterId) {
        _isSavingOpenRouter = true;
      }
    });

    try {
      if (providerId == ProviderCatalog.geminiProviderId) {
        await ref.read(apiKeyStatusProvider.notifier).saveKey(text);
      } else if (providerId == ProviderCatalog.openRouterId) {
        await ref.read(openRouterKeyStatusProvider.notifier).saveKey(text);
      } else {
        await ref.read(openAiKeyStatusProvider.notifier).saveKey(text);
      }
      controller.clear();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '$providerName API key securely saved to local storage.',
          ),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Failed to save $providerName API key to secure storage.',
          ),
          backgroundColor: Colors.redAccent,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          if (providerId == ProviderCatalog.geminiProviderId) {
            _isSavingGemini = false;
          } else if (providerId == ProviderCatalog.openAiProviderId) {
            _isSavingOpenAi = false;
          } else if (providerId == ProviderCatalog.openRouterId) {
            _isSavingOpenRouter = false;
          }
        });
      }
    }
  }

  Future<void> _deleteKey(String providerId) async {
    final String providerName = ProviderCatalog.getProviderName(providerId);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete $providerName API Key'),
        content: Text(
          'Are you sure you want to remove your saved $providerName API key from this device?\n\n'
          'Your existing conversations and message history will not be deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton.tonal(
            style: FilledButton.styleFrom(
              foregroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() {
      if (providerId == ProviderCatalog.geminiProviderId) {
        _isSavingGemini = true;
      } else if (providerId == ProviderCatalog.openAiProviderId) {
        _isSavingOpenAi = true;
      } else if (providerId == ProviderCatalog.openRouterId) {
        _isSavingOpenRouter = true;
      }
    });

    try {
      if (providerId == ProviderCatalog.geminiProviderId) {
        await ref.read(apiKeyStatusProvider.notifier).deleteKey();
        _geminiKeyController.clear();
      } else if (providerId == ProviderCatalog.openRouterId) {
        await ref.read(openRouterKeyStatusProvider.notifier).deleteKey();
        _openRouterKeyController.clear();
      } else {
        await ref.read(openAiKeyStatusProvider.notifier).deleteKey();
        _openAiKeyController.clear();
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$providerName API key deleted from secure storage.'),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to delete $providerName API key.'),
          backgroundColor: Colors.redAccent,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          if (providerId == ProviderCatalog.geminiProviderId) {
            _isSavingGemini = false;
          } else if (providerId == ProviderCatalog.openAiProviderId) {
            _isSavingOpenAi = false;
          } else if (providerId == ProviderCatalog.openRouterId) {
            _isSavingOpenRouter = false;
          }
        });
      }
    }
  }

  ProviderHealthNotifier _getHealthNotifier(String providerId) {
    switch (providerId.toLowerCase()) {
      case ProviderCatalog.openAiProviderId:
        return ref.read(openAiHealthProvider.notifier);
      case ProviderCatalog.openRouterId:
        return ref.read(openRouterHealthProvider.notifier);
      case ProviderCatalog.geminiProviderId:
      default:
        return ref.read(geminiHealthProvider.notifier);
    }
  }

  ProviderCatalogNotifier _getCatalogNotifier(String providerId) {
    switch (providerId.toLowerCase()) {
      case ProviderCatalog.openAiProviderId:
        return ref.read(openAiCatalogProvider.notifier);
      case ProviderCatalog.openRouterId:
        return ref.read(openRouterCatalogProvider.notifier);
      case ProviderCatalog.geminiProviderId:
      default:
        return ref.read(geminiCatalogProvider.notifier);
    }
  }

  Future<void> _testConnection(String providerId) async {
    final String providerName = ProviderCatalog.getProviderName(providerId);

    setState(() {
      if (providerId == ProviderCatalog.geminiProviderId) {
        _isTestingGemini = true;
      } else if (providerId == ProviderCatalog.openAiProviderId) {
        _isTestingOpenAi = true;
      } else if (providerId == ProviderCatalog.openRouterId) {
        _isTestingOpenRouter = true;
      }
    });

    try {
      final healthNotifier = _getHealthNotifier(providerId);
      final success = await healthNotifier.testConnection();

      if (!mounted) return;

      final healthState = ref.read(providerHealthFamily(providerId));

      if (success) {
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            icon: const Icon(
              Icons.check_circle_outline,
              color: Colors.green,
              size: 40,
            ),
            title: Text('$providerName Connected'),
            content: Text(
              'Successfully verified connectivity with $providerName servers using your configured API key.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      } else {
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            icon: const Icon(
              Icons.error_outline,
              color: Colors.redAccent,
              size: 40,
            ),
            title: Text('$providerName Connection Failed'),
            content: Text(
              healthState.message ??
                  'Connection test failed. Please verify your credentials and network.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Dismiss'),
              ),
            ],
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          if (providerId == ProviderCatalog.geminiProviderId) {
            _isTestingGemini = false;
          } else if (providerId == ProviderCatalog.openAiProviderId) {
            _isTestingOpenAi = false;
          } else if (providerId == ProviderCatalog.openRouterId) {
            _isTestingOpenRouter = false;
          }
        });
      }
    }
  }

  Future<void> _refreshModels(String providerId) async {
    final String providerName = ProviderCatalog.getProviderName(providerId);

    setState(() {
      if (providerId == ProviderCatalog.geminiProviderId) {
        _isRefreshingGemini = true;
      } else if (providerId == ProviderCatalog.openAiProviderId) {
        _isRefreshingOpenAi = true;
      } else if (providerId == ProviderCatalog.openRouterId) {
        _isRefreshingOpenRouter = true;
      }
    });

    try {
      final catalogNotifier = _getCatalogNotifier(providerId);
      final success = await catalogNotifier.refreshModels();

      if (!mounted) return;

      final catalogState = ref.read(providerCatalogFamily(providerId));

      if (success) {
        final count = catalogState.models.length;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              count == 0
                  ? 'Model refresh completed: 0 compatible models found for $providerName.'
                  : 'Successfully discovered $count models from $providerName.',
            ),
            backgroundColor: Colors.green,
          ),
        );
      } else {
        final errorMsg =
            catalogState.errorMessage ?? 'Unable to retrieve models';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Failed to refresh models: $errorMsg (Preserving existing catalog)',
            ),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          if (providerId == ProviderCatalog.geminiProviderId) {
            _isRefreshingGemini = false;
          } else if (providerId == ProviderCatalog.openAiProviderId) {
            _isRefreshingOpenAi = false;
          } else if (providerId == ProviderCatalog.openRouterId) {
            _isRefreshingOpenRouter = false;
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final geminiKeyStatus = ref.watch(apiKeyStatusProvider);
    final openAiKeyStatus = ref.watch(openAiKeyStatusProvider);
    final openRouterKeyStatus = ref.watch(openRouterKeyStatusProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('API Key Settings'),
        actions: [
          IconButton(
            key: const Key('gateway_settings_button'),
            icon: const Icon(Icons.dns_outlined),
            tooltip: 'Backend Gateway Settings',
            onPressed: () => GatewaySettingsSheet.show(context),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(icon: Icon(Icons.auto_awesome), text: 'Google Gemini'),
            Tab(icon: Icon(Icons.psychology), text: 'OpenAI'),
            Tab(icon: Icon(Icons.alt_route), text: 'OpenRouter'),
          ],
        ),
      ),
      body: SafeArea(
        child: TabBarView(
          controller: _tabController,
          children: [
            // Gemini Tab
            _buildProviderTab(
              context: context,
              providerId: ProviderCatalog.geminiProviderId,
              providerName: 'Google Gemini',
              statusAsync: geminiKeyStatus,
              controller: _geminiKeyController,
              obscureText: _obscureGeminiKey,
              onToggleObscure: () =>
                  setState(() => _obscureGeminiKey = !_obscureGeminiKey),
              isSaving: _isSavingGemini,
              isTesting: _isTestingGemini,
              isRefreshing: _isRefreshingGemini,
              hintText: 'Paste your Google AI Studio API key here',
              docsUrl: 'https://aistudio.google.com/app/apikey',
              billingUrl: 'https://aistudio.google.com',
            ),

            // OpenAI Tab
            _buildProviderTab(
              context: context,
              providerId: ProviderCatalog.openAiProviderId,
              providerName: 'OpenAI',
              statusAsync: openAiKeyStatus,
              controller: _openAiKeyController,
              obscureText: _obscureOpenAiKey,
              onToggleObscure: () =>
                  setState(() => _obscureOpenAiKey = !_obscureOpenAiKey),
              isSaving: _isSavingOpenAi,
              isTesting: _isTestingOpenAi,
              isRefreshing: _isRefreshingOpenAi,
              hintText: 'Paste your OpenAI API key (sk-...) here',
              docsUrl: 'https://platform.openai.com/api-keys',
              billingUrl:
                  'https://platform.openai.com/account/billing/overview',
            ),

            // OpenRouter Tab
            _buildProviderTab(
              context: context,
              providerId: ProviderCatalog.openRouterId,
              providerName: 'OpenRouter',
              statusAsync: openRouterKeyStatus,
              controller: _openRouterKeyController,
              obscureText: _obscureOpenRouterKey,
              onToggleObscure: () => setState(
                () => _obscureOpenRouterKey = !_obscureOpenRouterKey,
              ),
              isSaving: _isSavingOpenRouter,
              isTesting: _isTestingOpenRouter,
              isRefreshing: _isRefreshingOpenRouter,
              hintText: 'Paste your OpenRouter API key (sk-or-...) here',
              docsUrl: 'https://openrouter.ai/keys',
              billingUrl: 'https://openrouter.ai/credits',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProviderTab({
    required BuildContext context,
    required String providerId,
    required String providerName,
    required AsyncValue<bool> statusAsync,
    required TextEditingController controller,
    required bool obscureText,
    required VoidCallback onToggleObscure,
    required bool isSaving,
    required bool isTesting,
    required bool isRefreshing,
    required String hintText,
    required String docsUrl,
    required String billingUrl,
  }) {
    final theme = Theme.of(context);
    final hasKey = statusAsync.value ?? false;
    final healthState = ref.watch(providerHealthFamily(providerId));
    final catalogState = ref.watch(providerCatalogFamily(providerId));

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        // Status Card
        _buildStatusCard(
          context: context,
          providerId: providerId,
          providerName: providerName,
          statusAsync: statusAsync,
          healthState: healthState,
        ),
        const SizedBox(height: 20),

        // Model Catalog Summary Card
        _buildModelCatalogCard(
          context: context,
          providerId: providerId,
          providerName: providerName,
          catalogState: catalogState,
        ),
        const SizedBox(height: 24),

        // Input section
        Text(
          'Enter $providerName API Key',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          obscureText: obscureText,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            hintText: hintText,
            prefixIcon: const Icon(Icons.key),
            suffixIcon: IconButton(
              icon: Icon(obscureText ? Icons.visibility : Icons.visibility_off),
              onPressed: onToggleObscure,
              tooltip: obscureText ? 'Reveal key' : 'Mask key',
            ),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),

        // Save / Delete Action buttons
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: isSaving ? null : () => _saveKey(providerId),
                icon: isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.save),
                label: const Text('Save Key'),
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              onPressed: (isSaving || !hasKey)
                  ? null
                  : () => _deleteKey(providerId),
              style: OutlinedButton.styleFrom(
                foregroundColor: theme.colorScheme.error,
              ),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Delete'),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Test Connection & Refresh Models Action Buttons
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: (!hasKey || isTesting || isRefreshing)
                    ? null
                    : () => _testConnection(providerId),
                icon: isTesting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.network_check),
                label: Text(isTesting ? 'Testing...' : 'Test Connection'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: (!hasKey || isTesting || isRefreshing)
                    ? null
                    : () => _refreshModels(providerId),
                icon: isRefreshing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.sync),
                label: Text(isRefreshing ? 'Refreshing...' : 'Refresh Models'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 28),

        // Key acquisition guidance
        Card(
          elevation: 0,
          color: theme.colorScheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            side: BorderSide(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'How to get an API key & manage billing',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  providerId == ProviderCatalog.geminiProviderId
                      ? '1. Visit Google AI Studio ($docsUrl).\n'
                            '2. Sign in with your Google account.\n'
                            '3. Create a free Gemini API key and paste it above.\n'
                            '4. Manage quotas and billing at $billingUrl.'
                      : (providerId == ProviderCatalog.openRouterId
                            ? '1. Visit OpenRouter ($docsUrl).\n'
                                  '2. Sign in and create an API key.\n'
                                  '3. Check balance and purchase testing credits at $billingUrl.\n'
                                  'Note: Validates OpenRouter routing, distinct from direct OpenAI API access.'
                            : '1. Visit OpenAI Platform ($docsUrl).\n'
                                  '2. Sign in and create an API key under User Settings > API keys.\n'
                                  '3. Check active billing credits at $billingUrl.'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),

        // Security notice
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: theme.colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.security,
                      color: theme.colorScheme.primary,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Security Notice',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '• Encrypted with platform storage (Android Keystore / EncryptedSharedPreferences).\n'
                  '• Never logged, transmitted to third parties, or embedded in app binaries.\n'
                  '• Client-side storage notice: suitable for personal developer prototypes. For multi-user distribution, keys should reside behind a secure server proxy.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStatusCard({
    required BuildContext context,
    required String providerId,
    required String providerName,
    required AsyncValue<bool> statusAsync,
    required ProviderHealthState healthState,
  }) {
    final theme = Theme.of(context);

    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: statusAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Center(child: CircularProgressIndicator.adaptive()),
          ),
          error: (_, _) => Row(
            children: [
              Icon(
                Icons.error_outline,
                color: theme.colorScheme.error,
                size: 28,
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Text('Unable to read secure storage status.'),
              ),
            ],
          ),
          data: (configured) {
            // When key is not saved
            if (!configured ||
                healthState.status == ProviderHealthStatus.unconfigured) {
              return Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: Colors.orange,
                    size: 28,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'No $providerName Key Configured',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Enter your key below to chat with $providerName models.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            }

            // Icon, Badge, and Title by ProviderHealthStatus
            final IconData statusIcon;
            final Color statusColor;
            final String statusTitle;
            final String badgeText;
            final String statusDescription;

            switch (healthState.status) {
              case ProviderHealthStatus.testing:
                statusIcon = Icons.sync;
                statusColor = theme.colorScheme.primary;
                statusTitle = '$providerName: Testing Connection...';
                badgeText = 'Testing';
                statusDescription =
                    'Verifying credentials with $providerName servers...';
                break;
              case ProviderHealthStatus.connected:
                statusIcon = Icons.check_circle;
                statusColor = Colors.green;
                statusTitle = '$providerName is Connected';
                badgeText = 'Connected';
                statusDescription =
                    'Your personal $providerName API key is securely stored on this device. (Connection verified${healthState.lastTestedAt != null ? " at ${_formatTimestamp(healthState.lastTestedAt!)}" : ""})';
                break;
              case ProviderHealthStatus.authError:
                statusIcon = Icons.lock_person_outlined;
                statusColor = Colors.redAccent;
                statusTitle = '$providerName: Invalid Credentials';
                badgeText = 'Auth Failed';
                statusDescription =
                    '${healthState.message ?? "The saved key was rejected (HTTP 401/403)."}\nAction: Check that you copied the complete, active API key.';
                break;
              case ProviderHealthStatus.quotaExceeded:
                statusIcon = Icons.credit_card_off_outlined;
                statusColor = Colors.amber.shade900;
                statusTitle = '$providerName: Insufficient Credits / Quota';
                badgeText = 'Quota / Credits';
                statusDescription =
                    '${healthState.message ?? "Account quota exceeded or zero credit balance."}\nAction: Check your billing page to add credits or replenish quota.';
                break;
              case ProviderHealthStatus.rateLimited:
                statusIcon = Icons.hourglass_empty_rounded;
                statusColor = Colors.orange;
                statusTitle = '$providerName: Rate Limited';
                badgeText = 'Rate Limited';
                statusDescription =
                    '${healthState.message ?? "Too many requests (HTTP 429)."}\nAction: Please wait a moment before sending more requests.';
                break;
              case ProviderHealthStatus.serverUnavailable:
                statusIcon = Icons.cloud_off_rounded;
                statusColor = Colors.red;
                statusTitle = '$providerName: Server Unavailable';
                badgeText = 'Server Down';
                statusDescription =
                    '${healthState.message ?? "Provider servers temporarily unavailable (HTTP 5xx)."}\nAction: Please try again later.';
                break;
              case ProviderHealthStatus.networkError:
                statusIcon = Icons.wifi_off_rounded;
                statusColor = Colors.redAccent;
                statusTitle = '$providerName: Network Error';
                badgeText = 'Network Error';
                statusDescription =
                    '${healthState.message ?? "Connection timed out or DNS lookup failed."}\nAction: Verify your internet connectivity and retry.';
                break;
              case ProviderHealthStatus.unknownError:
                statusIcon = Icons.error_outline;
                statusColor = Colors.red;
                statusTitle = '$providerName: Connection Failed';
                badgeText = 'Error';
                statusDescription =
                    healthState.message ?? 'An unexpected error occurred.';
                break;
              case ProviderHealthStatus.untested:
              default:
                statusIcon = Icons.check_circle;
                statusColor = Colors.green;
                statusTitle = '$providerName is Configured';
                badgeText = 'Untested';
                statusDescription =
                    'Your personal $providerName API key is securely stored on this device. (Not tested yet)';
                break;
            }

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(statusIcon, color: statusColor, size: 28),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              statusTitle,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: statusColor.withValues(alpha: 0.5),
                              ),
                            ),
                            child: Text(
                              badgeText,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: statusColor,
                                fontWeight: FontWeight.bold,
                                fontSize: 10,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        statusDescription,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildModelCatalogCard({
    required BuildContext context,
    required String providerId,
    required String providerName,
    required ProviderCatalogState catalogState,
  }) {
    final theme = Theme.of(context);
    final count = catalogState.models.length;

    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.list_alt_rounded,
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Model Catalog',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: catalogState.isDynamic
                        ? Colors.green.withValues(alpha: 0.15)
                        : theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: catalogState.isDynamic
                          ? Colors.green.withValues(alpha: 0.5)
                          : theme.colorScheme.outlineVariant,
                    ),
                  ),
                  child: Text(
                    catalogState.isDynamic
                        ? 'Dynamically Synced'
                        : 'Bundled Defaults',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: catalogState.isDynamic
                          ? Colors.green.shade800
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              count == 0
                  ? 'No compatible models found for $providerName.'
                  : '$count model${count == 1 ? '' : 's'} available (${catalogState.isDynamic ? "verified via API" : "offline defaults"}).',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (catalogState.lastSyncedAt != null) ...[
              const SizedBox(height: 4),
              Text(
                'Last synced: ${_formatTimestamp(catalogState.lastSyncedAt!)}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            ],
            if (catalogState.errorMessage != null &&
                catalogState.errorMessage!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: theme.colorScheme.errorContainer.withValues(
                    alpha: 0.5,
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 16,
                      color: theme.colorScheme.error,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Last sync notice: ${catalogState.errorMessage}\n(Retained previous catalog)',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onErrorContainer,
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
    );
  }
}
