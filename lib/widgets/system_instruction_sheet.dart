import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../app_providers.dart';
import '../models/persona_preset.dart';
import 'generation_settings_sheet.dart';

/// Modal bottom sheet for configuring conversation-specific system instructions
/// and selecting or managing persona presets.
class SystemInstructionSheet extends ConsumerStatefulWidget {
  const SystemInstructionSheet({super.key});

  @override
  ConsumerState<SystemInstructionSheet> createState() =>
      _SystemInstructionSheetState();
}

class _SystemInstructionSheetState
    extends ConsumerState<SystemInstructionSheet> {
  late TextEditingController _instructionController;
  String? _selectedPresetId;

  @override
  void initState() {
    super.initState();
    final chatState = ref.read(chatNotifierProvider);
    _instructionController = TextEditingController(
      text: chatState.systemInstruction ?? '',
    );
    _selectedPresetId = chatState.presetId;
  }

  @override
  void dispose() {
    _instructionController.dispose();
    super.dispose();
  }

  void _saveChanges() async {
    final customText = _instructionController.text.trim();
    await ref
        .read(chatNotifierProvider.notifier)
        .updateConversationInstruction(
          systemInstruction: customText.isEmpty ? null : customText,
          clearSystemInstruction: customText.isEmpty,
          presetId: _selectedPresetId,
          clearPresetId: _selectedPresetId == null,
        );

    if (mounted) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('System instructions updated.'),
          duration: Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _clearAll() {
    setState(() {
      _instructionController.clear();
      _selectedPresetId = null;
    });
  }

  void _openPresetPicker(List<PersonaPreset> presets) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => PresetPickerModal(
        presets: presets,
        selectedPresetId: _selectedPresetId,
        onSelected: (presetId) {
          setState(() {
            _selectedPresetId = presetId;
          });
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final presetsAsync = ref.watch(presetsListProvider);

    final presets = presetsAsync.asData?.value ?? PersonaPreset.builtInPresets;
    final selectedPreset = _selectedPresetId != null
        ? presets.cast<PersonaPreset?>().firstWhere(
            (p) => p?.id == _selectedPresetId,
            orElse: () => null,
          )
        : null;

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
                    Icons.psychology_outlined,
                    color: theme.colorScheme.primary,
                    size: 24,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Persona & Instructions',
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

              // Persona Preset Selector Card
              Container(
                decoration: BoxDecoration(
                  color: isDark
                      ? theme.colorScheme.surfaceContainerHighest.withValues(
                          alpha: 0.4,
                        )
                      : theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: selectedPreset != null
                        ? theme.colorScheme.primary.withValues(alpha: 0.5)
                        : theme.colorScheme.outlineVariant.withValues(
                            alpha: 0.4,
                          ),
                  ),
                ),
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.psychology_outlined,
                          size: 18,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Persona Preset',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        const Spacer(),
                        if (selectedPreset != null)
                          TextButton(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                            ),
                            onPressed: () {
                              setState(() {
                                _selectedPresetId = null;
                              });
                            },
                            child: const Text('Clear Persona'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (selectedPreset != null) ...[
                      Text(
                        selectedPreset.name,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (selectedPreset.description.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          selectedPreset.description,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surface,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          selectedPreset.systemInstruction,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontStyle: FontStyle.italic,
                            fontSize: 12,
                          ),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ] else ...[
                      Text(
                        'None (Default Assistant)',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Standard model behavior without a persona overlay.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.outline,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => _openPresetPicker(presets),
                      icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                      label: Text(
                        selectedPreset == null
                            ? 'Choose Persona'
                            : 'Change Persona',
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // Custom Conversation Instructions
              Text(
                'Conversation Instructions',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Specific rules or context for this chat. Combined with any selected persona.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _instructionController,
                minLines: 3,
                maxLines: 6,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText:
                      'e.g. Provide answers in Arabic, focus on Flutter best practices, keep explanations concise...',
                  hintStyle: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.outline,
                  ),
                  filled: true,
                  fillColor: isDark
                      ? theme.colorScheme.surfaceContainerHighest.withValues(
                          alpha: 0.3,
                        )
                      : theme.colorScheme.surfaceContainerLow,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: theme.colorScheme.outlineVariant,
                    ),
                  ),
                  contentPadding: const EdgeInsets.all(12),
                ),
              ),

              const SizedBox(height: 16),

              // Quick link to Generation Settings
              OutlinedButton.icon(
                icon: const Icon(Icons.tune_outlined, size: 16),
                label: const Text(
                  'Model Generation Settings (Temperature, Top-P...)',
                ),
                onPressed: () {
                  Navigator.of(context).pop();
                  GenerationSettingsSheet.show(context);
                },
              ),

              const SizedBox(height: 16),

              // Action Buttons
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _clearAll,
                    child: const Text('Clear All'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _saveChanges,
                    child: const Text('Apply Instructions'),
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
}

/// Bottom sheet dialog for picking, creating, and editing persona presets.
class PresetPickerModal extends ConsumerStatefulWidget {
  final List<PersonaPreset> presets;
  final String? selectedPresetId;
  final ValueChanged<String?> onSelected;

  const PresetPickerModal({
    super.key,
    required this.presets,
    required this.selectedPresetId,
    required this.onSelected,
  });

  @override
  ConsumerState<PresetPickerModal> createState() => _PresetPickerModalState();
}

class _PresetPickerModalState extends ConsumerState<PresetPickerModal> {
  final TextEditingController _searchController = TextEditingController();
  String _search = '';

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      setState(() {
        _search = _searchController.text.trim().toLowerCase();
      });
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openCreateOrEditDialog({PersonaPreset? existing}) {
    showDialog(
      context: context,
      builder: (ctx) => PresetEditorDialog(preset: existing),
    );
  }

  void _confirmDelete(PersonaPreset preset) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Persona'),
        content: Text(
          'Are you sure you want to delete "${preset.name}"? Existing conversations that reference this persona will gracefully fall back to default behavior.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () async {
              Navigator.of(ctx).pop();
              await ref
                  .read(presetsListProvider.notifier)
                  .deletePreset(preset.id);
              if (widget.selectedPresetId == preset.id) {
                widget.onSelected(null);
              }
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final presetsAsync = ref.watch(presetsListProvider);
    final currentPresets = presetsAsync.asData?.value ?? widget.presets;

    final filtered = currentPresets.where((p) {
      if (_search.isEmpty) return true;
      return p.name.toLowerCase().contains(_search) ||
          p.description.toLowerCase().contains(_search);
    }).toList();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'Choose a Persona',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => _openCreateOrEditDialog(),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('New Persona'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _searchController,
            decoration: InputDecoration(
              hintText: 'Search personas...',
              prefixIcon: const Icon(Icons.search, size: 18),
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 8,
              ),
            ),
          ),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.5,
            ),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: filtered.length + 1,
              separatorBuilder: (context, index) => const Divider(height: 1),
              itemBuilder: (context, index) {
                if (index == 0) {
                  // Default (None) option
                  final isSelected = widget.selectedPresetId == null;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      isSelected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      color: isSelected
                          ? theme.colorScheme.primary
                          : theme.colorScheme.outline,
                      size: 20,
                    ),
                    title: const Text('None (Default Assistant)'),
                    subtitle: const Text('Standard AI Core behavior'),
                    trailing: isSelected
                        ? Icon(Icons.check, color: theme.colorScheme.primary)
                        : null,
                    onTap: () {
                      widget.onSelected(null);
                      Navigator.of(context).pop();
                    },
                  );
                }

                final preset = filtered[index - 1];
                final isSelected = widget.selectedPresetId == preset.id;

                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    isSelected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    color: isSelected
                        ? theme.colorScheme.primary
                        : theme.colorScheme.outline,
                    size: 20,
                  ),
                  title: Row(
                    children: [
                      Flexible(
                        child: Text(
                          preset.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (preset.isBuiltIn)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'Built-in',
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: theme.colorScheme.onSecondaryContainer,
                            ),
                          ),
                        ),
                    ],
                  ),
                  subtitle: Text(
                    preset.description.isNotEmpty
                        ? preset.description
                        : preset.systemInstruction,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!preset.isBuiltIn) ...[
                        IconButton(
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          tooltip: 'Edit Persona',
                          onPressed: () =>
                              _openCreateOrEditDialog(existing: preset),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 18),
                          tooltip: 'Delete Persona',
                          onPressed: () => _confirmDelete(preset),
                        ),
                      ],
                    ],
                  ),
                  onTap: () {
                    widget.onSelected(preset.id);
                    Navigator.of(context).pop();
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

/// Dialog for creating a new persona preset or editing an existing user preset.
class PresetEditorDialog extends ConsumerStatefulWidget {
  final PersonaPreset? preset;

  const PresetEditorDialog({super.key, this.preset});

  @override
  ConsumerState<PresetEditorDialog> createState() => _PresetEditorDialogState();
}

class _PresetEditorDialogState extends ConsumerState<PresetEditorDialog> {
  late TextEditingController _nameController;
  late TextEditingController _descriptionController;
  late TextEditingController _instructionController;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.preset?.name ?? '');
    _descriptionController = TextEditingController(
      text: widget.preset?.description ?? '',
    );
    _instructionController = TextEditingController(
      text: widget.preset?.systemInstruction ?? '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _instructionController.dispose();
    super.dispose();
  }

  void _save() async {
    final name = _nameController.text.trim();
    final description = _descriptionController.text.trim();
    final instruction = _instructionController.text.trim();

    if (name.isEmpty) {
      setState(() => _errorMessage = 'Please provide a name.');
      return;
    }
    if (instruction.isEmpty) {
      setState(() => _errorMessage = 'Please provide system instructions.');
      return;
    }

    final now = DateTime.now().toUtc();
    final newPreset = PersonaPreset(
      id: widget.preset?.id ?? '',
      name: name,
      description: description,
      systemInstruction: instruction,
      isBuiltIn: widget.preset?.isBuiltIn ?? false,
      createdAt: widget.preset?.createdAt ?? now,
      updatedAt: now,
    );

    try {
      await ref.read(presetsListProvider.notifier).savePreset(newPreset);
      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      setState(() => _errorMessage = 'Failed to save preset: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isEditing = widget.preset != null;

    return AlertDialog(
      title: Text(isEditing ? 'Edit Persona' : 'Create Custom Persona'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_errorMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: theme.colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _errorMessage!,
                  style: TextStyle(color: theme.colorScheme.onErrorContainer),
                ),
              ),
              const SizedBox(height: 10),
            ],
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Name',
                hintText: 'e.g. Code Reviewer, Story Writer',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _descriptionController,
              decoration: const InputDecoration(
                labelText: 'Short Description',
                hintText: 'e.g. Focuses on code safety and performance',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _instructionController,
              minLines: 4,
              maxLines: 8,
              decoration: const InputDecoration(
                labelText: 'System Instructions',
                hintText:
                    'Detailed prompt defining behavior, tone, and constraints...',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
