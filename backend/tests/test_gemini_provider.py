"""Unit tests for the Google Gemini provider adapter using controlled test doubles."""

from types import SimpleNamespace
from typing import Any, Optional
from unittest.mock import AsyncMock, MagicMock
import pytest

from app.providers.base import (
    ProviderAuthError,
    ProviderConfigError,
    ProviderError,
    ProviderRateLimitError,
    ProviderTimeoutError,
)
from app.providers.gemini_provider import GeminiProvider
from app.schemas.chat import ChatMessage, ChatRequest, Hyperparameters, Role, UsageInfo
from app.schemas.events import DoneEvent, TextDeltaEvent, UsageEvent
from google.genai.errors import APIError


def build_fake_gemini_response(text: str = "Test response", meta: Optional[Any] = None):
    return SimpleNamespace(
        text=text,
        usage_metadata=meta,
    )


def build_fake_usage_metadata(
    prompt: int = 15,
    candidates: int = 30,
    total: int = 45,
    cached: int = 0,
    thoughts: int = 0,
):
    return SimpleNamespace(
        prompt_token_count=prompt,
        candidates_token_count=candidates,
        total_token_count=total,
        cached_content_token_count=cached,
        thoughts_token_count=thoughts,
    )


@pytest.fixture
def mock_sdk_client():
    """Mock Google GenAI SDK client."""
    client = MagicMock()
    client.aio = MagicMock()
    client.aio.models = MagicMock()
    return client


@pytest.mark.asyncio
async def test_gemini_missing_api_key_raises_config_error(monkeypatch):
    """Verifies that GeminiProvider raises ProviderConfigError when key is absent."""
    monkeypatch.setenv("GEMINI_API_KEY", "")
    provider = GeminiProvider(client=None, api_key=None)
    req = ChatRequest(
        provider="gemini",
        model="gemini-2.5-flash",
        messages=[ChatMessage(role=Role.USER, content="Hello")],
    )
    with pytest.raises(ProviderConfigError) as exc_info:
        await provider.generate_non_streaming(req)
    assert "Gemini API key is missing" in str(exc_info.value)


@pytest.mark.asyncio
async def test_gemini_message_mapping(mock_sdk_client):
    """Verifies that system, user, and assistant messages map correctly to Gemini structures."""
    provider = GeminiProvider(client=mock_sdk_client, api_key="AIzaSyTestKey1234567890123456789012")

    mock_sdk_client.aio.models.generate_content = AsyncMock(
        return_value=build_fake_gemini_response("Mapped response")
    )

    req = ChatRequest(
        provider="gemini",
        model="gemini-2.5-flash",
        messages=[
            ChatMessage(role=Role.SYSTEM, content="You are a system tester."),
            ChatMessage(role=Role.USER, content="Question 1"),
            ChatMessage(role=Role.ASSISTANT, content="Answer 1"),
            ChatMessage(role=Role.USER, content="Question 2"),
        ],
        hyperparameters=Hyperparameters(temperature=0.5, top_p=0.9, max_output_tokens=500),
    )

    response = await provider.generate_non_streaming(req)
    assert response.content == "Mapped response"
    assert response.provider == "gemini"
    assert response.model == "gemini-2.5-flash"

    # Inspect call arguments to SDK
    call_kwargs = mock_sdk_client.aio.models.generate_content.call_args.kwargs
    assert call_kwargs["model"] == "gemini-2.5-flash"
    contents = call_kwargs["contents"]
    assert len(contents) == 3  # system instruction is separated into config
    assert contents[0].role == "user"
    assert contents[0].parts[0].text == "Question 1"
    assert contents[1].role == "model"
    assert contents[1].parts[0].text == "Answer 1"
    assert contents[2].role == "user"
    assert contents[2].parts[0].text == "Question 2"

    config = call_kwargs["config"]
    assert config.system_instruction == "You are a system tester."
    assert config.temperature == 0.5
    assert config.top_p == 0.9
    assert config.max_output_tokens == 500


@pytest.mark.asyncio
async def test_gemini_streaming_event_order_and_usage(mock_sdk_client):
    """Verifies streaming event ordering: text_delta chunks -> usage -> done."""
    provider = GeminiProvider(client=mock_sdk_client, api_key="AIzaSyTestKey1234567890123456789012")

    async def mock_stream_gen():
        yield SimpleNamespace(text="First ", usage_metadata=None)
        yield SimpleNamespace(text="second ", usage_metadata=None)
        yield SimpleNamespace(
            text="chunk.",
            usage_metadata=build_fake_usage_metadata(prompt=12, candidates=24, total=36, cached=0, thoughts=4),
        )

    mock_sdk_client.aio.models.generate_content_stream = AsyncMock(return_value=mock_stream_gen())

    req = ChatRequest(
        provider="gemini",
        model="gemini-2.5-flash",
        messages=[ChatMessage(role=Role.USER, content="Stream test")],
        stream=True,
    )

    events = [event async for event in provider.generate_streaming(req)]

    # Expected events: 3 text_deltas, 1 usage, 1 done
    assert len(events) == 5
    assert isinstance(events[0], TextDeltaEvent)
    assert events[0].text == "First "
    assert isinstance(events[1], TextDeltaEvent)
    assert events[1].text == "second "
    assert isinstance(events[2], TextDeltaEvent)
    assert events[2].text == "chunk."

    assert isinstance(events[3], UsageEvent)
    assert events[3].prompt_tokens == 12
    assert events[3].completion_tokens == 24
    assert events[3].total_tokens == 36
    assert events[3].reasoning_tokens == 4

    assert isinstance(events[4], DoneEvent)
    assert events[4].finish_reason == "stop"


@pytest.mark.asyncio
async def test_gemini_usage_zero_preservation(mock_sdk_client):
    """Verifies that an explicitly zero token count is preserved and not coerced to None."""
    provider = GeminiProvider(client=mock_sdk_client, api_key="AIzaSyTestKey1234567890123456789012")

    zero_meta = build_fake_usage_metadata(prompt=0, candidates=0, total=0, cached=0, thoughts=0)
    mock_sdk_client.aio.models.generate_content = AsyncMock(
        return_value=build_fake_gemini_response("Zero count", meta=zero_meta)
    )

    req = ChatRequest(
        provider="gemini",
        model="gemini-2.5-flash",
        messages=[ChatMessage(role=Role.USER, content="Zero test")],
    )

    res = await provider.generate_non_streaming(req)
    assert res.usage is not None
    assert res.usage.prompt_tokens == 0
    assert res.usage.completion_tokens == 0
    assert res.usage.total_tokens == 0


@pytest.mark.asyncio
async def test_gemini_usage_absent(mock_sdk_client):
    """Verifies that absent usage returns None rather than inventing default zeros."""
    provider = GeminiProvider(client=mock_sdk_client, api_key="AIzaSyTestKey1234567890123456789012")

    mock_sdk_client.aio.models.generate_content = AsyncMock(
        return_value=build_fake_gemini_response("No usage", meta=None)
    )

    req = ChatRequest(
        provider="gemini",
        model="gemini-2.5-flash",
        messages=[ChatMessage(role=Role.USER, content="Absent usage test")],
    )

    res = await provider.generate_non_streaming(req)
    assert res.usage is None



@pytest.mark.asyncio
async def test_gemini_error_status_mapping_and_redaction(mock_sdk_client):
    """Verifies that APIError codes 401, 429, 504 are mapped to appropriate exceptions and redact secrets."""
    provider = GeminiProvider(client=mock_sdk_client, api_key="AIzaSyTestSecretKeyToScrub1234567890")

    # 401 Auth Error with exposed secret in error message
    err_401 = APIError(401, "Invalid API key AIzaSyTestSecretKeyToScrub1234567890 provided.")
    mock_sdk_client.aio.models.generate_content = AsyncMock(side_effect=err_401)

    req = ChatRequest(
        provider="gemini",
        model="gemini-2.5-flash",
        messages=[ChatMessage(role=Role.USER, content="Auth error test")],
    )

    with pytest.raises(ProviderAuthError) as exc_info:
        await provider.generate_non_streaming(req)
    assert exc_info.value.status_code == 401
    assert "AIzaSyTestSecretKeyToScrub1234567890" not in str(exc_info.value)
    assert "[REDACTED_GEMINI_KEY]" in str(exc_info.value)

    # 429 Rate limit
    err_429 = APIError(429, "Resource has been exhausted (e.g. check quota).")
    mock_sdk_client.aio.models.generate_content = AsyncMock(side_effect=err_429)
    with pytest.raises(ProviderRateLimitError) as exc_info_429:
        await provider.generate_non_streaming(req)
    assert exc_info_429.value.status_code == 429
