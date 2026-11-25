import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/persona_preset.dart';
import '../repositories/preset_repository.dart';
import 'conversation_providers.dart';

/// Provider for [PresetRepository].
final presetRepositoryProvider = Provider<PresetRepository>((ref) {
  final dbService = ref.watch(databaseServiceProvider);
  return PresetRepository(databaseService: dbService);
});

/// Manages the list of available persona presets.
class PresetsListNotifier
    extends StateNotifier<AsyncValue<List<PersonaPreset>>> {
  PresetsListNotifier(this._repository) : super(const AsyncValue.loading()) {
    loadPresets();
  }

  final PresetRepository _repository;

  /// Loads all presets ordered by built-in status first, then name.
  Future<void> loadPresets() async {
    try {
      final list = await _repository.getPresets();
      if (!mounted) return;
      state = AsyncValue.data(list);
    } catch (e, st) {
      if (!mounted) return;
      state = AsyncValue.error(e, st);
    }
  }

  /// Saves or updates a preset and refreshes the list.
  Future<PersonaPreset> savePreset(PersonaPreset preset) async {
    final saved = await _repository.savePreset(preset);
    await loadPresets();
    return saved;
  }

  /// Deletes a custom preset and refreshes the list.
  Future<void> deletePreset(String id) async {
    await _repository.deletePreset(id);
    await loadPresets();
  }
}

/// Provider for the list of available persona presets.
final presetsListProvider =
    StateNotifierProvider<PresetsListNotifier, AsyncValue<List<PersonaPreset>>>(
      (ref) {
        final repo = ref.watch(presetRepositoryProvider);
        return PresetsListNotifier(repo);
      },
    );
