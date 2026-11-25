import 'package:flutter_test/flutter_test.dart';
import 'package:ai_core/services/prompt_composer.dart';

void main() {
  group('PromptComposer Precedence & Composition Tests', () {
    test('returns null when both preset and custom instructions are null', () {
      final result = PromptComposer.compose(
        presetInstruction: null,
        customInstruction: null,
      );
      expect(result, isNull);
    });

    test(
      'returns null when both preset and custom instructions are empty or whitespace',
      () {
        final result = PromptComposer.compose(
          presetInstruction: '   \n\t  ',
          customInstruction: '     ',
        );
        expect(result, isNull);
      },
    );

    test('returns preset instruction when only preset is provided', () {
      const preset = 'You are a senior software engineer.';
      final result = PromptComposer.compose(
        presetInstruction: '  $preset  ',
        customInstruction: null,
      );
      expect(result, equals(preset));
    });

    test(
      'returns custom instruction when only custom instruction is provided',
      () {
        const custom = 'Always reply in Arabic with bullet points.';
        final result = PromptComposer.compose(
          presetInstruction: '   ',
          customInstruction: '  $custom \n ',
        );
        expect(result, equals(custom));
      },
    );

    test(
      'cleanly composes both preset and custom instructions with distinct boundary',
      () {
        const preset = 'You are an expert research analyst.';
        const custom = 'Focus strictly on renewable energy trends in 2026.';

        final result = PromptComposer.compose(
          presetInstruction: preset,
          customInstruction: custom,
        );

        expect(
          result,
          equals(
            'You are an expert research analyst.\n\nAdditional Guidelines:\nFocus strictly on renewable energy trends in 2026.',
          ),
        );
      },
    );

    test(
      'is deterministic and idempotent (no duplicate concatenation on repeat)',
      () {
        const preset = 'You are an editor.';
        const custom = 'Fix grammar only.';

        final first = PromptComposer.compose(
          presetInstruction: preset,
          customInstruction: custom,
        );
        final second = PromptComposer.compose(
          presetInstruction: preset,
          customInstruction: custom,
        );

        expect(first, equals(second));
        expect(
          first,
          isNot(contains('You are an editor.\nYou are an editor.')),
        );
      },
    );

    test('switching presets updates the composed prompt properly', () {
      const custom = 'Respond concisely.';
      final promptA = PromptComposer.compose(
        presetInstruction: 'Preset A',
        customInstruction: custom,
      );
      final promptB = PromptComposer.compose(
        presetInstruction: 'Preset B',
        customInstruction: custom,
      );

      expect(
        promptA,
        equals('Preset A\n\nAdditional Guidelines:\nRespond concisely.'),
      );
      expect(
        promptB,
        equals('Preset B\n\nAdditional Guidelines:\nRespond concisely.'),
      );
    });
  });
}
