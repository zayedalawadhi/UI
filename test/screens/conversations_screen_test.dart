import 'package:ai_core/providers/conversation_providers.dart';
import 'package:ai_core/repositories/conversation_repository.dart';
import 'package:ai_core/screens/conversations_screen.dart';
import 'package:ai_core/services/database_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  group('ConversationsScreen Widget Tests', () {
    late DatabaseService dbService;
    late ConversationRepository repository;

    setUp(() {
      dbService = DatabaseService(
        databaseFactory: databaseFactoryFfi,
        customDbPath: inMemoryDatabasePath,
      );
      repository = ConversationRepository(databaseService: dbService);
    });

    tearDown(() {
      // In-memory test database
    });

    Future<void> pumpAsync(WidgetTester tester) async {
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 300));
      });
      await tester.pumpAndSettle();
    }

    testWidgets('renders empty state when there are no saved conversations', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
          ],
          child: const MaterialApp(home: ConversationsScreen()),
        ),
      );

      await pumpAsync(tester);

      expect(find.text('Conversations'), findsOneWidget);
      expect(find.text('No saved conversations'), findsOneWidget);
      expect(find.text('Start New Chat'), findsOneWidget);
    });

    testWidgets(
      'renders list of saved conversations with titles and previews',
      (tester) async {
        await tester.runAsync(() async {
          await repository.createConversation(title: 'Flutter Database Guide');
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              conversationRepositoryProvider.overrideWithValue(repository),
            ],
            child: const MaterialApp(home: ConversationsScreen()),
          ),
        );

        await pumpAsync(tester);

        expect(find.text('Flutter Database Guide'), findsOneWidget);
        expect(find.text('gemini-3.8-flash'), findsOneWidget);
        expect(find.text('No messages yet'), findsOneWidget);
      },
    );

    testWidgets(
      'tapping export option in PopupMenuButton opens ExportConversationDialog',
      (tester) async {
        await tester.runAsync(() async {
          await repository.createConversation(title: 'Export Target Chat');
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              conversationRepositoryProvider.overrideWithValue(repository),
            ],
            child: const MaterialApp(home: ConversationsScreen()),
          ),
        );

        await pumpAsync(tester);

        // Tap the PopupMenuButton on the conversation item
        await tester.tap(find.byType(PopupMenuButton<String>).last);
        await tester.pumpAndSettle();

        // Verify 'Export' option is shown
        expect(find.text('Export'), findsOneWidget);

        // Tap 'Export'
        await tester.tap(find.text('Export'));
        await pumpAsync(tester);

        // Verify ExportConversationDialog appears
        expect(find.text('Export Conversation'), findsOneWidget);
        expect(find.textContaining('Export Target Chat'), findsOneWidget);
      },
    );

    test('formatTimestamp formats dates correctly', () {
      final now = DateTime.now().toUtc();
      expect(ConversationsScreen.formatTimestamp(now), 'Just now');

      final fiveMinAgo = now.subtract(const Duration(minutes: 5));
      expect(ConversationsScreen.formatTimestamp(fiveMinAgo), '5m ago');

      final twoHoursAgo = now.subtract(const Duration(hours: 2));
      expect(ConversationsScreen.formatTimestamp(twoHoursAgo), '2h ago');

      final threeDaysAgo = now.subtract(const Duration(days: 3));
      expect(ConversationsScreen.formatTimestamp(threeDaysAgo), '3d ago');
    });
  });
}
