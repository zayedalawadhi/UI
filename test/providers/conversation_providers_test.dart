import 'package:ai_core/providers/conversation_providers.dart';
import 'package:ai_core/repositories/conversation_repository.dart';
import 'package:ai_core/services/database_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  group('ConversationsListNotifier (Riverpod Providers)', () {
    late DatabaseService dbService;
    late ConversationRepository repository;
    late ProviderContainer container;

    setUp(() {
      dbService = DatabaseService(
        databaseFactory: databaseFactoryFfi,
        customDbPath: inMemoryDatabasePath,
      );
      repository = ConversationRepository(databaseService: dbService);
      container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await dbService.close();
    });

    test(
      'initializes with loading and then populates conversations list',
      () async {
        await repository.createConversation(title: 'Chat 1');
        await repository.createConversation(title: 'Chat 2');

        final notifier = container.read(conversationsListProvider.notifier);
        await notifier.loadConversations();

        final state = container.read(conversationsListProvider);
        expect(state.hasValue, isTrue);
        expect(state.value!.length, 2);
      },
    );

    test('createConversation creates and updates list', () async {
      final notifier = container.read(conversationsListProvider.notifier);
      final conv = await notifier.createConversation(title: 'New Discussion');

      expect(conv.title, 'New Discussion');

      final state = container.read(conversationsListProvider);
      expect(state.value!.any((c) => c.id == conv.id), isTrue);
    });

    test('renameConversation updates title in list and in database', () async {
      final notifier = container.read(conversationsListProvider.notifier);
      final conv = await notifier.createConversation(title: 'Old Title');

      await notifier.renameConversation(conv.id, 'Fresh Title');

      final state = container.read(conversationsListProvider);
      final updated = state.value!.firstWhere((c) => c.id == conv.id);
      expect(updated.title, 'Fresh Title');

      final dbRecord = await repository.getConversationById(conv.id);
      expect(dbRecord!.title, 'Fresh Title');
    });

    test(
      'deleteConversation removes conversation from list and database',
      () async {
        final notifier = container.read(conversationsListProvider.notifier);
        final conv = await notifier.createConversation(title: 'To Be Deleted');

        await notifier.deleteConversation(conv.id);

        final state = container.read(conversationsListProvider);
        expect(state.value!.any((c) => c.id == conv.id), isFalse);

        final dbRecord = await repository.getConversationById(conv.id);
        expect(dbRecord, isNull);
      },
    );

    test('activeConversationProvider tracks selected conversation', () async {
      final notifier = container.read(conversationsListProvider.notifier);
      final conv1 = await notifier.createConversation(title: 'Chat A');
      final conv2 = await notifier.createConversation(title: 'Chat B');

      expect(container.read(activeConversationProvider), isNull);

      container.read(activeConversationIdProvider.notifier).state = conv1.id;
      expect(container.read(activeConversationProvider)?.title, 'Chat A');

      container.read(activeConversationIdProvider.notifier).state = conv2.id;
      expect(container.read(activeConversationProvider)?.title, 'Chat B');
    });
  });
}
