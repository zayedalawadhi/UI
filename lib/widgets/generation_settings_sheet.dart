import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../app_providers.dart';

/// Modal bottom sheet for configuring conversation-specific model generation hyperparameters
/// (Temperature, Top-P, and Max Output Tokens).
class GenerationSettingsSheet extends ConsumerStatefulWidget {
  const GenerationSettingsSheet({super.key});

  /// Displays the [GenerationSettingsSheet] as a modal bottom sheet.
  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const GenerationSettingsSheet(),
    );
  }

  @override
  ConsumerState<GenerationSettingsSheet> createState() =>
      _GenerationSettingsSheetState();
}

class _GenerationSettingsSheetState
    extends ConsumerState<GenerationSettingsSheet> {
  // Temperature state
  bool _customTemperatureEnabled = false;
  double _temperatureValue = 1.0;

  // Top-P state
  bool _customTopPEnabled = false;
  double _topPValue = 1.0;

  // Max Tokens state
  bool _customMaxTokensEnabled = false;
  late TextEditingController _maxTokensController;
  String? _maxTokensError;

  @override
  void initState() {
    super.initState();
    final chatState = ref.read(chatNotifierProvider);
    final config = chatState.generationConfig;

    if (config?.temperature != null) {
      _customTemperatureEnabled = true;
      _temperatureValue = config!.temperature!.clamp(0.0, 2.0);
    } else {
      _customTemperatureEnabled = false;
      _temperatureValue = 1.0;
    }

    if (config?.topP != null) {
      _customTopPEnabled = true;
      _topPValue = config!.topP!.clamp(0.01, 1.0);
    } else {
      _customTopPEnabled = false;
      _topPValue = 1.0;
    }

    if (config?.maxOutputTokens != null) {
      _customMaxTokensEnabled = true;
      _maxTokensController = TextEditingController(
        text: config!.maxOutputTokens.toString(),
      );
    } else {
      _customMaxTokensEnabled = false;
      _maxTokensController = TextEditingController();
    }
  }

  @override
  void dispose() {
    _maxTokensController.dispose();
    super.dispose();
  }

  void _validateMaxTokens(String value) {
    if (!_customMaxTokensEnabled) {
      setState(() => _maxTokensError = null);
      return;
    }

    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      setState(
        () => _maxTokensError =
            'Please enter a token limit or disable custom limit.',
      );
      return;
    }

    final parsed = int.tryParse(trimmed);
    if (parsed == null || parsed <= 0) {
      setState(
        () => _maxTokensError = 'Must be a positive integer greater than 0.',
      );
    } else {
      setState(() => _maxTokensError = null);
    }
  }

  void _resetToDefaults() {
    setState(() {
      _customTemperatureEnabled = false;
      _temperatureValue = 1.0;

      _customTopPEnabled = false;
      _topPValue = 1.0;

      _customMaxTokensEnabled = false;
      _maxTokensController.clear();
      _maxTokensError = null;
    });
  }

  Future<void> _saveSettings() async {
    int? maxTokens;
    if (_customMaxTokensEnabled) {
      final trimmed = _maxTokensController.text.trim();
      final parsed = int.tryParse(trimmed);
      if (parsed == null || parsed <= 0) {
        setState(
          () => _maxTokensError = 'Must be a positive integer greater than 0.',
        );
        return;
      }
      maxTokens = parsed;
    }

    final config = GenerationConfig(
      temperature: _customTemperatureEnabled ? _temperatureValue : null,
      topP: _customTopPEnabled ? _topPValue : null,
      maxOutputTokens: maxTokens,
    );

    try {
      config.validate();
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Validation error: $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
      return;
    }

    await ref
        .read(chatNotifierProvider.notifier)
        .updateGenerationConfig(config);

    if (mounted) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Generation settings saved.'),
          duration: Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final mediaQuery = MediaQuery.of(context);

    return Padding(
      padding: EdgeInsets.only(
        bottom: mediaQuery.viewInsets.bottom,
        left: 16,
        right: 16,
        top: 8,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: mediaQuery.size.height * 0.85),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                children: [
                  Icon(
                    Icons.tune_outlined,
                    color: theme.colorScheme.primary,
                    size: 24,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Generation Parameters',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: 'Close',
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // 1. Temperature Control Card
              _buildControlCard(
                theme: theme,
                isDark: isDark,
                title: 'Temperature',
                description:
                    'Controls randomness and creativity. Lower values are more deterministic and analytical; higher values are more creative.',
                isCustom: _customTemperatureEnabled,
                onToggleCustom: (val) {
                  setState(() => _customTemperatureEnabled = val);
                },
                currentValueLabel: _customTemperatureEnabled
                    ? _temperatureValue.toStringAsFixed(2)
                    : 'Default (Native)',
                content: _customTemperatureEnabled
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '0.0 (Precise)',
                                style: theme.textTheme.bodySmall,
                              ),
                              Text(
                                _temperatureValue.toStringAsFixed(2),
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                              Text(
                                '2.0 (Creative)',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                          Slider(
                            value: _temperatureValue,
                            min: 0.0,
                            max: 2.0,
                            divisions: 40,
                            label: _temperatureValue.toStringAsFixed(2),
                            onChanged: (val) {
                              setState(() => _temperatureValue = val);
                            },
                          ),
                        ],
                      )
                    : Text(
                        'Using provider native default sampling temperature.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
              ),

              const SizedBox(height: 12),

              // 2. Top-P Control Card
              _buildControlCard(
                theme: theme,
                isDark: isDark,
                title: 'Top-P (Nucleus Sampling)',
                description:
                    'Probability threshold for nucleus sampling. Tokens comprising the top probability mass are considered.',
                isCustom: _customTopPEnabled,
                onToggleCustom: (val) {
                  setState(() => _customTopPEnabled = val);
                },
                currentValueLabel: _customTopPEnabled
                    ? _topPValue.toStringAsFixed(2)
                    : 'Default (Native)',
                content: _customTopPEnabled
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('0.01', style: theme.textTheme.bodySmall),
                              Text(
                                _topPValue.toStringAsFixed(2),
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                              Text('1.00', style: theme.textTheme.bodySmall),
                            ],
                          ),
                          Slider(
                            value: _topPValue,
                            min: 0.01,
                            max: 1.0,
                            divisions: 99,
                            label: _topPValue.toStringAsFixed(2),
                            onChanged: (val) {
                              setState(() => _topPValue = val);
                            },
                          ),
                        ],
                      )
                    : Text(
                        'Using provider native default nucleus sampling.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
              ),

              const SizedBox(height: 12),

              // 3. Max Output Tokens Control Card
              _buildControlCard(
                theme: theme,
                isDark: isDark,
                title: 'Max Output Tokens',
                description:
                    'Upper bound on the number of generated response tokens. Leave default to use the model standard context ceiling.',
                isCustom: _customMaxTokensEnabled,
                onToggleCustom: (val) {
                  setState(() {
                    _customMaxTokensEnabled = val;
                    if (val && _maxTokensController.text.isEmpty) {
                      _maxTokensController.text = '2048';
                    }
                    _validateMaxTokens(_maxTokensController.text);
                  });
                },
                currentValueLabel: _customMaxTokensEnabled
                    ? (_maxTokensController.text.trim().isNotEmpty
                          ? _maxTokensController.text.trim()
                          : 'Unset')
                    : 'Default (Model Limit)',
                content: _customMaxTokensEnabled
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            controller: _maxTokensController,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            decoration: InputDecoration(
                              labelText: 'Maximum Tokens',
                              hintText: 'e.g. 2048',
                              errorText: _maxTokensError,
                              border: const OutlineInputBorder(),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                            ),
                            onChanged: _validateMaxTokens,
                          ),
                        ],
                      )
                    : Text(
                        'Using model context ceiling without custom token limit.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
              ),

              const SizedBox(height: 20),

              // Action Buttons: Reset to Defaults and Save Settings
              Row(
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Reset to Defaults'),
                    onPressed: _resetToDefaults,
                  ),
                  const Spacer(),
                  FilledButton.icon(
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Save Settings'),
                    onPressed: _saveSettings,
                  ),
                ],
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildControlCard({
    required ThemeData theme,
    required bool isDark,
    required String title,
    required String description,
    required bool isCustom,
    required ValueChanged<bool> onToggleCustom,
    required String currentValueLabel,
    required Widget content,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: isDark
            ? theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4)
            : theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isCustom
              ? theme.colorScheme.primary.withValues(alpha: 0.5)
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Switch(value: isCustom, onChanged: onToggleCustom),
            ],
          ),
          const SizedBox(height: 10),
          content,
        ],
      ),
    );
  }
}
