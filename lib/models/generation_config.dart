import 'package:flutter/foundation.dart';

/// Immutable configuration holding model generation hyperparameters for a conversation.
///
/// Unset properties ([temperature], [topP], [maxOutputTokens] are `null`) indicate that the
/// provider's native backend defaults should be preserved.
@immutable
class GenerationConfig {
  const GenerationConfig({this.temperature, this.topP, this.maxOutputTokens});

  /// Sampling temperature controlling randomness.
  /// Suggested range: 0.0 (deterministic) to 2.0 (creative).
  final double? temperature;

  /// Nucleus sampling probability threshold.
  /// Range: 0.0 < topP <= 1.0.
  final double? topP;

  /// Maximum tokens to generate in the model response.
  /// Must be a positive integer (> 0).
  final int? maxOutputTokens;

  /// Returns true if all hyperparameter overrides are null (provider defaults).
  bool get isUnset =>
      temperature == null && topP == null && maxOutputTokens == null;

  /// Validates the configured hyperparameters.
  /// Throws [ArgumentError] if any value violates provider bounds.
  void validate() {
    if (temperature != null) {
      if (temperature!.isNaN || temperature!.isInfinite) {
        throw ArgumentError.value(
          temperature,
          'temperature',
          'Temperature must be a finite number.',
        );
      }
      if (temperature! < 0.0 || temperature! > 2.0) {
        throw ArgumentError.value(
          temperature,
          'temperature',
          'Temperature must be between 0.0 and 2.0.',
        );
      }
    }

    if (topP != null) {
      if (topP!.isNaN || topP!.isInfinite) {
        throw ArgumentError.value(
          topP,
          'topP',
          'Top-P must be a finite number.',
        );
      }
      if (topP! <= 0.0 || topP! > 1.0) {
        throw ArgumentError.value(
          topP,
          'topP',
          'Top-P must be greater than 0.0 and less than or equal to 1.0.',
        );
      }
    }

    if (maxOutputTokens != null) {
      if (maxOutputTokens! <= 0) {
        throw ArgumentError.value(
          maxOutputTokens,
          'maxOutputTokens',
          'Max output tokens must be a positive integer greater than 0.',
        );
      }
    }
  }

  /// Converts this configuration to SQLite-compatible map entries.
  Map<String, dynamic> toSqliteMap() {
    return {
      'temperature': temperature,
      'top_p': topP,
      'max_output_tokens': maxOutputTokens,
    };
  }

  /// Creates a [GenerationConfig] from a SQLite map row.
  factory GenerationConfig.fromSqliteMap(Map<String, dynamic> map) {
    return GenerationConfig(
      temperature: (map['temperature'] as num?)?.toDouble(),
      topP: (map['top_p'] as num?)?.toDouble(),
      maxOutputTokens: map['max_output_tokens'] as int?,
    );
  }

  /// Creates a copy with optional parameter overrides or explicit clears.
  GenerationConfig copyWith({
    double? temperature,
    bool clearTemperature = false,
    double? topP,
    bool clearTopP = false,
    int? maxOutputTokens,
    bool clearMaxOutputTokens = false,
  }) {
    return GenerationConfig(
      temperature: clearTemperature ? null : (temperature ?? this.temperature),
      topP: clearTopP ? null : (topP ?? this.topP),
      maxOutputTokens: clearMaxOutputTokens
          ? null
          : (maxOutputTokens ?? this.maxOutputTokens),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GenerationConfig &&
        other.temperature == temperature &&
        other.topP == topP &&
        other.maxOutputTokens == maxOutputTokens;
  }

  @override
  int get hashCode => Object.hash(temperature, topP, maxOutputTokens);

  @override
  String toString() =>
      'GenerationConfig(temperature: $temperature, topP: $topP, maxOutputTokens: $maxOutputTokens)';
}
