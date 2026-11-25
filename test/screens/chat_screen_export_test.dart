import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_core/app_providers.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/providers/conversation_providers.dart';
import 'package:ai_core/repositories/conversation_repository.dart';
import 'package:ai_core/screens/chat_screen.dart';
import 'package:ai_core/services/database_service.dart';
import 'package:ai_core/widgets/export_conversation_dialog.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  group('ChatScreen Export Action Tests', () {
    late DatabaseService dbService;
    late ConversationRepository repository;

    setUp(() {
      dbService = DatabaseService(
        databaseFactory: databaseFactoryFfi,
        customDbPath: inMemoryDatabasePath,
      );
      repository = ConversationRepository(databaseService: dbService);
    });

    testWidgets(
      'export button is hidden when chat has no messages and visible when messages exist',
      (tester) async {
        final container = ProviderContainer(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
          ],
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: ChatScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // When there are no messages, export button should NOT be visible
        expect(find.byTooltip('Export Conversation'), findsNothing);

        // Create conversation and add messages to notifier
        await tester.runAsync(() async {
          final conv = await repository.createConversation(
            title: 'Export Flow Test',
          );
          final msg = ChatMessage(
            id: 'msg-exp-1',
            conversationId: conv.id,
            text: 'Hello world for export',
            isUser: true,
            timestamp: DateTime.now().toUtc(),
          );
          await repository.saveMessage(msg);
          await container
              .read(chatNotifierProvider.notifier)
              .loadConversation(conv.id);
        });
        await tester.pumpAndSettle();

        // Now export button should be visible in AppBar
        expect(find.byTooltip('Export Conversation'), findsOneWidget);

        // Tap export button
        await tester.runAsync(() async {
          await tester.tap(find.byTooltip('Export Conversation'));
          await Future.delayed(const Duration(milliseconds: 100));
        });
        await tester.pumpAndSettle();

        // Verify ExportConversationDialog opened
        expect(find.byType(ExportConversationDialog), findsOneWidget);
        expect(find.text('Export Conversation'), findsOneWidget);
      },
    );
  });
}
