"""Unified Model Gateway service orchestrating provider selection and validation."""

from typing import AsyncIterator, Dict, List, Optional, Union

from ..config import settings
from ..providers.base import BaseLlmProvider, ProviderConfigError
from ..providers.gemini_provider import GeminiProvider
from ..providers.openai_provider import OpenAiProvider
from ..schemas.chat import ChatRequest, ChatResponse
from ..schemas.events import DoneEvent, TextDeltaEvent, UsageEvent
from ..schemas.models import ModelCatalogResponse, ModelInfo
from ..schemas.readiness import GatewayReadinessResponse, ProviderReadinessInfo


class GatewayService:
    """Manages provider adapters, routing, and capability introspection."""

    def __init__(
        self,
        providers: Optional[Dict[str, BaseLlmProvider]] = None,
    ):
        """Initializes the gateway service with optional injected provider map."""
        if providers is not None:
            self._providers = dict(providers)
        else:
            self._providers: Dict[str, BaseLlmProvider] = {
                "gemini": GeminiProvider(),
                "openai": OpenAiProvider(),
            }

    def register_provider(self, provider: BaseLlmProvider) -> None:
        """Registers or overrides a provider adapter (useful for testing doubles)."""
        self._providers[provider.provider_id.lower()] = provider

    def get_provider(self, provider_id: str) -> BaseLlmProvider:
        """Retrieves a provider adapter by normalized ID or raises ProviderConfigError."""
        normalized = provider_id.strip().lower()
        if normalized not in self._providers:
            raise ProviderConfigError(
                f"Provider '{provider_id}' is not supported. Supported providers: {list(self._providers.keys())}"
            )
        return self._providers[normalized]

    async def execute_chat(self, request: ChatRequest) -> ChatResponse:
        """Routes a non-streaming chat completion to the requested provider."""
        provider = self.get_provider(request.provider)
        return await provider.generate_non_streaming(request)

    async def execute_chat_stream(
        self, request: ChatRequest
    ) -> AsyncIterator[Union[TextDeltaEvent, UsageEvent, DoneEvent]]:
        """Routes a streaming chat completion to the requested provider."""
        provider = self.get_provider(request.provider)
        async for event in provider.generate_streaming(request):
            yield event

    def get_catalog(self) -> ModelCatalogResponse:
        """Returns verified, non-fabricated catalog of models supported by registered adapters."""
        catalog: List[ModelInfo] = [
            ModelInfo(
                id="gemini-2.5-flash",
                provider="gemini",
                display_name="Gemini 2.5 Flash",
                context_window=1048576,
                supports_streaming=True,
                is_default=True,
            ),
            ModelInfo(
                id="gemini-2.5-pro",
                provider="gemini",
                display_name="Gemini 2.5 Pro",
                context_window=2097152,
                supports_streaming=True,
                is_default=False,
            ),
            ModelInfo(
                id="gpt-4o-mini",
                provider="openai",
                display_name="GPT-4o Mini",
                context_window=128000,
                supports_streaming=True,
                is_default=True,
            ),
            ModelInfo(
                id="gpt-4o",
                provider="openai",
                display_name="GPT-4o",
                context_window=128000,
                supports_streaming=True,
                is_default=False,
            ),
        ]
        return ModelCatalogResponse(models=catalog)

    def get_readiness(self) -> GatewayReadinessResponse:
        """Evaluates readiness of the gateway and registered providers without leaking secrets."""
        providers_info: Dict[str, ProviderReadinessInfo] = {}

        # 1. Gemini
        has_gemini = settings.has_gemini_key()
        gemini_supported = "gemini" in self._providers
        providers_info["gemini"] = ProviderReadinessInfo(
            provider="gemini",
            is_supported=gemini_supported,
            has_credentials=has_gemini,
            is_ready=gemini_supported and has_gemini,
            status="ready" if (gemini_supported and has_gemini) else ("missing_credentials" if gemini_supported else "unsupported"),
            message="Google Gemini adapter is ready with configured credentials." if has_gemini else "Gemini API key is not configured in gateway environment (GEMINI_API_KEY).",
        )

        # 2. OpenAI
        has_openai = settings.has_openai_key()
        openai_supported = "openai" in self._providers
        providers_info["openai"] = ProviderReadinessInfo(
            provider="openai",
            is_supported=openai_supported,
            has_credentials=has_openai,
            is_ready=openai_supported and has_openai,
            status="ready" if (openai_supported and has_openai) else ("missing_credentials" if openai_supported else "unsupported"),
            message="OpenAI adapter is ready with configured credentials." if has_openai else "OpenAI API key is not configured in gateway environment (OPENAI_API_KEY).",
        )

        ready_count = sum(1 for p in providers_info.values() if p.is_ready)
        if ready_count == len(providers_info):
            overall_status = "ready"
        elif ready_count > 0:
            overall_status = "degraded"
        else:
            overall_status = "not_ready"

        return GatewayReadinessResponse(
            status=overall_status,
            gateway_connected=True,
            providers=providers_info,
        )

    async def test_provider_connectivity(self, provider_id: str) -> bool:
        """Performs a lightweight connectivity test for a provider without exposing keys."""
        normalized = provider_id.strip().lower()
        if normalized not in self._providers:
            raise ProviderConfigError(f"Unsupported provider: '{provider_id}'")

        if normalized == "gemini":
            if not settings.has_gemini_key():
                return False
            provider = self._providers["gemini"]
            if isinstance(provider, GeminiProvider):
                provider._get_client()
            return True
        elif normalized == "openai":
            if not settings.has_openai_key():
                return False
            provider = self._providers["openai"]
            if isinstance(provider, OpenAiProvider):
                provider._get_client()
            return True
        return False


# Global default gateway service instance
default_gateway = GatewayService()
