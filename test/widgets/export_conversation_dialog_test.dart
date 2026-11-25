import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_core/app_providers.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/models/conversation.dart';
import 'package:ai_core/widgets/export_conversation_dialog.dart';

class FakeTestShareService implements ShareService {
  bool shareFileCalled = false;
  String? lastFilePath;
  String? lastMimeType;
  String? lastSubject;
  bool shouldSucceed = true;
  Exception? errorToThrow;

  @override
  Future<bool> shareFile({
    required String filePath,
    required String mimeType,
    String? subject,
    String? text,
    Rect? sharePositionOrigin,
  }) async {
    if (errorToThrow != null) throw errorToThrow!;
    shareFileCalled = true;
    lastFilePath = filePath;
    lastMimeType = mimeType;
    lastSubject = subject;
    return shouldSucceed;
  }

  @override
  Future<bool> shareText(
    String text, {
    String? subject,
    Rect? sharePositionOrigin,
  }) async {
    return true;
  }
}

void main() {
  group('ExportConversationDialog Widget Tests', () {
    late Directory tempDir;
    late ConversationExportService exportService;
    late FakeTestShareService fakeShareService;
    late List<ChatMessage> testMessagesWithAttachment;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('dialog_export_test_');
      exportService = ConversationExportService(customExportDir: tempDir);
      fakeShareService = FakeTestShareService();

      testMessagesWithAttachment = [
        ChatMessage(
          id: 'msg-dialog-1',
          conversationId: 'conv-dialog-test',
          text: 'Review the architecture diagram.',
          isUser: true,
          timestamp: DateTime.utc(2026, 10, 21, 14, 5, 0),
          attachments: [
            ChatAttachment(
              id: 'att-diag-1',
              fileName: 'arch_diagram.png',
              mimeType: 'image/png',
              fileSize: 1024 * 120,
              localPath: '${tempDir.path}/arch_diagram.png',
            ),
          ],
        ),
        ChatMessage(
          id: 'msg-dialog-2',
          conversationId: 'conv-dialog-test',
          text: 'The architecture looks scalable and clean.',
          isUser: false,
          timestamp: DateTime.utc(2026, 10, 21, 14, 6, 0),
        ),
      ];
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final testConv = Conversation(
      id: 'conv-dialog-test',
      title: 'Project Architecture Review',
      providerId: 'gemini',
      modelId: 'gemini-3.8-flash',
      createdAt: DateTime.utc(2026, 10, 21, 14, 0, 0),
      updatedAt: DateTime.utc(2026, 10, 21, 14, 30, 0),
    );

    Widget buildTestDialog({
      required Conversation conversation,
      required List<ChatMessage> messages,
    }) {
      return ProviderScope(
        overrides: [
          conversationExportServiceProvider.overrideWithValue(exportService),
          shareServiceProvider.overrideWithValue(fakeShareService),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => ExportConversationDialog.show(
                  ctx,
                  conversation: conversation,
                  messages: messages,
                ),
                child: const Text('Open Export Dialog'),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('renders dialog title, options, and attachment disclaimer', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestDialog(
          conversation: testConv,
          messages: testMessagesWithAttachment,
        ),
      );

      // Open the dialog
      await tester.tap(find.text('Open Export Dialog'));
      await tester.pumpAndSettle();

      // Verify header and title
      expect(find.text('Export Conversation'), findsOneWidget);
      expect(
        find.textContaining('Project Architecture Review'),
        findsOneWidget,
      );

      // Verify format selection options
      expect(find.text('Markdown (.md)'), findsOneWidget);
      expect(find.text('Structured JSON (.json)'), findsOneWidget);

      // Verify attachment note is displayed because message has attachments
      expect(
        find.textContaining('Attachment metadata will be included'),
        findsOneWidget,
      );

      // Tap Cancel to dismiss
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.byType(ExportConversationDialog), findsNothing);
      expect(fakeShareService.shareFileCalled, isFalse);
    });

    testWidgets(
      'exporting as Markdown writes .md file and invokes share sheet',
      (tester) async {
        await tester.pumpWidget(
          buildTestDialog(
            conversation: testConv,
            messages: testMessagesWithAttachment,
          ),
        );

        await tester.tap(find.text('Open Export Dialog'));
        await tester.pumpAndSettle();

        // Tap Export & Share with default Markdown format
        await tester.runAsync(() async {
          await tester.tap(find.text('Export & Share'));
          await Future.delayed(const Duration(milliseconds: 100));
        });
        await tester.pumpAndSettle();

        // Verify shareService was invoked
        expect(fakeShareService.shareFileCalled, isTrue);
        expect(fakeShareService.lastMimeType, 'text/markdown');
        expect(fakeShareService.lastFilePath?.endsWith('.md'), isTrue);
        expect(
          fakeShareService.lastSubject,
          contains('Project Architecture Review'),
        );

        // Verify dialog is closed after successful share
        expect(find.byType(ExportConversationDialog), findsNothing);
      },
    );

    testWidgets(
      'exporting as JSON switches format and invokes share sheet with .json',
      (tester) async {
        await tester.pumpWidget(
          buildTestDialog(
            conversation: testConv,
            messages: testMessagesWithAttachment,
          ),
        );

        await tester.tap(find.text('Open Export Dialog'));
        await tester.pumpAndSettle();

        // Select JSON option
        await tester.tap(find.text('Structured JSON (.json)'));
        await tester.pumpAndSettle();

        // Tap Export & Share
        await tester.runAsync(() async {
          await tester.tap(find.text('Export & Share'));
          await Future.delayed(const Duration(milliseconds: 100));
        });
        await tester.pumpAndSettle();

        // Verify shareService was invoked with application/json
        expect(fakeShareService.shareFileCalled, isTrue);
        expect(fakeShareService.lastMimeType, 'application/json');
        expect(fakeShareService.lastFilePath?.endsWith('.json'), isTrue);
      },
    );

    testWidgets('displays error message gracefully if export fails', (
      tester,
    ) async {
      fakeShareService.errorToThrow = const SocketException(
        'Share sheet unavailable',
      );

      await tester.pumpWidget(
        buildTestDialog(
          conversation: testConv,
          messages: testMessagesWithAttachment,
        ),
      );

      await tester.tap(find.text('Open Export Dialog'));
      await tester.pumpAndSettle();

      // Tap Export & Share
      await tester.runAsync(() async {
        await tester.tap(find.text('Export & Share'));
        await Future.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();

      // Verify dialog remains open with error text
      expect(find.byType(ExportConversationDialog), findsOneWidget);
      expect(
        find.textContaining('Export failed: SocketException'),
        findsOneWidget,
      );
    });
  });
}
