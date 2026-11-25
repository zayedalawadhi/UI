import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_core/app_providers.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/models/conversation.dart';
import 'package:ai_core/providers/conversation_providers.dart';
import 'package:ai_core/repositories/conversation_repository.dart';
import 'package:ai_core/screens/chat_screen.dart';
import 'package:ai_core/screens/conversations_screen.dart';
import 'package:ai_core/services/database_service.dart';
import 'package:ai_core/widgets/export_conversation_dialog.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class MockAuditShareService implements ShareService {
  bool shareInvoked = false;
  String? sharedFilePath;
  String? sharedMimeType;
  String? sharedSubject;
  String? sharedText;
  bool returnSuccess = true;
  Exception? throwError;

  @override
  Future<bool> shareFile({
    required String filePath,
    required String mimeType,
    String? subject,
    String? text,
    Rect? sharePositionOrigin,
  }) async {
    if (throwError != null) throw throwError!;
    shareInvoked = true;
    sharedFilePath = filePath;
    sharedMimeType = mimeType;
    sharedSubject = subject;
    sharedText = text;
    return returnSuccess;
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
  sqfliteFfiInit();

  group('Milestone 5 Acceptance Audit Suite', () {
    late Directory tempAuditDir;
    late ConversationExportService exportService;
    late MockAuditShareService mockShareService;
    late DatabaseService dbService;
    late ConversationRepository repository;

    setUp(() async {
      tempAuditDir = await Directory.systemTemp.createTemp('m5_audit_');
      exportService = ConversationExportService(customExportDir: tempAuditDir);
      mockShareService = MockAuditShareService();
      dbService = DatabaseService(
        databaseFactory: databaseFactoryFfi,
        customDbPath: inMemoryDatabasePath,
      );
      repository = ConversationRepository(databaseService: dbService);
    });

    tearDown(() async {
      if (await tempAuditDir.exists()) {
        await tempAuditDir.delete(recursive: true);
      }
    });

    // -------------------------------------------------------------------------
    // Audit Check 1: Arabic Conversation Markdown Export
    // -------------------------------------------------------------------------
    test(
      'Check 1: Export Arabic conversation to Markdown with formatting fidelity',
      () async {
        final arabicConv = Conversation(
          id: 'conv-arabic-001',
          title: 'برمجة فلاتر وتطوير التطبيقات',
          providerId: 'gemini',
          modelId: 'gemini-3.8-flash',
          createdAt: DateTime.utc(2026, 10, 21, 15, 0, 0),
          updatedAt: DateTime.utc(2026, 10, 21, 15, 30, 0),
          systemInstruction: 'أنت خبير في تطوير تطبيقات فلاتر ودارت.',
          presetId: 'senior_engineer',
        );

        final arabicMessages = [
          ChatMessage(
            id: 'msg-ar-1',
            conversationId: arabicConv.id,
            text:
                'كيف يمكنني تصدير المحادثات بصيغة Markdown مع دعم اللغة العربية؟',
            isUser: true,
            timestamp: DateTime.utc(2026, 10, 21, 15, 5, 0),
          ),
          ChatMessage(
            id: 'msg-ar-2',
            conversationId: arabicConv.id,
            text: '''يمكنك استخدام ترميز UTF-8 مع الدالة التالية:

```dart
String exportToMarkdown(Conversation conv, List<ChatMessage> messages) {
  // يكتب النص العربي وترميز كود دارت
  return '# \${conv.title}\\n\\n';
}
```

هذا الكود يحافظ على التنسيق والمسافات المتعددة الأسطر.''',
            isUser: false,
            timestamp: DateTime.utc(2026, 10, 21, 15, 6, 0),
          ),
        ];

        final file = await exportService.writeExportToFile(
          conversation: arabicConv,
          messages: arabicMessages,
          format: ExportFormat.markdown,
        );

        expect(file.existsSync(), isTrue);
        final rawBytes = await file.readAsBytes();
        final content = utf8.decode(rawBytes);

        // Verify UTF-8 Arabic text
        expect(content, contains('# برمجة فلاتر وتطوير التطبيقات'));
        expect(content, contains('أنت خبير في تطوير تطبيقات فلاتر ودارت.'));
        expect(
          content,
          contains(
            'كيف يمكنني تصدير المحادثات بصيغة Markdown مع دعم اللغة العربية؟',
          ),
        );
        expect(
          content,
          contains('هذا الكود يحافظ على التنسيق والمسافات المتعددة الأسطر.'),
        );

        // Verify speakers & timestamps
        expect(content, contains('### User'));
        expect(content, contains('*Time:* 2026-10-21T15:05:00.000Z'));
        expect(content, contains('### Assistant'));
        expect(content, contains('*Time:* 2026-10-21T15:06:00.000Z'));

        // Verify code fence intact
        expect(
          content,
          contains(
            '```dart\nString exportToMarkdown(Conversation conv, List<ChatMessage> messages) {',
          ),
        );
        expect(content, contains('}\n```'));
      },
    );

    // -------------------------------------------------------------------------
    // Audit Check 2: Arabic Conversation JSON Export & Parse
    // -------------------------------------------------------------------------
    test(
      'Check 2: Export Arabic conversation to JSON and verify parse & schema',
      () async {
        final arabicConv = Conversation(
          id: 'conv-arabic-002',
          title: 'استفسار عن الذكاء الاصطناعي',
          providerId: 'openai',
          modelId: 'gpt-4o',
          createdAt: DateTime.utc(2026, 10, 21, 16, 0, 0),
          updatedAt: DateTime.utc(2026, 10, 21, 16, 20, 0),
          systemInstruction: 'تعليمات النظام باللغة العربية',
        );

        final messages = [
          ChatMessage(
            id: 'msg-json-1',
            conversationId: arabicConv.id,
            text: 'السؤال الأول',
            isUser: true,
            timestamp: DateTime.utc(2026, 10, 21, 16, 5, 0),
          ),
          ChatMessage(
            id: 'msg-json-2',
            conversationId: arabicConv.id,
            text: 'الإجابة الأولى من النموذج',
            isUser: false,
            timestamp: DateTime.utc(2026, 10, 21, 16, 6, 0),
          ),
        ];

        final file = await exportService.writeExportToFile(
          conversation: arabicConv,
          messages: messages,
          format: ExportFormat.json,
        );

        final rawContent = await file.readAsString(encoding: utf8);
        final jsonMap = jsonDecode(rawContent) as Map<String, dynamic>;

        expect(jsonMap['schema_version'], '1.0');
        expect(jsonMap['attachment_binaries_included'], isFalse);

        final convMap = jsonMap['conversation'] as Map<String, dynamic>;
        expect(convMap['id'], 'conv-arabic-002');
        expect(convMap['title'], 'استفسار عن الذكاء الاصطناعي');
        expect(convMap['provider_id'], 'openai');
        expect(convMap['model_id'], 'gpt-4o');
        expect(convMap['system_instruction'], 'تعليمات النظام باللغة العربية');

        final msgList = jsonMap['messages'] as List;
        expect(msgList.length, 2);
        expect(msgList[0]['text'], 'السؤال الأول');
        expect(msgList[0]['role'], 'user');
        expect(msgList[1]['text'], 'الإجابة الأولى من النموذج');
        expect(msgList[1]['role'], 'model');
      },
    );

    // -------------------------------------------------------------------------
    // Audit Check 3: Empty Conversation & Missing Optional Metadata
    // -------------------------------------------------------------------------
    test(
      'Check 3: Empty conversation and missing optional metadata export gracefully',
      () async {
        final emptyConv = Conversation(
          id: 'conv-empty-003',
          title: 'Empty Session',
          providerId: 'gemini',
          modelId: 'gemini-3.8-flash',
          createdAt: DateTime.utc(2026, 10, 21, 17, 0, 0),
          updatedAt: DateTime.utc(2026, 10, 21, 17, 0, 0),
          systemInstruction: null,
          presetId: null,
        );

        // Markdown
        final md = exportService.exportToMarkdown(emptyConv, const []);
        expect(md, contains('# Empty Session'));
        expect(md, contains('*(No messages in this conversation)*'));
        expect(md, isNot(contains('Persona Preset:')));
        expect(md, isNot(contains('System Instruction')));

        // JSON
        final jsonStr = exportService.exportToJson(emptyConv, const []);
        final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
        expect(decoded['conversation']['system_instruction'], isNull);
        expect(decoded['conversation']['preset_id'], isNull);
        expect((decoded['messages'] as List).isEmpty, isTrue);
      },
    );

    // -------------------------------------------------------------------------
    // Audit Check 4: Multimodal Attachments Representation & Disclosure
    // -------------------------------------------------------------------------
    test(
      'Check 4: Attachment metadata representation and binary omission disclosure',
      () async {
        final conv = Conversation(
          id: 'conv-att-004',
          title: 'Multimodal Attachment Export',
          createdAt: DateTime.utc(2026, 10, 21, 18, 0, 0),
          updatedAt: DateTime.utc(2026, 10, 21, 18, 10, 0),
        );

        final testAttImage = ChatAttachment(
          id: 'att-img-1',
          fileName: 'diagram.png',
          mimeType: 'image/png',
          fileSize: 1024 * 350,
          localPath: 'C:\\Users\\pc\\secret_workspace\\diagram.png',
        );

        final testAttDoc = ChatAttachment(
          id: 'att-pdf-1',
          fileName: 'report.pdf',
          mimeType: 'application/pdf',
          fileSize: 1024 * 1024 * 2, // 2 MB
          localPath: 'C:\\Users\\pc\\secret_workspace\\report.pdf',
        );

        final messages = [
          ChatMessage(
            id: 'msg-att-1',
            conversationId: conv.id,
            text: 'Here are the attached architecture diagrams and documents.',
            isUser: true,
            timestamp: DateTime.utc(2026, 10, 21, 18, 5, 0),
            attachments: [testAttImage, testAttDoc],
          ),
        ];

        // Test Markdown
        final md = exportService.exportToMarkdown(conv, messages);
        expect(md, contains('> **Attachments (2):**'));
        expect(md, contains('`diagram.png` (image/png, 350 KB)'));
        expect(md, contains('`report.pdf` (application/pdf, 2.0 MB)'));
        expect(
          md,
          contains(
            '(Attachment files are stored locally on device and not embedded)',
          ),
        );

        // Test JSON
        final jsonStr = exportService.exportToJson(conv, messages);
        final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
        expect(decoded['attachment_binaries_included'], isFalse);
        expect(
          decoded['notes'],
          contains(
            'Attachment metadata included. Binary files are stored locally on-device and omitted from export.',
          ),
        );

        final firstMsgAtts = decoded['messages'][0]['attachments'] as List;
        expect(firstMsgAtts.length, 2);
        expect(firstMsgAtts[0]['file_name'], 'diagram.png');
        expect(firstMsgAtts[0]['mime_type'], 'image/png');
        expect(firstMsgAtts[0]['formatted_size'], '350 KB');
        expect(firstMsgAtts[1]['file_name'], 'report.pdf');
        expect(firstMsgAtts[1]['formatted_size'], '2.0 MB');
      },
    );

    // -------------------------------------------------------------------------
    // Audit Check 5: Export from ChatScreen and ConversationsScreen
    // -------------------------------------------------------------------------
    testWidgets(
      'Check 5A: Export action is accessible from ChatScreen AppBar',
      (tester) async {
        final container = ProviderContainer(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            conversationExportServiceProvider.overrideWithValue(exportService),
            shareServiceProvider.overrideWithValue(mockShareService),
          ],
        );

        await tester.runAsync(() async {
          final conv = await repository.createConversation(
            title: 'ChatScreen Export Test',
          );
          final msg = ChatMessage(
            id: 'msg-cs-1',
            conversationId: conv.id,
            text: 'User prompt in chat screen',
            isUser: true,
            timestamp: DateTime.now().toUtc(),
          );
          await repository.saveMessage(msg);
          await container
              .read(chatNotifierProvider.notifier)
              .loadConversation(conv.id);
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: ChatScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Verify Export button is visible in AppBar
        final exportBtn = find.byTooltip('Export Conversation');
        expect(exportBtn, findsOneWidget);

        await tester.runAsync(() async {
          await tester.tap(exportBtn);
          await Future.delayed(const Duration(milliseconds: 100));
        });
        await tester.pumpAndSettle();

        // Verify ExportConversationDialog opened
        expect(find.byType(ExportConversationDialog), findsOneWidget);
        expect(find.text('Export Conversation'), findsOneWidget);

        // Tap Export & Share
        await tester.runAsync(() async {
          await tester.tap(find.text('Export & Share'));
          await Future.delayed(const Duration(milliseconds: 100));
        });
        await tester.pumpAndSettle();

        expect(mockShareService.shareInvoked, isTrue);
        expect(mockShareService.sharedMimeType, 'text/markdown');
      },
    );

    testWidgets(
      'Check 5B: Export action is accessible from ConversationsScreen menu',
      (tester) async {
        await tester.runAsync(() async {
          await repository.createConversation(title: 'Saved List Export Test');
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              conversationRepositoryProvider.overrideWithValue(repository),
              conversationExportServiceProvider.overrideWithValue(
                exportService,
              ),
              shareServiceProvider.overrideWithValue(mockShareService),
            ],
            child: const MaterialApp(home: ConversationsScreen()),
          ),
        );

        await tester.runAsync(() async {
          await Future.delayed(const Duration(milliseconds: 300));
        });
        await tester.pumpAndSettle();

        // Open PopupMenu on the conversation item
        final menuBtn = find.byType(PopupMenuButton<String>).last;
        await tester.tap(menuBtn);
        await tester.pumpAndSettle();

        // Verify 'Export' item is in popup menu
        final exportItem = find.text('Export');
        expect(exportItem, findsOneWidget);

        await tester.tap(exportItem);
        await tester.runAsync(() async {
          await Future.delayed(const Duration(milliseconds: 300));
        });
        await tester.pumpAndSettle();

        // Verify ExportConversationDialog opened with correct title
        expect(find.byType(ExportConversationDialog), findsOneWidget);
        expect(find.textContaining('Saved List Export Test'), findsOneWidget);
      },
    );

    // -------------------------------------------------------------------------
    // Audit Check 7: No Secrets, API Keys, or Private Paths Leaked
    // -------------------------------------------------------------------------
    test(
      'Check 7: Exported files strictly do not contain API keys, headers, or private paths',
      () async {
        final conv = Conversation(
          id: 'conv-sec-007',
          title: 'Security Verification Chat',
          providerId: 'gemini',
          modelId: 'gemini-3.8-flash',
          createdAt: DateTime.utc(2026, 10, 21, 19, 0, 0),
          updatedAt: DateTime.utc(2026, 10, 21, 19, 10, 0),
        );

        final privateFilePath =
            'C:\\Users\\pc\\AppData\\Local\\PrivateVault\\sensitive_att.png';
        final messages = [
          ChatMessage(
            id: 'msg-sec-1',
            conversationId: conv.id,
            text: 'Testing security leak prevention.',
            isUser: true,
            timestamp: DateTime.utc(2026, 10, 21, 19, 5, 0),
            attachments: [
              ChatAttachment(
                id: 'att-sec-1',
                fileName: 'sensitive_att.png',
                mimeType: 'image/png',
                fileSize: 1024 * 50,
                localPath: privateFilePath,
              ),
            ],
          ),
        ];

        final fileMd = await exportService.writeExportToFile(
          conversation: conv,
          messages: messages,
          format: ExportFormat.markdown,
        );
        final fileJson = await exportService.writeExportToFile(
          conversation: conv,
          messages: messages,
          format: ExportFormat.json,
        );

        final mdText = await fileMd.readAsString(encoding: utf8);
        final jsonText = await fileJson.readAsString(encoding: utf8);

        for (final text in [mdText, jsonText]) {
          // Assert absence of private directory paths
          expect(text, isNot(contains('PrivateVault')));
          expect(text, isNot(contains('AppData')));
          expect(text, isNot(contains(privateFilePath)));
          expect(text, isNot(contains('C:\\Users')));

          // Assert absence of credentials / auth patterns
          expect(text, isNot(contains('AIzaSy')));
          expect(text, isNot(contains('sk-proj')));
          expect(text, isNot(contains('Bearer ')));
          expect(text, isNot(contains('Authorization:')));
          expect(text, isNot(contains('api_key')));
          expect(text, isNot(contains('apiKey')));
        }
      },
    );

    // -------------------------------------------------------------------------
    // Audit Check 8: Error Handling and Cleanup
    // -------------------------------------------------------------------------
    testWidgets(
      'Check 8: Error handling displays user feedback if share fails',
      (tester) async {
        mockShareService.throwError = const FileSystemException(
          'Device storage full',
        );

        final conv = Conversation(
          id: 'conv-err-008',
          title: 'Error Handling Chat',
          createdAt: DateTime.utc(2026, 10, 21, 20, 0, 0),
          updatedAt: DateTime.utc(2026, 10, 21, 20, 0, 0),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              conversationExportServiceProvider.overrideWithValue(
                exportService,
              ),
              shareServiceProvider.overrideWithValue(mockShareService),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => ElevatedButton(
                    onPressed: () => ExportConversationDialog.show(
                      ctx,
                      conversation: conv,
                      messages: const [],
                    ),
                    child: const Text('Open Dialog'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Dialog'));
        await tester.pumpAndSettle();

        await tester.runAsync(() async {
          await tester.tap(find.text('Export & Share'));
          await Future.delayed(const Duration(milliseconds: 100));
        });
        await tester.pumpAndSettle();

        // Dialog remains open showing the actionable error
        expect(find.byType(ExportConversationDialog), findsOneWidget);
        expect(
          find.textContaining('Export failed: FileSystemException'),
          findsOneWidget,
        );
      },
    );
  });
}
