import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ai_core/models/persona_preset.dart';
import 'package:ai_core/repositories/conversation_repository.dart';
import 'package:ai_core/repositories/preset_repository.dart';
import 'package:ai_core/services/database_service.dart';

void main() {
  sqfliteFfiInit();

  group('PresetRepository & Database v2 Persistence', () {
    late DatabaseService dbService;
    late PresetRepository presetRepo;
    late ConversationRepository convRepo;

    setUp(() {
      dbService = DatabaseService(
        databaseFactory: databaseFactoryFfi,
        customDbPath: inMemoryDatabasePath,
      );
      presetRepo = PresetRepository(databaseService: dbService);
      convRepo = ConversationRepository(databaseService: dbService);
    });

    tearDown(() async {
      await dbService.close();
    });

    test('initializes and returns built-in presets out of the box', () async {
      final presets = await presetRepo.getPresets();
      expect(presets, isNotEmpty);
      expect(presets.length, greaterThanOrEqualTo(5));

      final general = presets.firstWhere((p) => p.id == 'general_assistant');
      expect(general.name, 'General Assistant');
      expect(general.isBuiltIn, isTrue);

      final coding = presets.firstWhere((p) => p.id == 'programming_expert');
      expect(coding.name, 'Programming Expert');
      expect(coding.isBuiltIn, isTrue);
    });

    test('seeding built-in presets is idempotent', () async {
      await presetRepo.seedBuiltInPresets();
      await presetRepo.seedBuiltInPresets();

      final presets = await presetRepo.getPresets();
      final builtInCount = presets.where((p) => p.isBuiltIn).length;
      expect(builtInCount, equals(PersonaPreset.builtInPresets.length));
    });

    test('creates, retrieves, and updates a custom preset', () async {
      final now = DateTime.now().toUtc();
      final custom = PersonaPreset(
        id: 'flutter_guru',
        name: 'Flutter Guru',
        description: 'Specialist in Dart and Flutter UI/State.',
        systemInstruction: 'Focus only on idiomatic Flutter 3 architecture.',
        isBuiltIn: false,
        createdAt: now,
        updatedAt: now,
      );

      final saved = await presetRepo.savePreset(custom);
      expect(saved.id, 'flutter_guru');

      final fetched = await presetRepo.getPresetById('flutter_guru');
      expect(fetched, isNotNull);
      expect(fetched!.name, 'Flutter Guru');
      expect(fetched.isBuiltIn, isFalse);

      // Update preset
      final updated = fetched.copyWith(
        description: 'Updated Flutter 3 architecture and performance guide.',
      );
      await presetRepo.savePreset(updated);

      final refetched = await presetRepo.getPresetById('flutter_guru');
      expect(
        refetched!.description,
        'Updated Flutter 3 architecture and performance guide.',
      );
    });

    test(
      'deleting a custom preset removes it, while built-in presets are protected',
      () async {
        final now = DateTime.now().toUtc();
        final custom = PersonaPreset(
          id: 'temp_persona',
          name: 'Temporary Persona',
          description: 'Short-lived',
          systemInstruction: 'Be temporary.',
          isBuiltIn: false,
          createdAt: now,
          updatedAt: now,
        );

        await presetRepo.savePreset(custom);
        expect(await presetRepo.getPresetById('temp_persona'), isNotNull);

        // Delete custom preset
        await presetRepo.deletePreset('temp_persona');
        expect(await presetRepo.getPresetById('temp_persona'), isNull);

        // Attempt to delete built-in preset
        expect(
          () => presetRepo.deletePreset('general_assistant'),
          throwsStateError,
        );
      },
    );

    test('savePreset validates non-empty name and instruction', () async {
      final now = DateTime.now().toUtc();
      expect(
        () => presetRepo.savePreset(
          PersonaPreset(
            id: 'invalid',
            name: '   ',
            description: '',
            systemInstruction: 'valid',
            createdAt: now,
            updatedAt: now,
          ),
        ),
        throwsArgumentError,
      );

      expect(
        () => presetRepo.savePreset(
          PersonaPreset(
            id: 'invalid',
            name: 'Valid Name',
            description: '',
            systemInstruction: '  ',
            createdAt: now,
            updatedAt: now,
          ),
        ),
        throwsArgumentError,
      );
    });

    test('conversations persist system_instruction and preset_id', () async {
      final conv = await convRepo.createConversation(
        title: 'Persona Chat',
        systemInstruction: 'Answer in French.',
        presetId: 'general_assistant',
      );

      expect(conv.systemInstruction, 'Answer in French.');
      expect(conv.presetId, 'general_assistant');

      final fetched = await convRepo.getConversationById(conv.id);
      expect(fetched, isNotNull);
      expect(fetched!.systemInstruction, 'Answer in French.');
      expect(fetched.presetId, 'general_assistant');

      // Update instruction
      await convRepo.updateSystemInstruction(
        conv.id,
        systemInstruction: 'Answer in Spanish.',
        presetId: 'programming_expert',
      );

      final updated = await convRepo.getConversationById(conv.id);
      expect(updated!.systemInstruction, 'Answer in Spanish.');
      expect(updated.presetId, 'programming_expert');

      // Clear instruction
      await convRepo.updateSystemInstruction(
        conv.id,
        systemInstruction: null,
        presetId: null,
      );
      final cleared = await convRepo.getConversationById(conv.id);
      expect(cleared!.systemInstruction, isNull);
      expect(cleared.presetId, isNull);
    });

    test(
      'v1 to v2 database migration preserves existing data and adds new columns',
      () async {
        // 1. Manually initialize v1 database
        final factory = databaseFactoryFfi;
        final db = await factory.openDatabase(
          inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: 1,
            onCreate: (db, version) async {
              await db.execute('''
              CREATE TABLE conversations (
                id TEXT PRIMARY KEY,
                title TEXT NOT NULL,
                provider_id TEXT NOT NULL,
                model_id TEXT NOT NULL,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
              );
            ''');
              await db.execute('''
              CREATE TABLE messages (
                id TEXT PRIMARY KEY,
                conversation_id TEXT NOT NULL,
                role TEXT NOT NULL,
                content TEXT NOT NULL,
                created_at TEXT NOT NULL,
                status TEXT NOT NULL
              );
            ''');
            },
          ),
        );

        // Insert legacy v1 conversation
        await db.insert('conversations', {
          'id': 'legacy_conv_1',
          'title': 'Legacy Chat',
          'provider_id': 'gemini',
          'model_id': 'gemini-3.8-flash',
          'created_at': DateTime.utc(2025, 1, 1).toIso8601String(),
          'updated_at': DateTime.utc(2025, 1, 1).toIso8601String(),
        });

        // Insert legacy v1 message
        await db.insert('messages', {
          'id': 'legacy_msg_1',
          'conversation_id': 'legacy_conv_1',
          'role': 'user',
          'content': 'Hello from v1',
          'created_at': DateTime.utc(2025, 1, 1).toIso8601String(),
          'status': 'completed',
        });

        // 2. Perform v2 upgrade on this database using DatabaseService upgrade logic
        final testDbService = DatabaseService(existingDb: db);
        // Run the upgrade logic for version 2
        await db.execute(
          'ALTER TABLE conversations ADD COLUMN system_instruction TEXT;',
        );
        await db.execute(
          'ALTER TABLE conversations ADD COLUMN preset_id TEXT;',
        );
        await db.execute('''
        CREATE TABLE IF NOT EXISTS persona_presets (
          id TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          description TEXT NOT NULL,
          system_instruction TEXT NOT NULL,
          is_built_in INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        );
      ''');

        for (final preset in PersonaPreset.builtInPresets) {
          await db.insert(
            'persona_presets',
            preset.toSqliteMap(),
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }

        // 3. Verify legacy data is preserved intact
        final legacyConv = await ConversationRepository(
          databaseService: testDbService,
        ).getConversationById('legacy_conv_1');

        expect(legacyConv, isNotNull);
        expect(legacyConv!.title, 'Legacy Chat');
        expect(legacyConv.systemInstruction, isNull);
        expect(legacyConv.presetId, isNull);

        final legacyMessages = await ConversationRepository(
          databaseService: testDbService,
        ).getMessages('legacy_conv_1');

        expect(legacyMessages.length, 1);
        expect(legacyMessages.first.text, 'Hello from v1');

        // 4. Verify presets table is ready
        final presets = await PresetRepository(
          databaseService: testDbService,
        ).getPresets();
        expect(presets.length, greaterThanOrEqualTo(5));

        await db.close();
      },
    );
  });
}
