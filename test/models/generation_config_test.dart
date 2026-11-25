import 'package:flutter_test/flutter_test.dart';
import 'package:ai_core/models/conversation.dart';
import 'package:ai_core/models/generation_config.dart';

void main() {
  group('GenerationConfig & Conversation Model Tests', () {
    test('default construction has null settings and isUnset is true', () {
      const config = GenerationConfig();
      expect(config.temperature, isNull);
      expect(config.topP, isNull);
      expect(config.maxOutputTokens, isNull);
      expect(config.isUnset, isTrue);
    });

    test('explicit values are populated and isUnset is false', () {
      const config = GenerationConfig(
        temperature: 0.7,
        topP: 0.95,
        maxOutputTokens: 1024,
      );
      expect(config.temperature, 0.7);
      expect(config.topP, 0.95);
      expect(config.maxOutputTokens, 1024);
      expect(config.isUnset, isFalse);
    });

    test('copyWith updates individual fields and allows explicit clearing', () {
      const initial = GenerationConfig(
        temperature: 0.5,
        topP: 0.8,
        maxOutputTokens: 500,
      );

      final updated = initial.copyWith(temperature: 1.2);
      expect(updated.temperature, 1.2);
      expect(updated.topP, 0.8);
      expect(updated.maxOutputTokens, 500);

      final clearedTemp = updated.copyWith(clearTemperature: true);
      expect(clearedTemp.temperature, isNull);
      expect(clearedTemp.topP, 0.8);
      expect(clearedTemp.maxOutputTokens, 500);

      final clearedAll = clearedTemp.copyWith(
        clearTopP: true,
        clearMaxOutputTokens: true,
      );
      expect(clearedAll.temperature, isNull);
      expect(clearedAll.topP, isNull);
      expect(clearedAll.maxOutputTokens, isNull);
      expect(clearedAll.isUnset, isTrue);
    });

    test('serialization roundtrip via toSqliteMap and fromSqliteMap', () {
      const config = GenerationConfig(
        temperature: 1.5,
        topP: 0.75,
        maxOutputTokens: 4096,
      );

      final map = config.toSqliteMap();
      expect(map['temperature'], 1.5);
      expect(map['top_p'], 0.75);
      expect(map['max_output_tokens'], 4096);

      final restored = GenerationConfig.fromSqliteMap(map);
      expect(restored, equals(config));
      expect(restored.hashCode, equals(config.hashCode));
    });

    test('validation succeeds on boundary and valid inputs', () {
      const valid1 = GenerationConfig();
      expect(() => valid1.validate(), returnsNormally);

      const valid2 = GenerationConfig(
        temperature: 0.0,
        topP: 0.01,
        maxOutputTokens: 1,
      );
      expect(() => valid2.validate(), returnsNormally);

      const valid3 = GenerationConfig(
        temperature: 2.0,
        topP: 1.0,
        maxOutputTokens: 128000,
      );
      expect(() => valid3.validate(), returnsNormally);
    });

    test('validation rejects invalid temperature values', () {
      expect(
        () => const GenerationConfig(temperature: -0.1).validate(),
        throwsArgumentError,
      );
      expect(
        () => const GenerationConfig(temperature: 2.1).validate(),
        throwsArgumentError,
      );
      expect(
        () => const GenerationConfig(temperature: double.nan).validate(),
        throwsArgumentError,
      );
      expect(
        () => const GenerationConfig(temperature: double.infinity).validate(),
        throwsArgumentError,
      );
    });

    test('validation rejects invalid topP values', () {
      expect(
        () => const GenerationConfig(topP: 0.0).validate(),
        throwsArgumentError,
      );
      expect(
        () => const GenerationConfig(topP: -0.5).validate(),
        throwsArgumentError,
      );
      expect(
        () => const GenerationConfig(topP: 1.1).validate(),
        throwsArgumentError,
      );
      expect(
        () => const GenerationConfig(topP: double.nan).validate(),
        throwsArgumentError,
      );
      expect(
        () => const GenerationConfig(topP: double.infinity).validate(),
        throwsArgumentError,
      );
    });

    test('validation rejects invalid maxOutputTokens values', () {
      expect(
        () => const GenerationConfig(maxOutputTokens: 0).validate(),
        throwsArgumentError,
      );
      expect(
        () => const GenerationConfig(maxOutputTokens: -50).validate(),
        throwsArgumentError,
      );
    });

    test('Conversation model integrates generation hyperparameters', () {
      final now = DateTime.utc(2026, 10, 22);
      final conv = Conversation(
        id: 'c1',
        title: 'Title',
        createdAt: now,
        updatedAt: now,
        temperature: 0.8,
        topP: 0.9,
        maxOutputTokens: 2048,
      );

      expect(conv.temperature, 0.8);
      expect(conv.topP, 0.9);
      expect(conv.maxOutputTokens, 2048);
      expect(conv.generationConfig.temperature, 0.8);
      expect(conv.generationConfig.topP, 0.9);
      expect(conv.generationConfig.maxOutputTokens, 2048);

      final map = conv.toSqliteMap();
      expect(map['temperature'], 0.8);
      expect(map['top_p'], 0.9);
      expect(map['max_output_tokens'], 2048);

      final restored = Conversation.fromSqliteMap(map);
      expect(restored, equals(conv));
      expect(restored.hashCode, equals(conv.hashCode));

      final cleared = conv.copyWith(
        clearTemperature: true,
        clearTopP: true,
        clearMaxOutputTokens: true,
      );
      expect(cleared.temperature, isNull);
      expect(cleared.topP, isNull);
      expect(cleared.maxOutputTokens, isNull);
      expect(cleared.generationConfig.isUnset, isTrue);
    });
  });
}
