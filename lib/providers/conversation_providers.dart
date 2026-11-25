import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/conversation.dart';
import '../repositories/conversation_repository.dart';
import '../services/database_service.dart';

/// Provider for the singleton [DatabaseService].
final databaseServiceProvider = Provider<DatabaseService>((ref) {
  return DatabaseService.instance;
});

/// Provider for [ConversationRepository].
final conversationRepositoryProvider = Provider<ConversationRepository>((ref) {
  final dbService = ref.watch(databaseServiceProvider);
  return ConversationRepository(databaseService: dbService);
});

/// Manages the list of saved conversations.
class ConversationsListNotifier
    extends StateNotifier<AsyncValue<List<Conversation>>> {
  ConversationsListNotifier(this._repository)
    : super(const AsyncValue.loading()) {
    loadConversations();
  }

  final ConversationRepository _repository;

  /// Loads all conversations ordered by last updated.
  Future<void> loadConversations() async {
    try {
      final list = await _repository.getConversations();
      if (!mounted) return;
      state = AsyncValue.data(list);
    } catch (e, st) {
      if (!mounted) return;
      state = AsyncValue.error(e, st);
    }
  }

  /// Creates a new conversation and refreshes the list.
  Future<Conversation> createConversation({
    String? title,
    String providerId = Conversation.defaultProviderId,
    String modelId = Conversation.defaultModelId,
    String? systemInstruction,
    String? presetId,
    double? temperature,
    double? topP,
    int? maxOutputTokens,
  }) async {
    final conv = await _repository.createConversation(
      title: title,
      providerId: providerId,
      modelId: modelId,
      systemInstruction: systemInstruction,
      presetId: presetId,
      temperature: temperature,
      topP: topP,
      maxOutputTokens: maxOutputTokens,
    );
    await loadConversations();
    return conv;
  }

  /// Renames an existing conversation and refreshes the list.
  Future<void> renameConversation(String id, String newTitle) async {
    await _repository.renameConversation(id, newTitle);
    await loadConversations();
  }

  /// Deletes a conversation and refreshes the list.
  Future<void> deleteConversation(String id) async {
    await _repository.deleteConversation(id);
    await loadConversations();
  }
}

/// Provider for the list of saved conversations.
final conversationsListProvider =
    StateNotifierProvider<
      ConversationsListNotifier,
      AsyncValue<List<Conversation>>
    >((ref) {
      final repository = ref.watch(conversationRepositoryProvider);
      return ConversationsListNotifier(repository);
    });

/// Holds the ID of the currently selected conversation, or null if in a fresh unsaved state.
final activeConversationIdProvider = StateProvider<String?>((ref) => null);

/// Provides the active [Conversation] object derived from the active ID and conversations list.
final activeConversationProvider = Provider<Conversation?>((ref) {
  final activeId = ref.watch(activeConversationIdProvider);
  if (activeId == null) return null;

  final conversationsAsync = ref.watch(conversationsListProvider);
  return conversationsAsync.whenOrNull(
    data: (list) {
      for (final conv in list) {
        if (conv.id == activeId) return conv;
      }
      return null;
    },
  );
});
