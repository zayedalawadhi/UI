"""Schemas for gateway and provider readiness reporting."""

from typing import Dict
from pydantic import BaseModel, Field


class ProviderReadinessInfo(BaseModel):
    """Detailed readiness state for an individual model provider."""
    provider: str = Field(..., description="Provider identifier ('gemini' or 'openai')")
    is_supported: bool = Field(..., description="Whether provider is registered in the gateway")
    has_credentials: bool = Field(..., description="Whether API credentials are present in server environment")
    is_ready: bool = Field(..., description="Whether provider is ready to handle completions")
    status: str = Field(..., description="Status summary ('ready', 'missing_credentials', 'unsupported')")
    message: str = Field(..., description="Human-readable readiness explanation without leaking secrets")


class GatewayReadinessResponse(BaseModel):
    """Overall gateway readiness response."""
    status: str = Field(..., description="Overall gateway status ('ready', 'degraded', 'not_ready')")
    gateway_connected: bool = Field(default=True, description="Whether gateway server is reachable")
    providers: Dict[str, ProviderReadinessInfo] = Field(
        default_factory=dict,
        description="Map of provider IDs to their readiness state",
    )
