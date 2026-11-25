# AI Core — Strategic Roadmap Proposal (Post-Phase-6.0)

**Document Version:** 1.0.0  
**Date:** October 22, 2026  
**Status:** Proposal for Planning & Prioritization  
**Author:** Senior Flutter Software Architect  
**Project:** AI Core (Flutter Multi-Provider AI Client)  

---

## 1. Roadmap Architecture & Strategic Overview

Following the successful implementation and audit of **Phase 6.0 / P3-A (Model Generation Hyperparameters)**, the AI Core platform possesses a mature foundational baseline:
- Core multi-provider connectivity (Google Gemini, OpenAI, OpenRouter) with dynamic model catalogs and health monitoring.
- Real-time SSE streaming with cancellation and graceful error handling (Phase 5.0).
- Rich Markdown, syntax highlighting, and LaTeX math formatting (Phase 5.1).
- System instructions and reusable persona presets (Phase 5.2).
- Multimodal file and image attachment pipeline with sandboxed storage (Phase 5.3 / 5.3.1).
- Conversation export to Markdown and JSON (Milestone 5 / P2-C).
- Forward-compatible SQLite schema v4 with granular hyperparameter controls (Phase 6.0 / P3-A).
- 380 automated tests passing with zero static analysis issues.

This proposal organizes future development into prioritized tiers, clearly separating immediate production needs from research-grade initiatives.

---

## 2. Prioritized Work Packages

### 2.1 Tier P0 — Correctness, Security, or Data Integrity
*Critical blockers, security vulnerabilities, or data loss hazards.*

> **Status:** **NONE DETECTED.**  
> The current application code exhibits zero open security regressions, zero unhandled database corruption vectors, and 100% test passing rate. No P0 tasks are required prior to feature expansion.

---

### 2.2 Tier P1 — Reliability and Compatibility
*High-value improvements to existing infrastructure and observability.*

#### Task P1-C: Unified Token Usage & Context Window Tracking
- **Proposed Task ID:** `TASK-P1-C`
- **Requirement Classification:** Confirmed Requirement (Roadmap Evolution)
- **Problem & User Need:**  
  Currently, all three providers (Gemini, OpenAI, OpenRouter) return token usage metrics in their API responses, but AI Core discards them. Users have no insight into prompt token consumption, completion length, or context window saturation. Additionally, users who configure `max_output_tokens` in Phase 6.0 cannot see whether generation stopped naturally or hit the configured token limit.
- **Evidence & Affected Components:**  
  - `lib/services/gemini_service.dart`: Discards `usageMetadata` (`promptTokenCount`, `candidatesTokenCount`, `totalTokenCount`).
  - `lib/services/openai_service.dart`: Discards `usage` in unary mode; omits `"stream_options": {"include_usage": true}` in SSE requests.
  - `lib/services/openrouter_service.dart`: Discards `usage` object.
  - `lib/models/chat_message.dart`: Lacks token count attributes.
  - `lib/services/database_service.dart`: `messages` table lacks token columns.
- **Expected Outcome:**  
  - Capture and normalize token metrics (`promptTokens`, `completionTokens`, `totalTokens`, `cachedPromptTokens`, `reasoningTokens`) across unary and SSE responses for all three providers.
  - Persist attempt-level token records per message in a dedicated `message_token_usages` table (`attempt_number`, `is_active`).
  - Preserve historical usage on message retries, distinguishing active thread usage from cumulative session usage across attempts.
  - Safely record missing usage as `unavailable` with null counts (never fabricated zeros).
  - Render an unobtrusive token badge on completed assistant messages in the chat interface.
  - Surface both active and cumulative token totals in conversation export files.
- **Dependencies:** Milestone P3-A (Phase 6.0) complete.
- **Effort / Risk:** Medium Effort / Low Risk.
- **Database & API Compatibility:**  
  - Requires non-destructive SQLite migration from schema v4 to v5 introducing a dedicated `message_token_usages` table with `attempt_number`, `is_active`, and cascade delete (`FOREIGN KEY (message_id) REFERENCES messages(id) ON DELETE CASCADE`).
  - Enforces `UNIQUE(message_id, attempt_number)` to prevent duplicate usage event persistence.
  - Leaves `messages` table lean and prevents schema bloat for user-only messages.
  - Fully backward compatible with existing conversations and legacy messages (`tokenUsage` defaults to `null`).
- **Acceptance Criteria:**  
  1. `GeminiService`, `OpenAiService`, and `OpenRouterService` parse usage data from unary HTTP responses.
  2. SSE streaming requests for OpenAI/OpenRouter include `stream_options: {"include_usage": true}` and capture the final usage event.
  3. `ChatMessage` exposes a nullable `TokenUsage? tokenUsage` domain object.
  4. Retrying an assistant response sets previous attempt to `is_active = 0` and records the new attempt with `attempt_number = 2`, preserving historical usage.
  5. Missing usage metadata or cancelled streams store `status: unavailable` with null counts (never zero).
  6. Database migration v5 preserves all existing messages without data loss and enforces cascade deletion on parent messages/conversations.
  7. UI displays an unobtrusive token pill on assistant bubbles (e.g., `84 tokens` with a tooltip breakdown) and shows model context saturation in the conversation view.
- **Required Automated & Manual Tests:**  
  - Unit tests for token usage parsing across all three provider payload formats.
  - SQLite migration test validating v4 $\to$ v5 upgrade.
  - Provider streaming tests verifying token metadata capture on stream completion.
  - Widget tests verifying token pill display and empty/null fallback handling.

---

### 2.3 Tier P2 — Product Capabilities
*Features providing direct end-user productivity value.*

#### Task P2-D: Conversation Search & Full-Text Filtering
- **Proposed Task ID:** `TASK-P2-D`
- **Requirement Classification:** Optional Recommendation
- **Problem & User Need:**  
  As users accumulate conversations, the existing `ConversationsScreen` drawer requires manual linear scrolling. Users cannot search message contents or titles to locate past discussions.
- **Evidence & Affected Components:**  
  - `lib/screens/conversations_screen.dart`: Renders an unfiltered `ListView.builder`.
  - `lib/repositories/conversation_repository.dart`: Only provides `getConversations()`.
- **Expected Outcome:**  
  - Search bar in `ConversationsScreen` with debounce filter.
  - Repository search query searching titles and message contents (`LIKE %query%` or SQLite FTS4/FTS5 virtual table).
- **Dependencies:** P1-C complete.
- **Effort / Risk:** Low Effort / Low Risk.
- **Database & API Compatibility:** Zero schema changes if using standard `LIKE` query; optional index on `messages(content)`.
- **Acceptance Criteria:** Fast search results (<100ms) with keyword match highlighting.
- **Required Tests:** Repository query test with match assertions; widget search filter tests.

#### Task P2-E: Turn-Based Message Editing & Regrowth (Branching)
- **Proposed Task ID:** `TASK-P2-E`
- **Requirement Classification:** Optional Recommendation
- **Problem & User Need:**  
  Users currently can only retry failed assistant responses. They cannot edit a previous user prompt to explore an alternative response trajectory without starting an entirely new conversation.
- **Evidence & Affected Components:**  
  - `lib/screens/chat_screen.dart`: User message bubbles have copy action only.
  - `lib/providers/conversation_providers.dart`: Lacks branch truncation logic.
- **Expected Outcome:**  
  - "Edit Message" action on user bubbles that populates the composer, trims subsequent messages, or archives alternative branches.
- **Dependencies:** P1-C complete.
- **Effort / Risk:** Medium Effort / Medium Risk (state management complexity).
- **Database & API Compatibility:** Cascade delete of trimmed turns or branch tracking column.
- **Acceptance Criteria:** Editing message rewrites prompt and triggers new assistant response cleanly.
- **Required Tests:** Riverpod turn editing test; SQLite message prune verification test.

---

### 2.4 Research & Architecture
*Foundational exploration requiring design decisions prior to implementation.*

#### Task RES-1: Clean-Room Function Calling & Sandboxed Tool Execution Architecture
- **Proposed Task ID:** `TASK-RES-1`
- **Requirement Classification:** Prerequisite Research (Pre-MCP)
- **Problem & Scope:**  
  Before AI Core can support external tools or the Model Context Protocol (P3-B), the application must have a clean-room function-calling mechanism:
  - Standardizing tool schema declarations across Gemini (`tools: [{functionDeclarations: [...]}]`) and OpenAI/OpenRouter (`tools: [{type: "function", function: {...}}]`).
  - Parsing `tool_calls` from streaming chunks.
  - Managing an asynchronous multi-turn loop (User $\to$ Model `tool_call` $\to$ Execution $\to$ Tool Result $\to$ Final Stream).
  - Designing a strict human-in-the-loop permission boundary (modal confirmation before any action executes).
- **Dependencies:** None.
- **Effort / Risk:** High Effort / High Risk.
- **Governance:** Strictly clean-room. Zero code, dependencies, or modules from `kelivo-master` (AGPL-3.0).

#### Task RES-2: Model Context Protocol (MCP) Client Specification & Feasibility Study
- **Proposed Task ID:** `TASK-RES-2`
- **Requirement Classification:** Architectural Research (P3-B)
- **Problem & Scope:**  
  Formal evaluation of the Model Context Protocol JSON-RPC 2.0 transport over `stdio` and SSE. Assess desktop vs. mobile process execution limitations, credential isolation, and audit logging.
- **Deliverable:** Architectural specification document (`docs/mcp_architecture_evaluation.md`).
- **Dependencies:** Completion of `TASK-RES-1`.

---

### 2.5 Deferred / Not Recommended Work

| Proposal | Recommendation | Rationale |
| :--- | :--- | :--- |
| **Immediate Full MCP Implementation** | **DEFERRED** | Premature without first architecting single-step function calling, user permission dialogs, and stream-interruption models. |
| **Migrating Database to Drift** | **REJECTED** | `sqflite` is stable, performant, and verified with 380 tests. Introducing `drift` brings unnecessary `build_runner` overhead and migration risk with zero end-user benefit. |
| **State Management Migration (to Provider/Bloc)** | **REJECTED** | Riverpod 2.6.1 is modern, compile-time safe, and provides excellent testability and state scoping. |
| **Flutter Web Production Deployment** | **DEFERRED** | AI Core relies on `sqflite` and `dart:io` streaming, which are optimized for Android, iOS, and Desktop. Web requires wasm-sqlite and fetch stream adapters that are out of current scope. |

---

## 3. The Recommended Next Task

### **Designation: Phase 6.1 / TASK-P1-C — Unified Token Usage & Context Window Tracking**

### Why Phase 6.1 Precedes All Alternatives:
1. **Natural Continuity with Phase 6.0:** Phase 6.0 exposed `max_output_tokens` controls. Adding token usage tracking closes the feedback loop, allowing users to see exactly how many tokens their prompts and generations consume.
2. **Immediate Visibility & Cost Observability:** In multi-provider workflows, different models have vastly different tokenization rates and context budgets. Showing token consumption provides direct, tangible user value.
3. **Low Architectural Risk:** Does not require rewriting communication protocols, adding heavy third-party dependencies, or altering core UI flows. It is an incremental, forward-compatible enhancement.
4. **Prerequisite for Tooling & Agents:** Advanced capabilities like multi-step function calling (RES-1) and MCP (RES-2) cannot function reliably without context window budgeting to prevent silent token truncation.

### Conditions to Begin Phase 6.1:
- Explicit user authorization to begin Phase 6.1.
- Strict adherence to backward-compatible schema migrations (v4 $\to$ v5).
- Maintenance of the current 380 passing tests baseline.
