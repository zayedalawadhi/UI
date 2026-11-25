"""OpenAI provider adapter implementing the BaseLlmProvider interface."""

import asyncio
import base64
from typing import Any, AsyncIterator, List, Optional, Union

import openai
from openai import AsyncOpenAI
from openai import (
    APIConnectionError,
    APIStatusError,
    APITimeoutError,
    AuthenticationError,
    RateLimitError,
)

from ..config import settings
from ..schemas.chat import ChatMessage, ChatRequest, ChatResponse, UsageInfo
from ..schemas.events import DoneEvent, TextDeltaEvent, UsageEvent
from .base import (
    BaseLlmProvider,
    ProviderAuthError,
    ProviderConfigError,
    ProviderError,
    ProviderRateLimitError,
    ProviderTimeoutError,
    sanitize_error_message,
)


class OpenAiProvider(BaseLlmProvider):
    """Adapter for OpenAI using the official openai SDK."""

    SUPPORTED_MODELS = [
        "gpt-4o",
        "gpt-4o-mini",
        "gpt-4-turbo",
        "o1",
        "o1-mini",
        "o3-mini",
    ]

    def __init__(self, client: Optional[AsyncOpenAI] = None, api_key: Optional[str] = None):
        """Initializes the OpenAI provider with an optional injected client for testing."""
        self._client = client
        self._api_key = api_key

    @property
    def provider_id(self) -> str:
        return "openai"

    @property
    def supported_models(self) -> List[str]:
        return list(self.SUPPORTED_MODELS)

    def _get_client(self) -> AsyncOpenAI:
        """Retrieves or creates the AsyncOpenAI SDK client."""
        if self._client is not None:
            return self._client

        key = self._api_key or settings.get_openai_key()
        if not key:
            raise ProviderConfigError(
                "OpenAI API key is missing. Set OPENAI_API_KEY in the environment or .env file."
            )
        self._client = AsyncOpenAI(api_key=key, timeout=settings.upstream_timeout_seconds)
        return self._client

    def _build_openai_messages(self, messages: List[ChatMessage]) -> List[dict[str, Any]]:
        """Translates unified ChatMessage list to OpenAI wire format with multimodal attachment support."""
        from ..services.file_storage_service import default_file_storage

        wire_messages: List[dict[str, Any]] = []

        for msg in messages:
            if not msg.attachments:
                wire_messages.append({"role": msg.role.value, "content": msg.content})
            else:
                content_parts: List[dict[str, Any]] = []
                if msg.content and msg.content.strip():
                    content_parts.append({"type": "text", "text": msg.content.strip()})

                for att in msg.attachments:
                    file_bytes, meta = default_file_storage.get_file(att.file_id)
                    mime_type = meta.get("mime_type") or att.mime_type or "application/octet-stream"

                    if mime_type.startswith("image/"):
                        b64 = base64.b64encode(file_bytes).decode("ascii")
                        content_parts.append({
                            "type": "image_url",
                            "image_url": {"url": f"data:{mime_type};base64,{b64}"},
                        })
                    elif mime_type.startswith("text/") or mime_type in ("application/json", "text/csv"):
                        text_str = file_bytes.decode("utf-8", errors="replace")
                        content_parts.append({
                            "type": "text",
                            "text": f"Attachment [{att.filename}]:\n```\n{text_str}\n```",
                        })
                    elif mime_type == "application/pdf":
                        raise ProviderError(
                            f"Direct PDF binary input is not supported by standard OpenAI chat completions models for '{att.filename}'. Please use Google Gemini or convert PDF pages to images.",
                            status_code=400,
                        )
                    else:
                        raise ProviderError(
                            f"OpenAI adapter does not support '{mime_type}' attachments for '{att.filename}'.",
                            status_code=400,
                        )

                wire_messages.append({"role": msg.role.value, "content": content_parts})

        return wire_messages

    def _build_params(self, request: ChatRequest, stream: bool = False) -> dict[str, Any]:
        """Builds kwargs for chat.completions.create."""
        params: dict[str, Any] = {
            "model": request.model,
            "messages": self._build_openai_messages(request.messages),
            "stream": stream,
        }

        if stream:
            params["stream_options"] = {"include_usage": True}

        if request.hyperparameters is not None:
            hp = request.hyperparameters
            if hp.temperature is not None:
                params["temperature"] = hp.temperature
            if hp.top_p is not None:
                params["top_p"] = hp.top_p
            if hp.max_output_tokens is not None:
                # Modern OpenAI models accept max_completion_tokens
                params["max_completion_tokens"] = hp.max_output_tokens

        return params

    def _extract_usage(self, raw_usage: Optional[Any]) -> Optional[UsageInfo]:
        """Safely extracts UsageInfo from OpenAI completion usage."""
        if raw_usage is None:
            return None

        prompt_tokens = getattr(raw_usage, "prompt_tokens", None)
        completion_tokens = getattr(raw_usage, "completion_tokens", None)
        total_tokens = getattr(raw_usage, "total_tokens", None)

        cached_tokens: Optional[int] = None
        prompt_details = getattr(raw_usage, "prompt_tokens_details", None)
        if prompt_details is not None:
            cached_tokens = getattr(prompt_details, "cached_tokens", None)

        reasoning_tokens: Optional[int] = None
        completion_details = getattr(raw_usage, "completion_tokens_details", None)
        if completion_details is not None:
            reasoning_tokens = getattr(completion_details, "reasoning_tokens", None)

        if prompt_tokens is None and completion_tokens is None and total_tokens is None:
            return None

        return UsageInfo(
            prompt_tokens=prompt_tokens,
            completion_tokens=completion_tokens,
            total_tokens=total_tokens,
            cached_tokens=cached_tokens,
            reasoning_tokens=reasoning_tokens,
        )

    def _handle_openai_error(self, e: Exception) -> ProviderError:
        """Translates raw OpenAI SDK exceptions into sanitized, typed ProviderError instances."""
        if isinstance(e, ProviderError):
            return e

        msg = sanitize_error_message(str(e))
        if isinstance(e, AuthenticationError):
            return ProviderAuthError(f"OpenAI authentication failed: {msg}")
        if isinstance(e, RateLimitError):
            return ProviderRateLimitError(f"OpenAI rate limit or quota exceeded: {msg}")
        if isinstance(e, APITimeoutError):
            return ProviderTimeoutError(f"OpenAI request timed out: {msg}")
        if isinstance(e, APIStatusError):
            return ProviderError(f"OpenAI API error ({e.status_code}): {msg}", status_code=e.status_code)
        if isinstance(e, (asyncio.TimeoutError, TimeoutError)):
            return ProviderTimeoutError(f"OpenAI request timed out: {msg}")
        if isinstance(e, APIConnectionError):
            return ProviderError(f"OpenAI network connection failed: {msg}", status_code=502)

        return ProviderError(f"Unexpected error communicating with OpenAI: {msg}", status_code=500)

    async def generate_non_streaming(self, request: ChatRequest) -> ChatResponse:
        """Executes non-streaming completion using the official openai SDK."""
        client = self._get_client()
        params = self._build_params(request, stream=False)

        try:
            response = await asyncio.wait_for(
                client.chat.completions.create(**params),
                timeout=settings.upstream_timeout_seconds,
            )
            choice = response.choices[0] if response.choices else None
            content = choice.message.content or "" if choice and choice.message else ""
            finish_reason = getattr(choice, "finish_reason", "stop") if choice else "stop"
            usage = self._extract_usage(getattr(response, "usage", None))

            return ChatResponse(
                provider=self.provider_id,
                model=request.model,
                content=content,
                finish_reason=finish_reason,
                usage=usage,
            )
        except Exception as e:
            raise self._handle_openai_error(e) from e

    async def generate_streaming(
        self, request: ChatRequest
    ) -> AsyncIterator[Union[TextDeltaEvent, UsageEvent, DoneEvent]]:
        """Streams completion tokens using the official openai SDK."""
        client = self._get_client()
        params = self._build_params(request, stream=True)
        last_usage_event: Optional[UsageEvent] = None
        finish_reason = "stop"

        try:
            stream = await asyncio.wait_for(
                client.chat.completions.create(**params),
                timeout=settings.upstream_timeout_seconds,
            )

            async for chunk in stream:
                # 1. Choices and text deltas
                if chunk.choices:
                    choice = chunk.choices[0]
                    if getattr(choice, "finish_reason", None):
                        finish_reason = choice.finish_reason
                    delta = getattr(choice, "delta", None)
                    if delta and delta.content:
                        yield TextDeltaEvent(text=delta.content)

                # 2. Extract usage from final chunk if present
                raw_usage = getattr(chunk, "usage", None)
                if raw_usage is not None:
                    usage_info = self._extract_usage(raw_usage)
                    if usage_info is not None:
                        last_usage_event = UsageEvent(
                            prompt_tokens=usage_info.prompt_tokens,
                            completion_tokens=usage_info.completion_tokens,
                            total_tokens=usage_info.total_tokens,
                            cached_tokens=usage_info.cached_tokens,
                            reasoning_tokens=usage_info.reasoning_tokens,
                        )

            # Emit final authoritative usage if reported
            if last_usage_event is not None:
                yield last_usage_event

            # Terminal done event
            yield DoneEvent(finish_reason=finish_reason or "stop")

        except Exception as e:
            raise self._handle_openai_error(e) from e
