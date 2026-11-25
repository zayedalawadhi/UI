import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_providers.dart';

/// Bottom sheet dialog for inspecting and updating the AI Core Backend Gateway settings.
class GatewaySettingsSheet extends ConsumerStatefulWidget {
  const GatewaySettingsSheet({super.key});

  /// Displays the gateway settings bottom sheet.
  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => const GatewaySettingsSheet(),
    );
  }

  @override
  ConsumerState<GatewaySettingsSheet> createState() =>
      _GatewaySettingsSheetState();
}

class _GatewaySettingsSheetState extends ConsumerState<GatewaySettingsSheet> {
  late final TextEditingController _urlController;
  bool _isTesting = false;
  bool? _lastTestResult;

  @override
  void initState() {
    super.initState();
    final config = ref.read(gatewayConfigProvider);
    _urlController = TextEditingController(text: config.baseUrl);
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    setState(() {
      _isTesting = true;
      _lastTestResult = null;
    });

    try {
      final service = ref.read(backendGatewayServiceProvider);
      final healthy = await service.checkHealth();
      if (!mounted) return;
      setState(() {
        _lastTestResult = healthy;
        _isTesting = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            healthy
                ? 'Gateway connection successful! Service is healthy.'
                : 'Unable to reach gateway at ${_urlController.text.trim()}.',
          ),
          backgroundColor: healthy ? Colors.green : Colors.redAccent,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _lastTestResult = false;
        _isTesting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final config = ref.watch(gatewayConfigProvider);
    final isEnabled = config.isEnabled;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        left: 20,
        right: 20,
        top: 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.dns_rounded, size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Backend Model Gateway',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Route Gemini and OpenAI completions through the local FastAPI Unified Gateway without configuring client-side API keys.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Enable Backend Gateway Mode',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              isEnabled
                  ? 'Active: Gemini & OpenAI route via gateway'
                  : 'Inactive: Providers use direct REST connections',
            ),
            value: isEnabled,
            onChanged: (val) {
              ref.read(gatewayConfigProvider.notifier).setEnabled(val);
            },
          ),
          const Divider(height: 24),
          Text(
            'Gateway Base URL',
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _urlController,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    hintText: 'http://127.0.0.1:8000',
                    isDense: true,
                  ),
                  onSubmitted: (val) {
                    ref
                        .read(gatewayConfigProvider.notifier)
                        .setBaseUrl(val.trim());
                  },
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                onPressed: () {
                  final text = _urlController.text.trim();
                  if (text.isNotEmpty) {
                    ref.read(gatewayConfigProvider.notifier).setBaseUrl(text);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Gateway URL updated.')),
                    );
                  }
                },
                child: const Text('Save'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              OutlinedButton.icon(
                icon: _isTesting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.wifi_tethering, size: 18),
                label: Text(_isTesting ? 'Testing...' : 'Test Connection'),
                onPressed: _isTesting ? null : _testConnection,
              ),
              const SizedBox(width: 12),
              if (_lastTestResult != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _lastTestResult!
                          ? Icons.check_circle_rounded
                          : Icons.error_rounded,
                      color: _lastTestResult! ? Colors.green : Colors.red,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _lastTestResult! ? 'Connected' : 'Offline',
                      style: TextStyle(
                        color: _lastTestResult! ? Colors.green : Colors.red,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              const Spacer(),
              TextButton(
                onPressed: () {
                  _urlController.text = GatewayConfig.defaultBaseUrl;
                  ref.read(gatewayConfigProvider.notifier).resetDefaults();
                },
                child: const Text('Reset Defaults'),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
