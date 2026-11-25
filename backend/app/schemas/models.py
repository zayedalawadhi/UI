"""Model catalog schemas for verified provider capabilities."""

from typing import List, Optional
from pydantic import BaseModel, Field


class ModelInfo(BaseModel):
    """Information regarding a verified supported model."""
    id: str = Field(..., description="Unique model identifier")
    provider: str = Field(..., description="Provider identifier ('gemini' or 'openai')")
    display_name: str = Field(..., description="Human-readable model name")
    context_window: Optional[int] = Field(default=None, description="Maximum context window in tokens")
    supports_streaming: bool = Field(default=True, description="Whether streaming SSE is supported")
    is_default: bool = Field(default=False, description="Whether this is the recommended default model")


class ModelCatalogResponse(BaseModel):
    """Verified catalog of supported models."""
    models: List[ModelInfo] = Field(default_factory=list, description="List of verified models")
