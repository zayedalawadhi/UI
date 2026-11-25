import 'dart:async';
import 'package:ai_core/app_providers.dart';
import 'package:ai_core/models/ai_exception.dart';
import 'package:ai_core/models/ai_provider_model.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/providers/conversation_providers.dart';
import 'package:ai_core/repositories/conversation_repository.dart';
import 'package:ai_core/services/ai_provider.dart';
import 'package:ai_core/services/api_key_storage.dart';
import 'package:ai_core/services/database_service.dart';
import 'package:ai_core/services/gemini_service.dart';
import 'package:ai_core/services/openai_service.dart';
import 'package:ai_core/services/provider_registry.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class MockStorage extends FlutterSecureStorage {
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => 'test-key';
}

class FakeStreamingProvider implements AiProvider {
  FakeStreamingProvider({
    required this.id,
    required this.displayName,
    required this.defaultModelId,
    required this.supportedModelIds,
  });

  @override
  final String id;
  @override
  final String displayName;
  @override
  final String defaultModelId;
  @override
  final List<String> supportedModelIds;

  StreamController<String>? streamController;
  CancelToken? lastCancelToken;
  List<String>? fixedChunks;
  Exception? errorToThrow;

  @override
  Future<bool> isConfigured() async => true;

  @override
  Future<bool> testConnection() async => true;

  @override
  Future<List<AiModelInfo>> fetchAvailableModels() async => [];

  @override
  Future<String> sendMessage({
    required List<ChatMessage> history,
    String? modelId,
    String? systemInstruction,
    GenerationConfig? generationConfig,
    void Function(TokenUsage)? onUsageReceived,
  }) async => 'Non-streaming fallback';

  @override
  Stream<String> sendMessageStream({
    required List<ChatMessage> history,
    String? modelId,
    String? systemInstruction,
    CancelToken? cancelToken,
    GenerationConfig? generationConfig,
    void Function(TokenUsage)? onUsageReceived,
  }) async* {
    lastCancelToken = cancelToken;
    if (errorToThrow != null) {
      throw errorToThrow!;
    }
    if (fixedChunks != null) {
      for (final chunk in fixedChunks!) {
        if (cancelToken?.isCancelled ?? false) break;
        yield chunk;
      }
      return;
    }
    if (streamController != null) {
      yield* streamController!.stream;
    }
  }
}

void main() {
  sqfliteFfiInit();

  group('Streaming ChatNotifier Tests', () {
    late DatabaseService dbService;
    late ConversationRepository repository;
    late FakeStreamingProvider streamingProvider;
    late AiProviderRegistry registry;
    late ProviderContainer container;

    setUp(() {
      dbService = DatabaseService(
        databaseFactory: databaseFactoryFfi,
        customDbPath: inMemoryDatabasePath,
      );
      repository = ConversationRepository(databaseService: dbService);

      streamingProvider = FakeStreamingProvider(
        id: ProviderCatalog.geminiProviderId,
        displayName: 'Google Gemini',
        defaultModelId: ProviderCatalog.geminiDefaultModel,
        supportedModelIds: ['gemini-3.8-flash'],
      );

      final dummyStorage = ApiKeyStorage(storage: MockStorage());
      final realGemini = GeminiService(apiKeyStorage: dummyStorage);
      final realOpenAi = OpenAiService(apiKeyStorage: dummyStorage);
      registry = AiProviderRegistry(
        geminiService: realGemini,
        openAiService: realOpenAi,
      );
      registry.registerProvider(streamingProvider);

      container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
          aiProviderRegistryProvider.overrideWithValue(registry),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await dbService.close();
    });

    test(
      'streams response incrementally and persists final completed message',
      () async {
        streamingProvider.fixedChunks = ['Hello', ' wonderful', ' world!'];

        final notifier = container.read(chatNotifierProvider.notifier);
        await notifier.sendMessage('Hi AI');

        final state = container.read(chatNotifierProvider);
        expect(state.isLoading, isFalse);
        expect(state.isStreaming, isFalse);
        expect(state.errorMessage, isNull);
        expect(state.messages.length, 2);

        final assistantMsg = state.messages.last;
        expect(assistantMsg.isUser, isFalse);
        expect(assistantMsg.text, 'Hello wonderful world!');
        expect(assistantMsg.status, MessageStatus.completed);

        // Verify persistence in SQLite
        final persisted = await repository.getMessages(state.conversationId!);
        expect(persisted.length, 2);
        expect(persisted.last.text, 'Hello wonderful world!');
        expect(persisted.last.status, MessageStatus.completed);
      },
    );

    test(
      'user cancellation terminates stream, retains partial text, and preserves provider health',
      () async {
        final controller = StreamController<String>();
        streamingProvider.streamController = controller;

        final notifier = container.read(chatNotifierProvider.notifier);
        final sendFuture = notifier.sendMessage('Start streaming');

        // Yield initial partial chunk
        controller.add('Partial output before stop...');
        await Future<void>.delayed(const Duration(milliseconds: 50));

        var state = container.read(chatNotifierProvider);
        expect(state.isStreaming, isTrue);
        expect(state.messages.last.text, 'Partial output before stop...');

        // User hits cancel
        notifier.cancelGeneration();
        controller.close();
        await sendFuture;

        state = container.read(chatNotifierProvider);
        expect(state.isLoading, isFalse);
        expect(state.isStreaming, isFalse);
        expect(state.errorMessage, isNull);
        expect(state.messages.last.text, 'Partial output before stop...');
        expect(state.messages.last.status, MessageStatus.cancelled);

        // Verify cancel token was cancelled
        expect(streamingProvider.lastCancelToken?.isCancelled, isTrue);

        // Verify provider health was NOT marked as serverUnavailable
        final health = container.read(
          providerHealthFamily(ProviderCatalog.geminiProviderId),
        );
        expect(health.status, isNot(ProviderHealthStatus.serverUnavailable));

        // Verify persisted state has partial text
        final persisted = await repository.getMessages(state.conversationId!);
        expect(persisted.last.text, 'Partial output before stop...');
      },
    );

    test(
      'stream error retains partial output, marks status error, and records health failure',
      () async {
        final controller = StreamController<String>();
        streamingProvider.streamController = controller;

        final notifier = container.read(chatNotifierProvider.notifier);
        final sendFuture = notifier.sendMessage('Generate');

        controller.add('Beginning of thought...');
        await Future<void>.delayed(const Duration(milliseconds: 50));

        controller.addError(
          const AiServerException(
            '500 Server error mid-stream',
            statusCode: 500,
          ),
        );
        await sendFuture;

        final state = container.read(chatNotifierProvider);
        expect(state.isLoading, isFalse);
        expect(state.isStreaming, isFalse);
        expect(state.errorMessage, contains('500 Server error mid-stream'));
        expect(state.messages.last.text, 'Beginning of thought...');
        expect(state.messages.last.status, MessageStatus.error);

        // Verify health recorded as failed
        final health = container.read(
          providerHealthFamily(ProviderCatalog.geminiProviderId),
        );
        expect(health.status, ProviderHealthStatus.serverUnavailable);
      },
    );

    test('switching conversation cleanly aborts active stream', () async {
      final controller = StreamController<String>();
      streamingProvider.streamController = controller;

      final notifier = container.read(chatNotifierProvider.notifier);
      final sendFuture = notifier.sendMessage('Stream in conv 1');

      // Wait for initial DB setup and streaming start
      await Future<void>.delayed(const Duration(milliseconds: 50));
      controller.add('Chunk 1');
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(container.read(chatNotifierProvider).isStreaming, isTrue);

      // Switch conversation
      final conv2 = await repository.createConversation(
        id: 'conv-2',
        title: 'Conversation 2',
      );
      await notifier.loadConversation(conv2.id);
      controller.close();
      await sendFuture;

      // Stream must be aborted
      expect(streamingProvider.lastCancelToken?.isCancelled, isTrue);
      expect(container.read(chatNotifierProvider).conversationId, 'conv-2');
      expect(container.read(chatNotifierProvider).isStreaming, isFalse);
    });

    test('newConversation cleanly aborts active stream', () async {
      final controller = StreamController<String>();
      streamingProvider.streamController = controller;

      final notifier = container.read(chatNotifierProvider.notifier);
      final sendFuture = notifier.sendMessage('Stream before new conv');

      // Wait for initial DB setup and streaming start
      await Future<void>.delayed(const Duration(milliseconds: 50));
      controller.add('Chunk 1');
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(container.read(chatNotifierProvider).isStreaming, isTrue);

      // Start new conversation
      notifier.newConversation();
      controller.close();
      await sendFuture;

      expect(streamingProvider.lastCancelToken?.isCancelled, isTrue);
      expect(container.read(chatNotifierProvider).conversationId, isNull);
      expect(container.read(chatNotifierProvider).isStreaming, isFalse);
    });
  });
}
