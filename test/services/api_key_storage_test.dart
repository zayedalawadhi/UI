import 'package:ai_core/services/api_key_storage.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeFlutterSecureStorage extends FlutterSecureStorage {
  final Map<String, String> _storage = {};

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
    if (value == null) {
      _storage.remove(key);
    } else {
      _storage[key] = value;
    }
  }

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
    return _storage[key];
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
    _storage.remove(key);
  }
}

void main() {
  group('ApiKeyStorage', () {
    late FakeFlutterSecureStorage fakeStorage;
    late ApiKeyStorage apiKeyStorage;

    setUp(() {
      fakeStorage = FakeFlutterSecureStorage();
      apiKeyStorage = ApiKeyStorage(storage: fakeStorage);
    });

    test('getApiKey returns null initially', () async {
      final key = await apiKeyStorage.getApiKey();
      expect(key, isNull);
      expect(await apiKeyStorage.hasApiKey(), isFalse);
    });

    test('saveApiKey rejects empty or whitespace-only keys', () async {
      expect(() => apiKeyStorage.saveApiKey(''), throwsA(isA<ArgumentError>()));
      expect(
        () => apiKeyStorage.saveApiKey('   '),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => apiKeyStorage.saveApiKey('\n\t '),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('saveApiKey rejects non-ASCII or multiline strings', () async {
      expect(
        () => apiKeyStorage.saveApiKey('كيف تتعامل مع تقييمات العملاء؟'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => apiKeyStorage.saveApiKey('AIzaSyTest\nSecondLine'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => apiKeyStorage.saveApiKey('AIzaSyKey With Space'),
        throwsA(isA<FormatException>()),
      );
    });

    test('isValidKeyFormat validates properly', () {
      expect(
        ApiKeyStorage.isValidKeyFormat('AIzaSyValidKey123_abc-XYZ'),
        isTrue,
      );
      expect(ApiKeyStorage.isValidKeyFormat(''), isFalse);
      expect(ApiKeyStorage.isValidKeyFormat('   '), isFalse);
      expect(ApiKeyStorage.isValidKeyFormat('نص عربي'), isFalse);
      expect(ApiKeyStorage.isValidKeyFormat('AIza\nSyKey'), isFalse);
      expect(ApiKeyStorage.isValidKeyFormat('AIza SyKey'), isFalse);
    });

    test('saveApiKey trims and stores valid key', () async {
      const sampleKey = 'AIzaSyFakeKeyForTest12345';
      await apiKeyStorage.saveApiKey('  $sampleKey  ');

      expect(await apiKeyStorage.hasApiKey(), isTrue);
      final retrieved = await apiKeyStorage.getApiKey();
      expect(retrieved, equals(sampleKey));
    });

    test('deleteApiKey removes key from storage', () async {
      await apiKeyStorage.saveApiKey('AIzaSyTestKey');
      expect(await apiKeyStorage.hasApiKey(), isTrue);

      await apiKeyStorage.deleteApiKey();
      expect(await apiKeyStorage.hasApiKey(), isFalse);
      expect(await apiKeyStorage.getApiKey(), isNull);
    });

    test('OpenRouter key save, retrieval, and deletion', () async {
      const openRouterKey = 'sk-or-v1-abc123def456ghi789';
      expect(await apiKeyStorage.hasOpenRouterApiKey(), isFalse);

      await apiKeyStorage.saveOpenRouterApiKey('  $openRouterKey  ');
      expect(await apiKeyStorage.hasOpenRouterApiKey(), isTrue);
      expect(await apiKeyStorage.getOpenRouterApiKey(), equals(openRouterKey));

      await apiKeyStorage.deleteOpenRouterApiKey();
      expect(await apiKeyStorage.hasOpenRouterApiKey(), isFalse);
      expect(await apiKeyStorage.getOpenRouterApiKey(), isNull);
    });
  });
}
