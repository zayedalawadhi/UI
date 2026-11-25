import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../app_providers.dart' show secureStorageProvider;
import '../models/gateway_config.dart';
import '../services/backend_gateway_service.dart';

/// Notifier managing persistent [GatewayConfig] state.
class GatewayConfigNotifier extends StateNotifier<GatewayConfig> {
  GatewayConfigNotifier(this._storage) : super(const GatewayConfig()) {
    _loadFromStorage();
  }

  final FlutterSecureStorage _storage;

  static const String baseUrlStorageKey = 'ai_core_gateway_base_url';
  static const String enabledStorageKey = 'ai_core_gateway_enabled';

  Future<void> _loadFromStorage() async {
    try {
      final savedUrl = await _storage.read(key: baseUrlStorageKey);
      final savedEnabled = await _storage.read(key: enabledStorageKey);

      state = state.copyWith(
        baseUrl: (savedUrl != null && savedUrl.trim().isNotEmpty)
            ? savedUrl.trim()
            : GatewayConfig.platformDefaultBaseUrl,
        isEnabled: savedEnabled == 'true',
      );
    } catch (_) {
      // In case of secure storage errors, preserve default config
    }
  }

  /// Sets the backend gateway base URL.
  Future<void> setBaseUrl(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return;
    state = state.copyWith(baseUrl: trimmed);
    try {
      await _storage.write(key: baseUrlStorageKey, value: trimmed);
    } catch (_) {}
  }

  /// Toggles gateway routing mode on or off.
  Future<void> setEnabled(bool enabled) async {
    state = state.copyWith(isEnabled: enabled);
    try {
      await _storage.write(key: enabledStorageKey, value: enabled.toString());
    } catch (_) {}
  }

  /// Resets configuration to default platform URL and disabled mode.
  Future<void> resetDefaults() async {
    state = const GatewayConfig(
      baseUrl: GatewayConfig.defaultBaseUrl,
      isEnabled: false,
    );
    try {
      await _storage.delete(key: baseUrlStorageKey);
      await _storage.delete(key: enabledStorageKey);
    } catch (_) {}
  }
}

/// Provider for [GatewayConfig].
final gatewayConfigProvider =
    StateNotifierProvider<GatewayConfigNotifier, GatewayConfig>((ref) {
      final storage = ref.watch(secureStorageProvider);
      return GatewayConfigNotifier(storage);
    });

/// Dedicated Dio client configured specifically for communicating with the backend gateway.
final backendGatewayDioProvider = Provider<Dio>((ref) {
  final config = ref.watch(gatewayConfigProvider);
  return Dio(
    BaseOptions(
      baseUrl: config.baseUrl,
      connectTimeout: config.connectTimeout,
      sendTimeout: const Duration(seconds: 15),
      receiveTimeout: config.receiveTimeout,
      headers: {'Content-Type': 'application/json'},
    ),
  );
});

/// Exposes the active [BackendGatewayService].
final backendGatewayServiceProvider = Provider<BackendGatewayService>((ref) {
  final dio = ref.watch(backendGatewayDioProvider);
  final config = ref.watch(gatewayConfigProvider);
  return BackendGatewayService(dio: dio, config: config);
});

/// Async check of backend gateway reachability and health (`/health`).
final gatewayHealthProvider = FutureProvider.autoDispose<bool>((ref) async {
  final service = ref.watch(backendGatewayServiceProvider);
  return service.checkHealth();
});
