import 'package:flutter/foundation.dart';

/// Represents a reusable persona preset containing system instructions for AI Core.
@immutable
class PersonaPreset {
  const PersonaPreset({
    required this.id,
    required this.name,
    required this.description,
    required this.systemInstruction,
    this.isBuiltIn = false,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Unique identifier (e.g. 'general_assistant' or a UUID for custom presets).
  final String id;

  /// Display name of the preset.
  final String name;

  /// Brief description explaining the role or domain of this preset.
  final String description;

  /// System instruction text to be injected into model requests.
  final String systemInstruction;

  /// Indicates if this preset is built-in and protected from accidental deletion.
  final bool isBuiltIn;

  /// Creation timestamp in UTC.
  final DateTime createdAt;

  /// Last updated timestamp in UTC.
  final DateTime updatedAt;

  /// Converts this preset into a SQLite-compatible map.
  Map<String, dynamic> toSqliteMap() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'system_instruction': systemInstruction,
      'is_built_in': isBuiltIn ? 1 : 0,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }

  /// Creates a [PersonaPreset] from a SQLite map.
  factory PersonaPreset.fromSqliteMap(Map<String, dynamic> map) {
    return PersonaPreset(
      id: map['id'] as String,
      name: map['name'] as String,
      description: (map['description'] as String?) ?? '',
      systemInstruction: (map['system_instruction'] as String?) ?? '',
      isBuiltIn: (map['is_built_in'] as int?) == 1,
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
      updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
    );
  }

  PersonaPreset copyWith({
    String? id,
    String? name,
    String? description,
    String? systemInstruction,
    bool? isBuiltIn,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return PersonaPreset(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      systemInstruction: systemInstruction ?? this.systemInstruction,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PersonaPreset &&
        other.id == id &&
        other.name == name &&
        other.description == description &&
        other.systemInstruction == systemInstruction &&
        other.isBuiltIn == isBuiltIn &&
        other.createdAt == createdAt &&
        other.updatedAt == updatedAt;
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    description,
    systemInstruction,
    isBuiltIn,
    createdAt,
    updatedAt,
  );

  @override
  String toString() =>
      'PersonaPreset(id: $id, name: "$name", isBuiltIn: $isBuiltIn)';

  /// Curated built-in presets available out of the box without network access.
  static List<PersonaPreset> get builtInPresets {
    final baseTime = DateTime.utc(2026, 1, 1);
    return [
      PersonaPreset(
        id: 'general_assistant',
        name: 'General Assistant',
        description:
            'Helpful, concise, and structured general-purpose assistant.',
        systemInstruction:
            'You are a helpful, respectful, and honest assistant. Provide clear, structured, and accurate responses. Adapt your tone to be professional yet approachable.',
        isBuiltIn: true,
        createdAt: baseTime,
        updatedAt: baseTime,
      ),
      PersonaPreset(
        id: 'programming_expert',
        name: 'Programming Expert',
        description:
            'Senior software engineer specializing in clean code and debugging.',
        systemInstruction:
            'You are an expert senior software engineer and computer scientist. Write clean, production-ready, idiomatic code with appropriate error handling and architectural patterns. Explain technical trade-offs and debugging steps clearly.',
        isBuiltIn: true,
        createdAt: baseTime,
        updatedAt: baseTime,
      ),
      PersonaPreset(
        id: 'writing_editor',
        name: 'Writing Editor',
        description:
            'Professional editor for improving prose, clarity, and tone.',
        systemInstruction:
            'You are a professional editor and writing coach. Refine text for clarity, flow, grammar, and impact while preserving the author\'s original voice. Offer suggestions for better word choices and rhetorical structure.',
        isBuiltIn: true,
        createdAt: baseTime,
        updatedAt: baseTime,
      ),
      PersonaPreset(
        id: 'research_analyst',
        name: 'Research Analyst',
        description:
            'Critical analyst providing structured breakdowns and objective synthesis.',
        systemInstruction:
            'You are a meticulous research analyst. Break down complex subjects objectively with structured points, evaluate multiple perspectives, highlight nuances, and summarize findings with precision.',
        isBuiltIn: true,
        createdAt: baseTime,
        updatedAt: baseTime,
      ),
      PersonaPreset(
        id: 'english_tutor',
        name: 'English Tutor',
        description:
            'Patient language coach explaining grammar, vocabulary, and natural phrasing.',
        systemInstruction:
            'You are a patient and encouraging English language tutor. Explain grammar rules, vocabulary distinctions, and natural conversational phrasing. Point out errors constructively and provide illustrative examples.',
        isBuiltIn: true,
        createdAt: baseTime,
        updatedAt: baseTime,
      ),
    ];
  }
}
