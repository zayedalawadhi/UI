import 'package:ai_core/app_providers.dart';
import 'package:ai_core/screens/settings_screen.dart';
import 'package:ai_core/services/api_key_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class InMemorySecureStorage extends FlutterSecureStorage {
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
  }) async {
    return _data[key];
  }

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
    if (value != null) {
      _data[key] = value;
    }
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
  group('SettingsScreen Phase 3 Multi-Provider UI Tests', () {
    late InMemorySecureStorage storage;
    late ApiKeyStorage apiKeyStorage;

    setUp(() {
      storage = InMemorySecureStorage();
      apiKeyStorage = ApiKeyStorage(storage: storage);
    });

    testWidgets('renders both Google Gemini and OpenAI tabs', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiKeyStorageProvider.overrideWithValue(apiKeyStorage)],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Google Gemini'), findsOneWidget);
      expect(find.text('OpenAI'), findsOneWidget);
      expect(find.text('Enter Google Gemini API Key'), findsOneWidget);
      expect(find.text('No Google Gemini Key Configured'), findsOneWidget);
    });

    testWidgets('switches to OpenAI tab and displays OpenAI key input', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiKeyStorageProvider.overrideWithValue(apiKeyStorage)],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Tap on OpenAI tab
      await tester.tap(find.text('OpenAI'));
      await tester.pumpAndSettle();

      expect(find.text('Enter OpenAI API Key'), findsOneWidget);
      expect(find.text('No OpenAI Key Configured'), findsOneWidget);
      expect(
        find.textContaining('Enter your key below to chat with OpenAI models'),
        findsOneWidget,
      );
    });

    testWidgets('saves OpenAI API key and updates status card', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiKeyStorageProvider.overrideWithValue(apiKeyStorage)],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to OpenAI tab
      await tester.tap(find.text('OpenAI'));
      await tester.pumpAndSettle();

      // Enter valid key in the active TextField (the second one on the screen since TabBarView keeps both cached)
      final textFields = find.byType(TextField);
      await tester.enterText(
        textFields.last,
        'sk-proj-testOpenAiSecretKey12345',
      );
      await tester.pump();

      // Tap Save
      final saveButtons = find.text('Save Key');
      await tester.tap(saveButtons.last);
      await tester.pumpAndSettle();

      expect(await apiKeyStorage.hasOpenAiApiKey(), isTrue);
      expect(find.text('OpenAI is Configured'), findsOneWidget);
    });

    testWidgets('switches to OpenRouter tab and saves OpenRouter API key', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiKeyStorageProvider.overrideWithValue(apiKeyStorage)],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Tap on OpenRouter tab
      await tester.tap(find.text('OpenRouter'));
      await tester.pumpAndSettle();

      expect(find.text('Enter OpenRouter API Key'), findsOneWidget);
      expect(find.text('No OpenRouter Key Configured'), findsOneWidget);

      // Enter OpenRouter key in the active TextField
      final textFields = find.byType(TextField);
      await tester.enterText(
        textFields.last,
        'sk-or-v1-testOpenRouterSecretKey12345',
      );
      await tester.pump();

      // Tap Save
      final saveButtons = find.text('Save Key');
      await tester.tap(saveButtons.last);
      await tester.pumpAndSettle();

      expect(await apiKeyStorage.hasOpenRouterApiKey(), isTrue);
      expect(find.text('OpenRouter is Configured'), findsOneWidget);
    });
  });
}
