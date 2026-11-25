import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_core/models/ai_exception.dart';
import 'package:ai_core/models/ai_provider_model.dart';
import 'package:ai_core/services/ai_provider.dart';
import 'package:ai_core/services/backend_gateway_service.dart';
import 'package:ai_core/services/gateway_provider_adapter.dart';

class _FakeGatewayAdapter implements HttpClientAdapter {
  _FakeGatewayAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<dynamic>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('GatewayProviderAdapter Tests', () {
    test(
      'adapter conforms to AiProvider contract and reports configured without client keys',
      () async {
        final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'));
        dio.httpClientAdapter = _FakeGatewayAdapter((options) async {
          if (options.path == '/health') {
            return ResponseBody.fromString(
              jsonEncode({'status': 'ok'}),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          if (options.path == '/v1/providers/gemini/readiness') {
            return ResponseBody.fromString(
              jsonEncode({
                'provider': 'gemini',
                'is_supported': true,
                'has_credentials': true,
                'is_ready': true,
                'status': 'ready',
                'message': 'Provider configured and ready',
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          if (options.path == '/v1/providers/gemini/test') {
            return ResponseBody.fromString(
              jsonEncode({'provider': 'gemini', 'status': 'ok'}),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          return ResponseBody.fromString('{}', 200);
        });

        final gatewayService = BackendGatewayService(dio: dio);
        final adapter = GatewayProviderAdapter(
          id: ProviderCatalog.geminiProviderId,
          displayName: 'Google Gemini',
          defaultModelId: ProviderCatalog.geminiDefaultModel,
          supportedModelIds: ProviderCatalog.geminiModels
              .map((m) => m.id)
              .toList(),
          gatewayService: gatewayService,
        );

        expect(adapter, isA<AiProvider>());
        expect(adapter.id, equals('gemini'));
        expect(adapter.displayName, equals('Google Gemini'));
        expect(
          adapter.defaultModelId,
          equals(ProviderCatalog.geminiDefaultModel),
        );
        expect(adapter.supportedModelIds, contains('gemini-3.8-flash'));

        // In gateway mode, configured status checks gateway health without needing API key in storage
        final isConfigured = await adapter.isConfigured();
        expect(isConfigured, isTrue);

        final testResult = await adapter.testConnection();
        expect(testResult, isTrue);
      },
    );

    test(
      'testConnection throws AiNetworkException when gateway is unhealthy',
      () async {
        final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'));
        dio.httpClientAdapter = _FakeGatewayAdapter((options) async {
          return ResponseBody.fromString('offline', 503);
        });

        final gatewayService = BackendGatewayService(dio: dio);
        final adapter = GatewayProviderAdapter(
          id: ProviderCatalog.openAiProviderId,
          displayName: 'OpenAI',
          defaultModelId: ProviderCatalog.openAiDefaultModel,
          supportedModelIds: ProviderCatalog.openAiModels
              .map((m) => m.id)
              .toList(),
          gatewayService: gatewayService,
        );

        final isConfigured = await adapter.isConfigured();
        expect(isConfigured, isFalse);

        expect(
          () => adapter.testConnection(),
          throwsA(isA<AiNetworkException>()),
        );
      },
    );

    test(
      'fetchAvailableModels routes to gateway fetchAvailableModels',
      () async {
        final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'));
        dio.httpClientAdapter = _FakeGatewayAdapter((options) async {
          if (options.path == '/v1/models') {
            return ResponseBody.fromString(
              jsonEncode({
                'models': [
                  {
                    'id': 'gpt-4o-mini',
                    'provider': 'openai',
                    'display_name': 'GPT-4o Mini',
                    'context_window': 128000,
                    'supports_streaming': true,
                    'is_default': true,
                  },
                  {
                    'id': 'gemini-2.5-flash',
                    'provider': 'gemini',
                    'display_name': 'Gemini 2.5 Flash',
                    'context_window': 1048576,
                    'supports_streaming': true,
                    'is_default': true,
                  },
                ],
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          return ResponseBody.fromString('{}', 200);
        });

        final gatewayService = BackendGatewayService(dio: dio);
        final adapter = GatewayProviderAdapter(
          id: ProviderCatalog.openAiProviderId,
          displayName: 'OpenAI',
          defaultModelId: ProviderCatalog.openAiDefaultModel,
          supportedModelIds: ProviderCatalog.openAiModels
              .map((m) => m.id)
              .toList(),
          gatewayService: gatewayService,
        );

        final models = await adapter.fetchAvailableModels();
        expect(models, hasLength(1));
        expect(models.first.id, equals('gpt-4o-mini'));
        expect(models.first.providerId, equals('openai'));
      },
    );

    test(
      'isConfigured returns false when provider has missing credentials on gateway',
      () async {
        final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'));
        dio.httpClientAdapter = _FakeGatewayAdapter((options) async {
          if (options.path == '/v1/providers/openai/readiness') {
            return ResponseBody.fromString(
              jsonEncode({
                'provider': 'openai',
                'is_supported': true,
                'has_credentials': false,
                'is_ready': false,
                'status': 'missing_credentials',
                'message': 'No API key configured for OpenAI',
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          return ResponseBody.fromString('{}', 200);
        });

        final gatewayService = BackendGatewayService(dio: dio);
        final adapter = GatewayProviderAdapter(
          id: ProviderCatalog.openAiProviderId,
          displayName: 'OpenAI',
          defaultModelId: ProviderCatalog.openAiDefaultModel,
          supportedModelIds: ProviderCatalog.openAiModels
              .map((m) => m.id)
              .toList(),
          gatewayService: gatewayService,
        );

        final isConfigured = await adapter.isConfigured();
        expect(isConfigured, isFalse);
      },
    );

    test(
      'testConnection throws AiNetworkException when provider connectivity check fails',
      () async {
        final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'));
        dio.httpClientAdapter = _FakeGatewayAdapter((options) async {
          if (options.path == '/v1/providers/openai/test') {
            return ResponseBody.fromString(
              jsonEncode({
                'provider': 'openai',
                'status': 'error',
                'message': 'Invalid API Key',
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          return ResponseBody.fromString('{}', 200);
        });

        final gatewayService = BackendGatewayService(dio: dio);
        final adapter = GatewayProviderAdapter(
          id: ProviderCatalog.openAiProviderId,
          displayName: 'OpenAI',
          defaultModelId: ProviderCatalog.openAiDefaultModel,
          supportedModelIds: ProviderCatalog.openAiModels
              .map((m) => m.id)
              .toList(),
          gatewayService: gatewayService,
        );

        expect(
          () => adapter.testConnection(),
          throwsA(
            isA<AiNetworkException>().having(
              (e) => e.message,
              'message',
              contains('is not ready on backend gateway'),
            ),
          ),
        );
      },
    );
  });
}
