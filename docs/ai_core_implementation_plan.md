# AI Core — Autonomous Agent Platform Implementation Plan

**Document Version:** 1.0.0  
**Date:** October 24, 2026  
**Status:** Approved Architectural Blueprint & Phase Execution Roadmap  
**Target Milestone:** Stage B.1 (Minimal Backend & Model Gateway Vertical Slice)  

---

## 1. Overview & Strategy

This implementation plan defines the structured, multi-phase technical roadmap for transforming **AI Core** from an on-device multi-provider chat application into a production-oriented, general-purpose **AI Agent Platform** inspired by Manus and Claude agentic tools.

To maintain system integrity and avoid disruption to the existing Flutter application (which currently boasts **403 passing tests** and clean static analysis), this transition is organized into **six decoupled stages (Stage A through Stage F)**.

Each stage defines:
- Concrete functional deliverables.
- Strict technical boundaries and dependencies.
- Measurable acceptance criteria.
- Database schema evolution requirements.
- Risk analysis and rollback/recovery procedures.

---

## 2. Phased Platform Roadmap (Stage A through Stage F)

```
[ Stage A: Architecture & Strategic Assessment ] (COMPLETED)
                     |
                     v
[ Stage B: Backend Foundation & Unified Model Gateway ]
   - B.1: Minimal Gateway Vertical Slice (Gemini / OpenAI SSE Mediation)  <-- FIRST TASK
   - B.2: Server-Side API Key Vault & Tenant Token Quotas
   - B.3: Unified Provider Tool Declaration Abstraction
                     |
                     v
[ Stage C: Agent Orchestration Engine & Core Loop ]
   - C.1: Bounded Execution Loop State Machine (Plan-Act-Observe)
   - C.2: Pydantic Tool Registry & Parameter Validation Engine
   - C.3: Human-in-the-Loop (HITL) Interceptor & Suspension Tokens
                     |
                     v
[ Stage D: Toolset Implementation & Sandboxed Execution ]
   - D.1: Workspace Toolset (read_file, write_file, edit_file, list_dir, grep)
   - D.2: Sandboxed Process Worker (Docker / Process Isolation Jail)
   - D.3: Unified Diff Engine & Rollback Journal
                     |
                     v
[ Stage E: Flutter Client Evolution & Agent Canvas ]
   - E.1: Gateway Client Service & Stream Event Normalizer
   - E.2: Agent Execution Canvas (Thoughts, Steps, Tool Telemetry)
   - E.3: Interactive Human Approval Cards & Diff Viewer
   - E.4: Local SQLite Schema Migration (v5 -> v6) for Agent Sessions
                     |
                     v
[ Stage F: Production Hardening, Observability & Verification ]
   - F.1: OpenTelemetry Tracing & Authoritative Cost Ledger
   - F.2: Context Compaction & Tool Output Truncation Pipeline
   - F.3: End-to-End Autonomous Agent Benchmark & Verification
```

---

### Stage A: Strategic Architecture & Planning (Completed)
- **Objective**: Conduct comprehensive assessment of existing Flutter codebase, SQLite schema v5, and 4 reference projects; design target 11-boundary platform architecture; evaluate orchestration frameworks; establish copyleft-free legal boundaries.
- **Status**: **100% Complete** (Documented in `docs/ai_core_strategic_assessment.md`).

---

### Stage B: Backend Foundation & Unified Model Gateway
- **Objective**: Establish the Python / FastAPI backend service to decouple the client from direct upstream provider calls, secure API credentials server-side, and standardize streaming protocols.
- **Components**:
  - `gateway/`: FastAPI application directory.
  - `gateway/providers/`: Normalized adapters for Gemini (`google-genai`), OpenAI (`openai`), Anthropic Claude (`anthropic`), and OpenRouter.
  - `gateway/schemas/`: Pydantic models for chat requests, tool schemas, and streaming events.
- **Deliverables**:
  - `POST /v1/chat/completions`: Standardized non-streaming and SSE streaming endpoint.
  - `GET /v1/models`: Aggregated, capability-annotated model catalog.
  - Standardized SSE Event Protocol emitting `text_delta`, `tool_call`, `thought_delta`, `usage`, and `error` events.
- **Database Schema Impact**: None on client SQLite; server-side optional SQLite/PostgreSQL for key/quota caching.
- **Acceptance Criteria**:
  - Client can stream completions through gateway for both Gemini 2.5 Flash and OpenAI GPT-4o-mini using an identical JSON request schema.
  - Upstream provider API keys are never transmitted to or held by the client application.
  - Authoritative token usage is reported accurately across all providers in a single standardized format.
- **Risk & Rollback**: Low risk. Gateway operates as an independent microservice; Flutter client can toggle between Direct Mode (legacy) and Gateway Mode via settings.

---

### Stage C: Agent Orchestration Engine & Core Loop
- **Objective**: Implement the server-side autonomous execution loop capable of multi-step reasoning, plan reflection, and safe tool invocation.
- **Components**:
  - `gateway/orchestrator/`: State machine governing `IDLE -> PLANNING -> EXECUTING_TOOL -> AWAITING_APPROVAL -> OBSERVING -> COMPLETE / FAILED`.
  - `gateway/orchestrator/loop.py`: Bounded step manager with recursion limits (max 15 steps) and wall-clock timeouts.
  - `gateway/tools/registry.py`: Dynamic registry that exposes tool schemas to models and routes execution calls.
- **Deliverables**:
  - `POST /v1/agent/run`: Streaming endpoint that emits fine-grained agent lifecycle events.
  - `POST /v1/agent/resume`: Resumption endpoint to unpause execution after a user approves a high-risk tool.
- **Database Schema Impact**: Server-side session journal table recording event sequences.
- **Acceptance Criteria**:
  - Agent successfully completes a 3-step reasoning task (e.g., read file -> analyze content -> write summary) in an automated loop.
  - Loop strictly terminates when step limit or token ceiling is reached, preventing infinite recursion.
  - Tier 2/3 tools reliably suspend the loop, emit an approval token, and wait for client confirmation.
- **Risk & Rollback**: Medium risk. Complex state handling. Mitigated by strict unit testing of state transitions with mock tools.

---

### Stage D: Toolset Implementation & Sandboxed Execution
- **Objective**: Implement production-grade workspace tools and isolate execution inside a secure containment jail.
- **Components**:
  - `gateway/tools/workspace/`: Filesystem tools (`read_file`, `write_file`, `edit_file`, `list_dir`, `grep`).
  - `gateway/tools/terminal/`: Command execution tool with process timeout, stdout/stderr capture, and exit code inspection.
  - `gateway/sandbox/`: Docker container manager or restricted local process runner enforcing path jail boundaries.
- **Deliverables**:
  - Safe workspace manipulation engine with search-and-replace block editing and fuzzy patch fallback.
  - Isolated execution environment preventing directory traversal outside the active workspace directory.
  - Unified diff generator creating standard Git-style patch previews before modifying existing files.
- **Database Schema Impact**: None.
- **Acceptance Criteria**:
  - Path traversal attempts (`../../etc/passwd` or outside workspace root) are detected and hard-rejected with a security exception.
  - `edit_file` accurately modifies targeted text blocks without corrupting surrounding code.
  - Terminal commands terminate within configured timeout (e.g., 30s) even if running infinite loops.
- **Risk & Rollback**: High risk (Host security). Mitigated by unprivileged container isolation, read-only root filesystems, and strict path canonicalization.

---

### Stage E: Flutter Client Evolution & Agent Canvas
- **Objective**: Upgrade the Flutter UI from a simple chat feed into a rich, interactive agent workstation while preserving full backwards compatibility with standard chat.
- **Components**:
  - `lib/services/agent_gateway_service.dart`: Client networking service handling WebSocket / SSE agent event streams.
  - `lib/models/agent_event.dart`, `lib/models/agent_step.dart`, `lib/models/agent_plan.dart`.
  - `lib/screens/agent_screen.dart`: Dedicated agent workspace UI.
  - `lib/widgets/agent/`: Thought tree, step timeline, diff visualizer, and action approval cards.
- **Deliverables**:
  - Mode Switcher: Seamlessly toggle between "Standard Chat" and "Agent Mode".
  - Real-time collapsible view of model internal thoughts (`reasoning_tokens` and reasoning streams).
  - Interactive Action Approval Card allowing users to inspect proposed tool arguments and unified diffs before clicking "Approve" or "Reject".
- **Database Schema Impact**: **Client SQLite Migration to Schema v6**:
  - Add `agent_sessions` table (`id`, `goal`, `status`, `created_at`, `completed_at`, `total_steps`).
  - Add `agent_steps` table (`id`, `session_id`, `step_number`, `type`, `thought`, `tool_name`, `tool_input`, `tool_output`, `status`).
  - Add `agent_artifacts` table (`id`, `session_id`, `file_path`, `diff_content`, `created_at`).
- **Acceptance Criteria**:
  - All existing 403 Flutter tests continue to pass; standard chat functions completely unaffected.
  - User can watch an agent execute live, inspect step details, and approve/reject actions with immediate UI feedback.
  - Agent sessions persist across app restarts and can be reviewed in historical audit logs.
- **Risk & Rollback**: Medium risk. Prevent regression by keeping the agent UI in a separate module/route, decoupling it from the existing `ChatScreen`.

---

### Stage F: Production Hardening, Observability & Verification
- **Objective**: Implement enterprise-grade observability, token cost tracking, context compaction, and stress testing.
- **Components**:
  - OpenTelemetry telemetry hooks tracking per-step latencies, model response times, and tool execution durations.
  - Context Compaction Engine: Automatically truncates or summarizes large tool outputs when approaching model context window boundaries.
  - End-to-end autonomous evaluation suite executing complex multi-file refactoring benchmarks.
- **Deliverables**:
  - Comprehensive dashboard displaying cumulative token usage, cost breakdowns, and agent success rates.
  - Zero-data-loss context compaction preserving vital reasoning clues while staying under token caps.
- **Database Schema Impact**: Additional telemetry and audit index optimizations.
- **Acceptance Criteria**:
  - Agent successfully executes an autonomous benchmark consisting of at least 10 coordinated tool operations.
  - Memory consumption and token budgets remain bounded regardless of session length.
- **Risk & Rollback**: Low risk. Refinements and optimizations over established base architecture.

---

## 3. Selection & Rationale for the Single First Implementation Task

### Recommended First Implementation Task:
> [!IMPORTANT]
> **Stage B.1: Minimal Backend & Model Gateway Vertical Slice (FastAPI + SSE Streaming)**

### Detailed Rationale:
1. **Architectural Prerequisite**: It is technically impossible to implement safe, autonomous agent loops directly inside a Flutter mobile/desktop client without creating massive security vulnerabilities (client-side API keys, unrestricted host process execution) or duplicating complex orchestration logic across multiple client platforms. The gateway is the foundational pillar upon which all subsequent agent capabilities rely.
2. **Elimination of Secret Exposure**: Currently, AI Core stores user API keys on the client device in `FlutterSecureStorage`. Stage B.1 introduces the centralized gateway that holds provider credentials securely on the server, establishing true enterprise security posture.
3. **Provider Normalization**: The existing codebase has separate, diverging implementations for Gemini, OpenAI, and OpenRouter in `lib/services/`. Stage B.1 unifies these behind a single, consistent API contract, eliminating provider-specific logic from the client.
4. **Zero Regression Guarantee for Existing App**: Stage B.1 can be constructed and verified as an independent backend service *without modifying or endangering a single line of existing Flutter application code or breaking any of the 403 passing tests*. The Flutter app can subsequently be connected via an optional configuration switch.
5. **Lowest Risk, Highest Foundation Value**: Developing the minimal gateway vertical slice verifies async streaming, token usage reporting, and error handling early, providing an immediate, testable foundation for Stage B.2 and Stage C.

---

## 4. Standalone Implementation Prompt for the Next Session

Below is the complete, self-contained, English implementation prompt to execute **Stage B.1** in the upcoming session:

```markdown
# AI Core — Stage B.1: Minimal Backend & Model Gateway Vertical Slice

## Role
Act as a senior backend engineer, API architect, and Python systems specialist.

## Objective
Implement Stage B.1 of the AI Core Agent Platform: a standalone, production-ready FastAPI backend service located in `backend/` that acts as a Unified Model Gateway. 

The gateway must mediate streaming and non-streaming requests to Google Gemini and OpenAI, normalize provider responses into a single standard event protocol, securely manage provider API credentials, and calculate authoritative token usage.

Do NOT modify or break any existing Flutter application code or SQLite database tables in `lib/` or `test/`. The existing 403 Flutter unit/widget tests must remain 100% passing.

---

## 1. Directory Structure to Create
Create the backend service in a dedicated `backend/` directory at the project root:

```
backend/
├── app/
│   ├── __init__.py
│   ├── main.py                     # FastAPI entrypoint, CORS, exception handlers
│   ├── config.py                   # Pydantic Settings (API keys, ports, environments)
│   ├── schemas/
│   │   ├── __init__.py
│   │   ├── models.py               # Model catalog & capability schemas
│   │   ├── chat.py                 # Unified ChatRequest and ChatResponse schemas
│   │   └── events.py               # SSE streaming event models
│   ├── providers/
│   │   ├── __init__.py
│   │   ├── base.py                 # Abstract BaseLlmProvider interface
│   │   ├── gemini_provider.py      # Google Gemini implementation (google-genai SDK)
│   │   └── openai_provider.py      # OpenAI implementation (openai SDK)
│   └── services/
│       ├── __init__.py
│       ├── gateway_service.py      # Provider routing, fallback, and validation logic
│       └── usage_calculator.py     # Unified token usage & cost estimator
├── tests/
│   ├── __init__.py
│   ├── conftest.py                 # Pytest fixtures and mock client setup
│   ├── test_gateway_api.py         # End-to-end FastAPI endpoint tests
│   ├── test_gemini_provider.py     # Gemini provider adapter unit tests (mocked)
│   └── test_openai_provider.py     # OpenAI provider adapter unit tests (mocked)
├── requirements.txt                # Python dependencies
├── .env.example                    # Template environment variables
└── README.md                       # Startup, configuration, and API documentation
```

---

## 2. Technical Specifications & Dependencies

### Python Environment
- Python 3.10+ compatible.
- `requirements.txt` dependencies:
  - `fastapi>=0.110.0`
  - `uvicorn[standard]>=0.28.0`
  - `pydantic>=2.6.0`
  - `pydantic-settings>=2.2.0`
  - `google-genai>=0.1.1` (or official current Google GenAI SDK)
  - `openai>=1.14.0`
  - `httpx>=0.27.0`
  - `sse-starlette>=2.0.0`
  - `pytest>=8.0.0`
  - `pytest-asyncio>=0.23.0`

### Unified Request Contract (`POST /v1/chat/completions`)
The gateway must accept a unified, provider-neutral JSON payload:
```json
{
  "provider": "gemini",             // "gemini" | "openai"
  "model": "gemini-2.5-flash",       // Target model ID
  "messages": [
    {"role": "system", "content": "You are a helpful assistant."},
    {"role": "user", "content": "Hello, explain photosynthesis in two sentences."}
  ],
  "stream": true,                   // Boolean: SSE streaming vs synchronous JSON
  "hyperparameters": {
    "temperature": 0.7,
    "top_p": 0.95,
    "max_output_tokens": 1024
  }
}
```

### Unified SSE Event Protocol
When `stream: true`, the response must be `text/event-stream` with standard JSON chunks:
- `event: text_delta` -> `{"type": "text_delta", "text": "Photosynthesis is..."}`
- `event: thought_delta` -> `{"type": "thought_delta", "thought": "Thinking..."}` (when supported by model)
- `event: usage` ->
  ```json
  {
    "type": "usage",
    "prompt_tokens": 24,
    "completion_tokens": 48,
    "total_tokens": 72,
    "cached_tokens": 0,
    "reasoning_tokens": 0
  }
  ```
- `event: done` -> `{"type": "done", "finish_reason": "stop"}`
- `event: error` -> `{"type": "error", "message": "Rate limit exceeded", "code": 429}`

---

## 3. Implementation Requirements

1. **Security & Configuration**:
   - Upstream API keys (`GEMINI_API_KEY`, `OPENAI_API_KEY`) must be read exclusively from environment variables or a local `.env` file via `pydantic-settings`.
   - Never expose upstream keys to API responses or logs.
   - Configure CORS middleware allowing requests from local development origins (`http://localhost:*`, `http://127.0.0.1:*`).

2. **Provider Abstraction**:
   - Implement `BaseLlmProvider` defining `generate_stream(...)` and `generate_sync(...)`.
   - `GeminiProvider`: Map unified messages and hyperparameters to Gemini SDK `contents` and `GenerateContentConfig`. Parse streaming chunks and token usage.
   - `OpenAIProvider`: Map unified messages and hyperparameters to OpenAI SDK chat completion params. Parse streaming deltas and final chunk usage.

3. **Robust Error Handling**:
   - Handle provider timeouts, invalid API keys, model rate limits, and schema validation errors gracefully.
   - Map upstream errors to standardized HTTP status codes and JSON error responses without crashing the server.

4. **Automated Testing Suite**:
   - Write comprehensive Pytest tests with mocked upstream providers (no live API calls required during automated testing).
   - Verify non-streaming and streaming endpoints for both Gemini and OpenAI.
   - Verify correct token usage extraction and error handling.

5. **Flutter Preservation**:
   - Do NOT edit existing Dart files in `lib/` or `test/`.
   - Run `flutter test` at the conclusion to confirm all 403 existing Flutter tests remain completely green.

---

## 4. Acceptance Criteria
1. `backend/` is fully scaffolded and runs cleanly via `uvicorn app.main:app --port 8000`.
2. `pytest backend/tests` passes with 100% success rate across all mocked provider tests.
3. `POST /v1/chat/completions` responds correctly in both streaming (`text/event-stream`) and non-streaming (`application/json`) modes.
4. Upstream API keys are fully encapsulated in backend configuration.
5. Existing Flutter project is 100% intact: `flutter analyze` reports 0 issues, and `flutter test` reports 403 passing tests.
```
