import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_core/app_providers.dart';
import 'package:ai_core/models/persona_preset.dart';
import 'package:ai_core/repositories/preset_repository.dart';
import 'package:ai_core/screens/chat_screen.dart';
import 'package:ai_core/services/gemini_service.dart';
import 'package:ai_core/services/openai_service.dart';
import 'package:ai_core/services/openrouter_service.dart';
import 'package:ai_core/services/provider_registry.dart';
import 'package:ai_core/widgets/system_instruction_sheet.dart';

class MockGemini extends Fake implements GeminiService {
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

class MockOpenAi extends Fake implements OpenAiService {}

class MockOpenRouter extends Fake implements OpenRouterService {}

class FakePresetRepository extends Fake implements PresetRepository {
  final List<PersonaPreset> _presets = [...PersonaPreset.builtInPresets];

  @override
  Future<List<PersonaPreset>> getPresets() async => List.unmodifiable(_presets);

  @override
  Future<PersonaPreset?> getPresetById(String id) async {
    try {
      return _presets.firstWhere((p) => p.id == id);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<PersonaPreset> savePreset(PersonaPreset preset) async {
    final id = preset.id.isEmpty ? 'custom-${_presets.length + 1}' : preset.id;
    final prepared = preset.copyWith(id: id);
    _presets.removeWhere((p) => p.id == id);
    _presets.add(prepared);
    return prepared;
  }

  @override
  Future<void> deletePreset(String id) async {
    _presets.removeWhere((p) => p.id == id);
  }
}

void main() {
  Widget wrapWithScope(Widget child, ProviderContainer container) {
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: ThemeData.light(useMaterial3: true),
        home: Scaffold(body: child),
      ),
    );
  }

  group('SystemInstructionSheet UI & Preset Management', () {
    late FakePresetRepository presetRepo;
    late ProviderContainer container;

    setUp(() {
      presetRepo = FakePresetRepository();

      container = ProviderContainer(
        overrides: [
          presetRepositoryProvider.overrideWithValue(presetRepo),
          geminiServiceProvider.overrideWithValue(MockGemini()),
          aiProviderRegistryProvider.overrideWithValue(
            AiProviderRegistry(
              geminiService: MockGemini(),
              openAiService: MockOpenAi(),
              openRouterService: MockOpenRouter(),
            ),
          ),
        ],
      );
    });

    tearDown(() {
      container.dispose();
    });

    testWidgets(
      'renders initial empty state with None selected and empty text field',
      (tester) async {
        await tester.pumpWidget(
          wrapWithScope(const SystemInstructionSheet(), container),
        );
        await tester.pumpAndSettle();

        expect(find.text('Persona & Instructions'), findsOneWidget);
        expect(find.text('None (Default Assistant)'), findsOneWidget);
        expect(find.text('Choose Persona'), findsOneWidget);
        expect(find.text('Apply Instructions'), findsOneWidget);
      },
    );

    testWidgets('allows entering custom instructions and applying them', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapWithScope(const SystemInstructionSheet(), container),
      );
      await tester.pumpAndSettle();

      final textField = find.byType(TextField);
      expect(textField, findsOneWidget);

      await tester.enterText(textField, 'Always answer in bullet points.');
      await tester.tap(find.text('Apply Instructions'));
      await tester.pumpAndSettle();

      final chatState = container.read(chatNotifierProvider);
      expect(chatState.systemInstruction, 'Always answer in bullet points.');
      expect(chatState.presetId, isNull);
    });

    testWidgets(
      'allows opening persona picker and selecting a built-in persona',
      (tester) async {
        await tester.pumpWidget(
          wrapWithScope(const SystemInstructionSheet(), container),
        );
        await tester.pumpAndSettle();

        // Tap Choose Persona
        await tester.tap(find.text('Choose Persona'));
        await tester.pumpAndSettle();

        expect(find.text('Choose a Persona'), findsOneWidget);
        expect(find.text('Programming Expert'), findsOneWidget);

        // Select Programming Expert
        await tester.tap(find.text('Programming Expert'));
        await tester.pumpAndSettle();

        // Verify selected preset card updated
        expect(find.text('Programming Expert'), findsOneWidget);
        expect(find.text('Change Persona'), findsOneWidget);

        // Tap Apply Instructions
        await tester.ensureVisible(find.text('Apply Instructions'));
        await tester.tap(find.text('Apply Instructions'));
        await tester.pumpAndSettle();

        final chatState = container.read(chatNotifierProvider);
        expect(chatState.presetId, 'programming_expert');
      },
    );

    testWidgets('Clear All button clears both preset and custom instructions', (
      tester,
    ) async {
      // Pre-set some instruction
      container
          .read(chatNotifierProvider.notifier)
          .updateConversationInstruction(
            systemInstruction: 'Initial instruction',
            presetId: 'general_assistant',
          );

      await tester.pumpWidget(
        wrapWithScope(const SystemInstructionSheet(), container),
      );
      await tester.pumpAndSettle();

      expect(find.text('General Assistant'), findsOneWidget);
      expect(find.text('Initial instruction'), findsOneWidget);

      // Tap Clear All
      await tester.ensureVisible(find.text('Clear All'));
      await tester.tap(find.text('Clear All'));
      await tester.pumpAndSettle();

      expect(find.text('None (Default Assistant)'), findsOneWidget);
      expect(find.text('Initial instruction'), findsNothing);

      // Apply
      await tester.ensureVisible(find.text('Apply Instructions'));
      await tester.tap(find.text('Apply Instructions'));
      await tester.pumpAndSettle();

      final state = container.read(chatNotifierProvider);
      expect(state.systemInstruction, isNull);
      expect(state.presetId, isNull);
    });

    testWidgets(
      'PresetEditorDialog creates a new custom persona and saves to repository',
      (tester) async {
        await tester.pumpWidget(
          wrapWithScope(
            Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showDialog(
                    context: context,
                    builder: (_) => const PresetEditorDialog(),
                  ),
                  child: const Text('Open Dialog'),
                ),
              ),
            ),
            container,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open Dialog'));
        await tester.pumpAndSettle();

        expect(find.text('Create Custom Persona'), findsOneWidget);

        // Fill in fields
        await tester.enterText(
          find.widgetWithText(TextField, 'Name'),
          'SQL DBA',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Short Description'),
          'Database tuning expert',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'System Instructions'),
          'Optimize SQL queries and explain execution plans.',
        );

        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        // Verify new persona is present in presets list
        final presets = await presetRepo.getPresets();
        final created = presets.firstWhere((p) => p.name == 'SQL DBA');
        expect(created.isBuiltIn, isFalse);
        expect(created.description, 'Database tuning expert');
      },
    );

    testWidgets(
      'ChatScreen persona action button opens SystemInstructionSheet',
      (tester) async {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: ChatScreen()),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Find psychology button in AppBar
        final personaButton = find.byTooltip('System instructions & persona');
        expect(personaButton, findsOneWidget);

        await tester.tap(personaButton);
        await tester.pumpAndSettle();

        expect(find.text('Persona & Instructions'), findsOneWidget);
        expect(find.text('Choose Persona'), findsOneWidget);
      },
    );
  });
}
