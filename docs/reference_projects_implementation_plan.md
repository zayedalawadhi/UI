# Phase 4.6 — Reference Projects Implementation Plan

## 1. Executive Summary & Guiding Principles

This implementation plan translates the findings of the **Reference Projects Audit & Architecture Analysis** (`docs/reference_projects_analysis.md`) into a structured, phased roadmap for future AI Core evolution.

### 1.1 Guiding Principles
1. **Preserve Current Stability & Architecture:** Do not rebuild the application from scratch or discard working features. All existing Riverpod 2.6.1 state management, SQLite schemas, Dio client configurations, error normalization, and 206 passing tests must be preserved.
2. **Strict Licensing Boundaries:** **Zero code copying from `kelivo-master` (GNU AGPLv3).** Any features inspired by Kelivo (such as MCP tools) must be engineered clean-room from the ground up without using any Kelivo code, files, or dependencies.
3. **Incremental Delivery with Safety Gates:** Changes are scheduled in isolated, test-driven phases. Each milestone includes automated regression tests, backward compatibility verification, and rollback readiness.
4. **Zero Downtime for Existing Conversations:** Ensure database migrations and serialization changes are backward-compatible with conversations stored in SQLite.

---

## 2. Prioritized Improvement Matrix

| Priority | Feature Description | Expected Benefit | Effort | Risk | Dependencies / Prerequisites | Affected Modules | Recommendation |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **P1-A** | **Server-Sent Events (SSE) Streaming** | Instant perceived response latency; smooth word-by-word typing effect; eliminates 10–30s waiting blocks. | Medium | Medium | Dio streaming response handling; provider streaming endpoints. | `ai_provider.dart`, provider services, `chat_notifier`, `chat_screen.dart`. | **Adopt (High Priority)** |
| **P1-B** | **Rich Markdown & Code Syntax Highlighting** | Readable code blocks with language tags, one-tap copy button, formatted tables, LaTeX math formulas. | Low | Low | `flutter_markdown` or `flutter_markdown_plus`, `highlight`, `flutter_math_fork`. | `chat_screen.dart`, message bubble widgets. | **Adopt (High Priority)** |
| **P2-A** | **Multimodal Attachment Pipeline** | Allows users to attach images and documents to prompts across Gemini and OpenAI/OpenRouter vision models. | Medium | Medium | `image_picker`, `file_picker`, MIME type detection, base64 payload serialization. | `chat_screen.dart`, `ChatMessage` model, `database_service.dart`, provider services. | **Adopt (Next Milestone)** |
| **P2-B** | **System Instructions & Persona Presets** | Gives users control over AI persona, tone, language, and behavior; custom instructions per chat. | Low | Low | SQLite schema migration (add `system_prompt` column to `conversations`). | `conversation.dart`, `conversation_repository.dart`, `chat_screen.dart`, provider services. | **Adopt (Next Milestone)** |
| **P2-C** | **Conversation Export (Markdown / JSON)** | Enables users to backup, share, or export conversations to formatted markdown or JSON files. | Low | Low | `share_plus`, `path_provider`. | `conversations_screen.dart`, `conversation_repository.dart`. | **Adopt (Next Milestone)** |
| **P3-A** | **Generation Hyperparameters (Temperature, Top-P)** | Advanced controls for creative writing vs. deterministic coding outputs. | Low | Low | Model settings bottom sheet; payload parameter injection. | `AiProvider`, provider services, settings UI. | **Investigate / Plan** |
| **P3-B** | **Model Context Protocol (MCP) Tool Integration** | Enables LLMs to execute local tools, search workspace files, and interact with external systems. | High | High | MCP JSON-RPC protocol implementation; sandboxed tool execution engine. | Brand new `mcp/` domain layer and tool runner. | **Investigate (Deferred to later phase)** |

---

## 3. High-Priority Implementations (P1)

### 3.1 P1-A: Server-Sent Events (SSE) Streaming Architecture

#### 3.1.1 Rationale & Scope
Currently, AI Core uses `Future<String> sendMessage(...)`, forcing the user to wait for the complete generation before any text appears. In high-context models, this creates a 10–30 second latency penalty. Adopting a streaming architecture yields chunks in real time, rendering text token-by-token.

#### 3.1.2 Architecture & Protocol Design
Extend `AiProvider` to support stream-based generation while keeping `sendMessage` as a fallback:
```dart
abstract class AiProvider {
  AiProviderType get providerType;
  Future<String> sendMessage(List<ChatMessage> history, String modelId);
  Stream<String> sendMessageStream(List<ChatMessage> history, String modelId);
  Future<List<AiModelInfo>> listModels();
  Future<bool> testConnection();
}
```

```mermaid
sequenceDiagram
    participant User as Chat UI
    participant Notifier as ChatNotifier
    participant Provider as AiProvider (Dio)
    participant API as LLM Endpoint (SSE)
    
    User->>Notifier: sendUserPrompt("Explain Quantum Computing")
    Notifier->>Notifier: insert optimistic user message & assistant pending message
    Notifier->>Provider: sendMessageStream(history, modelId)
    Provider->>API: POST stream request (Accept: text/event-stream)
    loop SSE Chunks
        API-->>Provider: data: {"choices":[{"delta":{"content":"Quantum"}}]}
        Provider-->>Notifier: yield "Quantum"
        Notifier-->>User: append to active message bubble in real time
    end
    API-->>Provider: data: [DONE]
    Provider-->>Notifier: Stream closes
    Notifier->>Notifier: persist final complete message to SQLite with MessageStatus.sent
```

#### 3.1.3 Implementation Strategy by Provider
1. **Google Gemini:** Use `streamGenerateContent?alt=sse` endpoint:
   - URL: `https://generativelanguage.googleapis.com/v1beta/models/{modelId}:streamGenerateContent?alt=sse`
   - Yields SSE events containing `candidates[0].content.parts[0].text`.
2. **Direct OpenAI & OpenRouter:** Use standard `chat/completions` with `"stream": true`:
   - Headers: `Accept: text/event-stream`
   - Yields `data: {"choices":[{"delta":{"content":"..."}}]}` ending with `data: [DONE]`.
3. **Dio Stream Transport:**
   - Use `dio.post(..., options: Options(responseType: ResponseType.stream))`.
   - Process `response.data.stream` via `utf8.decoder` and `LineSplitter`.

#### 3.1.4 Acceptance Criteria
- Response text begins rendering in the chat UI within 1–2 seconds of sending a prompt.
- If a stream encounters a network interruption, any accumulated tokens are preserved and the message transitions to `MessageStatus.error` with retry capability.
- SQLite database writes occur at message completion or failure, avoiding excessive I/O during streaming.
- Existing non-streaming fallback remains available for testing or providers without streaming support.

---

### 3.2 P1-B: Rich Markdown Rendering, Code Highlighting & Actions

#### 3.2.1 Rationale & Scope
AI responses frequently contain source code, lists, and formatted tables. Currently, message bubbles render standard text. Users cannot copy code blocks easily or view syntax highlighting.

#### 3.2.2 Design & Component Architecture
- Introduce a dedicated Markdown component (e.g. `flutter_markdown` or `flutter_markdown_plus`) combined with `highlight` and `flutter_math_fork`.
- **Custom Code Block Builder:**
  - Distinct container with language label (e.g., `dart`, `python`, `sql`, `json`).
  - One-tap "Copy Code" button with clipboard confirmation.
  - Dark-mode syntax color themes.
- **LaTeX Math Rendering:**
  - Parse mathematical equations enclosed in `$$` or `$` using `flutter_math_fork`.

#### 3.2.3 Acceptance Criteria
- Fenced code blocks (` ```dart ... ``` `) render with syntax highlighting and a copy button.
- Markdown tables, bold, italics, blockquotes, and links render correctly.
- Tapping a link opens the external browser via `url_launcher`.
- Chat list scrolling remains smooth (60+ FPS) during rendering and streaming.

---

## 4. Medium-Priority Implementations (P2)

### 4.1 P2-A: Multimodal Attachment Pipeline

#### 4.1.1 Rationale & Scope
Enable users to attach images (camera/gallery) and documents to prompts. Vision models (e.g., `gemini-2.5-flash`, `gpt-4o`, `anthropic/claude-3.5-sonnet`) can inspect diagrams, code screenshots, and photos.

#### 4.1.2 Technical Plan
1. **Model & Schema Updates:**
   - Add `attachments` column to `messages` table (JSON encoded string or dedicated `message_attachments` table with foreign keys).
   - Domain class `ChatAttachment`: `id`, `fileName`, `mimeType`, `localPath`, `fileSize`.
2. **Provider Payload Construction:**
   - **Gemini:** Map image bytes to `inline_data` part (`mime_type` + base64 data).
   - **OpenAI / OpenRouter:** Map to `type: "image_url"` with `data:{mimeType};base64,{base64Data}`.
3. **UI Composer Integration:**
   - Add attachment icon button in chat input bar.
   - Horizontal preview tray showing thumbnails of attached files before sending.

---

### 4.2 P2-B: System Instructions & Persona Presets

#### 4.2.1 Rationale & Scope
Currently, all conversations use default AI system behavior. Allowing custom system prompts enables specialized roles (e.g., "Senior Flutter Architect", "Concise Code Reviewer", "Language Tutor").

#### 4.2.2 Technical Plan
1. **Schema Update:**
   - Add nullable `system_prompt` column to `conversations` table via a clean `DatabaseService` migration (`ALTER TABLE conversations ADD COLUMN system_prompt TEXT`).
2. **Preset Library:**
   - Provide a curated set of built-in presets (General Assistant, Software Engineer, Creative Writer, Academic Researcher).
   - Allow users to create, edit, and persist custom presets.
3. **Provider Injection:**
   - Gemini: Inject into `system_instruction` payload.
   - OpenAI / OpenRouter: Prepend as the first message with role `system`.

---

### 4.3 P2-C: Conversation Export & Sharing

#### 4.3.1 Rationale & Scope
Users need the ability to share or archive conversations outside the application.

#### 4.3.2 Technical Plan
1. **Export Formats:**
   - **Markdown (`.md`):** Clean, formatted document with timestamps, headers, and code fences.
   - **JSON (`.json`):** Full structured export including conversation metadata, provider, model ID, and message list.
2. **UI & Actions:**
   - Add "Export Conversation" action in the conversation header menu.
   - Trigger system share sheet via `share_plus` or save to local downloads.

---

## 5. Low-Priority / Deferred Integrations (P3)

### 5.1 P3-A: Model Generation Hyperparameters
- **Scope:** Expose `temperature`, `top_p`, and `max_output_tokens` sliders in a conversation settings modal.
- **Effort:** Low.
- **Status:** Deferred until P1 streaming and P2 presets are stabilized.

### 5.2 P3-B: Model Context Protocol (MCP) Tool Integration
- **Scope:** Allow AI models to call local and external tools via the Model Context Protocol.
- **Effort:** High.
- **Governance:** Must be a 100% clean-room implementation. **Zero code or modules from `kelivo-master` may be used.**
- **Status:** Research & architecture phase only.

---

## 6. Explicitly Deferred / Rejected Architectural Changes

| Proposal | Verdict | Technical & Strategic Rationale |
| :--- | :--- | :--- |
| **Migrating from `sqflite` to `drift`** | **REJECTED** | `sqflite` is already fully operational, rock-solid, and validated with 206 tests. Introducing `drift` would require `build_runner` code generation, risky database data migration, and heavy development overhead with zero tangible benefit to users. |
| **Replacing Riverpod with `provider`** | **REJECTED** | Riverpod 2.6.1 is substantially superior in compile-time safety, testability, and state isolation compared to legacy `package:provider` used in `kelivo-master`. |
| **Storing API Keys in `shared_preferences`** | **REJECTED** | Storing unencrypted keys (as seen in `LumenFlow-main`) is a critical security anti-pattern. AI Core's AES-encrypted `FlutterSecureStorage` must be retained. |
| **Copying Code from `kelivo-master`** | **REJECTED** | `kelivo-master` is licensed under GNU AGPLv3. Incorporating any code from it would legally require open-sourcing the entire AI Core project under AGPLv3. |
| **Replacing Custom Chat Screen with `flutter_ai_toolkit`** | **REJECTED** | `flutter_ai_toolkit` (`ai-main`) is an opinionated, self-contained UI widget that lacks integration with multi-provider registries, SQLite persistence, and health monitoring. Adapting streaming patterns from it is valuable; replacing the entire UI is unnecessary and disruptive. |

---

## 7. Execution Sequence, Milestones & Dependencies

```mermaid
flowchart LR
    M1["Milestone 1:<br/>SSE Streaming (P1-A)"] --> M2["Milestone 2:<br/>Rich Markdown & Code (P1-B)"]
    M2 --> M3["Milestone 3:<br/>System Prompts & Presets (P2-B)"]
    M3 --> M4["Milestone 4:<br/>Multimodal Pipeline (P2-A)"]
    M4 --> M5["Milestone 5:<br/>Export & Archiving (P2-C)"]
```

### Milestone 1: SSE Streaming Architecture (Phase 5.0)
- **Dependencies:** None. Build on existing `AiProvider` and Dio setup.
- **Affected Files:**
  - `lib/services/ai_provider.dart`
  - `lib/services/gemini_service.dart`
  - `lib/services/openai_service.dart`
  - `lib/services/openrouter_service.dart`
  - `lib/providers/conversation_providers.dart`
  - `lib/screens/chat_screen.dart`
- **Deliverables:**
  - `sendMessageStream(...)` implementation for Gemini, OpenAI, and OpenRouter.
  - Real-time token appending in `ChatNotifier`.
  - Comprehensive unit and widget tests for streaming responses, partial stream errors, and cancellation.

### Milestone 2: Rich Markdown & Code Presentation (Phase 5.1)
- **Dependencies:** Milestone 1 complete.
- **Affected Files:**
  - `pubspec.yaml` (add `flutter_markdown` or `flutter_markdown_plus`, `highlight`, `flutter_math_fork`)
  - `lib/screens/chat_screen.dart`
  - New widget: `lib/widgets/markdown_message_view.dart`
- **Deliverables:**
  - Syntax-highlighted code blocks with copy buttons.
  - LaTeX equation rendering.
  - Widget tests validating markdown rendering and tap interactions.

### Milestone 3: System Prompts & Persona Presets (Phase 5.2)
- **Dependencies:** None (can run in parallel or after M2).
- **Affected Files:**
  - `lib/services/database_service.dart` (v2 migration)
  - `lib/models/conversation.dart`
  - `lib/repositories/conversation_repository.dart`
  - Provider service request payload formatters.
  - Conversation settings UI modal.
- **Deliverables:**
  - Safe SQLite schema migration adding `system_prompt`.
  - Curated default presets and custom user preset management.
  - Tests ensuring legacy databases migrate seamlessly without data loss.

### Milestone 4: Multimodal Attachment Pipeline (Phase 5.3)
- **Dependencies:** Milestone 1 & 2 complete.
- **Affected Files:**
  - `pubspec.yaml` (add `image_picker`, `file_picker`)
  - `lib/models/chat_message.dart`
  - `lib/services/database_service.dart`
  - Provider vision payload formatters.
  - Chat input attachment action bar.

---

## 8. Test Strategies & Regression Safeguards

To maintain AI Core's pristine 206-test record, the following validation framework is required for each milestone:

1. **Unit & Service Layer Tests:**
   - Mock Dio chunked HTTP streams to verify SSE parser line splitting, UTF-8 character boundary reassembly, and `[DONE]` signal detection.
   - Test abnormal stream termination (network drop, socket timeout) and ensure proper `AiNetworkException` elevation.
2. **State & Provider Layer Tests:**
   - Verify `ChatNotifier` updates message content incrementally during streaming.
   - Verify that SQLite message records are not updated on every chunk, but committed atomically upon stream completion.
3. **Database Migration Tests:**
   - Execute automated migration tests starting from schema v1 databases to verify zero data loss when adding `system_prompt` or attachment columns.
4. **Widget Tests:**
   - Pump streaming updates into `ChatScreen` and ensure no overflow errors, layout thrashing, or scroll hiccups occur.
   - Verify code block copy action interacts properly with the system clipboard mock.

---

## 9. Risk Assessment, Mitigation & Rollback

| Risk | Impact | Likelihood | Mitigation Strategy | Rollback Strategy |
| :--- | :--- | :--- | :--- | :--- |
| **SSE Stream Parser Malformed Chunks** | High | Low | Implement strict line splitting and fallback buffering for broken JSON chunks across chunk boundaries. | Fallback to synchronous `sendMessage` if streaming fails. |
| **High Memory Usage on Long Streams** | Medium | Low | Discard raw HTTP chunk buffers immediately after string decoding; keep only the running message buffer. | Impose maximum token / context limits per request. |
| **Database Migration Corruption** | Critical | Low | Use transactional SQLite migrations (`db.transaction`) with schema version checking. | Database backup prior to migration; automated rollback if `ALTER TABLE` fails. |
| **AGPL License Contamination** | Critical | Zero | Enforce strict quarantine: **no code, libraries, or files from `kelivo-master` may be imported or copied.** | Clean-room development verification before merging any future feature. |

---
*End of Reference Projects Implementation Plan.*
