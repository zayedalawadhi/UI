"""Abstract base provider adapter and normalized error hierarchy."""

import abc
import re
from typing import AsyncIterator, List, Union

from ..schemas.chat import ChatRequest, ChatResponse
from ..schemas.events import DoneEvent, TextDeltaEvent, UsageEvent


class ProviderError(Exception):
    """Base exception for all normalized provider failures."""
    def __init__(self, message: str, status_code: int = 500):
        super().__init__(sanitize_error_message(message))
        self.message = sanitize_error_message(message)
        self.status_code = status_code


class ProviderAuthError(ProviderError):
    """Authentication or authorization failure with upstream provider."""
    def __init__(self, message: str = "Provider authentication failed."):
        super().__init__(message, status_code=401)


class ProviderRateLimitError(ProviderError):
    """Rate limit or quota exhaustion with upstream provider."""
    def __init__(self, message: str = "Provider rate limit or quota exceeded."):
        super().__init__(message, status_code=429)


class ProviderTimeoutError(ProviderError):
    """Upstream request timeout."""
    def __init__(self, message: str = "Upstream provider request timed out."):
        super().__init__(message, status_code=504)


class ProviderConfigError(ProviderError):
    """Provider configuration error, such as missing API key."""
    def __init__(self, message: str = "Provider configuration is incomplete or missing."):
        super().__init__(message, status_code=400)


def sanitize_error_message(message: str) -> str:
    """Redacts potential API keys, tokens, or credential signatures from error strings."""
    if not message:
        return ""
    # Redact common key patterns (e.g. AIza..., sk-..., Bearer ...)
    redacted = re.sub(r"AIza[0-9A-Za-z-_]{20,}", "[REDACTED_GEMINI_KEY]", message)
    redacted = re.sub(r"sk-[a-zA-Z0-9_-]{20,}", "[REDACTED_OPENAI_KEY]", redacted)
    redacted = re.sub(r"Bearer\s+[a-zA-Z0-9_\-\.]{20,}", "Bearer [REDACTED_TOKEN]", redacted)
    return redacted


class BaseLlmProvider(abc.ABC):
    """Abstract interface that all upstream provider adapters must implement."""

    @property
    @abc.abstractmethod
    def provider_id(self) -> str:
        """Unique provider identifier (e.g. 'gemini', 'openai')."""
        pass

    @property
    @abc.abstractmethod
    def supported_models(self) -> List[str]:
        """List of supported model identifiers."""
        pass

    @abc.abstractmethod
    async def generate_non_streaming(self, request: ChatRequest) -> ChatResponse:
        """Executes a non-streaming generation request against the upstream provider."""
        pass

    @abc.abstractmethod
    async def generate_streaming(
        self, request: ChatRequest
    ) -> AsyncIterator[Union[TextDeltaEvent, UsageEvent, DoneEvent]]:
        """Executes a streaming generation request, yielding incremental events."""
        pass
