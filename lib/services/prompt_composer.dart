/// Deterministic prompt composition helper for combining persona preset
/// instructions and conversation-specific custom instructions.
class PromptComposer {
  const PromptComposer._();

  /// Composes an effective system instruction string from an optional persona preset
  /// instruction and an optional conversation-specific custom instruction.
  ///
  /// Precedence rules:
  /// - If both are empty or whitespace-only: returns `null`.
  /// - If only [presetInstruction] is present: returns the trimmed preset instruction.
  /// - If only [customInstruction] is present: returns the trimmed custom instruction.
  /// - If both are present: combines them cleanly with a clear boundary, preserving
  ///   the persona's foundational role and the conversation's supplemental requirements:
  ///   ```
  ///   {presetInstruction}
  ///
  ///   Additional Guidelines:
  ///   {customInstruction}
  ///   ```
  static String? compose({
    String? presetInstruction,
    String? customInstruction,
  }) {
    final cleanPreset = presetInstruction?.trim();
    final cleanCustom = customInstruction?.trim();

    final hasPreset = cleanPreset != null && cleanPreset.isNotEmpty;
    final hasCustom = cleanCustom != null && cleanCustom.isNotEmpty;

    if (!hasPreset && !hasCustom) {
      return null;
    }

    if (hasPreset && !hasCustom) {
      return cleanPreset;
    }

    if (!hasPreset && hasCustom) {
      return cleanCustom;
    }

    return '$cleanPreset\n\nAdditional Guidelines:\n$cleanCustom';
  }
}
