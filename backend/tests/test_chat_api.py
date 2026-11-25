"""Integration tests for the /v1/chat/completions endpoint."""

import json
import pytest

from app.providers.base import ProviderAuthError, ProviderRateLimitError, ProviderTimeoutError


@pytest.mark.asyncio
async def test_non_streaming_chat_success(client_with_mock_gateway):
    """Verifies that POST /v1/chat/completions succeeds with 200 and normalized ChatResponse."""
    payload = {
        "provider": "gemini",
        "model": "gemini-2.5-flash",
        "messages": [
            {"role": "system", "content": "You are a test assistant."},
            {"role": "user", "content": "Tell me a fact."},
        ],
        "stream": False,
        "hyperparameters": {
            "temperature": 0.5,
            "top_p": 0.9,
            "max_output_tokens": 100,
        },
    }

    response = await client_with_mock_gateway.post("/v1/chat/completions", json=payload)
    assert response.status_code == 200
    data = response.json()
    assert data["provider"] == "gemini"
    assert data["model"] == "gemini-2.5-flash"
    assert "content" in data
    assert data["content"] == "Mock Gemini response."
    assert data["finish_reason"] == "stop"
    assert "usage" in data
    assert data["usage"]["prompt_tokens"] == 10
    assert data["usage"]["completion_tokens"] == 20
    assert data["usage"]["total_tokens"] == 30


@pytest.mark.asyncio
async def test_streaming_sse_success(client_with_mock_gateway):
    """Verifies that POST /v1/chat/completions with stream=True returns SSE event stream."""
    payload = {
        "provider": "openai",
        "model": "gpt-4o-mini",
        "messages": [
            {"role": "user", "content": "Stream to me"},
        ],
        "stream": True,
    }

    response = await client_with_mock_gateway.post("/v1/chat/completions", json=payload)
    assert response.status_code == 200
    assert "text/event-stream" in response.headers["content-type"]

    lines = response.text.strip().split("\n")
    events = []
    current_event = None

    for line in lines:
        line = line.strip()
        if not line:
            continue
        if line.startswith("event:"):
            current_event = line.replace("event:", "").strip()
        elif line.startswith("data:"):
            data_str = line.replace("data:", "").strip()
            data = json.loads(data_str)
            events.append((current_event, data))

    # Expect text_delta, usage, and done events
    event_types = [e[0] for e in events]
    assert "text_delta" in event_types
    assert "usage" in event_types
    assert "done" in event_types

    # Verify done event is the last event
    assert event_types[-1] == "done"
    assert events[-1][1]["finish_reason"] == "stop"


@pytest.mark.asyncio
async def test_streaming_error_emits_error_event(client_with_mock_gateway, test_gateway):
    """Verifies that an upstream failure during streaming emits an SSE error event."""
    mock_gemini = test_gateway.get_provider("gemini")
    mock_gemini.fail_with_exception = ProviderAuthError("Gemini credentials rejected.")

    payload = {
        "provider": "gemini",
        "model": "gemini-2.5-flash",
        "messages": [{"role": "user", "content": "Trigger auth error"}],
        "stream": True,
    }

    response = await client_with_mock_gateway.post("/v1/chat/completions", json=payload)
    assert response.status_code == 200
    assert "text/event-stream" in response.headers["content-type"]

    assert "event: error" in response.text
    assert '"code": 401' in response.text
    assert "Gemini credentials rejected." in response.text


@pytest.mark.asyncio
async def test_validation_unsupported_provider(client):
    """Verifies that an unsupported provider returns 422 Unprocessable Entity."""
    payload = {
        "provider": "unsupported_llm_provider",
        "model": "some-model",
        "messages": [{"role": "user", "content": "Hello"}],
    }
    response = await client.post("/v1/chat/completions", json=payload)
    assert response.status_code == 422
    data = response.json()
    assert "error" in data
    assert "Unsupported provider" in data["error"]["message"]


@pytest.mark.asyncio
async def test_validation_empty_messages(client):
    """Verifies that an empty message list returns 422."""
    payload = {
        "provider": "gemini",
        "model": "gemini-2.5-flash",
        "messages": [],
    }
    response = await client.post("/v1/chat/completions", json=payload)
    assert response.status_code == 422


@pytest.mark.asyncio
async def test_validation_empty_message_content(client):
    """Verifies that a message with whitespace-only content returns 422."""
    payload = {
        "provider": "gemini",
        "model": "gemini-2.5-flash",
        "messages": [{"role": "user", "content": "   "}],
    }
    response = await client.post("/v1/chat/completions", json=payload)
    assert response.status_code == 422
    assert "Message content cannot be empty" in response.json()["error"]["message"]


@pytest.mark.asyncio
async def test_validation_invalid_role(client):
    """Verifies that an unrecognized role returns 422."""
    payload = {
        "provider": "gemini",
        "model": "gemini-2.5-flash",
        "messages": [{"role": "invalid_role", "content": "Hello"}],
    }
    response = await client.post("/v1/chat/completions", json=payload)
    assert response.status_code == 422


@pytest.mark.asyncio
async def test_validation_invalid_hyperparameters(client):
    """Verifies hyperparameter bounds checking for temperature, top_p, and max_output_tokens."""
    # Negative temperature
    res_temp = await client.post(
        "/v1/chat/completions",
        json={
            "provider": "gemini",
            "model": "gemini-2.5-flash",
            "messages": [{"role": "user", "content": "Hi"}],
            "hyperparameters": {"temperature": -0.5},
        },
    )
    assert res_temp.status_code == 422

    # Temperature > 2.0
    res_temp_high = await client.post(
        "/v1/chat/completions",
        json={
            "provider": "gemini",
            "model": "gemini-2.5-flash",
            "messages": [{"role": "user", "content": "Hi"}],
            "hyperparameters": {"temperature": 2.5},
        },
    )
    assert res_temp_high.status_code == 422

    # top_p = 0.0 (must be > 0.0)
    res_top_p = await client.post(
        "/v1/chat/completions",
        json={
            "provider": "gemini",
            "model": "gemini-2.5-flash",
            "messages": [{"role": "user", "content": "Hi"}],
            "hyperparameters": {"top_p": 0.0},
        },
    )
    assert res_top_p.status_code == 422

    # max_output_tokens <= 0
    res_tokens = await client.post(
        "/v1/chat/completions",
        json={
            "provider": "gemini",
            "model": "gemini-2.5-flash",
            "messages": [{"role": "user", "content": "Hi"}],
            "hyperparameters": {"max_output_tokens": 0},
        },
    )
    assert res_tokens.status_code == 422


@pytest.mark.asyncio
async def test_non_streaming_provider_auth_error_status(client_with_mock_gateway, test_gateway):
    """Verifies non-streaming auth errors map to HTTP 401."""
    mock_gemini = test_gateway.get_provider("gemini")
    mock_gemini.fail_with_exception = ProviderAuthError("Unauthorized API key AIzaSyTestKey1234567890123456789012")

    payload = {
        "provider": "gemini",
        "model": "gemini-2.5-flash",
        "messages": [{"role": "user", "content": "Auth test"}],
        "stream": False,
    }

    response = await client_with_mock_gateway.post("/v1/chat/completions", json=payload)
    assert response.status_code == 401
    data = response.json()
    assert data["error"]["code"] == 401
    # Check secret redaction
    assert "AIzaSyTestKey1234567890123456789012" not in data["error"]["message"]
    assert "[REDACTED_GEMINI_KEY]" in data["error"]["message"]


@pytest.mark.asyncio
async def test_non_streaming_provider_rate_limit_status(client_with_mock_gateway, test_gateway):
    """Verifies non-streaming rate limit errors map to HTTP 429."""
    mock_openai = test_gateway.get_provider("openai")
    mock_openai.fail_with_exception = ProviderRateLimitError("Quota exceeded.")

    payload = {
        "provider": "openai",
        "model": "gpt-4o-mini",
        "messages": [{"role": "user", "content": "Rate test"}],
        "stream": False,
    }

    response = await client_with_mock_gateway.post("/v1/chat/completions", json=payload)
    assert response.status_code == 429
    assert response.json()["error"]["code"] == 429


@pytest.mark.asyncio
async def test_non_streaming_provider_timeout_status(client_with_mock_gateway, test_gateway):
    """Verifies upstream timeouts map to HTTP 504."""
    mock_gemini = test_gateway.get_provider("gemini")
    mock_gemini.fail_with_exception = ProviderTimeoutError("Gateway timed out.")

    payload = {
        "provider": "gemini",
        "model": "gemini-2.5-flash",
        "messages": [{"role": "user", "content": "Timeout test"}],
        "stream": False,
    }

    response = await client_with_mock_gateway.post("/v1/chat/completions", json=payload)
    assert response.status_code == 504
    assert response.json()["error"]["code"] == 504


@pytest.mark.asyncio
async def test_non_streaming_openai_chat_success(client_with_mock_gateway):
    """Verifies that non-streaming OpenAI chat succeeds with 200 and expected payload."""
    payload = {
        "provider": "openai",
        "model": "gpt-4o-mini",
        "messages": [
            {"role": "user", "content": "Hello OpenAI"},
        ],
        "stream": False,
    }

    response = await client_with_mock_gateway.post("/v1/chat/completions", json=payload)
    assert response.status_code == 200
    data = response.json()
    assert data["provider"] == "openai"
    assert data["model"] == "gpt-4o-mini"
    assert data["content"] == "Mock OpenAI response."


@pytest.mark.asyncio
async def test_streaming_client_cancellation(client_with_mock_gateway):
    """Verifies that client can close/cancel an ongoing stream gracefully."""
    payload = {
        "provider": "gemini",
        "model": "gemini-2.5-flash",
        "messages": [{"role": "user", "content": "Cancel stream early"}],
        "stream": True,
    }

    async with client_with_mock_gateway.stream("POST", "/v1/chat/completions", json=payload) as response:
        assert response.status_code == 200
        # Read only the first chunk and disconnect early
        chunk_count = 0
        async for line in response.aiter_lines():
            if line.startswith("data:"):
                chunk_count += 1
                break
        assert chunk_count == 1
    # Client stream context exited cleanly without server exception

