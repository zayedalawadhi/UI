import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';
import 'models/ai_exception.dart';
import 'models/ai_provider_model.dart';
import 'models/chat_attachment.dart';
import 'models/chat_message.dart';
import 'providers/conversation_providers.dart';
import 'repositories/conversation_repository.dart';
import 'repositories/preset_repository.dart';
import 'services/ai_provider.dart';
import 'services/api_key_storage.dart';
import 'services/attachment_picker_service.dart';
import 'services/attachment_storage_service.dart';
import 'services/gemini_service.dart';
import 'services/openai_service.dart';
import 'services/openrouter_service.dart';
import 'services/prompt_composer.dart';
import 'services/provider_registry.dart';
import 'services/conversation_export_service.dart';
import 'services/share_service.dart';

import 'providers/gateway_providers.dart';
import 'providers/model_catalog_providers.dart';
import 'providers/preset_providers.dart';

export 'models/chat_attachment.dart';
export 'models/gateway_config.dart';
export 'models/gateway_models.dart';
export 'models/generation_config.dart';
export 'models/token_usage.dart';
export 'providers/gateway_providers.dart';
export 'providers/model_catalog_providers.dart';
export 'providers/preset_providers.dart';
export 'services/attachment_picker_service.dart';
export 'services/attachment_storage_service.dart';
export 'services/backend_gateway_service.dart';
export 'services/gateway_provider_adapter.dart';
export 'services/conversation_export_service.dart';
export 'services/share_service.dart';

/// Provider for the [ConversationExportService].
final conversationExportServiceProvider = Provider<ConversationExportService>((
  ref,
) {
  return ConversationExportService();
});

/// Provider for the [ShareService].
final shareServiceProvider = Provider<ShareService>((ref) {
  return const SharePlusService();
});

/// Provider for the managed [AttachmentStorageService].
final attachmentStorageServiceProvider = Provider<AttachmentStorageService>((
  ref,
) {
  return AttachmentStorageService();
});

/// Provider for the [AttachmentPickerService].
final attachmentPickerServiceProvider = Provider<AttachmentPickerService>((
  ref,
) {
  return const FileSelectorAttachmentPicker();
});

/// Exposes the platform secure storage instance.
final secureStorageProvider = Provider<FlutterSecureStorage>((ref) {
  return const FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );
});

/// Exposes the [ApiKeyStorage] service.
final apiKeyStorageProvider = Provider<ApiKeyStorage>((ref) {
  final storage = ref.watch(secureStorageProvider);
  return ApiKeyStorage(storage: storage);
});

/// Default network timeout configurations for AI provider REST requests.
const Duration _defaultConnectTimeout = Duration(seconds: 15);
const Duration _defaultSendTimeout = Duration(seconds: 15);
const Duration _defaultReceiveTimeout = Duration(seconds: 30);

/// Exposes a dedicated Dio HTTP client for Google Gemini.
final geminiDioProvider = Provider<Dio>((ref) {
  return Dio(
    BaseOptions(
      baseUrl: GeminiService.baseUrl,
      connectTimeout: _defaultConnectTimeout,
      sendTimeout: _defaultSendTimeout,
      receiveTimeout: _defaultReceiveTimeout,
      headers: {'Content-Type': 'application/json'},
    ),
  );
});

/// Exposes a dedicated Dio HTTP client for OpenAI.
final openAiDioProvider = Provider<Dio>((ref) {
  return Dio(
    BaseOptions(
      baseUrl: OpenAiService.baseUrl,
      connectTimeout: _defaultConnectTimeout,
      sendTimeout: _defaultSendTimeout,
      receiveTimeout: _defaultReceiveTimeout,
      headers: {'Content-Type': 'application/json'},
    ),
  );
});

/// Exposes a dedicated Dio HTTP client for OpenRouter.
final openRouterDioProvider = Provider<Dio>((ref) {
  return Dio(
    BaseOptions(
      baseUrl: OpenRouterService.baseUrl,
      connectTimeout: _defaultConnectTimeout,
      sendTimeout: _defaultSendTimeout,
      receiveTimeout: _defaultReceiveTimeout,
      headers: {
        'Content-Type': 'application/json',
        'HTTP-Referer': 'https://github.com/aicore',
        'X-Title': 'AI Core',
      },
    ),
  );
});

/// Generic/fallback Dio HTTP client provider.
final dioProvider = Provider<Dio>((ref) {
  return Dio(
    BaseOptions(
      connectTimeout: _defaultConnectTimeout,
      sendTimeout: _defaultSendTimeout,
      receiveTimeout: _defaultReceiveTimeout,
      headers: {'Content-Type': 'application/json'},
    ),
  );
});

/// Exposes the [GeminiService].
final geminiServiceProvider = Provider<GeminiService>((ref) {
  final storage = ref.watch(apiKeyStorageProvider);
  final dio = ref.watch(geminiDioProvider);
  return GeminiService(apiKeyStorage: storage, dio: dio);
});

/// Exposes the [OpenAiService].
final openAiServiceProvider = Provider<OpenAiService>((ref) {
  final storage = ref.watch(apiKeyStorageProvider);
  final dio = ref.watch(openAiDioProvider);
  return OpenAiService(apiKeyStorage: storage, dio: dio);
});

/// Exposes the [OpenRouterService].
final openRouterServiceProvider = Provider<OpenRouterService>((ref) {
  final storage = ref.watch(apiKeyStorageProvider);
  final dio = ref.watch(openRouterDioProvider);
  return OpenRouterService(apiKeyStorage: storage, dio: dio);
});

/// Exposes the central [AiProviderRegistry].
final aiProviderRegistryProvider = Provider<AiProviderRegistry>((ref) {
  final gemini = ref.watch(geminiServiceProvider);
  final openAi = ref.watch(openAiServiceProvider);
  final openRouter = ref.watch(openRouterServiceProvider);
  final gatewayConfig = ref.watch(gatewayConfigProvider);
  final gatewayService = ref.watch(backendGatewayServiceProvider);

  if (gatewayConfig.isEnabled) {
    return AiProviderRegistry.withGateway(
      gatewayService: gatewayService,
      openRouterService: openRouter,
    );
  }

  return AiProviderRegistry(
    geminiService: gemini,
    openAiService: openAi,
    openRouterService: openRouter,
  );
});

/// State of whether the Gemini API key is configured.
class ApiKeyStatusNotifier extends StateNotifier<AsyncValue<bool>> {
  ApiKeyStatusNotifier(this._storage, {this.onKeyChanged})
    : super(const AsyncValue.loading()) {
    checkKey();
  }

  final ApiKeyStorage _storage;
  final void Function(bool hasKey)? onKeyChanged;

  Future<void> checkKey() async {
    state = const AsyncValue.loading();
    try {
      final hasKey = await _storage.hasApiKey();
      if (!mounted) return;
      state = AsyncValue.data(hasKey);
    } catch (e, st) {
      if (!mounted) return;
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> saveKey(String key) async {
    await _storage.saveApiKey(key);
    await checkKey();
    onKeyChanged?.call(true);
  }

  Future<void> deleteKey() async {
    await _storage.deleteApiKey();
    await checkKey();
    onKeyChanged?.call(false);
  }
}

/// Provider for Gemini API key presence status.
final apiKeyStatusProvider =
    StateNotifierProvider<ApiKeyStatusNotifier, AsyncValue<bool>>((ref) {
      final storage = ref.watch(apiKeyStorageProvider);
      return ApiKeyStatusNotifier(
        storage,
        onKeyChanged: (hasKey) {
          ref.read(geminiHealthProvider.notifier).invalidateOnKeyChange(hasKey);
        },
      );
    });

/// State of whether the OpenAI API key is configured.
class OpenAiKeyStatusNotifier extends StateNotifier<AsyncValue<bool>> {
  OpenAiKeyStatusNotifier(this._storage, {this.onKeyChanged})
    : super(const AsyncValue.loading()) {
    checkKey();
  }

  final ApiKeyStorage _storage;
  final void Function(bool hasKey)? onKeyChanged;

  Future<void> checkKey() async {
    state = const AsyncValue.loading();
    try {
      final hasKey = await _storage.hasOpenAiApiKey();
      if (!mounted) return;
      state = AsyncValue.data(hasKey);
    } catch (e, st) {
      if (!mounted) return;
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> saveKey(String key) async {
    await _storage.saveOpenAiApiKey(key);
    await checkKey();
    onKeyChanged?.call(true);
  }

  Future<void> deleteKey() async {
    await _storage.deleteOpenAiApiKey();
    await checkKey();
    onKeyChanged?.call(false);
  }
}

/// Provider for OpenAI API key presence status.
final openAiKeyStatusProvider =
    StateNotifierProvider<OpenAiKeyStatusNotifier, AsyncValue<bool>>((ref) {
      final storage = ref.watch(apiKeyStorageProvider);
      return OpenAiKeyStatusNotifier(
        storage,
        onKeyChanged: (hasKey) {
          ref.read(openAiHealthProvider.notifier).invalidateOnKeyChange(hasKey);
        },
      );
    });

/// State of whether the OpenRouter API key is configured.
class OpenRouterKeyStatusNotifier extends StateNotifier<AsyncValue<bool>> {
  OpenRouterKeyStatusNotifier(this._storage, {this.onKeyChanged})
    : super(const AsyncValue.loading()) {
    checkKey();
  }

  final ApiKeyStorage _storage;
  final void Function(bool hasKey)? onKeyChanged;

  Future<void> checkKey() async {
    state = const AsyncValue.loading();
    try {
      final hasKey = await _storage.hasOpenRouterApiKey();
      if (!mounted) return;
      state = AsyncValue.data(hasKey);
    } catch (e, st) {
      if (!mounted) return;
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> saveKey(String key) async {
    await _storage.saveOpenRouterApiKey(key);
    await checkKey();
    onKeyChanged?.call(true);
  }

  Future<void> deleteKey() async {
    await _storage.deleteOpenRouterApiKey();
    await checkKey();
    onKeyChanged?.call(false);
  }
}

/// Provider for OpenRouter API key presence status.
final openRouterKeyStatusProvider =
    StateNotifierProvider<OpenRouterKeyStatusNotifier, AsyncValue<bool>>((ref) {
      final storage = ref.watch(apiKeyStorageProvider);
      return OpenRouterKeyStatusNotifier(
        storage,
        onKeyChanged: (hasKey) {
          ref
              .read(openRouterHealthProvider.notifier)
              .invalidateOnKeyChange(hasKey);
        },
      );
    });

// =============================================================================
// Phase 4.2: Health and Dynamic Catalog Providers
// =============================================================================

/// Health and connection state provider for Google Gemini.
final geminiHealthProvider =
    StateNotifierProvider<ProviderHealthNotifier, ProviderHealthState>((ref) {
      final gemini = ref.watch(geminiServiceProvider);
      return ProviderHealthNotifier(
        providerId: ProviderCatalog.geminiProviderId,
        provider: gemini,
      );
    });

/// Health and connection state provider for OpenAI.
final openAiHealthProvider =
    StateNotifierProvider<ProviderHealthNotifier, ProviderHealthState>((ref) {
      final openAi = ref.watch(openAiServiceProvider);
      return ProviderHealthNotifier(
        providerId: ProviderCatalog.openAiProviderId,
        provider: openAi,
      );
    });

/// Health and connection state provider for OpenRouter.
final openRouterHealthProvider =
    StateNotifierProvider<ProviderHealthNotifier, ProviderHealthState>((ref) {
      final openRouter = ref.watch(openRouterServiceProvider);
      return ProviderHealthNotifier(
        providerId: ProviderCatalog.openRouterId,
        provider: openRouter,
      );
    });

/// Dynamic model catalog provider for Google Gemini.
final geminiCatalogProvider =
    StateNotifierProvider<ProviderCatalogNotifier, ProviderCatalogState>((ref) {
      final gemini = ref.watch(geminiServiceProvider);
      final healthNotifier = ref.watch(geminiHealthProvider.notifier);
      return ProviderCatalogNotifier(
        providerId: ProviderCatalog.geminiProviderId,
        provider: gemini,
        initialDefaults: ProviderCatalog.geminiModels,
        healthNotifier: healthNotifier,
      );
    });

/// Dynamic model catalog provider for OpenAI.
final openAiCatalogProvider =
    StateNotifierProvider<ProviderCatalogNotifier, ProviderCatalogState>((ref) {
      final openAi = ref.watch(openAiServiceProvider);
      final healthNotifier = ref.watch(openAiHealthProvider.notifier);
      return ProviderCatalogNotifier(
        providerId: ProviderCatalog.openAiProviderId,
        provider: openAi,
        initialDefaults: ProviderCatalog.openAiModels,
        healthNotifier: healthNotifier,
      );
    });

/// Dynamic model catalog provider for OpenRouter.
final openRouterCatalogProvider =
    StateNotifierProvider<ProviderCatalogNotifier, ProviderCatalogState>((ref) {
      final openRouter = ref.watch(openRouterServiceProvider);
      final healthNotifier = ref.watch(openRouterHealthProvider.notifier);
      return ProviderCatalogNotifier(
        providerId: ProviderCatalog.openRouterId,
        provider: openRouter,
        initialDefaults: ProviderCatalog.openRouterModels,
        healthNotifier: healthNotifier,
      );
    });

/// Family provider resolving [ProviderCatalogState] by provider ID.
final providerCatalogFamily = Provider.family<ProviderCatalogState, String>((
  ref,
  providerId,
) {
  switch (providerId.toLowerCase()) {
    case ProviderCatalog.openAiProviderId:
      return ref.watch(openAiCatalogProvider);
    case ProviderCatalog.openRouterId:
      return ref.watch(openRouterCatalogProvider);
    case ProviderCatalog.geminiProviderId:
    default:
      return ref.watch(geminiCatalogProvider);
  }
});

/// Family provider resolving [ProviderHealthState] by provider ID.
final providerHealthFamily = Provider.family<ProviderHealthState, String>((
  ref,
  providerId,
) {
  switch (providerId.toLowerCase()) {
    case ProviderCatalog.openAiProviderId:
      return ref.watch(openAiHealthProvider);
    case ProviderCatalog.openRouterId:
      return ref.watch(openRouterHealthProvider);
    case ProviderCatalog.geminiProviderId:
    default:
      return ref.watch(geminiHealthProvider);
  }
});

/// Resolves the [ProviderCatalogNotifier] for the given [providerId].
ProviderCatalogNotifier getProviderCatalogNotifier(
  dynamic ref,
  String providerId,
) {
  return switch (providerId.toLowerCase()) {
    ProviderCatalog.openAiProviderId => ref.read(
      openAiCatalogProvider.notifier,
    ),
    ProviderCatalog.openRouterId => ref.read(
      openRouterCatalogProvider.notifier,
    ),
    _ => ref.read(geminiCatalogProvider.notifier),
  };
}

/// Resolves the [ProviderHealthNotifier] for the given [providerId].
ProviderHealthNotifier getProviderHealthNotifier(
  dynamic ref,
  String providerId,
) {
  return switch (providerId.toLowerCase()) {
    ProviderCatalog.openAiProviderId => ref.read(openAiHealthProvider.notifier),
    ProviderCatalog.openRouterId => ref.read(openRouterHealthProvider.notifier),
    _ => ref.read(geminiHealthProvider.notifier),
  };
}

/// Immutable state representing the active chat conversation.
class ChatState {
  const ChatState({
    this.conversationId,
    this.messages = const [],
    this.pendingAttachments = const [],
    this.isLoading = false,
    this.isStreaming = false,
    this.errorMessage,
    this.providerId = ProviderCatalog.geminiProviderId,
    this.modelId = ProviderCatalog.geminiDefaultModel,
    this.systemInstruction,
    this.presetId,
    this.generationConfig,
  });

  /// Active conversation ID in SQLite, or null if currently in an unsaved session.
  final String? conversationId;
  final List<ChatMessage> messages;

  /// Temporary attachments selected in the composer that have not yet been sent.
  final List<ChatAttachment> pendingAttachments;

  final bool isLoading;

  /// True when tokens are currently streaming from the active AI provider.
  final bool isStreaming;
  final String? errorMessage;

  /// Active AI provider for this conversation session ('gemini', 'openai', or 'openrouter').
  final String providerId;

  /// Active model ID for this conversation session.
  final String modelId;

  /// Optional custom system instruction for this conversation.
  final String? systemInstruction;

  /// Optional referenced persona preset ID.
  final String? presetId;

  /// Optional model generation hyperparameters for this conversation.
  final GenerationConfig? generationConfig;

  ChatState copyWith({
    String? conversationId,
    bool clearConversationId = false,
    List<ChatMessage>? messages,
    List<ChatAttachment>? pendingAttachments,
    bool clearPendingAttachments = false,
    bool? isLoading,
    bool? isStreaming,
    String? errorMessage,
    bool clearError = false,
    String? providerId,
    String? modelId,
    String? systemInstruction,
    bool clearSystemInstruction = false,
    String? presetId,
    bool clearPresetId = false,
    GenerationConfig? generationConfig,
    bool clearGenerationConfig = false,
  }) {
    return ChatState(
      conversationId: clearConversationId
          ? null
          : (conversationId ?? this.conversationId),
      messages: messages ?? this.messages,
      pendingAttachments: clearPendingAttachments
          ? const []
          : (pendingAttachments ?? this.pendingAttachments),
      isLoading: isLoading ?? this.isLoading,
      isStreaming: isStreaming ?? this.isStreaming,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      providerId: providerId ?? this.providerId,
      modelId: modelId ?? this.modelId,
      systemInstruction: clearSystemInstruction
          ? null
          : (systemInstruction ?? this.systemInstruction),
      presetId: clearPresetId ? null : (presetId ?? this.presetId),
      generationConfig: clearGenerationConfig
          ? null
          : (generationConfig ?? this.generationConfig),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ChatState &&
        other.conversationId == conversationId &&
        other.isLoading == isLoading &&
        other.isStreaming == isStreaming &&
        other.errorMessage == errorMessage &&
        other.providerId == providerId &&
        other.modelId == modelId &&
        other.systemInstruction == systemInstruction &&
        other.presetId == presetId &&
        other.generationConfig == generationConfig &&
        listEquals(other.messages, messages) &&
        listEquals(other.pendingAttachments, pendingAttachments);
  }

  @override
  int get hashCode => Object.hash(
    conversationId,
    isLoading,
    isStreaming,
    errorMessage,
    providerId,
    modelId,
    systemInstruction,
    presetId,
    generationConfig,
    Object.hashAll(messages),
    Object.hashAll(pendingAttachments),
  );
}

/// Manages active chat messages, requests, multi-provider dispatch, and SQLite persistence.
class ChatNotifier extends StateNotifier<ChatState> {
  ChatNotifier({
    AiProviderRegistry? providerRegistry,
    GeminiService? geminiService,
    required ConversationRepository conversationRepository,
    PresetRepository? presetRepository,
    AttachmentStorageService? storageService,
    AttachmentPickerService? pickerService,
    required Ref ref,
    String initialProviderId = ProviderCatalog.geminiProviderId,
    String initialModelId = ProviderCatalog.geminiDefaultModel,
    String? initialSystemInstruction,
    String? initialPresetId,
    GenerationConfig? initialGenerationConfig,
  }) : _providerRegistry =
           providerRegistry ??
           (geminiService != null
               ? AiProviderRegistry(
                   geminiService: geminiService,
                   openAiService: OpenAiService(apiKeyStorage: ApiKeyStorage()),
                   openRouterService: OpenRouterService(
                     apiKeyStorage: ApiKeyStorage(),
                   ),
                 )
               : null),
       _geminiService = geminiService,
       _conversationRepository = conversationRepository,
       _presetRepository = presetRepository ?? PresetRepository(),
       _storageService = storageService ?? AttachmentStorageService(),
       _pickerService = pickerService ?? const FileSelectorAttachmentPicker(),
       _ref = ref,
       super(
         ChatState(
           providerId: initialProviderId,
           modelId: initialModelId,
           systemInstruction: initialSystemInstruction,
           presetId: initialPresetId,
           generationConfig: initialGenerationConfig,
         ),
       );

  final AiProviderRegistry? _providerRegistry;
  final GeminiService? _geminiService;
  final ConversationRepository _conversationRepository;
  final PresetRepository _presetRepository;
  final AttachmentStorageService _storageService;
  final AttachmentPickerService _pickerService;
  final Ref _ref;

  CancelToken? _activeCancelToken;

  /// Context window limit policy:
  /// Retains full conversation in SQLite database, but sends up to the most
  /// recent 30 messages to the AI provider to stay well within token limits and avoid latency spikes.
  static const int maxContextMessages = 30;

  /// Cancels the currently active in-flight AI response stream.
  void cancelGeneration() {
    if (_activeCancelToken != null && !_activeCancelToken!.isCancelled) {
      _activeCancelToken!.cancel('User cancelled generation');
    }
  }

  @override
  void dispose() {
    _activeCancelToken?.cancel();
    super.dispose();
  }

  /// Resolves the provider instance for [providerId].
  AiProvider _getProvider(String providerId) {
    if (_providerRegistry != null &&
        _providerRegistry.hasProvider(providerId)) {
      return _providerRegistry.getProvider(providerId);
    }
    if (_geminiService != null &&
        providerId == ProviderCatalog.geminiProviderId) {
      return _geminiService;
    }
    if (_providerRegistry != null) {
      return _providerRegistry.getProvider(providerId);
    }
    throw StateError('No AI provider available for "$providerId".');
  }

  /// Sets the provider and model for the upcoming or active conversation.
  /// If the conversation is already in progress (messages exist), the selection is locked
  /// to preserve context integrity and formatting continuity.
  void setProviderAndModel(String providerId, String modelId) {
    if (state.isLoading) return;
    if (state.messages.isNotEmpty) return;
    state = state.copyWith(providerId: providerId, modelId: modelId);
  }

  void _recordHealthSuccess(String providerId) {
    try {
      final notifier = switch (providerId.toLowerCase()) {
        ProviderCatalog.openAiProviderId => _ref.read(
          openAiHealthProvider.notifier,
        ),
        ProviderCatalog.openRouterId => _ref.read(
          openRouterHealthProvider.notifier,
        ),
        _ => _ref.read(geminiHealthProvider.notifier),
      };
      notifier.recordSuccess();
    } catch (_) {}
  }

  void _recordHealthFailure(String providerId, Object error) {
    try {
      final notifier = switch (providerId.toLowerCase()) {
        ProviderCatalog.openAiProviderId => _ref.read(
          openAiHealthProvider.notifier,
        ),
        ProviderCatalog.openRouterId => _ref.read(
          openRouterHealthProvider.notifier,
        ),
        _ => _ref.read(geminiHealthProvider.notifier),
      };
      notifier.recordFailure(error);
    } catch (_) {}
  }

  /// Safely deletes physical files for any unpersisted attachments in [state.pendingAttachments].
  /// Never deletes files that are already attached to a persisted message.
  Future<void> _discardPendingAttachments() async {
    final pending = List<ChatAttachment>.from(state.pendingAttachments);
    if (pending.isEmpty) return;
    for (final att in pending) {
      if (att.messageId == null && att.filePath.isNotEmpty) {
        try {
          await _storageService.deleteAttachmentFile(att.filePath);
        } catch (_) {}
      }
    }
  }

  /// Loads a saved conversation by [conversationId] from SQLite.
  /// Automatically restores the conversation's saved provider, model, system instruction, and persona preset.
  Future<void> loadConversation(String conversationId) async {
    cancelGeneration();
    await _discardPendingAttachments();
    state = state.copyWith(
      isLoading: true,
      isStreaming: false,
      clearError: true,
    );
    try {
      final conv = await _conversationRepository.getConversationById(
        conversationId,
      );
      final messages = await _conversationRepository.getMessages(
        conversationId,
      );

      final providerId = conv?.providerId ?? ProviderCatalog.geminiProviderId;
      final modelId = conv?.modelId ?? ProviderCatalog.geminiDefaultModel;
      final systemInstruction = conv?.systemInstruction;
      final presetId = conv?.presetId;
      final generationConfig = conv?.generationConfig;

      state = ChatState(
        conversationId: conversationId,
        messages: messages,
        providerId: providerId,
        modelId: modelId,
        systemInstruction: systemInstruction,
        presetId: presetId,
        generationConfig:
            (generationConfig != null && !generationConfig.isUnset)
            ? generationConfig
            : null,
        pendingAttachments: const [],
        isLoading: false,
        isStreaming: false,
      );
      _ref.read(activeConversationIdProvider.notifier).state = conversationId;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        isStreaming: false,
        errorMessage: 'Failed to load conversation: $e',
      );
    }
  }

  /// Resets the chat interface to a fresh, unsaved conversation state.
  void newConversation({
    String? providerId,
    String? modelId,
    String? systemInstruction,
    String? presetId,
    GenerationConfig? generationConfig,
  }) {
    cancelGeneration();
    _discardPendingAttachments();
    final targetProvider = providerId ?? state.providerId;
    final targetModel =
        modelId ??
        (providerId != null
            ? (ProviderCatalog.getProvider(providerId)?.defaultModelId ??
                  ProviderCatalog.geminiDefaultModel)
            : state.modelId);

    state = ChatState(
      providerId: targetProvider,
      modelId: targetModel,
      systemInstruction: systemInstruction,
      presetId: presetId,
      generationConfig: generationConfig,
      pendingAttachments: const [],
    );
    _ref.read(activeConversationIdProvider.notifier).state = null;
  }

  /// Picks multiple files using [_pickerService], imports and validates them using [_storageService],
  /// and adds them to [state.pendingAttachments] (up to max 5 total attachments).
  Future<void> pickAndAddAttachments() async {
    if (state.isLoading) return;
    final currentCount = state.pendingAttachments.length;
    if (currentCount >= AttachmentStorageService.maxAttachmentsPerMessage) {
      state = state.copyWith(
        errorMessage:
            'Maximum ${AttachmentStorageService.maxAttachmentsPerMessage} attachments allowed per message.',
      );
      return;
    }

    try {
      final pickedFiles = await _pickerService.pickFiles(
        allowedExtensions: AttachmentStorageService.supportedExtensions,
      );
      if (pickedFiles.isEmpty) return;

      final remainingSlots =
          AttachmentStorageService.maxAttachmentsPerMessage - currentCount;
      final filesToProcess = pickedFiles.take(remainingSlots).toList();
      if (pickedFiles.length > remainingSlots) {
        state = state.copyWith(
          errorMessage:
              'Only $remainingSlots more attachment(s) could be added (max ${AttachmentStorageService.maxAttachmentsPerMessage}).',
        );
      }

      final newAttachments = <ChatAttachment>[];
      for (final file in filesToProcess) {
        try {
          final originalName = file.uri.pathSegments.isNotEmpty
              ? file.uri.pathSegments.last
              : null;
          final attachment = await _storageService.importAndValidateFile(
            sourcePath: file.path,
            originalName: originalName,
          );
          newAttachments.add(attachment);
        } catch (e) {
          state = state.copyWith(
            errorMessage: e.toString().replaceFirst(
              RegExp(r'^Exception:\s*'),
              '',
            ),
          );
        }
      }

      if (newAttachments.isNotEmpty && mounted) {
        state = state.copyWith(
          pendingAttachments: [...state.pendingAttachments, ...newAttachments],
        );
      }
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to pick attachments: $e');
    }
  }

  /// Adds a validated [ChatAttachment] directly to pending attachments (useful for tests or drag-and-drop).
  void addPendingAttachment(ChatAttachment attachment) {
    if (state.pendingAttachments.length >=
        AttachmentStorageService.maxAttachmentsPerMessage) {
      state = state.copyWith(
        errorMessage:
            'Maximum ${AttachmentStorageService.maxAttachmentsPerMessage} attachments allowed per message.',
      );
      return;
    }
    state = state.copyWith(
      pendingAttachments: [...state.pendingAttachments, attachment],
    );
  }

  /// Removes an attachment from pending attachments and cleans up its file if not attached to any message.
  Future<void> removePendingAttachment(String attachmentId) async {
    final toRemove = state.pendingAttachments.firstWhere(
      (a) => a.id == attachmentId,
      orElse: () => const ChatAttachment(
        id: '',
        fileName: '',
        localPath: '',
        mimeType: '',
        fileSize: 0,
      ),
    );
    if (toRemove.id.isNotEmpty) {
      state = state.copyWith(
        pendingAttachments: state.pendingAttachments
            .where((a) => a.id != attachmentId)
            .toList(),
      );
      if (toRemove.messageId == null) {
        try {
          await _storageService.deleteAttachmentFile(toRemove.filePath);
        } catch (_) {}
      }
    }
  }

  /// Clears all pending attachments and cleans up their temp files.
  Future<void> clearPendingAttachments() async {
    final pending = List<ChatAttachment>.from(state.pendingAttachments);
    state = state.copyWith(pendingAttachments: const []);
    for (final att in pending) {
      if (att.messageId == null && att.filePath.isNotEmpty) {
        try {
          await _storageService.deleteAttachmentFile(att.filePath);
        } catch (_) {}
      }
    }
  }

  /// Updates the active conversation's system instruction and/or persona preset ID.
  Future<void> updateConversationInstruction({
    String? systemInstruction,
    bool clearSystemInstruction = false,
    String? presetId,
    bool clearPresetId = false,
  }) async {
    final newInstruction = clearSystemInstruction
        ? null
        : (systemInstruction ?? state.systemInstruction);
    final newPresetId = clearPresetId ? null : (presetId ?? state.presetId);

    state = state.copyWith(
      systemInstruction: newInstruction,
      clearSystemInstruction: clearSystemInstruction,
      presetId: newPresetId,
      clearPresetId: clearPresetId,
    );

    final activeConvId = state.conversationId;
    if (activeConvId != null && activeConvId.isNotEmpty) {
      try {
        await _conversationRepository.updateSystemInstruction(
          activeConvId,
          systemInstruction: newInstruction,
          presetId: newPresetId,
        );
      } catch (_) {}
    }
  }

  /// Updates the active conversation's model generation hyperparameters.
  Future<void> updateGenerationConfig(GenerationConfig? config) async {
    config?.validate();
    final isUnset = config == null || config.isUnset;
    state = state.copyWith(
      generationConfig: isUnset ? null : config,
      clearGenerationConfig: isUnset,
    );

    final activeConvId = state.conversationId;
    if (activeConvId != null && activeConvId.isNotEmpty) {
      try {
        await _conversationRepository.updateGenerationConfig(
          activeConvId,
          temperature: config?.temperature,
          clearTemperature: config?.temperature == null,
          topP: config?.topP,
          clearTopP: config?.topP == null,
          maxOutputTokens: config?.maxOutputTokens,
          clearMaxOutputTokens: config?.maxOutputTokens == null,
        );
      } catch (_) {}
    }
  }

  /// Sends a new message in the conversation.
  ///
  /// Automatically creates a SQLite conversation record on the first message
  /// with the configured provider and model, persists the user prompt as pending,
  /// streams response chunks from the active AI provider, and persists the model response as completed.
  Future<void> sendMessage(String text) async {
    final trimmed = text.trim();
    if ((trimmed.isEmpty && state.pendingAttachments.isEmpty) ||
        state.isLoading) {
      return;
    }

    final attachmentsToSend = List<ChatAttachment>.from(
      state.pendingAttachments,
    );

    state = state.copyWith(
      isLoading: true,
      isStreaming: true,
      clearError: true,
    );

    String activeConvId = state.conversationId ?? '';

    // 1. If there is no active conversation yet, create one now with auto-generated title
    if (activeConvId.isEmpty) {
      try {
        final title = trimmed.isNotEmpty
            ? _conversationRepository.generateTitleFromMessage(trimmed)
            : (attachmentsToSend.isNotEmpty
                  ? 'File: ${attachmentsToSend.first.fileName}'
                  : 'New Conversation');
        final newConv = await _conversationRepository.createConversation(
          title: title,
          providerId: state.providerId,
          modelId: state.modelId,
          systemInstruction: state.systemInstruction,
          presetId: state.presetId,
          temperature: state.generationConfig?.temperature,
          topP: state.generationConfig?.topP,
          maxOutputTokens: state.generationConfig?.maxOutputTokens,
        );
        activeConvId = newConv.id;
        state = state.copyWith(conversationId: activeConvId);
        _ref.read(activeConversationIdProvider.notifier).state = activeConvId;
      } catch (e) {
        state = state.copyWith(
          isLoading: false,
          isStreaming: false,
          errorMessage: 'Failed to create conversation: $e',
        );
        return;
      }
    }

    // 2. Build and persist user message immediately with pending status
    final userMessageId = '${DateTime.now().microsecondsSinceEpoch}_user';
    final userAttachments = attachmentsToSend
        .map((a) => a.copyWith(messageId: userMessageId))
        .toList();

    final userMessage = ChatMessage(
      id: userMessageId,
      conversationId: activeConvId,
      text: trimmed,
      isUser: true,
      timestamp: DateTime.now().toUtc(),
      status: MessageStatus.pending,
      attachments: userAttachments,
    );

    try {
      await _conversationRepository.saveMessage(userMessage);
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        isStreaming: false,
        errorMessage: 'Failed to save message: $e',
      );
      return;
    }

    // 3. Create assistant message placeholder in memory
    final assistantMessageId = '${DateTime.now().microsecondsSinceEpoch}_model';
    var assistantMessage = ChatMessage(
      id: assistantMessageId,
      conversationId: activeConvId,
      text: '',
      isUser: false,
      timestamp: DateTime.now().toUtc(),
      status: MessageStatus.pending,
    );

    // 4. Update in-memory state, clear pending attachments, and refresh conversations list
    state = state.copyWith(
      messages: [...state.messages, userMessage],
      pendingAttachments: const [],
      isLoading: true,
      isStreaming: true,
    );
    _ref.read(conversationsListProvider.notifier).loadConversations();

    // 5. Prepare context history (exclude in-flight assistant placeholder)
    final validHistory = state.messages
        .where(
          (m) =>
              (m.isCompleted || m.id == userMessage.id) &&
              m.id != assistantMessageId,
        )
        .toList();
    final historyToSend = validHistory.length > maxContextMessages
        ? validHistory.sublist(validHistory.length - maxContextMessages)
        : validHistory;

    final cancelToken = CancelToken();
    _activeCancelToken = cancelToken;

    var accumulatedText = '';
    var wasCancelled = false;
    TokenUsage? capturedUsage;

    try {
      // Resolve effective system instruction
      String? presetInstruction;
      if (state.presetId != null && state.presetId!.isNotEmpty) {
        final preset = await _presetRepository.getPresetById(state.presetId!);
        presetInstruction = preset?.systemInstruction;
      }

      final effectiveInstruction = PromptComposer.compose(
        presetInstruction: presetInstruction,
        customInstruction: state.systemInstruction,
      );

      final requestGenerationConfig = state.generationConfig;

      final provider = _getProvider(state.providerId);
      Stream<String> stream;
      try {
        stream = provider.sendMessageStream(
          history: historyToSend,
          modelId: state.modelId,
          cancelToken: cancelToken,
          systemInstruction: effectiveInstruction,
          generationConfig: requestGenerationConfig,
          onUsageReceived: (usage) {
            capturedUsage = usage;
          },
        );
      } catch (e) {
        if (e is! AiException && e is! GeminiException && e is! DioException) {
          // Safe fallback if mock / fake provider only implements sendMessage
          final fullText = await provider.sendMessage(
            history: historyToSend,
            modelId: state.modelId,
            systemInstruction: effectiveInstruction,
            generationConfig: requestGenerationConfig,
            onUsageReceived: (usage) {
              capturedUsage = usage;
            },
          );
          stream = Stream.value(fullText);
        } else {
          rethrow;
        }
      }

      await for (final chunk in stream) {
        if (cancelToken.isCancelled || state.conversationId != activeConvId) {
          wasCancelled = true;
          break;
        }

        accumulatedText += chunk;
        assistantMessage = assistantMessage.copyWith(text: accumulatedText);

        if (state.conversationId == activeConvId && mounted) {
          final updatedMessages = List<ChatMessage>.of(state.messages);
          final idx = updatedMessages.indexWhere(
            (m) => m.id == assistantMessageId,
          );
          if (idx != -1) {
            updatedMessages[idx] = assistantMessage;
          } else {
            updatedMessages.add(assistantMessage);
          }
          state = state.copyWith(messages: updatedMessages);
        }
      }
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel || cancelToken.isCancelled) {
        wasCancelled = true;
      } else {
        await _handleStreamError(
          error: e,
          userMessage: userMessage,
          assistantMessage: assistantMessage,
          accumulatedText: accumulatedText,
          activeConvId: activeConvId,
          capturedUsage: capturedUsage,
          attemptNumber: 1,
        );
        return;
      }
    } catch (e) {
      if (cancelToken.isCancelled) {
        wasCancelled = true;
      } else {
        await _handleStreamError(
          error: e,
          userMessage: userMessage,
          assistantMessage: assistantMessage,
          accumulatedText: accumulatedText,
          activeConvId: activeConvId,
          capturedUsage: capturedUsage,
          attemptNumber: 1,
        );
        return;
      }
    } finally {
      if (_activeCancelToken == cancelToken) {
        _activeCancelToken = null;
      }
    }

    if (wasCancelled || cancelToken.isCancelled) {
      await _handleStreamCancellation(
        userMessage: userMessage,
        assistantMessage: assistantMessage,
        accumulatedText: accumulatedText,
        activeConvId: activeConvId,
        capturedUsage: capturedUsage,
        attemptNumber: 1,
      );
      return;
    }

    // 6. Normal completion: verify non-empty text
    final finalText = accumulatedText.trim();
    if (finalText.isEmpty) {
      await _handleStreamError(
        error: const AiEmptyResponseException(
          'Empty response received from model.',
        ),
        userMessage: userMessage,
        assistantMessage: assistantMessage,
        accumulatedText: '',
        activeConvId: activeConvId,
        capturedUsage: capturedUsage,
        attemptNumber: 1,
      );
      return;
    }

    // 7. Persist completed response to SQLite
    await _conversationRepository.updateMessageStatus(
      userMessage.id,
      MessageStatus.completed,
    );

    final finalUsage = capturedUsage != null
        ? capturedUsage!.copyWith(
            id: capturedUsage!.id.isNotEmpty
                ? capturedUsage!.id
                : const Uuid().v4(),
            messageId: assistantMessageId,
            conversationId: activeConvId,
            providerId: state.providerId,
            modelId: state.modelId,
            attemptNumber: 1,
            isActive: true,
            status: TokenUsageStatus.reported,
          )
        : TokenUsage(
            id: const Uuid().v4(),
            messageId: assistantMessageId,
            conversationId: activeConvId,
            providerId: state.providerId,
            modelId: state.modelId,
            attemptNumber: 1,
            isActive: true,
            status: TokenUsageStatus.unavailable,
            createdAt: DateTime.now().toUtc(),
          );

    final finalModelMessage = assistantMessage.copyWith(
      text: finalText,
      status: MessageStatus.completed,
      tokenUsage: finalUsage,
    );
    await _conversationRepository.saveMessage(finalModelMessage);
    await _conversationRepository.saveTokenUsage(finalUsage);

    _recordHealthSuccess(state.providerId);

    if (state.conversationId == activeConvId && mounted) {
      final completedUserMessage = userMessage.copyWith(
        status: MessageStatus.completed,
      );
      final finalMessages = [
        for (final m in state.messages)
          if (m.id == userMessage.id)
            completedUserMessage
          else if (m.id == assistantMessage.id)
            finalModelMessage
          else
            m,
      ];
      state = state.copyWith(
        messages: finalMessages,
        isLoading: false,
        isStreaming: false,
      );
      _ref.read(conversationsListProvider.notifier).loadConversations();
    }
  }

  /// Retries sending a previously failed user message without duplicating it.
  Future<void> retryMessage(String messageId) async {
    if (state.isLoading) return;

    final messageIndex = state.messages.indexWhere((m) => m.id == messageId);
    if (messageIndex == -1) return;

    final targetMessage = state.messages[messageIndex];
    if (!targetMessage.isUser) return;

    final convId = targetMessage.conversationId ?? state.conversationId;
    if (convId == null || convId.isEmpty) return;

    final conv = await _conversationRepository.getConversationById(convId);
    final targetProviderId = conv?.providerId ?? state.providerId;
    final targetModelId = conv?.modelId ?? state.modelId;
    final targetPresetId = conv?.presetId ?? state.presetId;
    final targetCustomInstruction =
        conv?.systemInstruction ?? state.systemInstruction;

    String? presetInstruction;
    if (targetPresetId != null && targetPresetId.isNotEmpty) {
      final preset = await _presetRepository.getPresetById(targetPresetId);
      presetInstruction = preset?.systemInstruction;
    }

    final effectiveInstruction = PromptComposer.compose(
      presetInstruction: presetInstruction,
      customInstruction: targetCustomInstruction,
    );

    state = state.copyWith(
      isLoading: true,
      isStreaming: true,
      clearError: true,
    );

    // 1. Mark status as pending in SQLite and in-memory state
    await _conversationRepository.updateMessageStatus(
      messageId,
      MessageStatus.pending,
    );
    final pendingUserMessage = targetMessage.copyWith(
      status: MessageStatus.pending,
    );

    var currentMessages = [
      for (int i = 0; i < state.messages.length; i++)
        if (state.messages[i].id == messageId)
          pendingUserMessage
        else
          state.messages[i],
    ];

    // If there was an assistant message immediately following, preserve its ID for attempt accounting
    final priorAssistant =
        (messageIndex + 1 < currentMessages.length &&
            !currentMessages[messageIndex + 1].isUser)
        ? currentMessages[messageIndex + 1]
        : null;

    if (priorAssistant != null) {
      currentMessages.removeAt(messageIndex + 1);
    }

    final assistantMessageId =
        priorAssistant?.id ?? '${DateTime.now().microsecondsSinceEpoch}_model';
    final attemptNumber = await _conversationRepository.getNextAttemptNumber(
      assistantMessageId,
    );
    var assistantMessage = ChatMessage(
      id: assistantMessageId,
      conversationId: convId,
      text: '',
      isUser: false,
      timestamp: DateTime.now().toUtc(),
      status: MessageStatus.pending,
    );

    currentMessages = [
      ...currentMessages.sublist(0, messageIndex + 1),
      assistantMessage,
      ...currentMessages.sublist(messageIndex + 1),
    ];
    state = state.copyWith(
      messages: currentMessages,
      isLoading: true,
      isStreaming: true,
    );

    // 2. Prepare context up to target message
    final messagesUpToTarget = currentMessages.sublist(0, messageIndex + 1);
    final validHistory = messagesUpToTarget
        .where((m) => m.isCompleted || m.id == messageId)
        .toList();
    final historyToSend = validHistory.length > maxContextMessages
        ? validHistory.sublist(validHistory.length - maxContextMessages)
        : validHistory;

    final cancelToken = CancelToken();
    _activeCancelToken = cancelToken;

    var accumulatedText = '';
    var wasCancelled = false;
    TokenUsage? capturedUsage;

    try {
      final targetGenerationConfig = conv?.generationConfig;
      final provider = _getProvider(targetProviderId);
      Stream<String> stream;
      try {
        stream = provider.sendMessageStream(
          history: historyToSend,
          modelId: targetModelId,
          cancelToken: cancelToken,
          systemInstruction: effectiveInstruction,
          generationConfig: targetGenerationConfig,
          onUsageReceived: (usage) {
            capturedUsage = usage;
          },
        );
      } catch (e) {
        if (e is! AiException && e is! GeminiException && e is! DioException) {
          final fullText = await provider.sendMessage(
            history: historyToSend,
            modelId: targetModelId,
            systemInstruction: effectiveInstruction,
            generationConfig: targetGenerationConfig,
            onUsageReceived: (usage) {
              capturedUsage = usage;
            },
          );
          stream = Stream.value(fullText);
        } else {
          rethrow;
        }
      }

      await for (final chunk in stream) {
        if (cancelToken.isCancelled || state.conversationId != convId) {
          wasCancelled = true;
          break;
        }

        accumulatedText += chunk;
        assistantMessage = assistantMessage.copyWith(text: accumulatedText);

        if (state.conversationId == convId && mounted) {
          final updated = List<ChatMessage>.of(state.messages);
          final idx = updated.indexWhere((m) => m.id == assistantMessageId);
          if (idx != -1) {
            updated[idx] = assistantMessage;
          } else {
            updated.add(assistantMessage);
          }
          state = state.copyWith(messages: updated);
        }
      }
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel || cancelToken.isCancelled) {
        wasCancelled = true;
      } else {
        await _handleStreamError(
          error: e,
          userMessage: pendingUserMessage,
          assistantMessage: assistantMessage,
          accumulatedText: accumulatedText,
          activeConvId: convId,
          capturedUsage: capturedUsage,
          attemptNumber: attemptNumber,
          providerId: targetProviderId,
          modelId: targetModelId,
        );
        return;
      }
    } catch (e) {
      if (cancelToken.isCancelled) {
        wasCancelled = true;
      } else {
        await _handleStreamError(
          error: e,
          userMessage: pendingUserMessage,
          assistantMessage: assistantMessage,
          accumulatedText: accumulatedText,
          activeConvId: convId,
          capturedUsage: capturedUsage,
          attemptNumber: attemptNumber,
          providerId: targetProviderId,
          modelId: targetModelId,
        );
        return;
      }
    } finally {
      if (_activeCancelToken == cancelToken) {
        _activeCancelToken = null;
      }
    }

    if (wasCancelled || cancelToken.isCancelled) {
      await _handleStreamCancellation(
        userMessage: pendingUserMessage,
        assistantMessage: assistantMessage,
        accumulatedText: accumulatedText,
        activeConvId: convId,
        capturedUsage: capturedUsage,
        attemptNumber: attemptNumber,
        providerId: targetProviderId,
        modelId: targetModelId,
      );
      return;
    }

    final finalText = accumulatedText.trim();
    if (finalText.isEmpty) {
      await _handleStreamError(
        error: const AiEmptyResponseException(
          'Empty response received from model.',
        ),
        userMessage: pendingUserMessage,
        assistantMessage: assistantMessage,
        accumulatedText: '',
        activeConvId: convId,
        capturedUsage: capturedUsage,
        attemptNumber: attemptNumber,
        providerId: targetProviderId,
        modelId: targetModelId,
      );
      return;
    }

    await _conversationRepository.updateMessageStatus(
      messageId,
      MessageStatus.completed,
    );

    final finalUsage = capturedUsage != null
        ? capturedUsage!.copyWith(
            id: capturedUsage!.id.isNotEmpty
                ? capturedUsage!.id
                : const Uuid().v4(),
            messageId: assistantMessageId,
            conversationId: convId,
            providerId: targetProviderId,
            modelId: targetModelId,
            attemptNumber: attemptNumber,
            isActive: true,
            status: TokenUsageStatus.reported,
          )
        : TokenUsage(
            id: const Uuid().v4(),
            messageId: assistantMessageId,
            conversationId: convId,
            providerId: targetProviderId,
            modelId: targetModelId,
            attemptNumber: attemptNumber,
            isActive: true,
            status: TokenUsageStatus.unavailable,
            createdAt: DateTime.now().toUtc(),
          );

    final finalModelMessage = assistantMessage.copyWith(
      text: finalText,
      status: MessageStatus.completed,
      tokenUsage: finalUsage,
    );
    await _conversationRepository.saveMessage(finalModelMessage);
    await _conversationRepository.saveTokenUsage(finalUsage);

    _recordHealthSuccess(targetProviderId);

    if (state.conversationId == convId && mounted) {
      final completedUser = pendingUserMessage.copyWith(
        status: MessageStatus.completed,
      );
      final finalMessages = [
        for (final m in state.messages)
          if (m.id == messageId)
            completedUser
          else if (m.id == assistantMessage.id)
            finalModelMessage
          else
            m,
      ];
      state = state.copyWith(
        messages: finalMessages,
        isLoading: false,
        isStreaming: false,
      );
      _ref.read(conversationsListProvider.notifier).loadConversations();
    }
  }

  Future<void> _handleStreamCancellation({
    required ChatMessage userMessage,
    required ChatMessage assistantMessage,
    required String accumulatedText,
    required String activeConvId,
    TokenUsage? capturedUsage,
    int attemptNumber = 1,
    String? providerId,
    String? modelId,
  }) async {
    final effectiveProvider = providerId ?? state.providerId;
    final effectiveModel = modelId ?? state.modelId;
    final trimmedText = accumulatedText.trim();
    if (trimmedText.isNotEmpty) {
      final usage = capturedUsage != null
          ? capturedUsage.copyWith(
              id: capturedUsage.id.isNotEmpty
                  ? capturedUsage.id
                  : const Uuid().v4(),
              messageId: assistantMessage.id,
              conversationId: activeConvId,
              providerId: effectiveProvider,
              modelId: effectiveModel,
              attemptNumber: attemptNumber,
              isActive: true,
              status: TokenUsageStatus.reported,
            )
          : TokenUsage(
              id: const Uuid().v4(),
              messageId: assistantMessage.id,
              conversationId: activeConvId,
              providerId: effectiveProvider,
              modelId: effectiveModel,
              attemptNumber: attemptNumber,
              isActive: true,
              status: TokenUsageStatus.unavailable,
              createdAt: DateTime.now().toUtc(),
            );

      final partialModelMessage = assistantMessage.copyWith(
        text: trimmedText,
        status: MessageStatus.cancelled,
        tokenUsage: usage,
      );
      await _conversationRepository.saveMessage(partialModelMessage);
      await _conversationRepository.saveTokenUsage(usage);
      await _conversationRepository.updateMessageStatus(
        userMessage.id,
        MessageStatus.completed,
      );

      if (state.conversationId == activeConvId && mounted) {
        final completedUser = userMessage.copyWith(
          status: MessageStatus.completed,
        );
        final finalMessages = [
          for (final m in state.messages)
            if (m.id == userMessage.id)
              completedUser
            else if (m.id == assistantMessage.id)
              partialModelMessage
            else
              m,
        ];
        state = state.copyWith(
          messages: finalMessages,
          isLoading: false,
          isStreaming: false,
        );
        _ref.read(conversationsListProvider.notifier).loadConversations();
      }
    } else {
      await _conversationRepository.updateMessageStatus(
        userMessage.id,
        MessageStatus.failed,
      );

      if (state.conversationId == activeConvId && mounted) {
        final failedUser = userMessage.copyWith(status: MessageStatus.failed);
        final finalMessages = [
          for (final m in state.messages)
            if (m.id == userMessage.id)
              failedUser
            else if (m.id != assistantMessage.id)
              m,
        ];
        state = state.copyWith(
          messages: finalMessages,
          isLoading: false,
          isStreaming: false,
        );
        _ref.read(conversationsListProvider.notifier).loadConversations();
      }
    }
  }

  Future<void> _handleStreamError({
    required Object error,
    required ChatMessage userMessage,
    required ChatMessage assistantMessage,
    required String accumulatedText,
    required String activeConvId,
    TokenUsage? capturedUsage,
    int attemptNumber = 1,
    String? providerId,
    String? modelId,
  }) async {
    final effectiveProvider = providerId ?? state.providerId;
    final effectiveModel = modelId ?? state.modelId;
    _recordHealthFailure(effectiveProvider, error);

    final errorMsg = error is AiException
        ? error.message
        : (error is GeminiException ? error.message : error.toString());

    final trimmedText = accumulatedText.trim();
    if (trimmedText.isNotEmpty) {
      final usage = capturedUsage != null
          ? capturedUsage.copyWith(
              id: capturedUsage.id.isNotEmpty
                  ? capturedUsage.id
                  : const Uuid().v4(),
              messageId: assistantMessage.id,
              conversationId: activeConvId,
              providerId: effectiveProvider,
              modelId: effectiveModel,
              attemptNumber: attemptNumber,
              isActive: true,
              status: TokenUsageStatus.reported,
            )
          : TokenUsage(
              id: const Uuid().v4(),
              messageId: assistantMessage.id,
              conversationId: activeConvId,
              providerId: effectiveProvider,
              modelId: effectiveModel,
              attemptNumber: attemptNumber,
              isActive: true,
              status: TokenUsageStatus.unavailable,
              createdAt: DateTime.now().toUtc(),
            );

      final partialModelMessage = assistantMessage.copyWith(
        text: trimmedText,
        status: MessageStatus.error,
        tokenUsage: usage,
      );
      try {
        await _conversationRepository.saveMessage(partialModelMessage);
        await _conversationRepository.saveTokenUsage(usage);
      } catch (_) {}

      await _conversationRepository.updateMessageStatus(
        userMessage.id,
        MessageStatus.failed,
      );

      if (state.conversationId == activeConvId && mounted) {
        final failedUser = userMessage.copyWith(status: MessageStatus.failed);
        final finalMessages = [
          for (final m in state.messages)
            if (m.id == userMessage.id)
              failedUser
            else if (m.id == assistantMessage.id)
              partialModelMessage
            else
              m,
        ];
        state = state.copyWith(
          messages: finalMessages,
          isLoading: false,
          isStreaming: false,
          errorMessage: errorMsg,
        );
        _ref.read(conversationsListProvider.notifier).loadConversations();
      }
    } else {
      await _conversationRepository.updateMessageStatus(
        userMessage.id,
        MessageStatus.failed,
      );

      if (state.conversationId == activeConvId && mounted) {
        final failedUser = userMessage.copyWith(status: MessageStatus.failed);
        final finalMessages = [
          for (final m in state.messages)
            if (m.id == userMessage.id)
              failedUser
            else if (m.id != assistantMessage.id)
              m,
        ];
        state = state.copyWith(
          messages: finalMessages,
          isLoading: false,
          isStreaming: false,
          errorMessage: errorMsg,
        );
        _ref.read(conversationsListProvider.notifier).loadConversations();
      }
    }
  }

  /// Clears the current error message.
  void clearError() {
    state = state.copyWith(clearError: true);
  }

  /// Deletes the currently active conversation and resets to empty state.
  Future<void> deleteActiveConversation() async {
    cancelGeneration();
    final convId = state.conversationId;
    if (convId != null) {
      await _conversationRepository.deleteConversation(convId);
      await _ref.read(conversationsListProvider.notifier).loadConversations();
    }
    newConversation();
  }
}

/// StateNotifierProvider for chat messages and persistent interaction state.
final chatNotifierProvider = StateNotifierProvider<ChatNotifier, ChatState>((
  ref,
) {
  final registry = ref.watch(aiProviderRegistryProvider);
  final conversationRepository = ref.watch(conversationRepositoryProvider);
  final presetRepository = ref.watch(presetRepositoryProvider);
  final storageService = ref.watch(attachmentStorageServiceProvider);
  final pickerService = ref.watch(attachmentPickerServiceProvider);
  return ChatNotifier(
    providerRegistry: registry,
    conversationRepository: conversationRepository,
    presetRepository: presetRepository,
    storageService: storageService,
    pickerService: pickerService,
    ref: ref,
  );
});
