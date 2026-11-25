import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ai_core/app_providers.dart';
import 'package:ai_core/models/ai_provider_model.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/providers/conversation_providers.dart';
import 'package:ai_core/repositories/conversation_repository.dart';
import 'package:ai_core/services/api_key_storage.dart';
import 'package:ai_core/services/database_service.dart';
import 'package:ai_core/services/openrouter_service.dart';
import 'package:ai_core/services/provider_registry.dart';

class _MockGatewayAdapter implements HttpClientAdapter {
  _MockGatewayAdapter({required this.handler});

  Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

class _InMemorySecureStorage extends FlutterSecureStorage {
  final Map<String, String> _data = {};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _data[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value != null) _data[key] = value;
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _data.remove(key);
  }
}

void main() {
  sqfliteFfiInit();

  group('ChatNotifier Backend Gateway Integration Tests', () {
    late DatabaseService dbService;
    late ConversationRepository repository;
    late _InMemorySecureStorage secureStorage;
    late Dio gatewayDio;
    late _MockGatewayAdapter mockAdapter;
    late BackendGatewayService gatewayService;
    late ProviderContainer container;

    setUp(() {
      dbService = DatabaseService(
        databaseFactory: databaseFactoryFfi,
        customDbPath: inMemoryDatabasePath,
      );
      repository = ConversationRepository(databaseService: dbService);
      secureStorage = _InMemorySecureStorage();

      gatewayDio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'));
      mockAdapter = _MockGatewayAdapter(
        handler: (options) async {
          return ResponseBody.fromString('{}', 200);
        },
      );
      gatewayDio.httpClientAdapter = mockAdapter;
      gatewayService = BackendGatewayService(dio: gatewayDio);

      final gatewayRegistry = AiProviderRegistry.withGateway(
        gatewayService: gatewayService,
        openRouterService: OpenRouterService(
          apiKeyStorage: ApiKeyStorage(storage: secureStorage),
        ),
      );

      container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
          secureStorageProvider.overrideWithValue(secureStorage),
          aiProviderRegistryProvider.overrideWithValue(gatewayRegistry),
          backendGatewayServiceProvider.overrideWithValue(gatewayService),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await dbService.close();
    });

    test(
      'ChatNotifier routes Gemini request through GatewayProviderAdapter and streams tokens & usage',
      () async {
        mockAdapter.handler = (options) async {
          expect(options.path, equals('/v1/chat/completions'));
          final body = options.data as Map<String, dynamic>;
          expect(body['provider'], equals('gemini'));
          expect(body['stream'], isTrue);

          final ssePayload = [
            'event: text_delta\n',
            'data: {"type": "text_delta", "text": "Gateway response: "}\n\n',
            'event: text_delta\n',
            'data: {"type": "text_delta", "text": "Success!"}\n\n',
            'event: usage\n',
            'data: {"type": "usage", "prompt_tokens": 15, "completion_tokens": 5, "total_tokens": 20, "cached_tokens": 0, "reasoning_tokens": 0}\n\n',
            'event: done\n',
            'data: {"type": "done", "finish_reason": "stop"}\n\n',
          ].join();

          final stream = Stream.value(
            Uint8List.fromList(utf8.encode(ssePayload)),
          );
          return ResponseBody(
            stream,
            200,
            headers: {
              Headers.contentTypeHeader: ['text/event-stream'],
            },
          );
        };

        final notifier = container.read(chatNotifierProvider.notifier);

        await notifier.sendMessage('Hello via Gateway');

        final state = container.read(chatNotifierProvider);
        expect(state.isLoading, isFalse);
        expect(state.isStreaming, isFalse);
        expect(state.errorMessage, isNull);
        expect(state.messages, hasLength(2));

        final userMsg = state.messages[0];
        final assistantMsg = state.messages[1];

        expect(userMsg.isUser, isTrue);
        expect(userMsg.text, equals('Hello via Gateway'));
        expect(assistantMsg.isUser, isFalse);
        expect(assistantMsg.text, equals('Gateway response: Success!'));
        expect(assistantMsg.status, equals(MessageStatus.completed));

        // Verify authoritative token usage was persisted in SQLite
        final usages = await repository.getTokenUsagesForMessage(
          assistantMsg.id,
        );
        expect(usages, hasLength(1));
        final usage = usages.first;
        expect(usage.promptTokens, equals(15));
        expect(usage.completionTokens, equals(5));
        expect(usage.totalTokens, equals(20));
        expect(usage.status, equals(TokenUsageStatus.reported));
        expect(usage.providerId, equals('gemini'));
      },
    );

    test(
      'ChatNotifier routes OpenAI request through GatewayProviderAdapter and handles cancellation',
      () async {
        final controller = StreamController<Uint8List>();

        mockAdapter.handler = (options) async {
          expect(options.path, equals('/v1/chat/completions'));
          final body = options.data as Map<String, dynamic>;
          expect(body['provider'], equals('openai'));

          controller.add(
            Uint8List.fromList(
              utf8.encode(
                'event: text_delta\ndata: {"type": "text_delta", "text": "Initial stream "}\n\n',
              ),
            ),
          );

          return ResponseBody(
            controller.stream,
            200,
            headers: {
              Headers.contentTypeHeader: ['text/event-stream'],
            },
          );
        };

        final notifier = container.read(chatNotifierProvider.notifier);
        notifier.setProviderAndModel(
          ProviderCatalog.openAiProviderId,
          'gpt-4o-mini',
        );

        final sendFuture = notifier.sendMessage('Cancel me');

        // Wait briefly for first chunk to arrive
        await Future<void>.delayed(const Duration(milliseconds: 50));

        // Cancel stream
        notifier.cancelGeneration();
        controller.close();

        await sendFuture;

        final state = container.read(chatNotifierProvider);
        expect(state.isStreaming, isFalse);
        expect(state.messages, hasLength(2));
        expect(state.messages.last.status, equals(MessageStatus.cancelled));
        expect(state.messages.last.text, contains('Initial stream'));
      },
    );

    test(
      'OpenRouter provider remains direct and is not overridden by gateway adapter',
      () {
        final registry = container.read(aiProviderRegistryProvider);
        final openRouterProvider = registry.getProvider(
          ProviderCatalog.openRouterId,
        );

        expect(openRouterProvider, isA<OpenRouterService>());
        expect(openRouterProvider, isNot(isA<GatewayProviderAdapter>()));

        final geminiProvider = registry.getProvider(
          ProviderCatalog.geminiProviderId,
        );
        expect(geminiProvider, isA<GatewayProviderAdapter>());

        final openAiProvider = registry.getProvider(
          ProviderCatalog.openAiProviderId,
        );
        expect(openAiProvider, isA<GatewayProviderAdapter>());
      },
    );
  });
}
