import 'package:ai_core/app_providers.dart';
import 'package:ai_core/models/chat_message.dart';
import 'package:ai_core/screens/chat_screen.dart';
import 'package:ai_core/screens/settings_screen.dart';
import 'package:ai_core/services/api_key_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeSecureStorageForWidgetTest extends FlutterSecureStorage {
  FakeSecureStorageForWidgetTest([this.storedKey]);
  String? storedKey;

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
    return storedKey;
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
    storedKey = value;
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
    storedKey = null;
  }
}

void main() {
  testWidgets(
    'ChatScreen displays AI Core header and empty state without key',
    (tester) async {
      final fakeStorage = FakeSecureStorageForWidgetTest(null);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiKeyStorageProvider.overrideWithValue(
              ApiKeyStorage(storage: fakeStorage),
            ),
          ],
          child: const MaterialApp(home: ChatScreen()),
        ),
      );

      // Initial pump and settle for async Riverpod providers
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('AI Core'), findsOneWidget);
      expect(find.text('Google Gemini (gemini-3.8-flash)'), findsOneWidget);
      expect(find.text('API Key Not Configured'), findsOneWidget);
      expect(
        find.text('API Key required to chat with Gemini.'),
        findsOneWidget,
      );
      expect(find.byType(TextField), findsOneWidget);
    },
  );

  testWidgets('Navigating to SettingsScreen from ChatScreen works', (
    tester,
  ) async {
    final fakeStorage = FakeSecureStorageForWidgetTest(null);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiKeyStorageProvider.overrideWithValue(
            ApiKeyStorage(storage: fakeStorage),
          ),
        ],
        child: const MaterialApp(home: ChatScreen()),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Tap Settings icon in AppBar
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('API Key Settings'), findsOneWidget);
    expect(find.text('Save Key'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
  });

  testWidgets('ChatScreen renders failed user message with retry button', (
    tester,
  ) async {
    final fakeStorage = FakeSecureStorageForWidgetTest('test-key');
    final failedMsg = ChatMessage(
      id: 'failed-user-1',
      conversationId: 'c1',
      text: 'Message that failed to reach Gemini',
      isUser: true,
      timestamp: DateTime.now().toUtc(),
      status: MessageStatus.failed,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiKeyStorageProvider.overrideWithValue(
            ApiKeyStorage(storage: fakeStorage),
          ),
          chatNotifierProvider.overrideWith(
            (ref) => _StaticChatNotifier(
              ChatState(
                conversationId: 'c1',
                messages: [failedMsg],
                isLoading: false,
                errorMessage: 'Network timeout',
              ),
            ),
          ),
        ],
        child: const MaterialApp(home: ChatScreen()),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Message that failed to reach Gemini'), findsOneWidget);
    expect(find.text('Failed to send'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsWidgets);
  });
}

class _StaticChatNotifier extends StateNotifier<ChatState>
    implements ChatNotifier {
  _StaticChatNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
