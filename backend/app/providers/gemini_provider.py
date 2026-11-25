"""Google Gemini provider adapter implementing the BaseLlmProvider interface."""

import asyncio
from typing import Any, AsyncIterator, List, Optional, Union

from google import genai
from google.genai import types
from google.genai.errors import APIError

from ..config import settings
from ..schemas.chat import ChatMessage, ChatRequest, ChatResponse, Role, UsageInfo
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


class GeminiProvider(BaseLlmProvider):
    """Adapter for Google Gemini using the official google-genai SDK."""

    SUPPORTED_MODELS = [
        "gemini-2.5-flash",
        "gemini-2.5-pro",
        "gemini-2.0-flash",
        "gemini-1.5-flash",
        "gemini-1.5-pro",
    ]

    def __init__(self, client: Optional[genai.Client] = None, api_key: Optional[str] = None):
        """Initializes the Gemini provider with an optional injected client for testing."""
        self._client = client
        self._api_key = api_key

    @property
    def provider_id(self) -> str:
        return "gemini"

    @property
    def supported_models(self) -> List[str]:
        return list(self.SUPPORTED_MODELS)

    def _get_client(self) -> genai.Client:
        """Retrieves or creates the Gemini SDK client."""
        if self._client is not None:
            return self._client

        key = self._api_key or settings.get_gemini_key()
        if not key:
            raise ProviderConfigError(
                "Google Gemini API key is missing. Set GEMINI_API_KEY in the environment or .env file."
            )
        self._client = genai.Client(api_key=key)
        return self._client

    def _build_contents_and_config(
        self, request: ChatRequest
    ) -> tuple[List[types.Content], types.GenerateContentConfig]:
        """Translates unified ChatRequest into Gemini contents and GenerateContentConfig."""
        from ..services.file_storage_service import default_file_storage

        system_prompts: List[str] = []
        contents: List[types.Content] = []

        for msg in request.messages:
            if msg.role == Role.SYSTEM:
                if msg.attachments:
                    raise ProviderError("System instructions cannot contain file attachments.", status_code=400)
                if msg.content:
                    system_prompts.append(msg.content)
            else:
                parts: List[types.Part] = []
                if msg.content and msg.content.strip():
                    parts.append(types.Part.from_text(text=msg.content.strip()))

                for att in msg.attachments:
                    file_bytes, meta = default_file_storage.get_file(att.file_id)
                    mime_type = meta.get("mime_type") or att.mime_type or "application/octet-stream"

                    # Gemini natively supports images and PDF/text documents via Part.from_bytes
                    if (
                        mime_type.startswith("image/")
                        or mime_type in ("application/pdf", "text/plain", "text/markdown", "text/csv", "application/json")
                    ):
                        parts.append(types.Part.from_bytes(data=file_bytes, mime_type=mime_type))
                    else:
                        raise ProviderError(
                            f"Google Gemini adapter does not support '{mime_type}' attachments for '{att.filename}'.",
                            status_code=400,
                        )

                if parts:
                    role_str = "user" if msg.role == Role.USER else "model"
                    contents.append(types.Content(role=role_str, parts=parts))

        if not contents:
            raise ProviderError("At least one user or assistant message is required for generation.", status_code=400)

        # Build GenerateContentConfig
        config_kwargs = {}
        if system_prompts:
            config_kwargs["system_instruction"] = "\n\n".join(system_prompts)

        if request.hyperparameters is not None:
            hp = request.hyperparameters
            if hp.temperature is not None:
                config_kwargs["temperature"] = hp.temperature
            if hp.top_p is not None:
                config_kwargs["top_p"] = hp.top_p
            if hp.max_output_tokens is not None:
                config_kwargs["max_output_tokens"] = hp.max_output_tokens

        config = types.GenerateContentConfig(**config_kwargs)
        return contents, config

    def _extract_usage(self, meta: Optional[Any]) -> Optional[UsageInfo]:
        """Safely extracts UsageInfo from Gemini usage_metadata."""
        if meta is None:
            return None

        prompt_tokens = getattr(meta, "prompt_token_count", None)
        completion_tokens = getattr(meta, "candidates_token_count", None)
        total_tokens = getattr(meta, "total_token_count", None)
        cached_tokens = getattr(meta, "cached_content_token_count", None)
        reasoning_tokens = getattr(meta, "thoughts_token_count", None)

        if prompt_tokens is None and completion_tokens is None and total_tokens is None:
            return None

        return UsageInfo(
            prompt_tokens=prompt_tokens,
            completion_tokens=completion_tokens,
            total_tokens=total_tokens,
            cached_tokens=cached_tokens,
            reasoning_tokens=reasoning_tokens,
        )

    def _handle_gemini_error(self, e: Exception) -> ProviderError:
        """Translates raw SDK exceptions into sanitized, typed ProviderError instances."""
        if isinstance(e, ProviderError):
            return e

        msg = sanitize_error_message(str(e))
        if isinstance(e, APIError):
            code = getattr(e, "code", 500)
            if code in (401, 403):
                return ProviderAuthError(f"Gemini authentication failed: {msg}")
            if code == 429:
                return ProviderRateLimitError(f"Gemini rate limit or quota exceeded: {msg}")
            if code == 504:
                return ProviderTimeoutError(f"Gemini gateway timed out: {msg}")
            return ProviderError(f"Gemini API error ({code}): {msg}", status_code=code)

        if isinstance(e, (asyncio.TimeoutError, TimeoutError)):
            return ProviderTimeoutError(f"Gemini request timed out: {msg}")

        return ProviderError(f"Unexpected error communicating with Gemini: {msg}", status_code=500)

    async def generate_non_streaming(self, request: ChatRequest) -> ChatResponse:
        """Executes non-streaming completion using the official google-genai SDK."""
        client = self._get_client()
        contents, config = self._build_contents_and_config(request)

        try:
            response = await asyncio.wait_for(
                client.aio.models.generate_content(
                    model=request.model,
                    contents=contents,
                    config=config,
                ),
                timeout=settings.upstream_timeout_seconds,
            )
            generated_text = response.text or ""
            usage = self._extract_usage(getattr(response, "usage_metadata", None))

            return ChatResponse(
                provider=self.provider_id,
                model=request.model,
                content=generated_text,
                finish_reason="stop",
                usage=usage,
            )
        except Exception as e:
            raise self._handle_gemini_error(e) from e

    async def generate_streaming(
        self, request: ChatRequest
    ) -> AsyncIterator[Union[TextDeltaEvent, UsageEvent, DoneEvent]]:
        """Streams completion tokens using the official google-genai SDK."""
        client = self._get_client()
        contents, config = self._build_contents_and_config(request)
        last_usage_event: Optional[UsageEvent] = None

        try:
            stream_gen = await asyncio.wait_for(
                client.aio.models.generate_content_stream(
                    model=request.model,
                    contents=contents,
                    config=config,
                ),
                timeout=settings.upstream_timeout_seconds,
            )

            async for chunk in stream_gen:
                # 1. Emit text delta if non-empty
                text = getattr(chunk, "text", None)
                if text:
                    yield TextDeltaEvent(text=text)

                # 2. Extract usage metadata if present on chunk
                meta = getattr(chunk, "usage_metadata", None)
                if meta is not None:
                    usage_info = self._extract_usage(meta)
                    if usage_info is not None:
                        last_usage_event = UsageEvent(
                            prompt_tokens=usage_info.prompt_tokens,
                            completion_tokens=usage_info.completion_tokens,
                            total_tokens=usage_info.total_tokens,
                            cached_tokens=usage_info.cached_tokens,
                            reasoning_tokens=usage_info.reasoning_tokens,
                        )

            # Emit final authoritative usage if available
            if last_usage_event is not None:
                yield last_usage_event

            # Terminal done event
            yield DoneEvent(finish_reason="stop")

        except Exception as e:
            raise self._handle_gemini_error(e) from e
