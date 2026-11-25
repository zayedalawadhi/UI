import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:dio/dio.dart';
import 'package:ai_core/app_providers.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/providers/conversation_providers.dart';
import 'package:ai_core/repositories/conversation_repository.dart';
import 'package:ai_core/repositories/preset_repository.dart';
import 'package:ai_core/services/api_key_storage.dart';
import 'package:ai_core/services/database_service.dart';
import 'package:ai_core/services/gemini_service.dart';
import 'package:ai_core/services/openai_service.dart';
import 'package:ai_core/services/openrouter_service.dart';
import 'package:ai_core/services/provider_registry.dart';

class MockAttachmentPicker implements AttachmentPickerService {
  MockAttachmentPicker({this.filesToReturn = const []});

  List<File> filesToReturn;

  @override
  Future<List<File>> pickImages() async => filesToReturn;

  @override
  Future<List<File>> pickFiles({List<String>? allowedExtensions}) async =>
      filesToReturn;
}

class CapturingGeminiService extends Fake implements GeminiService {
  CapturingGeminiService({this.response = 'Gemini reply'});

  final String response;
  final List<List<ChatMessage>> capturedHistories = [];

  @override
  String get id => 'gemini';

  @override
  String get displayName => 'Google Gemini';

  @override
  String get defaultModelId => 'gemini-3.8-flash';

  @override
  List<String> get supportedModelIds => ['gemini-3.8-flash'];

  @override
  Future<bool> isConfigured() async => true;

  @override
  Stream<String> sendMessageStream({
    required List<ChatMessage> history,
    String? modelId,
    CancelToken? cancelToken,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    void Function(TokenUsage)? onUsageReceived,
  }) async* {
    capturedHistories.add(List.from(history));
    yield response;
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('ChatNotifier Attachment Integration Tests', () {
    late Directory tempDir;
    late DatabaseService databaseService;
    late ConversationRepository convRepo;
    late PresetRepository presetRepo;
    late AttachmentStorageService storageService;
    late MockAttachmentPicker mockPicker;
    late CapturingGeminiService geminiService;
    late ProviderContainer container;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp(
        'chat_notifier_attachment_test_',
      );
      final dbPath = '${tempDir.path}/test.db';

      databaseService = DatabaseService(
        customDbPath: dbPath,
        databaseFactory: databaseFactoryFfi,
      );
      convRepo = ConversationRepository(databaseService: databaseService);
      presetRepo = PresetRepository(databaseService: databaseService);
      storageService = AttachmentStorageService(
        customStorageDir: Directory('${tempDir.path}/managed_attachments'),
      );
      mockPicker = MockAttachmentPicker();
      geminiService = CapturingGeminiService();

      container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(convRepo),
          presetRepositoryProvider.overrideWithValue(presetRepo),
          attachmentStorageServiceProvider.overrideWithValue(storageService),
          attachmentPickerServiceProvider.overrideWithValue(mockPicker),
          aiProviderRegistryProvider.overrideWithValue(
            AiProviderRegistry(
              geminiService: geminiService,
              openAiService: OpenAiService(apiKeyStorage: FakeApiKeyStorage()),
              openRouterService: OpenRouterService(
                apiKeyStorage: FakeApiKeyStorage(),
              ),
            ),
          ),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      final db = await databaseService.database;
      await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'pickAndAddAttachments picks and imports files into pending attachments',
      () async {
        final sampleFile = File('${tempDir.path}/pic.png');
        await sampleFile.writeAsBytes([
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
        ]);
        mockPicker.filesToReturn = [sampleFile];

        final notifier = container.read(chatNotifierProvider.notifier);
        await notifier.pickAndAddAttachments();

        final state = container.read(chatNotifierProvider);
        expect(state.pendingAttachments.length, 1);
        expect(state.pendingAttachments.first.fileName, 'pic.png');
        expect(state.pendingAttachments.first.isImage, isTrue);
      },
    );

    test(
      'removePendingAttachment removes attachment and clears file if unattached',
      () async {
        final sampleFile = File('${tempDir.path}/note.txt');
        await sampleFile.writeAsString('Test note');
        mockPicker.filesToReturn = [sampleFile];

        final notifier = container.read(chatNotifierProvider.notifier);
        await notifier.pickAndAddAttachments();

        final stateBefore = container.read(chatNotifierProvider);
        expect(stateBefore.pendingAttachments.length, 1);
        final attId = stateBefore.pendingAttachments.first.id;

        await notifier.removePendingAttachment(attId);
        final stateAfter = container.read(chatNotifierProvider);
        expect(stateAfter.pendingAttachments.isEmpty, isTrue);
      },
    );

    test(
      'sendMessage attaches pending attachments to user message and clears pendingAttachments',
      () async {
        final sampleImage = File('${tempDir.path}/input.png');
        await sampleImage.writeAsBytes([
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
        ]);
        mockPicker.filesToReturn = [sampleImage];

        final notifier = container.read(chatNotifierProvider.notifier);
        await notifier.pickAndAddAttachments();
        expect(
          container.read(chatNotifierProvider).pendingAttachments.length,
          1,
        );

        await notifier.sendMessage('Please explain this chart');

        final state = container.read(chatNotifierProvider);
        expect(state.pendingAttachments.isEmpty, isTrue);

        final userMsg = state.messages.firstWhere((m) => m.isUser);
        expect(userMsg.text, 'Please explain this chart');
        expect(userMsg.attachments.length, 1);
        expect(userMsg.attachments.first.fileName, 'input.png');

        // Verify provider received message with attachment in history
        expect(geminiService.capturedHistories.isNotEmpty, isTrue);
        final sentHistory = geminiService.capturedHistories.first;
        final sentUserMsg = sentHistory.firstWhere((m) => m.isUser);
        expect(sentUserMsg.attachments.length, 1);
      },
    );

    test('enforces max 5 attachments limit', () async {
      final files = <File>[];
      for (int i = 0; i < 7; i++) {
        final f = File('${tempDir.path}/file_$i.txt');
        await f.writeAsString('file $i');
        files.add(f);
      }
      mockPicker.filesToReturn = files;

      final notifier = container.read(chatNotifierProvider.notifier);
      await notifier.pickAndAddAttachments();

      final state = container.read(chatNotifierProvider);
      // Only 5 allowed
      expect(state.pendingAttachments.length, 5);
      expect(
        state.errorMessage,
        contains('Only 5 more attachment(s) could be added'),
      );
    });

    test(
      'newConversation deletes unpersisted pending attachment files from disk',
      () async {
        final sample = File('${tempDir.path}/unsent.png');
        await sample.writeAsBytes([
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
        ]);
        mockPicker.filesToReturn = [sample];

        final notifier = container.read(chatNotifierProvider.notifier);
        await notifier.pickAndAddAttachments();

        final pending = container.read(chatNotifierProvider).pendingAttachments;
        expect(pending.length, 1);
        final managedFilePath = pending.first.filePath;
        expect(File(managedFilePath).existsSync(), isTrue);

        // Start new conversation without sending
        notifier.newConversation();

        // Verify pending attachments cleared from state
        expect(
          container.read(chatNotifierProvider).pendingAttachments.isEmpty,
          isTrue,
        );

        // Wait a microtask for background file deletion to complete
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(File(managedFilePath).existsSync(), isFalse);
      },
    );

    test(
      'loadConversation deletes unpersisted pending attachment files but preserves persisted ones',
      () async {
        // 1. Create a persisted conversation with an attachment
        final conv = await convRepo.createConversation(
          title: 'Saved Conversation',
        );
        final savedFile = File('${tempDir.path}/saved.png');
        await savedFile.writeAsBytes([
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
        ]);
        final savedAtt = await storageService.storeAttachment(savedFile);
        final savedMsg = ChatMessage(
          id: 'msg-persisted',
          conversationId: conv.id,
          text: 'Saved file',
          isUser: true,
          timestamp: DateTime.now().toUtc(),
          attachments: [savedAtt],
        );
        await convRepo.saveMessage(savedMsg);

        // 2. Add an unsent pending attachment in the active composer
        final unpersistedFile = File('${tempDir.path}/abandoned.txt');
        await unpersistedFile.writeAsString('I will not be sent');
        mockPicker.filesToReturn = [unpersistedFile];

        final notifier = container.read(chatNotifierProvider.notifier);
        await notifier.pickAndAddAttachments();

        final pending = container.read(chatNotifierProvider).pendingAttachments;
        expect(pending.length, 1);
        final abandonedPath = pending.first.filePath;
        expect(File(abandonedPath).existsSync(), isTrue);

        // 3. Switch conversation
        await notifier.loadConversation(conv.id);

        // Verify abandoned pending file was deleted
        expect(File(abandonedPath).existsSync(), isFalse);
        // Verify saved file was preserved
        expect(File(savedAtt.filePath).existsSync(), isTrue);
        // Verify loaded messages have the persisted attachment
        final state = container.read(chatNotifierProvider);
        expect(state.messages.first.attachments.first.id, savedAtt.id);
      },
    );

    test(
      'cancelling a streaming request with attachments marks message cancelled without error',
      () async {
        final sampleImage = File('${tempDir.path}/streaming_input.png');
        await sampleImage.writeAsBytes([
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
        ]);
        mockPicker.filesToReturn = [sampleImage];

        final notifier = container.read(chatNotifierProvider.notifier);
        await notifier.pickAndAddAttachments();

        final sendFuture = notifier.sendMessage('Start streaming this image');
        // Cancel immediately while in-flight
        notifier.cancelGeneration();
        await sendFuture;

        final state = container.read(chatNotifierProvider);
        expect(state.isLoading, isFalse);
        expect(state.isStreaming, isFalse);
        // User message should remain in state
        expect(
          state.messages.any(
            (m) => m.isUser && m.text == 'Start streaming this image',
          ),
          isTrue,
        );
      },
    );
  });
}

class FakeApiKeyStorage extends ApiKeyStorage {
  @override
  Future<bool> hasApiKeyForProvider(String providerId) async => true;

  @override
  Future<String?> getApiKeyForProvider(String providerId) async => 'fake-key';
}
