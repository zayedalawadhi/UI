import 'package:flutter/foundation.dart';

/// Configuration options for the AI Core Unified Backend Gateway.
@immutable
class GatewayConfig {
  const GatewayConfig({
    this.baseUrl = defaultBaseUrl,
    this.isEnabled = false,
    this.connectTimeout = const Duration(seconds: 15),
    this.receiveTimeout = const Duration(seconds: 45),
  });

  /// Default local gateway URL.
  static const String defaultBaseUrl = 'http://127.0.0.1:8000';

  /// Default gateway URL adjusted for platform (e.g. 10.0.2.2 on Android emulator).
  static String get platformDefaultBaseUrl {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8000';
    }
    return defaultBaseUrl;
  }

  /// Base URL where the FastAPI backend gateway is listening (e.g. `http://127.0.0.1:8000`).
  final String baseUrl;

  /// Whether routing through the backend gateway is active.
  ///
  /// When true, Gemini and OpenAI requests are dispatched to the FastAPI gateway
  /// rather than direct third-party REST endpoints, removing the need for direct
  /// API keys in the Flutter application.
  final bool isEnabled;

  /// Network connection timeout.
  final Duration connectTimeout;

  /// Network receive and streaming timeout.
  final Duration receiveTimeout;

  /// Providers routed through the backend gateway when enabled.
  static const List<String> supportedGatewayProviders = ['gemini', 'openai'];

  /// Checks if [providerId] is supported by the backend gateway.
  static bool isProviderSupported(String providerId) {
    return supportedGatewayProviders.contains(providerId.toLowerCase());
  }

  GatewayConfig copyWith({
    String? baseUrl,
    bool? isEnabled,
    Duration? connectTimeout,
    Duration? receiveTimeout,
  }) {
    return GatewayConfig(
      baseUrl: baseUrl ?? this.baseUrl,
      isEnabled: isEnabled ?? this.isEnabled,
      connectTimeout: connectTimeout ?? this.connectTimeout,
      receiveTimeout: receiveTimeout ?? this.receiveTimeout,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GatewayConfig &&
          runtimeType == other.runtimeType &&
          baseUrl == other.baseUrl &&
          isEnabled == other.isEnabled &&
          connectTimeout == other.connectTimeout &&
          receiveTimeout == other.receiveTimeout;

  @override
  int get hashCode =>
      Object.hash(baseUrl, isEnabled, connectTimeout, receiveTimeout);

  @override
  String toString() =>
      'GatewayConfig(baseUrl: $baseUrl, isEnabled: $isEnabled)';
}
