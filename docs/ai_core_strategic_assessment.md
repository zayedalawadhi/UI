# AI Core — Strategic Architecture Assessment: Evolution to General-Purpose AI Agent Platform

**Document Version:** 1.0.0  
**Date:** October 24, 2026  
**Status:** Architecture Assessment & Technical Audit (Non-Code Baseline)  
**Target Architecture:** Multi-Tier AI Agent Platform (Flutter Client + Sandboxed Agent Gateway)  

---

## 1. Executive Summary & Strategic Trajectory

### 1.1 The Evolutionary Shift: From Chat Interface to Autonomous Agent Platform
The AI Core project has achieved production-grade conversational maturity across Phases 1.0 through 6.1:
- Resilient SSE multi-provider streaming (Gemini, OpenAI, OpenRouter).
- Strict SQLite relational persistence (Schema v5) with attempt-level token usage tracking, system instructions, and generation hyperparameters.
- Markdown rendering, code syntax highlighting, conversational export/sharing (Markdown/JSON), and multimodal attachment management.
- Zero-defect test suite with **403 passing tests** and clean static analysis.

However, modern autonomous systems—exemplified by **Manus** (general-purpose autonomous workflow execution) and **Claude's Agentic Tool Architecture** (standardized computer use, bash execution, file editing, and recursive tool cycles)—have moved past single-turn text-generation interfaces. The strategic roadmap requires AI Core to evolve from a passive text-and-attachment chat utility into a **production-grade, general-purpose AI Agent Platform**.

```
CURRENT ARCHITECTURE (Phase 6.1):
[Flutter UI] ---> [Dio Client HTTP/SSE] ---> [Upstream LLM APIs: Gemini/OpenAI/OpenRouter]
     |
     +----------> [Local SQLite Database (v5)]
     +----------> [Client-Side API Key Storage]

TARGET ARCHITECTURE (Autonomous Platform):
[Flutter Client UI] <===(WSS / SSE)===> [Model Gateway & Agent Orchestrator (FastAPI/Python)]
  - Goal / Task Prompt                       |---> [Policy / Approval Engine (HITL)]
  - Thought/Tool Telemetry                   |---> [Unified LLM Gateway (Gemini/OpenAI/Claude)]
  - Artifact & Diff Visualizer               |---> [Bounded Agent Loop (ReAct / Plan-Act-Observe)]
  - Human Approval Cards                     |---> [Tool Registry & Schema Validator]
  - Local SQLite Cache (v6+)                 +---> [Sandboxed Execution Engine (Docker/Firecracker/PRoot)]
```

### 1.2 Core Autonomous Capabilities Required
1. **Goal Interpretation & Decomposition**: Translating ambiguous natural-language intent into bounded, executable step plans with clear exit criteria.
2. **Autonomous Tool Invocation**: Dynamic tool selection, strict JSON schema validation, and structured tool calling across disparate foundation models.
3. **Observation & Reflexive Evaluation**: Processing tool outputs, stderr/stdout, exit codes, and error traces back into model context to iteratively self-correct.
4. **Sandboxed & Safe Tool Execution**: Enforcing mathematical process isolation, path jail containment, and network egress controls.
5. **Human-in-the-Loop (HITL) Guardrails**: Explicit interactive authorization checkpoints for high-risk actions (file modifications, shell commands, API mutations).
6. **Unified Token, Cost & State Journaling**: Persisting step-by-step reasoning steps, tool payloads, and raw responses with immutable audit logs.

---

## 2. Verified Current Architecture & Feature Baseline

### 2.1 Technology Stack & Health Metrics
- **Framework**: Flutter SDK 3.11.3+ / Dart SDK 3.11.3
- **State Management**: Riverpod `2.6.1` with `StateNotifier` and stream-based subscription providers.
- **Networking**: Dio `5.11.1` handling SSE streams, cancellation tokens, and retry intercepts.
- **Persistence**: SQLite via `sqflite` `2.4.2+1` / `sqflite_common_ffi` `2.4.0+3`. Schema version: **5**.
- **Security Storage**: `flutter_secure_storage` `11.2.0` (storing plaintext API keys on-device).
- **Test Suite Status**: **403 passing tests, 0 failures, 0 skipped**.
- **Static Analysis Status**: **0 issues found** across `lib/` and `test/`.
- **Code Formatting**: 100% compliant with standard Dart conventions.

### 2.2 Database Schema State (Version 5)
The current SQLite schema is structured as follows:
```
                                 +-----------------------+
                                 |     conversations     |
                                 +-----------------------+
                                 | id (TEXT PK)          |
                                 | title (TEXT)          |
                                 | created_at, updated_at|
                                 | system_instruction    |
                                 | preset_id             |
                                 | temperature, top_p    |
                                 | max_output_tokens     |
                                 +-----------+-----------+
                                             | 1
                                             |
                                             | N
                                 +-----------v-----------+
                                 |       messages        |
                                 +-----------------------+
                                 | id (TEXT PK)          |
                                 | conversation_id (FK)  |
                                 | role, content         |
                                 | timestamp             |
                                 | status, error_message |
                                 +-----+-----------+-----+
                                       | 1         | 1
                         +-------------+           +-------------+
                         | N                                     | N
             +-----------v-----------+               +-----------v-----------+
             |  message_attachments  |               |  message_token_usages |
             +-----------------------+               +-----------------------+
             | id (TEXT PK)          |               | id (TEXT PK)          |
             | message_id (TEXT FK)  |               | message_id (TEXT FK)  |
             | file_path, file_name  |               | attempt_number (INT)  |
             | file_size, mime_type  |               | is_active (INT 0/1)   |
             | created_at            |               | prompt_tokens (INT)   |
             +-----------------------+               | completion_tokens     |
                                                     | total_tokens (INT)    |
                                                     | cached_tokens (INT)   |
                                                     | reasoning_tokens (INT)|
                                                     | recorded_at (TEXT)    |
                                                     +-----------------------+
```

### 2.3 Existing Capabilities & Structural Limitations
| Capability | Current State | Production Agent Platform Limitation |
|---|---|---|
| **API Key Storage** | Local device `FlutterSecureStorage` | Unacceptable for enterprise/multi-user; keys exposed to client memory; no centralized budget or token quota enforcement. |
| **Provider Invocation** | Direct client-to-API calls via Dio | Client device bears network latency; mobile battery/data drain during long-running recursive loops; provider API changes require client app updates. |
| **Model Abstraction** | Separate Gemini / OpenAI / OpenRouter services | No unified tool calling interface; parameters diverge; streaming format handling is split across multiple notifiers. |
| **Execution Loop** | Strictly single-turn request-response | No autonomous multi-step reasoning, no ReAct loops, no step budgeting, no plan reflection. |
| **Tool Execution** | Completely absent | App cannot inspect files, execute terminal commands, run code, or invoke external APIs. |
| **Session Model** | Chat messages with roles `user`, `assistant`, `system` | No first-class representation of `tool_call`, `tool_result`, `reasoning_step`, `plan`, or `artifact`. |

---

## 3. Reference Repository Deep-Dive & License Compliance

A thorough inspection was performed across all four local reference codebases located in `reference_projects/`:

### 3.1 `reference_projects/ai-main` (Flutter AI Toolkit)
- **Author / Origin**: Flutter Official Team (`flutter_ai_toolkit`).
- **License**: **BSD 3-Clause** (Permissive; commercial use allowed with copyright notice).
- **Core Architecture**:
  - Focuses strictly on the presentation layer: `LlmChatView`, `ChatMessage`, `Attachment`, and message bubbling.
  - Abstract `LlmProvider` protocol providing `sendMessageStream(String prompt, {Iterable<Attachment> attachments})`.
  - Built-in multi-modal attachment UI, voice input controllers, and customizable style themes.
- **Agent / Tool Capabilities**: **None**. It is exclusively an interactive chat widget library.
- **Architectural Value**: Provides reference patterns for streaming UI controllers, gesture handling, and attachment preview widgets.

### 3.2 `reference_projects/GidarAI-main`
- **Author / Origin**: `kasifdeveloper` (`gidar_ai`).
- **License**: **Apache License 2.0** (Permissive; patent grant, requires notice and attribution).
- **Core Architecture**:
  - Multi-provider Flutter application (Gemini, OpenRouter, Groq, Ollama) using Riverpod, GoRouter, and Drift ORM.
  - Features rich code execution previews via `webview_flutter` for HTML/JS/CSS rendering.
  - Exports chat sessions to PDF using `pdf` and `printing`.
- **Agent / Tool Capabilities**: **Limited UI Preview only**. Executes HTML/CSS in a sandboxed mobile WebView, but has no backend tool calling, shell execution, or recursive reasoning loop.
- **Architectural Value**: Reference implementation for HTML artifact previewing in Flutter, Drift SQLite schema conventions, and multi-provider Riverpod state structures.

### 3.3 `reference_projects/kelivo-master` (Kelivo App)
- **Author / Origin**: `Chevey339` (`kelivo`).
- **License**: **GNU Affero General Public License v3.0 (AGPLv3)**.
- **CRITICAL LEGAL NOTICE & COPYLEFT RESTRICTIONS**:
  > [!CAUTION]
  > **AGPLv3 Copyleft Enforceability**: Any direct source code copied, adapted, or dynamically linked from `kelivo-master` into AI Core will legally contaminate the entire AI Core project under the AGPLv3 terms, mandating complete source code disclosure over network services. **DIRECT CODE COPYING, TRANSCRIPTION, OR REPO MERGING IS STRICTLY FORBIDDEN**.
  > All architectural ideas derived from Kelivo must be implemented via **clean-room engineering** based solely on conceptual specifications.

- **Capabilities & Implementations Inspected**:
  1. **Agent Toolset**:
     - `read_file`, `write_file`, `edit_file` (with fuzzy matching and search/replace), `list_dir`, `glob`, `grep`.
     - `shell` tool executing CLI commands.
  2. **Mobile Sandboxing**:
     - Executes terminal tools inside **PRoot / iSH Linux environments** on Android and iOS to prevent root compromise.
     - On desktop platforms, executes via native `Process.start` with working directory boundaries.
  3. **Model Context Protocol (MCP)**:
     - Implements an internal MCP client/server protocol over HTTP/SSE and standard I/O (STDIO).
  4. **Web Search Integrations**:
     - 24 pluggable search providers (DuckDuckGo, Brave, Google, SearXNG, Bing, etc.).
  5. **Background Extraction**:
     - Runs background worker pipelines to extract long-term user memories into vector databases.
- **Architectural Value (Conceptual Only)**:
  - Demonstrates file modification tools (`edit_file` with search/replace blocks).
  - Highlights mobile sandboxing techniques (PRoot containment vs. desktop isolation).
  - Confirms the necessity of bounded step budgets and user permission prompts before executing shell tools.

### 3.4 `reference_projects/LumenFlow-main`
- **Author / Origin**: `HuanMeng-official` (`lumenflow`).
- **License**: **MIT License** (Highly permissive; simple attribution required).
- **Core Architecture**:
  - Multi-provider chat client supporting 12+ AI platforms (OpenAI, Anthropic, Gemini, DeepSeek, Groq, Moonshot, etc.).
  - Employs the `provider` state management pattern, SQLite conversation storage, and custom Markdown themes.
  - Features dedicated UI visualization for model **Thinking Blocks** (collapsible reasoning headers, execution elapsed timers).
  - Multi-format session export (TXT, JSON, PDF).
- **Agent / Tool Capabilities**: **None**. Operates purely as a streaming chat interface.
- **Architectural Value**: Clean UI pattern for rendering model reasoning steps (`reasoning_tokens` and internal thought streams) in collapsible Flutter cards.

---

### 3.5 Comparative Architecture Matrix

| Dimension | Existing AI Core | `ai-main` | `GidarAI-main` | `kelivo-master` | `LumenFlow-main` | Recommended Target Platform |
|---|---|---|---|---|---|---|
| **License** | Proprietary / Internal | BSD 3-Clause | Apache 2.0 | **AGPLv3** (Copyleft Risk) | MIT | **Dual: Proprietary Client + Controlled Core** |
| **Framework & Language** | Flutter 3.11 / Dart | Flutter / Dart | Flutter / Dart | Flutter / Dart / C | Flutter / Dart | **Flutter UI + Python/FastAPI Backend** |
| **State Management** | Riverpod 2.6.1 | None (StatefulWidget) | Riverpod 2.5 | Riverpod 2.x | Provider 6.x | **Riverpod (Client) + Pydantic/AsyncIO (Gateway)** |
| **Local Persistence** | SQLite (sqflite v5) | None (In-memory) | Drift (SQLite) | Sembast + SQLite | SQLite (sqflite) | **SQLite (Client Cache) + Postgres/SQLite (Server)** |
| **Provider Support** | Gemini, OpenAI, OpenRouter | Plug-in Providers | Gemini, OpenRouter, Groq | 20+ via OpenAI/Ollama | 12+ Providers | **Unified Gateway (Gemini, OpenAI, Claude, OpenRouter)** |
| **Tool Calling / Registry** | ❌ None | ❌ None | ❌ None | ✅ File, Shell, Search | ❌ None | **✅ Strict Pydantic Tool Registry & Schemas** |
| **Execution Sandboxing** | ❌ None | ❌ None | ⚠️ WebView HTML only | ⚠️ PRoot/iSH on Mobile | ❌ None | **✅ Docker Container / gVisor Sandboxed Worker** |
| **Human-in-the-Loop** | ❌ None | ❌ None | ❌ None | ⚠️ Basic prompt | ❌ None | **✅ Explicit Approval Protocol & UI Action Cards** |
| **Execution Loop / Plan** | ❌ Single-Turn | ❌ Single-Turn | ❌ Single-Turn | ⚠️ Linear Tool Chain | ❌ Single-Turn | **✅ Bounded ReAct / Plan-Act-Observe Loop** |
| **Reasoning Display** | ⚠️ Token counts only | ❌ None | ❌ None | ⚠️ Terminal stream | ✅ Collapsible Card | **✅ Streaming Thought & Tool Telemetry Tree** |
| **Legal Code Reuse** | N/A | Safe to adapt | Safe to adapt | ⛔ **DO NOT COPY CODE** | Safe to adapt | **Clean-Room Independent Implementation** |

---

## 4. Multi-Model Foundation Analysis & Gateway Strategy

### 4.1 Evaluation of Current Provider Integrations
1. **Google Gemini (`GeminiService`)**:
   - Currently uses direct REST calls to `generativelanguage.googleapis.com/v1beta/models/{model}:streamGenerateContent`.
   - **Strengths**: Native multimodal processing (images, audio, video), large context windows (1M-2M tokens), native Google Search grounding, competitive pricing and latency.
   - **Tool Calling Capabilities**: Supports `tools: [{functionDeclarations: [...]}]` and `toolConfig: {functionCallingConfig: {mode: "AUTO"|"ANY"|"NONE"}}`. Returns `functionCall` parts in the response stream.
   - **Agent Suitability**: High. Excellent for long-context workspace comprehension and multimodal tool inputs.

2. **OpenAI (`OpenAIService`)**:
   - Uses `api.openai.com/v1/chat/completions`.
   - **Strengths**: Standard benchmark for function calling reliability (`tools: [{type: 'function', function: ...}]`, `tool_choice: 'auto'`). Strong structured outputs with JSON schema enforcement.
   - **Agent Suitability**: Outstanding. GPT-4o / GPT-4o-mini have the lowest tool calling error rates and fastest deterministic response parsing.

3. **OpenRouter (`OpenRouterService`)**:
   - OpenRouter wraps dozens of open-source and proprietary models (Claude 3.5 Sonnet, DeepSeek V3, Llama 3.3).
   - **Strengths**: Instant access to Anthropic Claude 3.5 Sonnet without direct Anthropic account provisioning; automatic fallback routing.
   - **Weaknesses**: Heterogeneous tool support across models; some models fail JSON schema adherence; latency overhead.

4. **Anthropic Claude 3.5 Sonnet (Target Addition)**:
   - Industry gold standard for coding and general autonomous workflows (Manus uses Claude 3.5 Sonnet extensively).
   - Requires Messages API (`/v1/messages`) with content blocks (`text`, `tool_use`, `tool_result`).
   - Standardizes computer use and structured bash execution.

### 4.2 The Client-Side Provider Leakage Problem
In the current AI Core architecture, provider abstractions leak directly into the Flutter client layer:
- `chat_screen.dart` and `streaming_message_notifier.dart` make model-specific decisions.
- Hyperparameter naming diverges (e.g., Gemini `maxOutputTokens` vs. OpenAI `max_tokens`).
- Token accounting logic has to parse distinct JSON response structures on the client.
- Introducing Claude or local models multiplies client complexity and QA overhead.

**Gateway Conclusion**: All model routing, tool declaration translation, streaming normalization, and token usage accounting MUST be centralized inside a **Unified Model Gateway**.

---

## 5. Target Architecture: 11 Logical Boundaries

To achieve a production-grade, extensible, and secure AI Agent Platform, the system is architected across **11 decoupled logical boundaries**:

```
+---------------------------------------------------------------------------------------+
| 1. CLIENT PRESENTATION LAYER (Flutter)                                                |
|    - Goal Input & Steering Bar         - Collapsible Step & Thought Tree              |
|    - Artifact & Unified Diff Viewer    - Human-in-the-Loop Action Approval Cards      |
+-------------------------------------------+-------------------------------------------+
                                            | WebSocket / Bidirectional SSE
+-------------------------------------------v-------------------------------------------+
| 2. CLIENT LOCAL CACHE & OFFLINE STORE (SQLite Schema v6+)                            |
|    - Cached Sessions & Plans           - Offline Drafts & History                     |
|    - Local Read-Only Artifact Mirror   - Attempt-Level Usage Telemetry Cache          |
+---------------------------------------------------------------------------------------+
                                            | HTTPS / TLS 1.3
+-------------------------------------------v-------------------------------------------+
| 3. UNIFIED MODEL GATEWAY (FastAPI / Python)                                           |
|    - Provider Translation Layer (Gemini / OpenAI / Claude / OpenRouter)               |
|    - Centralized Secret Vault & Quota Manager                                         |
|    - Streaming SSE Normalizer (Standardized Agent Event Protocol)                     |
+-------------------------------------------+-------------------------------------------+
                                            |
+-------------------------------------------v-------------------------------------------+
| 4. AGENT ORCHESTRATOR & BOUNDED LOOP                                                  |
|    - Plan-Act-Observe Execution Engine   - Recursion & Loop Budget Guard              |
|    - Early Termination & Timeout Handlers- State Machine & Resumption Tokens         |
+-------------------+-----------------------+-------------------+-----------------------+
                    |                       |                   |
+-------------------v---+   +---------------v---+   +-----------v-----------------------+
| 5. GOAL PLANNER       |   | 6. TOOL REGISTRY  |   | 8. HUMAN-IN-THE-LOOP GUARDRAIL    |
| - Intent Parsing      |   | - Pydantic Schema |   | - Risk Assessment Engine          |
| - Task Graph / Steps  |   | - Type Validation |   | - Approval Suspension Tokens      |
| - Replanning Engine   |   | - Dynamic Filter  |   | - User Confirmation Handshake     |
+-----------------------+   +-------+-----------+   +-----------------------------------+
                                    |
                    +---------------v-------------------+
                    | 7. SANDBOXED EXECUTION ENVIRONMENT|
                    | - Process Jail (Docker/Firecracker)|
                    | - Virtual Workspace Filesystem    |
                    | - Network Egress Filter & Timeout |
                    +-----------------------------------+
                                    |
+-----------------------------------v---------------------------------------------------+
| 9. STATE PERSISTENCE & SESSION JOURNAL (PostgreSQL / SQLite Server Store)             |
|    - Immutable Event Logs (Append-Only)     - Tool Inputs & Execution Results         |
|    - Checkpoint Diffs & Snapshots           - Plan State & Step Statuses              |
+---------------------------------------------------------------------------------------+
                                    |
+-----------------------------------v---------------------------------------------------+
| 10. OBSERVABILITY & TOKEN / COST ACCOUNTING                                           |
|    - Authoritative Token Ledger             - Cost Allocation per Agent Step          |
|    - Latency & Tool Execution Metrics       - OpenTelemetry Traces                    |
+---------------------------------------------------------------------------------------+
                                    |
+-----------------------------------v---------------------------------------------------+
| 11. MEMORY & CONTEXT COMPACTOR                                                        |
|    - Sliding Context Window Manager         - Tool Result Truncator / Summarizer      |
|    - Artifact Storage (External File Spill) - Long-Term Semantic Memory (Vector Store)|
+---------------------------------------------------------------------------------------+
```

### Detailed Boundary Specifications

#### Boundary 1: Client Presentation Layer (Flutter)
- Renders the interactive agent canvas: Goal progress timeline, expandable multi-step reasoning thoughts, live terminal streaming outputs, and side-by-side file diffs.
- Renders **Human-in-the-Loop Action Approval Cards** allowing users to Review, Accept, Edit, or Reject proposed tool executions with a single tap.

#### Boundary 2: Client Local Cache & Offline Store (SQLite Schema v6+)
- Extends AI Core's existing SQLite database to cache sessions, step plans, and artifact metadata locally.
- Allows full offline browsing of past autonomous executions, exported artifacts, and token metrics.

#### Boundary 3: Unified Model Gateway (FastAPI / Python)
- Mediates all upstream foundation model communications.
- Exposes a unified API accepting standard schemas, translating requests into provider-specific formats (Gemini Content Parts, OpenAI Tool Calls, Anthropic Messages).
- Secures all provider API keys server-side; manages rate limits and tenant token quotas.

#### Boundary 4: Agent Orchestrator & Bounded Execution Loop
- Governs the autonomous cycle: `Model -> Tool Call -> Approval Check -> Sandbox Execution -> Observation Injection -> Model`.
- Enforces hard execution budgets: Maximum step depth (e.g., max 15 steps per goal), wall-clock timeouts (e.g., 5-minute timeout), and loop termination heuristics to prevent runaway recursive calls.

#### Boundary 5: Goal Decomposition & Planner
- Analyzes user goals and breaks them down into an ordered directed acyclic graph (DAG) or sequential checklist of atomic sub-tasks.
- Emits structured plan events to the client before executing actions, giving users immediate visibility into intended steps.

#### Boundary 6: Tool Registry & Schema Validator
- Houses the definitions of all executable capabilities (`workspace_read`, `workspace_write`, `workspace_edit`, `workspace_list`, `terminal_exec`, `web_search`).
- Validates model-generated parameters against strict Pydantic schemas before any execution attempt.

#### Boundary 7: Sandboxed Execution Environment
- Executes tool payloads in strict isolation from the host OS.
- Enforces root jail containment, working directory restrictions, ephemeral containers, CPU/memory limits, and network firewalls.

#### Boundary 8: Human-in-the-Loop (HITL) Guardrail Engine
- Classifies each registered tool by risk tier:
  - *Tier 0 (Read-Only)*: `workspace_read`, `workspace_list` -> Auto-approved.
  - *Tier 1 (Non-Destructive)*: `workspace_write` to new files -> Auto-approved or configurable.
  - *Tier 2 (Destructive / Mutation)*: `workspace_edit`, file deletion, Git commit -> Requires User Confirmation.
  - *Tier 3 (High-Risk Execution)*: `terminal_exec`, network requests, cloud deployment -> Mandatory User Approval.
- Suspends agent execution and yields an approval token until the user approves or rejects via the Flutter UI.

#### Boundary 9: State Persistence & Session Journal
- Records an append-only log of every thought, plan transition, tool call payload, tool stdout/stderr, and model response.
- Guarantees complete auditability and allows resuming interrupted agent runs from the latest checkpoint.

#### Boundary 10: Observability & Token / Cost Accounting
- Aggregates token consumption across each individual loop step, separating prompt, completion, cached, and reasoning tokens.
- Calculates monetary costs per session based on authoritative provider pricing matrices.

#### Boundary 11: Memory & Context Compactor
- Prevents context window exhaustion during multi-step runs.
- When tool outputs exceed token thresholds (e.g., large compiler outputs or file contents), automatically truncates, summarizes, or spills the full payload to external storage while injecting a concise snippet into the prompt.

---

## 6. Orchestration Framework Evaluation

To select the orchestration architecture for AI Core's Agent Platform, three approaches were rigorously evaluated:

| Criterion | 1. Custom Bounded Loop (FastAPI + Pydantic + AsyncIO) | 2. LangGraph (LangChain Ecosystem) | 3. OpenAI Agents SDK |
|---|---|---|---|
| **Architectural Control** | **Total**. Explicit state machine, direct control over every byte sent over SSE/WebSocket. | Partial. Trapped inside LangChain abstractions, hidden prompt wrappers, and complex Pregel graph engines. | Rigid. Strongly coupled to OpenAI's proprietary Assistants / Threads APIs. |
| **Provider Neutrality** | **Native**. First-class support for Gemini, Claude, OpenAI, and local models. | Nominal. Provider wrappers often lag behind official upstream releases (e.g., Gemini 2.0 / Claude 3.5 features). | **Poor**. Designed specifically for OpenAI models; poor support for Gemini or OpenRouter. |
| **Auditability & Security** | **Complete**. Direct inspection of tool inputs, sandbox boundary checks, and approval token enforcement. | Complex. Interceptors require deep hooks into LangGraph checkpointers and state channels. | Opacity in server-side thread management and code interpreter sandboxes. |
| **Performance & Overhead** | **Zero Bloat**. Minimal latency overhead; lean Python async runtime. | Heavy dependency tree (100+ sub-packages); significant latency and serialization overhead. | Cloud round-trips for thread state management. |
| **Deterministic Sandboxing**| Direct integration with Docker / Firecracker / local process jails. | Difficult to sandbox arbitrary nodes without wrapping the entire graph execution. | Relies on OpenAI's hosted execution environment. |
| **Maintainability** | Simple, explicit Python code that any backend engineer can debug and maintain. | High cognitive complexity; breaking API changes between major LangChain/LangGraph releases. | High vendor lock-in. |

### Architectural Recommendation
> [!IMPORTANT]
> **Definitive Decision: Custom Bounded Execution Loop.**  
> AI Core will implement a **custom, explicit, async execution loop** built on FastAPI and Pydantic. It offers total visibility, deterministic safety boundaries, complete model neutrality (Gemini, Claude, OpenAI), and zero dependency overhead. LangGraph and OpenAI Agents SDK are rejected for the primary orchestration engine.

---

## 7. Security Threat Model & Host Sandboxing

Operating an autonomous agent that can generate code and invoke tools introduces severe attack vectors that must be mitigated by design:

```
+------------------------------------------------------------------------------------+
|                                ATTACK SURFACE ANALYSIS                            |
+----------------------------------+-------------------------------------------------+
| Threat Vector                    | Architectural Defense & Mitigation Mechanism     |
+----------------------------------+-------------------------------------------------+
| 1. Prompt Injection via Tool     | - Tool outputs treated strictly as DATA, never  |
|    Output (Indirect Injection)   |   as system instructions.                       |
|                                  | - Context isolators & delimiter fences.         |
| 2. Arbitrary Command Execution   | - Model CANNOT execute shell directly on host.  |
|    (RCE on User Machine)         | - Must execute inside isolated container        |
|                                  |   (Docker / gVisor) or ephemeral process jail.  |
| 3. Directory Traversal           | - Strict path resolution against workspace root.|
|    (`../../etc/passwd`)          | - Symlinks resolved and verified inside jail.   |
| 4. Network Exfiltration via Tool | - Network egress disabled in worker sandbox by  |
|    (Data Theft via curl/ping)    |   default; explicit domain allowlist.           |
| 5. Runaway Loops & Token Drain   | - Step counter budget (max N iterations).       |
|                                  | - Cumulative token budget cap per session.      |
|                                  | - Wall-clock timeout per step and per goal.     |
| 6. Client API Key Leakage        | - Transition all upstream LLM keys to backend   |
|                                  |   secret store; client holds only session JWT.  |
| 7. Destructive File Overwrite    | - Mandatory Human-in-the-Loop confirmation card |
|                                  |   showing unified diff before write is applied. |
+----------------------------------+-------------------------------------------------+
```

### Sandboxing Strategy for Multi-Platform Deployment
1. **Cloud / Server Deployment**:
   - Agent workers run inside ephemeral, unprivileged **Docker containers** or **Firecracker microVMs**.
   - Read-only root filesystem with a dedicated, isolated `/workspace` mount.
   - Resource constraints: `cpus=2`, `memory=1GB`, `pids-limit=100`, no root privileges (`USER nonroot`).
2. **Local / Desktop Development**:
   - Worker runs in a sandboxed child process with restricted permissions.
   - Working directory strictly jailed to the active project folder.
   - Commands checked against an immutable blacklist of dangerous utilities (`rm -rf /`, `mkfs`, format commands, environment dumping).

---

## 8. Summary of Strategic Trajectory

The evolution of AI Core must proceed in carefully decoupled, testable stages:
1. **Stage A**: Architecture & Platform Blueprint (*Completed in this milestone*).
2. **Stage B**: Backend Infrastructure & Unified Model Gateway (FastAPI, provider mediation, secure key vault).
3. **Stage C**: Agent Orchestration Engine (Custom bounded loop, tool registry, Pydantic schemas).
4. **Stage D**: Toolset Implementation & Sandboxed Execution (Workspace tools, diff generator, containerization).
5. **Stage E**: Flutter Client Evolution (Agent canvas, thought streaming, diff cards, HITL approvals).
6. **Stage F**: Production Hardening, Observability & Verification.
