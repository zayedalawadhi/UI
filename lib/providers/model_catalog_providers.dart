import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/ai_exception.dart';
import '../models/ai_provider_model.dart';
import '../services/ai_provider.dart';

// =============================================================================
// Provider Health State & Notifier
// =============================================================================

/// Detailed health and connectivity status of an AI provider.
enum ProviderHealthStatus {
  /// No API key is configured in local secure storage.
  unconfigured,

  /// An API key is configured, but no test has been executed yet for the current key.
  untested,

  /// A connectivity or model fetch test is currently executing.
  testing,

  /// The latest connection test succeeded.
  connected,

  /// Authentication or permission failure (HTTP 401 or 403).
  authError,

  /// Billing quota exhausted or credits depleted (HTTP 402 or 429 quota exhaustion).
  quotaExceeded,

  /// Temporary request rate limit exceeded (HTTP 429 short-term limit).
  rateLimited,

  /// Provider backend servers are unavailable (HTTP 500/502/503/504).
  serverUnavailable,

  /// Network timeout, DNS resolution failure, TLS error, or connection drop.
  networkError,

  /// Any unexpected or unclassified error.
  unknownError,
}

/// Immutable state describing the latest health and verification result of an AI provider.
@immutable
class ProviderHealthState {
  const ProviderHealthState({
    required this.providerId,
    required this.status,
    this.message,
    this.lastTestedAt,
  });

  /// Provider identifier ('gemini', 'openai', 'openrouter').
  final String providerId;

  /// Discrete health status resulting from the latest check.
  final ProviderHealthStatus status;

  /// Sanitized user-facing detail message explaining the status or error.
  final String? message;

  /// Timestamp of the latest test (UTC).
  final DateTime? lastTestedAt;

  bool get isConnected => status == ProviderHealthStatus.connected;
  bool get isTesting => status == ProviderHealthStatus.testing;
  bool get hasError =>
      status == ProviderHealthStatus.authError ||
      status == ProviderHealthStatus.quotaExceeded ||
      status == ProviderHealthStatus.rateLimited ||
      status == ProviderHealthStatus.serverUnavailable ||
      status == ProviderHealthStatus.networkError ||
      status == ProviderHealthStatus.unknownError;

  ProviderHealthState copyWith({
    String? providerId,
    ProviderHealthStatus? status,
    String? message,
    bool clearMessage = false,
    DateTime? lastTestedAt,
  }) {
    return ProviderHealthState(
      providerId: providerId ?? this.providerId,
      status: status ?? this.status,
      message: clearMessage ? null : (message ?? this.message),
      lastTestedAt: lastTestedAt ?? this.lastTestedAt,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ProviderHealthState &&
        other.providerId == providerId &&
        other.status == status &&
        other.message == message &&
        other.lastTestedAt == lastTestedAt;
  }

  @override
  int get hashCode => Object.hash(providerId, status, message, lastTestedAt);

  @override
  String toString() =>
      'ProviderHealthState(provider: $providerId, status: $status, lastTestedAt: $lastTestedAt)';
}

/// Manages connectivity testing and health status tracking for a specific provider.
class ProviderHealthNotifier extends StateNotifier<ProviderHealthState> {
  ProviderHealthNotifier({
    required String providerId,
    required AiProvider provider,
    bool? hasKeyInitially,
  }) : _provider = provider,
       super(
         ProviderHealthState(
           providerId: providerId,
           status: hasKeyInitially != null
               ? (hasKeyInitially
                     ? ProviderHealthStatus.untested
                     : ProviderHealthStatus.unconfigured)
               : ProviderHealthStatus.untested,
         ),
       ) {
    if (hasKeyInitially == null) {
      _checkInitialStatus();
    }
  }

  final AiProvider _provider;
  int _operationSequence = 0;

  /// Returns the current operation sequence counter.
  int get currentOperationId => _operationSequence;

  /// Starts a new health operation sequence and returns its unique ID.
  int nextOperationId() => ++_operationSequence;

  Future<void> _checkInitialStatus() async {
    final opId = nextOperationId();
    try {
      final hasKey = await _provider.isConfigured();
      if (!mounted) return;
      if (opId < _operationSequence) return;
      if (state.status == ProviderHealthStatus.untested ||
          state.status == ProviderHealthStatus.unconfigured) {
        state = state.copyWith(
          status: hasKey
              ? ProviderHealthStatus.untested
              : ProviderHealthStatus.unconfigured,
        );
      }
    } catch (_) {}
  }

  /// Executes a connection test and updates health status based on the exact outcome.
  Future<bool> testConnection() async {
    final opId = nextOperationId();
    state = state.copyWith(
      status: ProviderHealthStatus.testing,
      clearMessage: true,
    );

    final isConfigured = await _provider.isConfigured();
    if (!isConfigured) {
      if (opId < _operationSequence) return false;
      state = state.copyWith(
        status: ProviderHealthStatus.unconfigured,
        message: 'No API key configured for ${state.providerId}.',
        lastTestedAt: DateTime.now().toUtc(),
      );
      return false;
    }

    try {
      final success = await _provider.testConnection();
      if (opId < _operationSequence) return success;
      if (success) {
        state = state.copyWith(
          status: ProviderHealthStatus.connected,
          clearMessage: true,
          lastTestedAt: DateTime.now().toUtc(),
        );
        return true;
      } else {
        state = state.copyWith(
          status: ProviderHealthStatus.unknownError,
          message: 'Connection test returned an unsuccessful status.',
          lastTestedAt: DateTime.now().toUtc(),
        );
        return false;
      }
    } catch (e) {
      if (opId < _operationSequence) return false;
      _applyError(e);
      return false;
    }
  }

  /// Categorizes and records an error into a discrete health status.
  void _applyError(Object error, [DateTime? timestamp]) {
    final now = timestamp ?? DateTime.now().toUtc();
    final String errorMsg = error is AiException
        ? error.message
        : error.toString();

    if (error is AiAuthException) {
      state = state.copyWith(
        status: ProviderHealthStatus.authError,
        message: errorMsg,
        lastTestedAt: now,
      );
    } else if (error is AiRateLimitException) {
      final lowerMsg = errorMsg.toLowerCase();
      final isCreditOrQuota =
          error.isQuotaExceeded ||
          lowerMsg.contains('insufficient') ||
          lowerMsg.contains('credit') ||
          lowerMsg.contains('quota');

      state = state.copyWith(
        status: isCreditOrQuota
            ? ProviderHealthStatus.quotaExceeded
            : ProviderHealthStatus.rateLimited,
        message: errorMsg,
        lastTestedAt: now,
      );
    } else if (error is AiServerException) {
      state = state.copyWith(
        status: ProviderHealthStatus.serverUnavailable,
        message: errorMsg,
        lastTestedAt: now,
      );
    } else if (error is AiNetworkException) {
      state = state.copyWith(
        status: ProviderHealthStatus.networkError,
        message: errorMsg,
        lastTestedAt: now,
      );
    } else {
      state = state.copyWith(
        status: ProviderHealthStatus.unknownError,
        message: errorMsg,
        lastTestedAt: now,
      );
    }
  }

  /// Invalidates previous connection results whenever an API key is saved or deleted.
  void invalidateOnKeyChange(bool hasKey) {
    nextOperationId();
    state = state.copyWith(
      status: hasKey
          ? ProviderHealthStatus.untested
          : ProviderHealthStatus.unconfigured,
      clearMessage: true,
      lastTestedAt: DateTime.now().toUtc(),
    );
  }

  /// Updates health state from an external error (e.g. during model fetch or chat).
  /// Rejects stale updates if a newer operation has since executed.
  void recordFailure(Object error, {DateTime? timestamp, int? operationId}) {
    if (operationId != null && operationId < _operationSequence) return;
    if (timestamp != null &&
        state.lastTestedAt != null &&
        timestamp.isBefore(state.lastTestedAt!)) {
      return;
    }
    nextOperationId();
    _applyError(error, timestamp);
  }

  /// Records a successful interaction (e.g. successful chat or model list).
  /// Rejects stale updates if a newer operation has since executed.
  void recordSuccess({DateTime? timestamp, int? operationId}) {
    if (operationId != null && operationId < _operationSequence) return;
    if (timestamp != null &&
        state.lastTestedAt != null &&
        timestamp.isBefore(state.lastTestedAt!)) {
      return;
    }
    nextOperationId();
    state = state.copyWith(
      status: ProviderHealthStatus.connected,
      clearMessage: true,
      lastTestedAt: timestamp ?? DateTime.now().toUtc(),
    );
  }
}

// =============================================================================
// Dynamic Model Catalog State & Notifier
// =============================================================================

/// Immutable state containing the active model catalog for a specific provider.
@immutable
class ProviderCatalogState {
  const ProviderCatalogState({
    required this.providerId,
    required this.models,
    this.isLoading = false,
    this.errorMessage,
    this.lastSyncedAt,
    this.isDynamic = false,
    this.lastSyncFoundCount,
  });

  /// The provider identifier ('gemini', 'openai', 'openrouter').
  final String providerId;

  /// The active models list (either bundled defaults or dynamically discovered).
  final List<AiModelInfo> models;

  /// Whether a catalog fetch/refresh is in progress.
  final bool isLoading;

  /// Any error message from the most recent refresh attempt.
  final String? errorMessage;

  /// Timestamp of the last successful dynamic sync (UTC).
  final DateTime? lastSyncedAt;

  /// Whether the current list of models was verified and retrieved dynamically.
  final bool isDynamic;

  /// Number of chat-compatible models returned in the latest dynamic sync.
  /// Null if dynamic discovery has not executed yet.
  final int? lastSyncFoundCount;

  /// True if dynamic discovery ran successfully but returned 0 chat-compatible models.
  bool get hasEmptyDynamicDiscovery =>
      lastSyncFoundCount != null &&
      lastSyncFoundCount == 0 &&
      errorMessage == null;

  /// Looks up a model by ID.
  /// If the ID is unknown or belongs to a historical conversation session,
  /// returns a safe unverified [AiModelInfo] without altering the catalog.
  AiModelInfo getModel(String modelId) {
    for (final m in models) {
      if (m.id == modelId) return m;
    }
    return AiModelInfo(
      id: modelId,
      name: modelId,
      providerId: providerId,
      description: 'Historical or unverified model',
      origin: ModelOrigin.historicalUnverified,
      isChatSupported: true,
    );
  }

  ProviderCatalogState copyWith({
    String? providerId,
    List<AiModelInfo>? models,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
    DateTime? lastSyncedAt,
    bool? isDynamic,
    int? lastSyncFoundCount,
  }) {
    return ProviderCatalogState(
      providerId: providerId ?? this.providerId,
      models: models ?? this.models,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      isDynamic: isDynamic ?? this.isDynamic,
      lastSyncFoundCount: lastSyncFoundCount ?? this.lastSyncFoundCount,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ProviderCatalogState &&
        other.providerId == providerId &&
        listEquals(other.models, models) &&
        other.isLoading == isLoading &&
        other.errorMessage == errorMessage &&
        other.lastSyncedAt == lastSyncedAt &&
        other.isDynamic == isDynamic &&
        other.lastSyncFoundCount == lastSyncFoundCount;
  }

  @override
  int get hashCode => Object.hash(
    providerId,
    Object.hashAll(models),
    isLoading,
    errorMessage,
    lastSyncedAt,
    isDynamic,
    lastSyncFoundCount,
  );

  @override
  String toString() =>
      'ProviderCatalogState(provider: $providerId, models: ${models.length}, dynamic: $isDynamic, found: $lastSyncFoundCount, loading: $isLoading)';
}

/// Manages caching, dynamic refresh, fallback, and deduplication of AI models.
class ProviderCatalogNotifier extends StateNotifier<ProviderCatalogState> {
  ProviderCatalogNotifier({
    required String providerId,
    required AiProvider provider,
    required List<AiModelInfo> initialDefaults,
    ProviderHealthNotifier? healthNotifier,
  }) : _provider = provider,
       _healthNotifier = healthNotifier,
       super(
         ProviderCatalogState(
           providerId: providerId,
           models: List.unmodifiable(initialDefaults),
           isLoading: false,
           isDynamic: false,
         ),
       );

  final AiProvider _provider;
  final ProviderHealthNotifier? _healthNotifier;

  /// Fetches the latest available models from the provider REST API.
  ///
  /// - On success: updates catalog with deduplicated models and marks them as dynamic.
  /// - On failure: preserves previous models (or bundled defaults) and exposes the error.
  Future<bool> refreshModels() async {
    if (state.isLoading) return false;

    final opId = _healthNotifier?.nextOperationId();
    state = state.copyWith(isLoading: true, clearError: true);

    final isConfigured = await _provider.isConfigured();
    if (!isConfigured) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'API key is not configured for ${state.providerId}.',
      );
      _healthNotifier?.invalidateOnKeyChange(false);
      return false;
    }

    try {
      final fetched = await _provider.fetchAvailableModels();

      // Deduplicate by model ID while preserving order
      final seenIds = <String>{};
      final deduped = <AiModelInfo>[];
      for (final m in fetched) {
        if (m.providerId == state.providerId && seenIds.add(m.id)) {
          deduped.add(m);
        }
      }

      state = state.copyWith(
        models: deduped.isNotEmpty ? List.unmodifiable(deduped) : state.models,
        isLoading: false,
        clearError: true,
        lastSyncedAt: DateTime.now().toUtc(),
        isDynamic: deduped.isNotEmpty,
        lastSyncFoundCount: deduped.length,
      );

      _healthNotifier?.recordSuccess(operationId: opId);
      return true;
    } catch (e) {
      final errorMsg = e is AiException ? e.message : e.toString();

      // Preserve existing models list (last successful sync or bundled defaults)
      state = state.copyWith(isLoading: false, errorMessage: errorMsg);

      _healthNotifier?.recordFailure(e, operationId: opId);
      return false;
    }
  }
}
