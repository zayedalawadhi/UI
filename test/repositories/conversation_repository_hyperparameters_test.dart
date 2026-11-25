import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:path/path.dart' as p;
import 'package:ai_core/repositories/conversation_repository.dart';
import 'package:ai_core/services/database_service.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('ConversationRepository Hyperparameter Management', () {
    late Directory tempDir;
    late DatabaseService dbService;
    late ConversationRepository repository;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('repo_hyperparams_');
      final dbPath = p.join(tempDir.path, 'ai_core.db');
      dbService = DatabaseService(
        databaseFactory: databaseFactoryFfi,
        customDbPath: dbPath,
      );
      repository = ConversationRepository(databaseService: dbService);
    });

    tearDown(() async {
      await dbService.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('createConversation persists generation hyperparameters', () async {
      final conv = await repository.createConversation(
        title: 'Configured Chat',
        temperature: 0.35,
        topP: 0.85,
        maxOutputTokens: 1000,
      );

      expect(conv.temperature, 0.35);
      expect(conv.topP, 0.85);
      expect(conv.maxOutputTokens, 1000);

      final fetched = await repository.getConversationById(conv.id);
      expect(fetched, isNotNull);
      expect(fetched!.temperature, 0.35);
      expect(fetched.topP, 0.85);
      expect(fetched.maxOutputTokens, 1000);
      expect(fetched.generationConfig.isUnset, isFalse);
    });

    test(
      'updateGenerationConfig updates individual fields without overwriting others',
      () async {
        final conv = await repository.createConversation(
          title: 'Initial Chat',
          temperature: 0.5,
          topP: 0.9,
          maxOutputTokens: 2000,
        );

        // Update only temperature
        await repository.updateGenerationConfig(conv.id, temperature: 1.1);

        var fetched = await repository.getConversationById(conv.id);
        expect(fetched!.temperature, 1.1);
        expect(fetched.topP, 0.9);
        expect(fetched.maxOutputTokens, 2000);

        // Update only maxOutputTokens
        await repository.updateGenerationConfig(conv.id, maxOutputTokens: 4000);

        fetched = await repository.getConversationById(conv.id);
        expect(fetched!.temperature, 1.1);
        expect(fetched.topP, 0.9);
        expect(fetched.maxOutputTokens, 4000);

        // Clear only topP
        await repository.updateGenerationConfig(conv.id, clearTopP: true);

        fetched = await repository.getConversationById(conv.id);
        expect(fetched!.temperature, 1.1);
        expect(fetched.topP, isNull);
        expect(fetched.maxOutputTokens, 4000);
      },
    );

    test(
      'independent settings are preserved between two distinct conversations',
      () async {
        final convA = await repository.createConversation(
          title: 'Creative Writing',
          temperature: 1.8,
          topP: 0.99,
          maxOutputTokens: 8000,
        );

        final convB = await repository.createConversation(
          title: 'Code Review',
          temperature: 0.1,
          topP: 0.2,
          maxOutputTokens: 500,
        );

        final fetchedA = await repository.getConversationById(convA.id);
        final fetchedB = await repository.getConversationById(convB.id);

        expect(fetchedA!.temperature, 1.8);
        expect(fetchedA.topP, 0.99);
        expect(fetchedA.maxOutputTokens, 8000);

        expect(fetchedB!.temperature, 0.1);
        expect(fetchedB.topP, 0.2);
        expect(fetchedB.maxOutputTokens, 500);

        // Mutating A does not touch B
        await repository.updateGenerationConfig(convA.id, temperature: 0.9);

        final reFetchedA = await repository.getConversationById(convA.id);
        final reFetchedB = await repository.getConversationById(convB.id);

        expect(reFetchedA!.temperature, 0.9);
        expect(reFetchedB!.temperature, 0.1);
      },
    );
  });
}
