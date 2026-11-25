import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_core/app_providers.dart';
import 'package:ai_core/widgets/gateway_settings_sheet.dart';

class _InMemorySecureStorage extends FlutterSecureStorage {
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
  }) async => _data[key];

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
    if (value != null) _data[key] = value;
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
  group('GatewaySettingsSheet Widget Tests', () {
    late _InMemorySecureStorage secureStorage;

    setUp(() {
      secureStorage = _InMemorySecureStorage();
    });

    testWidgets('renders title, toggle switch, URL field, and action buttons', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [secureStorageProvider.overrideWithValue(secureStorage)],
          child: const MaterialApp(
            home: Scaffold(body: GatewaySettingsSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Backend Model Gateway'), findsOneWidget);
      expect(find.text('Enable Backend Gateway Mode'), findsOneWidget);
      expect(find.text('Gateway Base URL'), findsOneWidget);
      expect(find.text('Test Connection'), findsOneWidget);
      expect(find.text('Reset Defaults'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
    });

    testWidgets('toggling switch updates gateway mode state', (tester) async {
      final container = ProviderContainer(
        overrides: [secureStorageProvider.overrideWithValue(secureStorage)],
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: GatewaySettingsSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(container.read(gatewayConfigProvider).isEnabled, isFalse);

      // Tap on the switch tile
      await tester.tap(find.text('Enable Backend Gateway Mode'));
      await tester.pumpAndSettle();

      expect(container.read(gatewayConfigProvider).isEnabled, isTrue);
    });

    testWidgets('editing URL and tapping Save updates gateway base URL', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [secureStorageProvider.overrideWithValue(secureStorage)],
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: GatewaySettingsSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final textField = find.byType(TextField);
      await tester.enterText(textField, 'http://192.168.1.100:8000');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(
        container.read(gatewayConfigProvider).baseUrl,
        equals('http://192.168.1.100:8000'),
      );
      expect(find.text('Gateway URL updated.'), findsOneWidget);
    });

    testWidgets(
      'tapping Reset Defaults resets configuration to default values',
      (tester) async {
        await secureStorage.write(
          key: GatewayConfigNotifier.baseUrlStorageKey,
          value: 'http://custom-host:9999',
        );
        await secureStorage.write(
          key: GatewayConfigNotifier.enabledStorageKey,
          value: 'true',
        );

        final container = ProviderContainer(
          overrides: [secureStorageProvider.overrideWithValue(secureStorage)],
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: Scaffold(body: GatewaySettingsSheet()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(container.read(gatewayConfigProvider).isEnabled, isTrue);
        expect(
          container.read(gatewayConfigProvider).baseUrl,
          equals('http://custom-host:9999'),
        );

        // Tap Reset Defaults
        await tester.tap(find.text('Reset Defaults'));
        await tester.pumpAndSettle();

        expect(container.read(gatewayConfigProvider).isEnabled, isFalse);
        expect(
          container.read(gatewayConfigProvider).baseUrl,
          equals(GatewayConfig.defaultBaseUrl),
        );
      },
    );
  });
}
