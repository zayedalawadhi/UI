"""Provider-neutral chat schemas and validation contracts."""

from enum import Enum
from typing import List, Optional
from pydantic import BaseModel, Field, field_validator, model_validator


class Role(str, Enum):
    """Allowed chat message roles."""
    SYSTEM = "system"
    USER = "user"
    ASSISTANT = "assistant"


class AttachmentReference(BaseModel):
    """Reference to an uploaded file attachment."""
    file_id: str = Field(..., description="Uploaded file identifier returned by /v1/files/upload")
    filename: str = Field(..., description="Original or display filename")
    mime_type: Optional[str] = Field(default=None, description="MIME type if known")


class ChatMessage(BaseModel):
    """Normalized chat message structure supporting text and multimodal attachments."""
    role: Role = Field(..., description="Message role (system, user, or assistant)")
    content: str = Field(default="", description="Text content of the message")
    attachments: List[AttachmentReference] = Field(
        default_factory=list,
        description="List of uploaded attachment references",
    )

    @model_validator(mode="after")
    def validate_content_or_attachments(self) -> "ChatMessage":
        has_text = bool(self.content and self.content.strip())
        has_attachments = bool(self.attachments)
        if not has_text and not has_attachments:
            raise ValueError("Message content cannot be empty or whitespace only when no attachments are provided.")
        return self


class Hyperparameters(BaseModel):
    """Optional model generation hyperparameters."""
    temperature: Optional[float] = Field(
        default=None,
        ge=0.0,
        le=2.0,
        description="Sampling temperature between 0.0 and 2.0",
    )
    top_p: Optional[float] = Field(
        default=None,
        gt=0.0,
        le=1.0,
        description="Nucleus sampling probability threshold (0.0 < top_p <= 1.0)",
    )
    max_output_tokens: Optional[int] = Field(
        default=None,
        gt=0,
        description="Maximum output tokens to generate (must be > 0)",
    )


class ChatRequest(BaseModel):
    """Standardized, provider-neutral chat completion request."""
    provider: str = Field(..., description="Provider identifier ('gemini' or 'openai')")
    model: str = Field(..., description="Model identifier (e.g., 'gemini-2.5-flash', 'gpt-4o-mini')")
    messages: List[ChatMessage] = Field(..., min_length=1, description="List of messages in chronological order")
    stream: bool = Field(default=False, description="Whether to stream responses via Server-Sent Events")
    hyperparameters: Optional[Hyperparameters] = Field(
        default=None,
        description="Optional generation hyperparameters",
    )

    @field_validator("provider")
    @classmethod
    def validate_provider(cls, v: str) -> str:
        normalized = v.strip().lower()
        if normalized not in ("gemini", "openai"):
            raise ValueError(f"Unsupported provider '{v}'. Supported providers are: 'gemini', 'openai'.")
        return normalized

    @field_validator("model")
    @classmethod
    def validate_model(cls, v: str) -> str:
        stripped = v.strip()
        if not stripped:
            raise ValueError("Model identifier cannot be empty.")
        return stripped

    @model_validator(mode="after")
    def validate_messages(self) -> "ChatRequest":
        if not self.messages:
            raise ValueError("Chat request must contain at least one message.")
        return self


class UsageInfo(BaseModel):
    """Authoritative token consumption metadata."""
    prompt_tokens: Optional[int] = Field(default=None, description="Number of input prompt tokens")
    completion_tokens: Optional[int] = Field(default=None, description="Number of generated output tokens")
    total_tokens: Optional[int] = Field(default=None, description="Total tokens consumed")
    cached_tokens: Optional[int] = Field(default=None, description="Cached prompt tokens if reported")
    reasoning_tokens: Optional[int] = Field(default=None, description="Reasoning or thinking tokens if reported")

    @property
    def effective_total(self) -> Optional[int]:
        """Calculates effective total if total_tokens is omitted."""
        if self.total_tokens is not None:
            return self.total_tokens
        if self.prompt_tokens is not None and self.completion_tokens is not None:
            return self.prompt_tokens + self.completion_tokens
        return self.prompt_tokens or self.completion_tokens


class ChatResponse(BaseModel):
    """Standardized non-streaming chat completion response."""
    provider: str = Field(..., description="Provider that processed the request")
    model: str = Field(..., description="Model that processed the request")
    content: str = Field(..., description="Generated message content")
    finish_reason: Optional[str] = Field(default="stop", description="Reason model stopped generating")
    usage: Optional[UsageInfo] = Field(default=None, description="Authoritative token usage if available")
