"""Pytest configuration, fixtures, and mock provider doubles."""

import asyncio
from typing import AsyncIterator, List, Optional, Union
import pytest
import pytest_asyncio
from httpx import ASGITransport, AsyncClient

from app.main import app, get_gateway_service
from app.providers.base import BaseLlmProvider
from app.schemas.chat import ChatMessage, ChatRequest, ChatResponse, Hyperparameters, Role, UsageInfo
from app.schemas.events import DoneEvent, TextDeltaEvent, UsageEvent
from app.services.gateway_service import GatewayService


class MockProvider(BaseLlmProvider):
    """Test double implementing BaseLlmProvider for isolated integration testing."""

    def __init__(
        self,
        provider_id: str = "mock_provider",
        supported_models: Optional[List[str]] = None,
        canned_response: str = "Hello from mock provider!",
        canned_usage: Optional[UsageInfo] = None,
        fail_with_exception: Optional[Exception] = None,
    ):
        self._provider_id = provider_id
        self._supported_models = supported_models or ["mock-model-1"]
        self.canned_response = canned_response
        self.canned_usage = canned_usage or UsageInfo(
            prompt_tokens=10,
            completion_tokens=20,
            total_tokens=30,
            cached_tokens=0,
            reasoning_tokens=0,
        )
        self.fail_with_exception = fail_with_exception
        self.recorded_requests: List[ChatRequest] = []

    @property
    def provider_id(self) -> str:
        return self._provider_id

    @property
    def supported_models(self) -> List[str]:
        return self._supported_models

    async def generate_non_streaming(self, request: ChatRequest) -> ChatResponse:
        self.recorded_requests.append(request)
        if self.fail_with_exception:
            raise self.fail_with_exception

        return ChatResponse(
            provider=self.provider_id,
            model=request.model,
            content=self.canned_response,
            finish_reason="stop",
            usage=self.canned_usage,
        )

    async def generate_streaming(
        self, request: ChatRequest
    ) -> AsyncIterator[Union[TextDeltaEvent, UsageEvent, DoneEvent]]:
        self.recorded_requests.append(request)
        if self.fail_with_exception:
            raise self.fail_with_exception

        # Stream words as text deltas
        for word in self.canned_response.split():
            yield TextDeltaEvent(text=f"{word} ")
            await asyncio.sleep(0.001)

        # Emit usage event if available
        if self.canned_usage:
            yield UsageEvent(
                prompt_tokens=self.canned_usage.prompt_tokens,
                completion_tokens=self.canned_usage.completion_tokens,
                total_tokens=self.canned_usage.total_tokens,
                cached_tokens=self.canned_usage.cached_tokens,
                reasoning_tokens=self.canned_usage.reasoning_tokens,
            )

        yield DoneEvent(finish_reason="stop")


@pytest_asyncio.fixture
async def client():
    """Async HTTP test client bound to FastAPI application."""
    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://testserver") as ac:
        yield ac


@pytest.fixture
def mock_gemini():
    return MockProvider(
        provider_id="gemini",
        supported_models=["gemini-2.5-flash", "gemini-2.5-pro"],
        canned_response="Mock Gemini response.",
    )


@pytest.fixture
def mock_openai():
    return MockProvider(
        provider_id="openai",
        supported_models=["gpt-4o-mini", "gpt-4o"],
        canned_response="Mock OpenAI response.",
    )


@pytest.fixture
def test_gateway(mock_gemini, mock_openai):
    """Gateway service populated with controllable mock providers."""
    gw = GatewayService(
        providers={
            "gemini": mock_gemini,
            "openai": mock_openai,
        }
    )
    return gw


@pytest_asyncio.fixture
async def client_with_mock_gateway(test_gateway):
    """HTTP client with dependency override injecting the test gateway."""
    app.dependency_overrides[get_gateway_service] = lambda: test_gateway
    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://testserver") as ac:
        yield ac
    app.dependency_overrides.clear()
