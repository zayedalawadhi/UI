import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_core/models/chat_attachment.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/models/conversation.dart';
import 'package:ai_core/services/conversation_export_service.dart';

void main() {
  group('ConversationExportService - Markdown & JSON Export Tests', () {
    late Directory tempDir;
    late ConversationExportService exportService;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('export_test_');
      exportService = ConversationExportService(customExportDir: tempDir);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final testConv = Conversation(
      id: 'conv-12345',
      title: 'Flutter Architecture & Arabic Test',
      providerId: 'gemini',
      modelId: 'gemini-3.8-flash',
      createdAt: DateTime.utc(2026, 10, 21, 10, 0, 0),
      updatedAt: DateTime.utc(2026, 10, 21, 10, 30, 0),
      systemInstruction: 'You are an expert Flutter engineer.',
      presetId: 'senior_flutter_architect',
    );

    final testMessages = [
      ChatMessage(
        id: 'msg-1',
        conversationId: 'conv-12345',
        text: 'مرحبا! How do I implement Riverpod with SQLite?',
        isUser: true,
        timestamp: DateTime.utc(2026, 10, 21, 10, 5, 0),
        attachments: [
          ChatAttachment(
            id: 'att-1',
            fileName: 'schema.png',
            mimeType: 'image/png',
            fileSize: 1024 * 450, // 450 KB
            localPath: 'C:\\private\\storage\\secret_dir\\att-1_schema.png',
          ),
        ],
      ),
      ChatMessage(
        id: 'msg-2',
        conversationId: 'conv-12345',
        text: '''Here is how you structure a Riverpod notifier:

```dart
class ChatNotifier extends StateNotifier<ChatState> {
  ChatNotifier() : super(ChatState.initial());
}
```

Good luck with your project!''',
        isUser: false,
        timestamp: DateTime.utc(2026, 10, 21, 10, 6, 0),
      ),
    ];

    test(
      'Markdown export includes metadata, headers, code fences, and attachments',
      () {
        final md = exportService.exportToMarkdown(testConv, testMessages);

        // Verify title & conversation metadata
        expect(md, contains('# Flutter Architecture & Arabic Test'));
        expect(md, contains('- **Conversation ID:** `conv-12345`'));
        expect(md, contains('- **Provider:** `gemini`'));
        expect(md, contains('- **Model:** `gemini-3.8-flash`'));
        expect(
          md,
          contains('- **Persona Preset:** `senior_flutter_architect`'),
        );
        expect(md, contains('> You are an expert Flutter engineer.'));

        // Verify speakers and timestamps
        expect(md, contains('### User'));
        expect(md, contains('*Time:* 2026-10-21T10:05:00.000Z'));
        expect(md, contains('### Assistant'));
        expect(md, contains('*Time:* 2026-10-21T10:06:00.000Z'));

        // Verify Arabic text preservation
        expect(md, contains('مرحبا! How do I implement Riverpod with SQLite?'));

        // Verify code block intact
        expect(
          md,
          contains(
            '```dart\nclass ChatNotifier extends StateNotifier<ChatState> {',
          ),
        );

        // Verify attachment metadata is present but local private path is NOT exposed
        expect(md, contains('`schema.png` (image/png, 450 KB)'));
        expect(
          md,
          contains(
            '(Attachment files are stored locally on device and not embedded)',
          ),
        );
        expect(md, isNot(contains('secret_dir')));
        expect(md, isNot(contains('C:\\private')));
      },
    );

    test(
      'Markdown export handles empty conversation and null optional metadata',
      () {
        final minimalConv = Conversation(
          id: 'conv-empty',
          title: 'Empty Chat',
          providerId: 'openai',
          modelId: 'gpt-4o',
          createdAt: DateTime.utc(2026, 10, 21, 12, 0, 0),
          updatedAt: DateTime.utc(2026, 10, 21, 12, 0, 0),
        );

        final md = exportService.exportToMarkdown(minimalConv, const []);
        expect(md, contains('# Empty Chat'));
        expect(md, contains('*(No messages in this conversation)*'));
        expect(md, isNot(contains('Persona Preset:')));
        expect(md, isNot(contains('System Instruction')));
      },
    );

    test(
      'JSON export generates valid UTF-8 schema with metadata and message ordering',
      () {
        final jsonStr = exportService.exportToJson(testConv, testMessages);

        // Verify valid parseable JSON
        final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
        expect(decoded['schema_version'], '1.0');
        expect(decoded['attachment_binaries_included'], isFalse);
        expect(decoded['notes'], contains('Attachment metadata included'));

        final convMap = decoded['conversation'] as Map<String, dynamic>;
        expect(convMap['id'], 'conv-12345');
        expect(convMap['title'], 'Flutter Architecture & Arabic Test');
        expect(convMap['provider_id'], 'gemini');
        expect(convMap['model_id'], 'gemini-3.8-flash');
        expect(
          convMap['system_instruction'],
          'You are an expert Flutter engineer.',
        );
        expect(convMap['preset_id'], 'senior_flutter_architect');

        final messagesList = decoded['messages'] as List;
        expect(messagesList.length, 2);

        final firstMsg = messagesList[0] as Map<String, dynamic>;
        expect(firstMsg['id'], 'msg-1');
        expect(firstMsg['role'], 'user');
        expect(firstMsg['is_user'], isTrue);
        expect(firstMsg['text'], contains('مرحبا!'));

        final attachments = firstMsg['attachments'] as List;
        expect(attachments.length, 1);
        final att = attachments[0] as Map<String, dynamic>;
        expect(att['file_name'], 'schema.png');
        expect(att['mime_type'], 'image/png');
        expect(att['file_size'], 1024 * 450);
        expect(att['formatted_size'], '450 KB');

        // Crucial security test: private local filesystem paths are not exported
        expect(att.containsKey('local_path'), isFalse);
        expect(att.containsKey('filePath'), isFalse);
        expect(jsonStr, isNot(contains('secret_dir')));

        final secondMsg = messagesList[1] as Map<String, dynamic>;
        expect(secondMsg['role'], 'model');
        expect(secondMsg['is_user'], isFalse);
        expect(secondMsg['text'], contains('```dart'));
      },
    );

    test(
      'writeExportToFile creates sanitized file with correct extension and UTF-8 content',
      () async {
        final fileMd = await exportService.writeExportToFile(
          conversation: testConv,
          messages: testMessages,
          format: ExportFormat.markdown,
        );

        expect(fileMd.existsSync(), isTrue);
        expect(fileMd.path.endsWith('.md'), isTrue);
        expect(fileMd.path, contains('flutter_architecture_arabic_test'));

        final readMd = await fileMd.readAsString(encoding: utf8);
        expect(readMd, contains('مرحبا!'));

        final fileJson = await exportService.writeExportToFile(
          conversation: testConv,
          messages: testMessages,
          format: ExportFormat.json,
        );

        expect(fileJson.existsSync(), isTrue);
        expect(fileJson.path.endsWith('.json'), isTrue);

        final readJson = await fileJson.readAsString(encoding: utf8);
        final decoded = jsonDecode(readJson) as Map<String, dynamic>;
        expect(decoded['schema_version'], '1.0');
      },
    );

    test(
      'sanitizeFileName handles non-ASCII, empty, and very long titles safely',
      () {
        expect(ConversationExportService.sanitizeFileName(''), 'chat');
        expect(ConversationExportService.sanitizeFileName('   ???   '), 'chat');
        expect(
          ConversationExportService.sanitizeFileName('Normal Title 123'),
          'normal_title_123',
        );
        expect(ConversationExportService.sanitizeFileName('A' * 50), 'a' * 32);
      },
    );
  });
}
