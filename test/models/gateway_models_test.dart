import 'package:flutter_test/flutter_test.dart';
import 'package:ai_core/models/gateway_config.dart';
import 'package:ai_core/models/gateway_models.dart';
import 'package:ai_core/models/generation_config.dart';

void main() {
  group('GatewayConfig Model Tests', () {
    test('default configuration has expected values', () {
      const config = GatewayConfig();
      expect(config.baseUrl, equals(GatewayConfig.defaultBaseUrl));
      expect(config.isEnabled, isFalse);
      expect(config.connectTimeout, equals(const Duration(seconds: 15)));
      expect(config.receiveTimeout, equals(const Duration(seconds: 45)));
    });

    test('isProviderSupported identifies supported gateway providers', () {
      expect(GatewayConfig.isProviderSupported('gemini'), isTrue);
      expect(GatewayConfig.isProviderSupported('GEMINI'), isTrue);
      expect(GatewayConfig.isProviderSupported('openai'), isTrue);
      expect(GatewayConfig.isProviderSupported('openrouter'), isFalse);
      expect(GatewayConfig.isProviderSupported('anthropic'), isFalse);
    });

    test('copyWith updates specified fields only', () {
      const config = GatewayConfig();
      final updated = config.copyWith(
        baseUrl: 'http://10.0.2.2:8000',
        isEnabled: true,
      );
      expect(updated.baseUrl, equals('http://10.0.2.2:8000'));
      expect(updated.isEnabled, isTrue);
      expect(updated.connectTimeout, equals(config.connectTimeout));
    });

    test('equality and hashcode behave correctly', () {
      const config1 = GatewayConfig(
        baseUrl: 'http://localhost:8000',
        isEnabled: true,
      );
      const config2 = GatewayConfig(
        baseUrl: 'http://localhost:8000',
        isEnabled: true,
      );
      const config3 = GatewayConfig(
        baseUrl: 'http://localhost:8000',
        isEnabled: false,
      );

      expect(config1, equals(config2));
      expect(config1.hashCode, equals(config2.hashCode));
      expect(config1, isNot(equals(config3)));
    });
  });

  group('GatewayChatMessage Model Tests', () {
    test('toJson and fromJson serialize and deserialize correctly', () {
      const message = GatewayChatMessage(
        role: 'user',
        content: 'Hello gateway',
      );
      final json = message.toJson();
      expect(json, equals({'role': 'user', 'content': 'Hello gateway'}));

      final deserialized = GatewayChatMessage.fromJson(json);
      expect(deserialized, equals(message));
    });
  });

  group('GatewayHyperparameters Model Tests', () {
    test('serializes only non-null values', () {
      const hp1 = GatewayHyperparameters(temperature: 0.7);
      expect(hp1.toJson(), equals({'temperature': 0.7}));

      const hp2 = GatewayHyperparameters(
        temperature: 0.8,
        topP: 0.95,
        maxOutputTokens: 2048,
      );
      expect(
        hp2.toJson(),
        equals({'temperature': 0.8, 'top_p': 0.95, 'max_output_tokens': 2048}),
      );
    });

    test('creates from GenerationConfig correctly', () {
      const config = GenerationConfig(
        temperature: 0.5,
        topP: 0.9,
        maxOutputTokens: 1000,
      );
      final hp = GatewayHyperparameters.fromGenerationConfig(config);
      expect(hp.temperature, equals(0.5));
      expect(hp.topP, equals(0.9));
      expect(hp.maxOutputTokens, equals(1000));
    });
  });

  group('GatewayChatRequest & Response Tests', () {
    test(
      'serializes complete request payload conforming to backend schema',
      () {
        const request = GatewayChatRequest(
          provider: 'gemini',
          model: 'gemini-2.5-flash',
          messages: [
            GatewayChatMessage(
              role: 'system',
              content: 'You are a helpful assistant.',
            ),
            GatewayChatMessage(
              role: 'user',
              content: 'Explain quantum computing.',
            ),
          ],
          stream: true,
          hyperparameters: GatewayHyperparameters(temperature: 0.7),
        );

        final json = request.toJson();
        expect(json['provider'], equals('gemini'));
        expect(json['model'], equals('gemini-2.5-flash'));
        expect(json['stream'], isTrue);
        expect(json['messages'], hasLength(2));
        expect(json['hyperparameters'], equals({'temperature': 0.7}));
      },
    );

    test('GatewayChatResponse parses non-streaming payload correctly', () {
      final json = {
        'id': 'gw-chat-123',
        'provider': 'openai',
        'model': 'gpt-4o-mini',
        'content': 'Quantum computing harnesses quantum mechanics.',
        'finish_reason': 'stop',
        'usage': {
          'prompt_tokens': 25,
          'completion_tokens': 50,
          'total_tokens': 75,
          'cached_tokens': 0,
          'reasoning_tokens': 0,
        },
      };

      final response = GatewayChatResponse.fromJson(json);
      expect(response.id, equals('gw-chat-123'));
      expect(response.provider, equals('openai'));
      expect(response.model, equals('gpt-4o-mini'));
      expect(
        response.content,
        equals('Quantum computing harnesses quantum mechanics.'),
      );
      expect(response.finishReason, equals('stop'));
      expect(response.usage?['total_tokens'], equals(75));
    });
  });
}
