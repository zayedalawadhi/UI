import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../models/ai_provider_model.dart';

/// Service responsible for managing local encrypted storage of API keys.
///
/// Keys are stored using platform-native secure storage mechanisms (e.g. Android Keystore
/// with EncryptedSharedPreferences, iOS Keychain).
///
/// Security note:
/// Keys stored directly on a mobile client are suitable for personal developer use and prototypes.
/// For broader multi-user production distribution, keys should be protected behind a secure backend proxy.
class ApiKeyStorage {
  ApiKeyStorage({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(resetOnError: true),
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock,
            ),
          );

  final FlutterSecureStorage _storage;

  /// Internal storage key for the Gemini API key.
  static const String geminiApiKeyStorageKey = 'ai_core_gemini_api_key';

  /// Internal storage key for the OpenAI API key.
  static const String openAiApiKeyStorageKey = 'ai_core_openai_api_key';

  /// Internal storage key for the OpenRouter API key.
  static const String openRouterApiKeyStorageKey = 'ai_core_openrouter_api_key';

  /// Maps a [providerId] to its internal secure storage key.
  static String storageKeyForProvider(String providerId) {
    switch (providerId.toLowerCase()) {
      case ProviderCatalog.openAiProviderId:
        return openAiApiKeyStorageKey;
      case ProviderCatalog.openRouterId:
        return openRouterApiKeyStorageKey;
      case ProviderCatalog.geminiProviderId:
      default:
        return geminiApiKeyStorageKey;
    }
  }

  /// Retrieves the saved API key for [providerId], or null if none is saved.
  /// Never prints or logs the key contents.
  Future<String?> getApiKeyForProvider(String providerId) async {
    try {
      final key = await _storage.read(key: storageKeyForProvider(providerId));
      if (key == null || key.trim().isEmpty) {
        return null;
      }
      return key.trim();
    } catch (_) {
      return null;
    }
  }

  /// Checks if a non-empty API key is saved for [providerId].
  Future<bool> hasApiKeyForProvider(String providerId) async {
    final key = await getApiKeyForProvider(providerId);
    return key != null && key.isNotEmpty;
  }

  /// Saves the given [apiKey] for [providerId] to encrypted storage after validation.
  Future<void> saveApiKeyForProvider(String providerId, String apiKey) async {
    final trimmed = apiKey.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('API key cannot be empty or whitespace.');
    }

    if (!isValidKeyFormat(trimmed)) {
      throw const FormatException(
        'Invalid API key format. API keys must only contain ASCII characters without spaces or newlines.',
      );
    }

    try {
      await _storage.write(
        key: storageKeyForProvider(providerId),
        value: trimmed,
      );
    } catch (e) {
      throw Exception('Failed to securely save API key to local storage.');
    }
  }

  /// Deletes the saved API key for [providerId] from encrypted storage.
  Future<void> deleteApiKeyForProvider(String providerId) async {
    try {
      await _storage.delete(key: storageKeyForProvider(providerId));
    } catch (e) {
      throw Exception('Failed to delete API key from local storage.');
    }
  }

  // --- Gemini convenience methods (Phase 1/2 backward compatibility) ---

  /// Retrieves the saved Gemini API key if present, or null.
  Future<String?> getApiKey() =>
      getApiKeyForProvider(ProviderCatalog.geminiProviderId);

  /// Checks if a Gemini API key is currently saved.
  Future<bool> hasApiKey() =>
      hasApiKeyForProvider(ProviderCatalog.geminiProviderId);

  /// Saves the Gemini API key.
  Future<void> saveApiKey(String apiKey) =>
      saveApiKeyForProvider(ProviderCatalog.geminiProviderId, apiKey);

  /// Deletes the Gemini API key.
  Future<void> deleteApiKey() =>
      deleteApiKeyForProvider(ProviderCatalog.geminiProviderId);

  // --- OpenAI convenience methods ---

  /// Retrieves the saved OpenAI API key if present, or null.
  Future<String?> getOpenAiApiKey() =>
      getApiKeyForProvider(ProviderCatalog.openAiProviderId);

  /// Checks if an OpenAI API key is currently saved.
  Future<bool> hasOpenAiApiKey() =>
      hasApiKeyForProvider(ProviderCatalog.openAiProviderId);

  /// Saves the OpenAI API key.
  Future<void> saveOpenAiApiKey(String apiKey) =>
      saveApiKeyForProvider(ProviderCatalog.openAiProviderId, apiKey);

  /// Deletes the OpenAI API key.
  Future<void> deleteOpenAiApiKey() =>
      deleteApiKeyForProvider(ProviderCatalog.openAiProviderId);

  // --- OpenRouter convenience methods ---

  /// Retrieves the saved OpenRouter API key if present, or null.
  Future<String?> getOpenRouterApiKey() =>
      getApiKeyForProvider(ProviderCatalog.openRouterId);

  /// Checks if an OpenRouter API key is currently saved.
  Future<bool> hasOpenRouterApiKey() =>
      hasApiKeyForProvider(ProviderCatalog.openRouterId);

  /// Saves the OpenRouter API key.
  Future<void> saveOpenRouterApiKey(String apiKey) =>
      saveApiKeyForProvider(ProviderCatalog.openRouterId, apiKey);

  /// Deletes the OpenRouter API key.
  Future<void> deleteOpenRouterApiKey() =>
      deleteApiKeyForProvider(ProviderCatalog.openRouterId);

  /// Validates whether a key string conforms to valid printable ASCII characters.
  /// Rejects keys with spaces, newlines, control characters, or non-ASCII characters.
  static bool isValidKeyFormat(String key) {
    final trimmed = key.trim();
    if (trimmed.isEmpty) return false;
    final asciiPrintableRegex = RegExp(r'^[\x21-\x7E]+$');
    return asciiPrintableRegex.hasMatch(trimmed);
  }
}
