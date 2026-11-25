import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../models/persona_preset.dart';
import '../services/database_service.dart';

/// Repository for managing persistent built-in and user-defined persona presets.
class PresetRepository {
  PresetRepository({DatabaseService? databaseService, Uuid? uuid})
    : _databaseService = databaseService ?? DatabaseService.instance,
      _uuid = uuid ?? const Uuid();

  final DatabaseService _databaseService;
  final Uuid _uuid;

  /// Retrieves all presets ordered by built-in status first, then by name.
  Future<List<PersonaPreset>> getPresets() async {
    final db = await _databaseService.database;
    final results = await db.query(
      'persona_presets',
      orderBy: 'is_built_in DESC, name ASC',
    );

    if (results.isEmpty) {
      await seedBuiltInPresets();
      final seeded = await db.query(
        'persona_presets',
        orderBy: 'is_built_in DESC, name ASC',
      );
      return seeded.map((row) => PersonaPreset.fromSqliteMap(row)).toList();
    }

    return results.map((row) => PersonaPreset.fromSqliteMap(row)).toList();
  }

  /// Retrieves a single preset by [id].
  Future<PersonaPreset?> getPresetById(String id) async {
    final db = await _databaseService.database;
    final results = await db.query(
      'persona_presets',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );

    if (results.isNotEmpty) {
      return PersonaPreset.fromSqliteMap(results.first);
    }

    // Fallback: check built-in presets
    try {
      return PersonaPreset.builtInPresets.firstWhere((p) => p.id == id);
    } catch (_) {
      return null;
    }
  }

  /// Saves a new preset or updates an existing preset.
  Future<PersonaPreset> savePreset(PersonaPreset preset) async {
    final name = preset.name.trim();
    if (name.isEmpty) {
      throw ArgumentError('Preset name cannot be empty.');
    }
    final instruction = preset.systemInstruction.trim();
    if (instruction.isEmpty) {
      throw ArgumentError('System instruction cannot be empty.');
    }

    final id = preset.id.isEmpty ? _uuid.v4() : preset.id;
    final now = DateTime.now().toUtc();
    final prepared = preset.copyWith(
      id: id,
      name: name,
      systemInstruction: instruction,
      description: preset.description.trim(),
      updatedAt: now,
    );

    final db = await _databaseService.database;
    await db.insert(
      'persona_presets',
      prepared.toSqliteMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    return prepared;
  }

  /// Deletes a preset by [id].
  ///
  /// Throws [StateError] if attempting to delete a built-in preset.
  Future<void> deletePreset(String id) async {
    final existing = await getPresetById(id);
    if (existing != null && existing.isBuiltIn) {
      throw StateError('Cannot delete built-in persona preset "$id".');
    }

    final db = await _databaseService.database;
    await db.delete('persona_presets', where: 'id = ?', whereArgs: [id]);
  }

  /// Seeds built-in presets into SQLite if not already present.
  /// Uses INSERT OR IGNORE so existing user edits are preserved.
  Future<void> seedBuiltInPresets() async {
    final db = await _databaseService.database;
    for (final preset in PersonaPreset.builtInPresets) {
      await db.insert(
        'persona_presets',
        preset.toSqliteMap(),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
  }
}
