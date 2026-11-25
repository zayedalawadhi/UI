# AI Core — Phase 6.1 Design Specification
## Unified Token Usage & Context Window Tracking

**Document Version:** 1.1.0 (Pre-Implementation Review & Correction)  
**Specification Date:** October 22, 2026  
**Status:** Approved for Implementation (Design Only — Code & Schema Unmodified)  
**Author:** Senior Flutter Software Architect  
**Target Milestone:** Phase 6.1 / TASK-P1-C  
**Preceding Milestones:** Phase 5.0 (Streaming), Phase 5.1 (Markdown/LaTeX), Phase 5.2 (System Presets), Phase 5.3 (Multimodal Attachments), Milestone 5 (Export), Phase 6.0 (Hyperparameters)

---

## 1. Executive Summary & Objective

The objective of **Phase 6.1** is to introduce robust, provider-neutral **token usage tracking** and **context-window observability** into the AI Core Flutter application across **Google Gemini**, **OpenAI**, and **OpenRouter**.

Following the completion of Phase 6.0 (Model Generation Hyperparameters), users can configure constraints like `max_output_tokens`, but the application currently discards the token usage metadata returned by upstream APIs. As a result, users have no visibility into:
1. Actual prompt token consumption (including context history, system instructions, and multimodal attachments).
2. Output token generation length and whether responses halted due to `max_output_tokens` limits.
3. Accumulated conversation token volume (distinguishing active message thread usage from cumulative session usage across retries).
4. Active model context-window capacity and saturation.

This revised specification incorporates essential design corrections:
- **Preserves attempt-level audit trails:** When an assistant response is retried, previous usage records are **not deleted**; they are preserved as historical attempts to maintain an accurate record of total provider resources consumed.
- **Differentiates active vs. cumulative usage:** Clearly distinguishes the token count of the currently visible conversation thread from the cumulative tokens billed across all attempts.
- **Formalizes missing-usage semantics:** Distinguishes unpopulated data (`status: unavailable` with null counts) from legitimate zero-token counts, avoiding fabricated numbers.
- **Grounds provider mechanics in official documentation:** Integrates official API schemas for Gemini (`UsageMetadata`), OpenAI Chat Completions (`usage` with `stream_options`), and OpenRouter.
- **Clarifies context-window metadata:** Strictly separates physical model context limits from configured output caps and turn prompt token counts.

---

## 2. Architecture & Request/Response Flow Baseline

### 2.1 Current Codebase State (Phase 6.0 Baseline)
- **Providers:** `GeminiService`, `OpenAiService`, and `OpenRouterService` implement `AiProvider` (`sendMessage` returning `Future<String>` and `sendMessageStream` yielding `Stream<String>`).
- **Response Parsing:**
  - `GeminiService`: `_parseResponse` extracts `candidates[0].content.parts[*].text`. It receives `usageMetadata` from the REST response but drops it. In streaming, `sseStream` yields text deltas and drops metadata.
  - `OpenAiService`: `sendMessage` extracts `choices[0].message.content` and drops `usage`. In streaming, it omits `stream_options: {"include_usage": true}`, causing OpenAI to omit usage events from the SSE stream.
  - `OpenRouterService`: `sendMessage` drops `usage`. In streaming, it yields text deltas without capturing trailing usage objects.
- **Persistence:** SQLite `schemaVersion = 4` with `conversations` (including `temperature`, `top_p`, `max_output_tokens`), `messages`, `persona_presets`, and `message_attachments`.
- **State Management:** Riverpod 2.6.1 `ChatNotifier` coordinates message creation, history windowing (`maxContextMessages = 50`), stream chunk accumulation, SQLite commits, and cancellation.

### 2.2 Phase 6.1 Architectural Goal
To support token usage tracking without breaking existing `AiProvider` signatures or UI contracts:
1. Providers capture authoritative usage data during both unary HTTP execution and SSE stream parsing.
2. An immutable, normalized `TokenUsage` domain model is associated with each message attempt.
3. A dedicated `message_token_usages` SQLite table (schema v5) persists metrics with relational integrity, attempt indexes, and cascade deletion.
4. Active vs. cumulative conversation usage totals are clearly separated.
5. Real-time context saturation metrics are surfaced in the UI alongside model context-window limits.

```mermaid
sequenceDiagram
    participant User as Chat UI
    participant Notifier as ChatNotifier
    participant Provider as AiProvider (Dio)
    participant API as LLM Endpoint (SSE)
    participant DB as SQLite (Schema v5)

    User->>Notifier: sendMessage("Explain Quantum Mechanics")
    Notifier->>DB: saveMessage(userMessage)
    Notifier->>Provider: sendMessageStream(history, modelId, ...)
    Provider->>API: POST /stream (with stream_options/include_usage)
    loop SSE Chunks
        API-->>Provider: text delta chunks
        Provider-->>Notifier: yield "token..."
        Notifier-->>User: append to active bubble
    end
    API-->>Provider: final chunk with usage payload
    Provider-->>Provider: parse and stash TokenUsage
    API-->>Provider: stream closed / [DONE]
    Provider-->>Notifier: Stream closes (usage callback: TokenUsage)
    Notifier->>DB: saveMessage(assistantMessage) + saveTokenUsage(tokenUsage, attempt: 1, active: 1)
    Notifier->>User: update message with authoritative TokenBadge
```

---

## 3. Normalized Data Model Specification

### 3.1 Domain Entity: `TokenUsage`

A new immutable domain model [`TokenUsage`](file:///d:/flutter%20projects/Ui/Ui_2/lib/models/token_usage.dart) will be introduced in `lib/models/token_usage.dart`:

```dart
import 'package:flutter/foundation.dart';

/// Status indicating how token usage was obtained.
enum TokenUsageStatus {
  /// Authoritative usage reported directly by the provider API.
  reported,

  /// Heuristic estimate calculated locally (e.g. offline fallback; clearly distinguished).
  estimated,

  /// Provider does not support usage, or request failed/cancelled before reporting.
  unavailable,
}

/// Normalized, provider-neutral representation of token consumption for a single message attempt.
@immutable
class TokenUsage {
  const TokenUsage({
    required this.id,
    required this.messageId,
    required this.conversationId,
    required this.providerId,
    required this.modelId,
    this.attemptNumber = 1,
    this.isActive = true,
    this.promptTokens,
    this.completionTokens,
    this.totalTokens,
    this.cachedPromptTokens,
    this.reasoningTokens,
    this.status = TokenUsageStatus.reported,
    required this.createdAt,
  });

  /// Unique identifier (UUID v4).
  final String id;

  /// Foreign key referencing messages.id.
  final String messageId;

  /// Foreign key referencing conversations.id.
  final String conversationId;

  /// Provider identifier that processed the request (e.g. 'gemini', 'openai', 'openrouter').
  final String providerId;

  /// Model identifier that processed the request (e.g. 'gpt-4o-mini', 'gemini-3.8-flash').
  final String modelId;

  /// 1-based attempt index for this message turn (1 for initial request, 2+ for retries).
  final int attemptNumber;

  /// Whether this attempt represents the currently visible/displayed response.
  final bool isActive;

  /// Number of input/prompt tokens consumed by this turn (context, prompt, system prompt, attachments).
  final int? promptTokens;

  /// Number of output/completion tokens generated by the model.
  final int? completionTokens;

  /// Total tokens consumed for this request (promptTokens + completionTokens, or provider-calculated total).
  final int? totalTokens;

  /// Cached prompt tokens, if reported by provider (OpenAI prompt caching, Gemini context caching).
  final int? cachedPromptTokens;

  /// Internal reasoning/thought tokens, if reported by provider (OpenAI o1/o3 reasoning, Gemini thoughts).
  final int? reasoningTokens;

  /// Origin and reliability status of this usage record.
  final TokenUsageStatus status;

  /// Timestamp when the usage record was captured.
  final DateTime createdAt;

  /// Whether authoritative numeric data is present.
  bool get hasAuthoritativeData =>
      status == TokenUsageStatus.reported &&
      (promptTokens != null || completionTokens != null || totalTokens != null);

  /// Safe effective total tokens (falls back to prompt + completion if totalTokens is omitted).
  int? get effectiveTotalTokens {
    if (totalTokens != null) return totalTokens;
    if (promptTokens != null && completionTokens != null) {
      return promptTokens! + completionTokens!;
    }
    return promptTokens ?? completionTokens;
  }

  /// Serialization to SQLite map.
  Map<String, dynamic> toSqliteMap() {
    return {
      'id': id,
      'message_id': messageId,
      'conversation_id': conversationId,
      'provider_id': providerId,
      'model_id': modelId,
      'attempt_number': attemptNumber,
      'is_active': isActive ? 1 : 0,
      'prompt_tokens': promptTokens,
      'completion_tokens': completionTokens,
      'total_tokens': effectiveTotalTokens,
      'cached_prompt_tokens': cachedPromptTokens,
      'reasoning_tokens': reasoningTokens,
      'status': status.name,
      'created_at': createdAt.toUtc().toIso8601String(),
    };
  }

  /// Deserialization from SQLite map.
  factory TokenUsage.fromSqliteMap(Map<String, dynamic> map) {
    return TokenUsage(
      id: map['id'] as String,
      messageId: map['message_id'] as String,
      conversationId: map['conversation_id'] as String,
      providerId: map['provider_id'] as String,
      modelId: map['model_id'] as String,
      attemptNumber: (map['attempt_number'] as int?) ?? 1,
      isActive: (map['is_active'] as int?) != 0,
      promptTokens: map['prompt_tokens'] as int?,
      completionTokens: map['completion_tokens'] as int?,
      totalTokens: map['total_tokens'] as int?,
      cachedPromptTokens: map['cached_prompt_tokens'] as int?,
      reasoningTokens: map['reasoning_tokens'] as int?,
      status: TokenUsageStatus.values.firstWhere(
        (e) => e.name == map['status'],
        orElse: () => TokenUsageStatus.reported,
      ),
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }

  TokenUsage copyWith({
    String? id,
    String? messageId,
    String? conversationId,
    String? providerId,
    String? modelId,
    int? attemptNumber,
    bool? isActive,
    int? promptTokens,
    int? completionTokens,
    int? totalTokens,
    int? cachedPromptTokens,
    int? reasoningTokens,
    TokenUsageStatus? status,
    DateTime? createdAt,
  }) {
    return TokenUsage(
      id: id ?? this.id,
      messageId: messageId ?? this.messageId,
      conversationId: conversationId ?? this.conversationId,
      providerId: providerId ?? this.providerId,
      modelId: modelId ?? this.modelId,
      attemptNumber: attemptNumber ?? this.attemptNumber,
      isActive: isActive ?? this.isActive,
      promptTokens: promptTokens ?? this.promptTokens,
      completionTokens: completionTokens ?? this.completionTokens,
      totalTokens: totalTokens ?? this.totalTokens,
      cachedPromptTokens: cachedPromptTokens ?? this.cachedPromptTokens,
      reasoningTokens: reasoningTokens ?? this.reasoningTokens,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
```

### 3.2 Updates to `ChatMessage`
`ChatMessage` in `lib/models/chat_message.dart` will expose:
```dart
/// Authoritative token usage for the active/displayed attempt of this message.
final TokenUsage? tokenUsage;
```
- Existing constructors and `copyWith` remain backward compatible.
- Serialization and SQLite queries map `tokenUsage` when available.

---

## 4. Provider-Specific Response Semantics & Official Documentation Grounding

The semantics below are grounded directly in official API specifications and verified through source inspection:

| Provider Feature | Google Gemini (`v1beta`) | OpenAI Chat Completions (`v1`) | OpenRouter (`api/v1`) |
| :--- | :--- | :--- | :--- |
| **API Protocol** | REST & SSE (`streamGenerateContent?alt=sse`) | REST & SSE (`/chat/completions`) | REST & SSE (`/chat/completions`) |
| **Verification Source** | Source Inspection & Official Gemini Reference (`generate-content.md#usagemetadata`) | Source Inspection & Official OpenAI API Reference | Source Inspection & OpenRouter API Specification |
| **Unary Payload Location** | `response.data['usageMetadata']` | `response.data['usage']` | `response.data['usage']` |
| **Streaming Usage Delivery** | Native in candidate SSE chunks (typically final chunk) | Requires **`stream_options: {"include_usage": true}`** in request body | Emitted on final event (supports `stream_options`) |
| **Streaming Event Format** | `{"candidates": [...], "usageMetadata": {...}}` | Final chunk before `[DONE]` with `choices: []`, `usage: {...}` | Final chunk before `[DONE]` with `choices: []`, `usage: {...}` |
| **Prompt Tokens Key** | `promptTokenCount` (int) | `prompt_tokens` (int) | `prompt_tokens` (int) |
| **Completion Tokens Key**| `candidatesTokenCount` (int) | `completion_tokens` (int) | `completion_tokens` (int) |
| **Total Tokens Key** | `totalTokenCount` (int) | `total_tokens` (int) | `total_tokens` (int) |
| **Cached Tokens Key** | `cachedContentTokenCount` (int) | `prompt_tokens_details.cached_tokens` (int) | `prompt_tokens_details.cached_tokens` (int, if supported) |
| **Reasoning Tokens Key** | `thoughtsTokenCount` (int) | `completion_tokens_details.reasoning_tokens` (int) | Under completion details (if supported) |
| **Live API Status** | **NOT RUN** (Mocked test validation verified) | **NOT RUN** (Mocked test validation verified) | **NOT RUN** (Mocked test validation verified) |

### 4.1 Google Gemini Details
- In official Gemini documentation (`UsageMetadata`):
  - `promptTokenCount`: Total tokens in the prompt (including cached content and system framing).
  - `candidatesTokenCount`: Generated response candidate tokens.
  - `cachedContentTokenCount`: Tokens served from Gemini context cache.
  - `thoughtsTokenCount`: Thinking tokens generated by Gemini Thinking models (`gemini-2.0-flash-thinking-exp`).
  - `totalTokenCount`: Sum of prompt + thoughts + candidate tokens.
- Gemini streaming emits `usageMetadata` natively; no extra query parameters or header flags are required.

### 4.2 OpenAI Chat Completions Details
- In official OpenAI documentation:
  - Non-streaming responses always return `usage`.
  - **Streaming SSE streams omit usage by default.** To receive usage, `stream_options: {"include_usage": true}` **MUST** be passed in the request body. When passed, OpenAI emits a dedicated usage event right before `data: [DONE]`:
    ```json
    data: {"id": "chatcmpl-123", "object": "chat.completion.chunk", "created": 1677652288, "model": "gpt-4o-mini", "choices": [], "usage": {"prompt_tokens": 19, "completion_tokens": 10, "total_tokens": 29, "prompt_tokens_details": {"cached_tokens": 0}, "completion_tokens_details": {"reasoning_tokens": 0}}}
    ```
  - For reasoning models (`o1`, `o3`), `completion_tokens` includes `completion_tokens_details.reasoning_tokens`.

### 4.3 OpenRouter Details
- OpenRouter normalizes requests to OpenAI-compatible payloads. Passing `stream_options: {"include_usage": true}` is supported. If a third-party upstream model does not support usage reporting and omits the object, AI Core records `status: TokenUsageStatus.unavailable`.

### 4.4 Non-Breaking Provider Contract Evolution
To maintain full backward compatibility with existing tests and UI flows, `AiProvider` receives an optional callback:
```dart
Future<String> sendMessage({
  required List<ChatMessage> history,
  String? modelId,
  String? systemInstruction,
  GenerationConfig? generationConfig,
  void Function(TokenUsage)? onUsageReceived,
});

Stream<String> sendMessageStream({
  required List<ChatMessage> history,
  String? modelId,
  String? systemInstruction,
  GenerationConfig? generationConfig,
  CancelToken? cancelToken,
  void Function(TokenUsage)? onUsageReceived,
});
```

---

## 5. Persistence, Attempt Accounting & Migration (v4 $\to$ v5)

### 5.1 Attempt-Level Accounting Architecture
Rather than deleting or overwriting previous records during retries, AI Core will preserve every attempt:
1. Every provider request that generates or attempts generation for a message turn receives an `attempt_number` ($1, 2, \dots$).
2. Only one record per `message_id` has `is_active = 1` (the currently displayed response). Previous attempts have `is_active = 0`.
3. A unique constraint `UNIQUE(message_id, attempt_number)` guarantees that a duplicate event cannot be inserted for the same attempt.

### 5.2 Schema v5 Definition

```sql
CREATE TABLE message_token_usages (
  id TEXT PRIMARY KEY,
  message_id TEXT NOT NULL,
  conversation_id TEXT NOT NULL,
  provider_id TEXT NOT NULL,
  model_id TEXT NOT NULL,
  attempt_number INTEGER NOT NULL DEFAULT 1,
  is_active INTEGER NOT NULL DEFAULT 1,
  prompt_tokens INTEGER,
  completion_tokens INTEGER,
  total_tokens INTEGER,
  cached_prompt_tokens INTEGER,
  reasoning_tokens INTEGER,
  status TEXT NOT NULL,
  created_at TEXT NOT NULL,
  FOREIGN KEY (message_id) REFERENCES messages(id) ON DELETE CASCADE,
  FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE,
  UNIQUE(message_id, attempt_number)
);

CREATE INDEX idx_token_usages_message_id ON message_token_usages(message_id);
CREATE INDEX idx_token_usages_conversation_id ON message_token_usages(conversation_id);
CREATE INDEX idx_token_usages_active ON message_token_usages(conversation_id, is_active);
```

### 5.3 Active vs. Cumulative Conversation Totals
With attempt-level accounting, conversation totals are defined unambiguously:
- **Active Thread Usage (Current Visible State):**
  ```sql
  SELECT 
    SUM(prompt_tokens) AS active_prompt_tokens,
    SUM(completion_tokens) AS active_completion_tokens,
    SUM(total_tokens) AS active_total_tokens
  FROM message_token_usages
  WHERE conversation_id = ? AND is_active = 1 AND status = 'reported';
  ```
  *Use Case:* Reflects the size and cost of the currently displayed dialogue tree.
- **Cumulative Session Usage (Total Billed / Consumed):**
  ```sql
  SELECT 
    SUM(total_tokens) AS cumulative_total_tokens
  FROM message_token_usages
  WHERE conversation_id = ? AND status = 'reported';
  ```
  *Use Case:* Reflects total API resources consumed, including discarded retry attempts.

### 5.4 Migration Logic in `DatabaseService._onUpgrade`

```dart
if (oldVersion < 5) {
  await db.transaction((txn) async {
    await txn.execute('''
      CREATE TABLE IF NOT EXISTS message_token_usages (
        id TEXT PRIMARY KEY,
        message_id TEXT NOT NULL,
        conversation_id TEXT NOT NULL,
        provider_id TEXT NOT NULL,
        model_id TEXT NOT NULL,
        attempt_number INTEGER NOT NULL DEFAULT 1,
        is_active INTEGER NOT NULL DEFAULT 1,
        prompt_tokens INTEGER,
        completion_tokens INTEGER,
        total_tokens INTEGER,
        cached_prompt_tokens INTEGER,
        reasoning_tokens INTEGER,
        status TEXT NOT NULL,
        created_at TEXT NOT NULL,
        FOREIGN KEY (message_id) REFERENCES messages(id) ON DELETE CASCADE,
        FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE,
        UNIQUE(message_id, attempt_number)
      );
    ''');
    await txn.execute(
      'CREATE INDEX IF NOT EXISTS idx_token_usages_message_id ON message_token_usages(message_id);',
    );
    await txn.execute(
      'CREATE INDEX IF NOT EXISTS idx_token_usages_conversation_id ON message_token_usages(conversation_id);',
    );
    await txn.execute(
      'CREATE INDEX IF NOT EXISTS idx_token_usages_active ON message_token_usages(conversation_id, is_active);',
    );
  });
}
```

- **Backward Compatibility:** All existing pre-v5 messages have no records in `message_token_usages`. When querying messages, a `LEFT JOIN` on `message_token_usages ... AND is_active = 1` yields `tokenUsage: null`, which the UI renders gracefully as "No usage data".

---

## 6. Streaming, Cancellation, Missing Usage & Retry Lifecycle

The exact lifecycle across all execution outcomes is defined below:

| Execution Outcome | Text / Message State | Usage Metadata Captured | SQLite `message_token_usages` Action | UI Display |
| :--- | :--- | :--- | :--- | :--- |
| **1. Successful Non-Streaming** | Full text, `MessageStatus.completed` | Authoritative `usageMetadata` / `usage` | Insert `attempt_number: 1`, `is_active: 1`, `status: reported` | Token badge with full breakdown |
| **2. Successful Streaming** | Full accumulated text, `MessageStatus.completed` | Final SSE chunk usage payload | Insert `attempt_number: 1`, `is_active: 1`, `status: reported` | Token badge with full breakdown |
| **3. Stream without Usage** | Full text, `MessageStatus.completed` | No usage chunk emitted before `[DONE]` | Insert `attempt_number: 1`, `is_active: 1`, `status: unavailable`, null counts | Badge omitted |
| **4. User Cancellation** | Partial text, `MessageStatus.error` | Interrupted; no final usage chunk | Insert `attempt_number: 1`, `is_active: 1`, `status: unavailable`, null counts | Badge omitted |
| **5. Pre-Output Network Failure**| No assistant message created | None | **No database record created** (request aborted before turn created) | Error snackbar |
| **6. Mid-Stream Network Drop** | Partial text, `MessageStatus.error` | Interrupted; no final usage chunk | Insert `attempt_number: 1`, `is_active: 1`, `status: unavailable`, null counts | Badge omitted, Retry available |
| **7. Retry of Failed Attempt** | Overwritten by retry stream | Captured on retry completion | 1. `UPDATE message_token_usages SET is_active = 0 WHERE message_id = ?;`<br>2. Insert new record with `attempt_number: 2`, `is_active: 1` | Displays Attempt 2 usage badge |
| **8. Retry of Completed Message**| Replaced with new generated text | Captured on retry completion | 1. Prior attempt marked `is_active = 0`<br>2. New record inserted with `attempt_number = prior + 1`, `is_active = 1` | Displays new active attempt usage |

### Strict Invariants:
1. **Never treat missing usage as zero.** Missing usage has `promptTokens: null, completionTokens: null, totalTokens: null` with `status: TokenUsageStatus.unavailable`. Zero tokens indicates free consumption, which is false.
2. **Never create premature usage records.** A usage record is only created when an attempt concludes (completed, cancelled, or failed with partial text). No speculative placeholder usage rows are inserted.

---

## 7. Context Window Tracking Boundaries & Metadata

### 7.1 Source, Confidence & Update Strategy

| Provider | Context Capacity Sourcing Method | Confidence Level | Update Strategy | Fallback if Missing |
| :--- | :--- | :--- | :--- | :--- |
| **Google Gemini** | Dynamic discovery via `listModels()` from `inputTokenLimit` | **Authoritative (API Verified)** | Updated during dynamic model catalog refresh | Curated catalog fallback |
| **OpenRouter** | Dynamic discovery via `listModels()` from `context_length` | **Authoritative (API Verified)** | Updated during dynamic model catalog refresh | `null` (Unknown Context Limit) |
| **OpenAI** | Curated catalog in `ProviderCatalog.openAiModels` | **Curated Static Metadata** | Maintained in app codebase (OpenAI `/models` returns 0 limit info) | `null` (Unknown Context Limit) |

### 7.2 Conceptual Separation of Constraints

```
┌────────────────────────────────────────────────────────────────────────┐
│                   TOTAL MODEL CONTEXT WINDOW CAPACITY                  │
│       e.g. 128,000 tokens (AiModelInfo.contextLength)                  │
├──────────────────────────────────────────────┬─────────────────────────┤
│            INPUT PROMPT TOKENS               │  OUTPUT TOKENS LIMIT    │
│  (History + System Prompt + Attachments)     │  e.g. 4,096 tokens      │
│  e.g. 1,450 tokens (TokenUsage.promptTokens) │ (max_output_tokens)     │
└──────────────────────────────────────────────┴─────────────────────────┘
```

1. **Total Context Window Capacity (`AiModelInfo.contextLength`):** Hard limit of the model architecture.
2. **Configured Maximum Output Tokens (`Conversation.maxOutputTokens`):** User ceiling on generation length.
3. **Turn Prompt Tokens (`TokenUsage.promptTokens`):** Actual input tokens consumed in that specific turn as reported by the provider.
4. **Estimated Conversation Context:** Any client-side character count heuristic is strictly labeled as `Estimated` and is never conflated with authoritative token counts.

---

## 8. UI and Export Presentation

### 8.1 Message Bubble Token Badge
- In `lib/screens/chat_screen.dart`, beneath the assistant message text:
  - An unobtrusive badge/chip:
    - If authoritative: `84 tokens` (with `Icons.data_usage_outlined`).
    - If multiple attempts exist: `Attempt 2: 84 tokens`.
    - Tapping opens a concise popover/tooltip:
      ```
      Attempt 2 of 2 (Active)
      Input: 11 tokens (Prompt & Context)
      Output: 73 tokens (Generated)
      Total: 84 tokens
      [Cached: 0 | Reasoning: 0]
      Model: gpt-4o-mini
      ```
    - If unavailable: Badge is omitted entirely.
    - If estimated: Preceded by `~` (e.g. `~85 tokens (Est.)`).

### 8.2 Conversation Context Saturation Indicator
- In the ChatScreen AppBar or Generation Settings Sheet:
  - If `contextLength` is known:
    `Context: 1,450 / 128,000 tokens (1.1%)`
  - If `contextLength` is unknown:
    `Last turn: 1,450 tokens (Context limit: Unknown)`

### 8.3 Markdown & JSON Export Integration
- **Markdown Export (`.md`):**
  - In message turns:
    ```markdown
    ### Assistant (Attempt 2)
    *Time:* 2026-10-22T20:15:00Z
    *Tokens:* 11 prompt + 73 output = 84 total (gpt-4o-mini)
    ```
  - In conversation metadata header:
    ```markdown
    - **Active Thread Tokens:** `412` (Prompt: `120`, Completion: `292`)
    - **Cumulative Billed Tokens:** `496` (Includes 1 retried attempt)
    ```
- **JSON Export (`.json`):**
  - In message objects:
    ```json
    "token_usage": {
      "attempt_number": 2,
      "is_active": true,
      "prompt_tokens": 11,
      "completion_tokens": 73,
      "total_tokens": 84,
      "cached_prompt_tokens": null,
      "reasoning_tokens": null,
      "status": "reported"
    }
    ```
  - In conversation summary:
    ```json
    "token_summary": {
      "active_prompt_tokens": 120,
      "active_completion_tokens": 292,
      "active_total_tokens": 412,
      "cumulative_total_tokens": 496
    }
    ```

---

## 9. Comprehensive Test & Acceptance Plan

| Test Suite / Category | File Target | Acceptance Criteria |
| :--- | :--- | :--- |
| **Model & Validation** | `test/models/token_usage_test.dart` | Validates instantiation, attempt numbering, effectiveTotalTokens calculation, serialization to/from SQLite map, and copyWith. |
| **Database Migration v5** | `test/services/database_migration_v5_test.dart` | Fresh v5 creation creates `message_token_usages` table and indexes. Migration from v4 preserves existing conversations/messages. Cascade delete verifies deleting conversation or message purges token usages. |
| **Gemini Usage Parsing** | `test/services/gemini_token_usage_test.dart` | Parses `usageMetadata` from unary response and streaming SSE chunks (`promptTokenCount`, `candidatesTokenCount`, `cachedContentTokenCount`, `thoughtsTokenCount`). |
| **OpenAI Usage Parsing** | `test/services/openai_token_usage_test.dart` | Injects `stream_options: {"include_usage": true}`. Parses unary and streaming usage objects, including `cached_tokens` and `reasoning_tokens`. |
| **OpenRouter Usage Parsing**| `test/services/openrouter_token_usage_test.dart` | Parses standard OpenAI-format usage payloads from OpenRouter. Gracefully handles unpopulated usage. |
| **Attempt Accounting & Retry** | `test/providers/chat_notifier_token_usage_test.dart` | Verifies retrying an assistant response preserves the first attempt record (`is_active = 0`), assigns `attempt_number: 2` to the new attempt, and correctly calculates active vs cumulative conversation totals. |
| **Cancellation & Errors** | `test/services/token_usage_error_lifecycle_test.dart` | Verifies cancellation or socket failure records `status: TokenUsageStatus.unavailable` with null token counts (never zero). |
| **Export Serialization** | `test/services/conversation_export_token_usage_test.dart` | Verifies Markdown and JSON exports include active and cumulative token metrics, preserving backward compatibility with legacy messages. |
| **UI Rendering** | `test/widgets/token_badge_widget_test.dart` | Verifies token badge renders correct counts on assistant messages, tooltip displays breakdown, and badge is hidden when usage is null. |

---

## 10. Decision Register, Remaining Uncertainties & Acceptance Criteria

### 10.1 Confirmed Design Decisions
1. **Attempt Preservation:** Prior attempt usage records are retained in `message_token_usages` with `is_active = 0`.
2. **Missing Usage Representation:** Unreported usage stores `null` token counts with `status: unavailable`. It is never treated as `0`.
3. **Dedicated Table:** Schema v5 introduces `message_token_usages` rather than modifying `messages`.
4. **OpenAI Streaming Flag:** `stream_options: {"include_usage": true}` is added to all OpenAI streaming requests.
5. **Cost Estimation Out of Scope:** Token pricing tables are excluded from Phase 6.1.

### 10.2 Remaining Uncertainties
1. **Third-Party Model Support on OpenRouter:** Certain open-source models routed through OpenRouter omit token counts in streaming. Handled safely by marking `status: unavailable`.
2. **Live Paid API Testing:** Execution of real requests against paid endpoints remains restricted in automated test suites; verification will rely on comprehensive mocked HTTP adapters matching documented API payloads.

### 10.3 Formal Acceptance Criteria for Phase 6.1
1. `dart format --output=none --set-exit-if-changed lib test` passes with 0 changes.
2. `flutter analyze lib test` passes with 0 errors, 0 warnings, and 0 lints.
3. Database migration v4 $\to$ v5 executes cleanly in unit tests with zero data loss.
4. All 9 Phase 6.1 test suites pass with 100% test coverage.
5. All pre-existing 380 regression tests pass with 0 failures.
6. `flutter build apk --debug` completes with exit code 0.
