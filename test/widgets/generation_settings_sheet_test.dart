import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ai_core/app_providers.dart';
import 'package:ai_core/providers/conversation_providers.dart';
import 'package:ai_core/repositories/conversation_repository.dart';
import 'package:ai_core/screens/chat_screen.dart';
import 'package:ai_core/services/database_service.dart';
import 'package:ai_core/services/gemini_service.dart';
import 'package:ai_core/widgets/generation_settings_sheet.dart';

class DummyGeminiService extends Fake implements GeminiService {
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
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  Widget wrapWithScope(Widget child, ProviderContainer container) {
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: ThemeData.light(useMaterial3: true),
        home: Scaffold(body: child),
      ),
    );
  }

  group('GenerationSettingsSheet Widget Tests', () {
    late DatabaseService dbService;
    late ConversationRepository convRepo;
    late ProviderContainer container;

    setUp(() {
      dbService = DatabaseService(
        databaseFactory: databaseFactoryFfi,
        customDbPath: inMemoryDatabasePath,
      );
      convRepo = ConversationRepository(databaseService: dbService);

      container = ProviderContainer(
        overrides: [
          databaseServiceProvider.overrideWithValue(dbService),
          conversationRepositoryProvider.overrideWithValue(convRepo),
          geminiServiceProvider.overrideWithValue(DummyGeminiService()),
        ],
      );
    });

    tearDown(() {
      container.dispose();
    });

    testWidgets('renders all controls with initial defaults', (tester) async {
      await tester.pumpWidget(
        wrapWithScope(const GenerationSettingsSheet(), container),
      );
      await tester.pumpAndSettle();

      expect(find.text('Generation Parameters'), findsOneWidget);
      expect(find.text('Temperature'), findsOneWidget);
      expect(find.text('Top-P (Nucleus Sampling)'), findsOneWidget);
      expect(find.text('Max Output Tokens'), findsOneWidget);

      expect(find.text('Reset to Defaults'), findsOneWidget);
      expect(find.text('Save Settings'), findsOneWidget);

      // Initially, switches are OFF (provider defaults)
      final switches = find.byType(Switch);
      expect(switches, findsNWidgets(3));
      for (final s in tester.widgetList<Switch>(switches)) {
        expect(s.value, isFalse);
      }
    });

    testWidgets(
      'renders pre-populated values when conversation has overrides',
      (tester) async {
        // Pre-populate notifier with configuration
        container
            .read(chatNotifierProvider.notifier)
            .updateGenerationConfig(
              const GenerationConfig(
                temperature: 0.8,
                topP: 0.95,
                maxOutputTokens: 1024,
              ),
            );

        await tester.pumpWidget(
          wrapWithScope(const GenerationSettingsSheet(), container),
        );
        await tester.pumpAndSettle();

        final switches = find.byType(Switch);
        expect(switches, findsNWidgets(3));
        for (final s in tester.widgetList<Switch>(switches)) {
          expect(s.value, isTrue);
        }

        expect(find.text('0.80'), findsWidgets);
        expect(find.text('0.95'), findsWidgets);
        expect(find.text('1024'), findsOneWidget);
      },
    );

    testWidgets(
      'enabling custom temperature allows adjusting slider and saving',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          wrapWithScope(const GenerationSettingsSheet(), container),
        );
        await tester.pumpAndSettle();

        // Toggle first switch (Temperature)
        final switches = find.byType(Switch);
        await tester.tap(switches.first);
        await tester.pumpAndSettle();

        expect(find.byType(Slider), findsOneWidget);

        // Save settings
        await tester.ensureVisible(find.text('Save Settings'));
        await tester.tap(find.text('Save Settings'));
        await tester.pumpAndSettle();

        final state = container.read(chatNotifierProvider);
        expect(state.generationConfig?.temperature, isNotNull);
        expect(state.generationConfig?.topP, isNull);
      },
    );

    testWidgets('entering invalid token count displays validation error', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        wrapWithScope(const GenerationSettingsSheet(), container),
      );
      await tester.pumpAndSettle();

      // Toggle third switch (Max Tokens)
      final switches = find.byType(Switch);
      await tester.ensureVisible(switches.at(2));
      await tester.tap(switches.at(2));
      await tester.pumpAndSettle();

      final textField = find.byType(TextField);
      expect(textField, findsOneWidget);

      await tester.enterText(textField, '0');
      await tester.pumpAndSettle();

      expect(
        find.text('Must be a positive integer greater than 0.'),
        findsOneWidget,
      );
    });

    testWidgets('Reset to Defaults turns off all custom overrides', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      container
          .read(chatNotifierProvider.notifier)
          .updateGenerationConfig(
            const GenerationConfig(
              temperature: 1.5,
              topP: 0.8,
              maxOutputTokens: 2048,
            ),
          );

      await tester.pumpWidget(
        wrapWithScope(const GenerationSettingsSheet(), container),
      );
      await tester.pumpAndSettle();

      // Tap Reset
      await tester.ensureVisible(find.text('Reset to Defaults'));
      await tester.tap(find.text('Reset to Defaults'));
      await tester.pumpAndSettle();

      final switches = find.byType(Switch);
      for (final s in tester.widgetList<Switch>(switches)) {
        expect(s.value, isFalse);
      }

      // Save reset state
      await tester.ensureVisible(find.text('Save Settings'));
      await tester.tap(find.text('Save Settings'));
      await tester.pumpAndSettle();

      final state = container.read(chatNotifierProvider);
      expect(state.generationConfig, isNull);
    });

    testWidgets('ChatScreen AppBar action opens GenerationSettingsSheet', (
      tester,
    ) async {
      await tester.pumpWidget(wrapWithScope(const ChatScreen(), container));
      await tester.pumpAndSettle();

      // Find generation settings action
      final tuneIcon = find.byTooltip('Generation settings');
      expect(tuneIcon, findsOneWidget);

      await tester.tap(tuneIcon);
      await tester.pumpAndSettle();

      expect(find.text('Generation Parameters'), findsOneWidget);
    });
  });
}
