"""Unit tests for the OpenAI provider adapter using controlled test doubles."""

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
from app.providers.openai_provider import OpenAiProvider
from app.schemas.chat import ChatMessage, ChatRequest, Hyperparameters, Role, UsageInfo
from app.schemas.events import DoneEvent, TextDeltaEvent, UsageEvent
from openai import APITimeoutError, AuthenticationError, RateLimitError


def build_fake_openai_response(
    content: str = "Test OpenAI response",
    finish_reason: str = "stop",
    usage: Optional[Any] = None,
):
    choice = SimpleNamespace(
        finish_reason=finish_reason,
        message=SimpleNamespace(content=content),
    )
    return SimpleNamespace(choices=[choice], usage=usage)


def build_fake_openai_usage(
    prompt: int = 20,
    completion: int = 40,
    total: int = 60,
    cached: int = 0,
    reasoning: int = 0,
):
    return SimpleNamespace(
        prompt_tokens=prompt,
        completion_tokens=completion,
        total_tokens=total,
        prompt_tokens_details=SimpleNamespace(cached_tokens=cached),
        completion_tokens_details=SimpleNamespace(reasoning_tokens=reasoning),
    )


@pytest.fixture
def mock_openai_client():
    """Mock AsyncOpenAI client."""
    client = MagicMock()
    client.chat = MagicMock()
    client.chat.completions = MagicMock()
    return client


@pytest.mark.asyncio
async def test_openai_missing_api_key_raises_config_error(monkeypatch):
    """Verifies that OpenAiProvider raises ProviderConfigError when key is absent."""
    monkeypatch.setenv("OPENAI_API_KEY", "")
    provider = OpenAiProvider(client=None, api_key=None)
    req = ChatRequest(
        provider="openai",
        model="gpt-4o-mini",
        messages=[ChatMessage(role=Role.USER, content="Hello")],
    )
    with pytest.raises(ProviderConfigError) as exc_info:
        await provider.generate_non_streaming(req)
    assert "OpenAI API key is missing" in str(exc_info.value)


@pytest.mark.asyncio
async def test_openai_message_and_param_mapping(mock_openai_client):
    """Verifies that messages and generation hyperparameters map accurately to OpenAI parameters."""
    provider = OpenAiProvider(client=mock_openai_client, api_key="sk-test-mock-key-1234567890123456")

    mock_openai_client.chat.completions.create = AsyncMock(
        return_value=build_fake_openai_response("Mapped response")
    )

    req = ChatRequest(
        provider="openai",
        model="gpt-4o-mini",
        messages=[
            ChatMessage(role=Role.SYSTEM, content="You are a helpful assistant."),
            ChatMessage(role=Role.USER, content="Question"),
            ChatMessage(role=Role.ASSISTANT, content="Answer"),
        ],
        hyperparameters=Hyperparameters(temperature=0.7, top_p=0.95, max_output_tokens=1000),
    )

    res = await provider.generate_non_streaming(req)
    assert res.content == "Mapped response"
    assert res.provider == "openai"
    assert res.model == "gpt-4o-mini"

    call_kwargs = mock_openai_client.chat.completions.create.call_args.kwargs
    assert call_kwargs["model"] == "gpt-4o-mini"
    assert call_kwargs["stream"] is False
    assert call_kwargs["temperature"] == 0.7
    assert call_kwargs["top_p"] == 0.95
    assert call_kwargs["max_completion_tokens"] == 1000

    messages = call_kwargs["messages"]
    assert len(messages) == 3
    assert messages[0] == {"role": "system", "content": "You are a helpful assistant."}
    assert messages[1] == {"role": "user", "content": "Question"}
    assert messages[2] == {"role": "assistant", "content": "Answer"}


@pytest.mark.asyncio
async def test_openai_streaming_event_order_and_usage(mock_openai_client):
    """Verifies streaming event ordering: text_delta chunks -> usage -> done."""
    provider = OpenAiProvider(client=mock_openai_client, api_key="sk-test-mock-key-1234567890123456")

    async def mock_stream_gen():
        # First chunk with delta
        yield SimpleNamespace(
            choices=[SimpleNamespace(delta=SimpleNamespace(content="Hello "), finish_reason=None)],
            usage=None,
        )
        # Second chunk with delta
        yield SimpleNamespace(
            choices=[SimpleNamespace(delta=SimpleNamespace(content="world!"), finish_reason=None)],
            usage=None,
        )
        # Final chunk with finish_reason and usage
        yield SimpleNamespace(
            choices=[SimpleNamespace(delta=SimpleNamespace(content=None), finish_reason="stop")],
            usage=build_fake_openai_usage(prompt=8, completion=16, total=24, cached=2, reasoning=6),
        )

    mock_openai_client.chat.completions.create = AsyncMock(return_value=mock_stream_gen())

    req = ChatRequest(
        provider="openai",
        model="gpt-4o-mini",
        messages=[ChatMessage(role=Role.USER, content="Stream test")],
        stream=True,
    )

    events = [e async for e in provider.generate_streaming(req)]

    # Expected: 2 text deltas, 1 usage, 1 done
    assert len(events) == 4
    assert isinstance(events[0], TextDeltaEvent)
    assert events[0].text == "Hello "
    assert isinstance(events[1], TextDeltaEvent)
    assert events[1].text == "world!"

    assert isinstance(events[2], UsageEvent)
    assert events[2].prompt_tokens == 8
    assert events[2].completion_tokens == 16
    assert events[2].total_tokens == 24
    assert events[2].cached_tokens == 2
    assert events[2].reasoning_tokens == 6

    assert isinstance(events[3], DoneEvent)
    assert events[3].finish_reason == "stop"


@pytest.mark.asyncio
async def test_openai_error_status_mapping_and_redaction(mock_openai_client):
    """Verifies that AuthenticationError, RateLimitError, and APITimeoutError are mapped properly."""
    provider = OpenAiProvider(client=mock_openai_client, api_key="sk-test-secret-key-1234567890123456")

    fake_response = MagicMock()
    fake_response.status_code = 401

    # AuthenticationError
    err_auth = AuthenticationError(
        "Incorrect API key sk-test-secret-key-1234567890123456 provided.",
        response=fake_response,
        body=None,
    )
    mock_openai_client.chat.completions.create = AsyncMock(side_effect=err_auth)

    req = ChatRequest(
        provider="openai",
        model="gpt-4o-mini",
        messages=[ChatMessage(role=Role.USER, content="Auth error")],
    )

    with pytest.raises(ProviderAuthError) as exc_info:
        await provider.generate_non_streaming(req)
    assert exc_info.value.status_code == 401
    assert "sk-test-secret-key-1234567890123456" not in str(exc_info.value)
    assert "[REDACTED_OPENAI_KEY]" in str(exc_info.value)

    # RateLimitError
    fake_response.status_code = 429
    err_rate = RateLimitError("Rate limit reached.", response=fake_response, body=None)
    mock_openai_client.chat.completions.create = AsyncMock(side_effect=err_rate)
    with pytest.raises(ProviderRateLimitError) as exc_rate:
        await provider.generate_non_streaming(req)
    assert exc_rate.value.status_code == 429

    # APITimeoutError
    err_timeout = APITimeoutError(request=MagicMock())
    mock_openai_client.chat.completions.create = AsyncMock(side_effect=err_timeout)
    with pytest.raises(ProviderTimeoutError) as exc_timeout:
        await provider.generate_non_streaming(req)
    assert exc_timeout.value.status_code == 504


@pytest.mark.asyncio
async def test_openai_usage_zero_and_absent(mock_openai_client):
    """Verifies that explicitly zero token usage is preserved and absent usage returns None."""
    provider = OpenAiProvider(client=mock_openai_client, api_key="sk-test-mock-key-1234567890123456")

    # 1. Zero usage
    zero_usage = build_fake_openai_usage(prompt=0, completion=0, total=0, cached=0, reasoning=0)
    mock_openai_client.chat.completions.create = AsyncMock(
        return_value=build_fake_openai_response("Zero content", usage=zero_usage)
    )

    req = ChatRequest(
        provider="openai",
        model="gpt-4o-mini",
        messages=[ChatMessage(role=Role.USER, content="Zero count test")],
    )

    res_zero = await provider.generate_non_streaming(req)
    assert res_zero.usage is not None
    assert res_zero.usage.prompt_tokens == 0
    assert res_zero.usage.completion_tokens == 0
    assert res_zero.usage.total_tokens == 0

    # 2. Absent usage
    mock_openai_client.chat.completions.create = AsyncMock(
        return_value=build_fake_openai_response("No usage content", usage=None)
    )
    res_absent = await provider.generate_non_streaming(req)
    assert res_absent.usage is None

