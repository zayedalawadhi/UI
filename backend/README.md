# AI Core — Unified Model Gateway (Backend Service)

**Milestone:** Stage B.1: Backend Foundation and Unified Model Gateway  
**Service Version:** 1.0.0  
**Framework:** FastAPI 0.162.0 / Pydantic 2.14.1 / Python 3.10+ (Tested on Python 3.13.1)  

---

## 1. Overview

The **Unified Model Gateway** is a standalone, provider-neutral backend service for **AI Core**. It provides a single, normalized API contract for foundation models (Google Gemini and OpenAI), decouples client applications from direct upstream API integration, normalizes Server-Sent Events (SSE) streaming and token usage reporting, and encapsulates upstream credentials server-side.

This service establishes the foundational architecture for AI Core's evolution towards a general-purpose AI Agent Platform without altering or disrupting the existing Flutter client codebase.

---

## 2. Requirements

- **Python**: Python 3.10 or newer (tested on Python 3.13.1 64-bit on Windows).
- **Package Manager**: `pip` (bundled with Python).
- **Environment**: Virtual environment (`venv`).

---

## 3. Setup and Installation

### 3.1 Create Virtual Environment
From the repository root or the `backend/` directory:
```bash
# Navigate to backend directory
cd backend

# Create an isolated virtual environment
python -m venv .venv

# Activate the virtual environment:
# Windows (PowerShell):
.venv\Scripts\Activate.ps1
# Windows (cmd.exe):
.venv\Scripts\activate.bat
# Linux / macOS:
source .venv/bin/activate
```

### 3.2 Install Locked Dependencies
```bash
python -m pip install -r requirements.txt
```

---

## 4. Configuration

All configuration is managed through environment variables or a local, untracked `.env` file via `pydantic-settings`.

Copy the provided template:
```bash
cp .env.example .env
```

Edit `.env` with your actual provider credentials:
```env
# Upstream Provider API Keys
GEMINI_API_KEY=your_gemini_api_key_here
OPENAI_API_KEY=your_openai_api_key_here

# Network Binding (Default: localhost only)
BACKEND_HOST=127.0.0.1
BACKEND_PORT=8000

# CORS Allowed Origins (JSON array of strings)
CORS_ORIGINS=["http://localhost:3000","http://127.0.0.1:3000","http://localhost:8080","http://127.0.0.1:8080"]

# Upstream Request Timeout in Seconds
UPSTREAM_TIMEOUT_SECONDS=30.0
```

> [!SECURITY NOTE]
> Never commit `.env` or any file containing real API keys to version control. The `.gitignore` file is configured to strictly exclude `.env` files.

---

## 5. Local Startup & Health Check

### 5.1 Start the Development Server
From inside the `backend/` directory:
```bash
uvicorn app.main:app --host 127.0.0.1 --port 8000 --reload
```

Or from the repository root:
```bash
python -m uvicorn --app-dir backend app.main:app --host 127.0.0.1 --port 8000
```

### 5.2 Health Check
Verify that the service is running:
```bash
curl http://127.0.0.1:8000/health
```

Expected Response (`200 OK`):
```json
{
  "status": "ok",
  "service": "ai-core-gateway",
  "version": "1.0.0"
}
```

### 5.3 Model Catalog Inspection
Retrieve verified supported models:
```bash
curl http://127.0.0.1:8000/v1/models
```

---

## 6. API Reference

### `POST /v1/chat/completions`

Sends a conversation history to the specified provider and model, returning either a synchronous JSON response or an SSE stream.

#### Request Schema
```json
{
  "provider": "gemini",
  "model": "gemini-2.5-flash",
  "messages": [
    {
      "role": "system",
      "content": "You are a concise science tutor."
    },
    {
      "role": "user",
      "content": "Explain cellular respiration in one sentence."
    }
  ],
  "stream": false,
  "hyperparameters": {
    "temperature": 0.7,
    "top_p": 0.95,
    "max_output_tokens": 512
  }
}
```

#### Field Validation Rules
| Field | Type | Required | Validation Rules |
|---|---|---|---|
| `provider` | string | Yes | Must be `"gemini"` or `"openai"`. Case-insensitive. |
| `model` | string | Yes | Non-empty string identifier. |
| `messages` | list | Yes | Non-empty list of message objects. |
| `messages[].role` | string | Yes | Must be `"system"`, `"user"`, or `"assistant"`. |
| `messages[].content` | string | Yes | Non-empty string (whitespace-only rejected). |
| `stream` | boolean | No | Default: `false`. If `true`, returns `text/event-stream`. |
| `hyperparameters.temperature` | float | No | Bounds: `0.0 <= temperature <= 2.0`. |
| `hyperparameters.top_p` | float | No | Bounds: `0.0 < top_p <= 1.0`. |
| `hyperparameters.max_output_tokens` | integer | No | Bounds: `max_output_tokens > 0`. |

---

### Non-Streaming Response Example (`stream: false`)
**HTTP Status:** `200 OK`  
**Content-Type:** `application/json`

```json
{
  "provider": "gemini",
  "model": "gemini-2.5-flash",
  "content": "Cellular respiration is the biochemical process by which cells break down glucose to produce ATP energy.",
  "finish_reason": "stop",
  "usage": {
    "prompt_tokens": 28,
    "completion_tokens": 19,
    "total_tokens": 47,
    "cached_tokens": 0,
    "reasoning_tokens": 0
  }
}
```

---

### Streaming SSE Protocol (`stream: true`)
**HTTP Status:** `200 OK`  
**Content-Type:** `text/event-stream`

When `stream: true`, the gateway yields structured SSE frames. Every frame contains valid JSON in its `data:` payload.

#### Event Types and Sequence:
1. `text_delta`: Emitted when actual incremental tokens are received from the upstream model.
2. `usage`: Emitted when authoritative token consumption is reported by the upstream provider.
3. `done`: Terminal event signaling successful completion.
4. `error`: Terminal event emitted if an upstream failure occurs during streaming.

#### Stream Payload Example:
```
event: text_delta
data: {"type": "text_delta", "text": "Cellular "}

event: text_delta
data: {"type": "text_delta", "text": "respiration "}

event: text_delta
data: {"type": "text_delta", "text": "generates ATP."}

event: usage
data: {"type": "usage", "prompt_tokens": 28, "completion_tokens": 19, "total_tokens": 47, "cached_tokens": 0, "reasoning_tokens": 0}

event: done
data: {"type": "done", "finish_reason": "stop"}
```

#### Stream Error Example:
```
event: error
data: {"type": "error", "message": "Gemini rate limit or quota exceeded.", "code": 429}
```

---

## 7. Error Handling & Secret Redaction

All API errors return consistent JSON structures:
```json
{
  "error": {
    "message": "Validation error: body.messages: Chat request must contain at least one message.",
    "code": 422
  }
}
```

### Security Safeguards
1. **Secret Redaction**: Upstream error messages are automatically sanitized using regex filters. API keys matching `AIza...`, `sk-...`, or `Bearer ...` patterns are replaced with `[REDACTED_*]` tokens before logging or client delivery.
2. **Explicit Errors**: No silent provider fallback. If Gemini fails, the error is returned directly to the caller.
3. **No Prompt Logging**: User prompts, conversation histories, and generated completions are excluded from standard server logs.

---

## 8. Automated Testing

All automated tests use controlled mocks and test doubles. **No live API keys or external network connectivity are required to run the test suite.**

Run tests from inside the `backend/` directory:
```bash
pytest -v tests
```

Or from the repository root:
```bash
& "backend/.venv/Scripts/pytest.exe" -v "backend/tests"
```

### Test Suite Coverage (26 Tests):
- `test_health.py`: Health inspection (`/health`) and model catalog (`/v1/models`).
- `test_chat_api.py`: Non-streaming completions, SSE streaming ordering, streaming cancellation, schema validation (providers, roles, empty content, bounds), provider auth/rate-limit/timeout mappings, and secret redaction.
- `test_gemini_provider.py`: Google GenAI SDK message and config mapping, streaming delta generation, zero-token preservation, absent usage handling, and APIError status mapping.
- `test_openai_provider.py`: OpenAI SDK message and param mapping, streaming options, delta generation, zero-token preservation, absent usage handling, and exception mapping.

---

## 9. Current Limitations & Production Deployment Requirements

### Current Limitations in Stage B.1:
1. **Local Development Binding**: The server is bound to `127.0.0.1` by default and designed for local client-to-backend communication.
2. **No User Authentication**: This milestone does not implement user accounts, API keys, or JWT tokens for gateway clients.
3. **In-Memory Catalog**: The `/v1/models` endpoint returns a verified static catalog rather than dynamically scraping live endpoints.
4. **No Autonomous Loop**: The service implements model mediation only. Autonomous agent loops, tool calling, and sandboxing are scheduled for Stages C and D.

### Requirements Before Public Deployment:
To deploy this service publicly or in production, the following infrastructure controls are mandatory:
- **Authentication & Authorization**: Implement JWT-based user authentication or client API key authentication.
- **Tenant Quotas & Rate Limiting**: Enforce per-user token and request rate limits via Redis / token bucket algorithms.
- **TLS 1.3 Termination**: Terminate HTTPS traffic via a reverse proxy (e.g. NGINX, Cloudflare, AWS ALB). Never expose plain HTTP to public networks.
- **Centralized Secrets Manager**: Store upstream provider API keys in a dedicated vault (e.g. AWS Secrets Manager, Google Secret Manager, HashiCorp Vault) rather than local `.env` files.
- **Strict CORS Domain Restrictions**: Replace development origins with production application origins.
