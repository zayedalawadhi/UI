"""Configuration management using Pydantic Settings."""

from typing import List, Optional
from pydantic import Field, SecretStr, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """Application settings loaded from environment variables and untracked .env file."""

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    # Provider Credentials (kept as SecretStr to prevent accidental exposure)
    gemini_api_key: Optional[SecretStr] = Field(default=None, alias="GEMINI_API_KEY")
    openai_api_key: Optional[SecretStr] = Field(default=None, alias="OPENAI_API_KEY")

    # Network & Server Binding (default strictly local)
    backend_host: str = Field(default="127.0.0.1", alias="BACKEND_HOST")
    backend_port: int = Field(default=8000, alias="BACKEND_PORT")

    # CORS Configuration: List of explicitly allowed origins
    cors_origins: List[str] = Field(
        default_factory=lambda: [
            "http://localhost:3000",
            "http://127.0.0.1:3000",
            "http://localhost:8080",
            "http://127.0.0.1:8080",
        ],
        alias="CORS_ORIGINS",
    )

    # Upstream Request Timeout (seconds)
    upstream_timeout_seconds: float = Field(default=30.0, alias="UPSTREAM_TIMEOUT_SECONDS")

    # Attachment Upload Restrictions
    max_upload_size_bytes: int = Field(default=20 * 1024 * 1024, alias="MAX_UPLOAD_SIZE_BYTES")
    upload_temp_dir: Optional[str] = Field(default=None, alias="UPLOAD_TEMP_DIR")

    @field_validator("cors_origins", mode="before")
    @classmethod
    def parse_cors_origins(cls, v):
        if isinstance(v, str):
            import json
            try:
                parsed = json.loads(v)
                if isinstance(parsed, list):
                    return [str(item) for item in parsed]
            except Exception:
                # Comma-separated fallback
                return [origin.strip() for origin in v.split(",") if origin.strip()]
        return v

    def has_gemini_key(self) -> bool:
        """Returns True if a non-empty Gemini API key is configured."""
        return bool(self.gemini_api_key and self.gemini_api_key.get_secret_value().strip())

    def get_gemini_key(self) -> str:
        """Returns the raw Gemini API key if present, else empty string."""
        if not self.has_gemini_key():
            return ""
        return self.gemini_api_key.get_secret_value().strip()

    def has_openai_key(self) -> bool:
        """Returns True if a non-empty OpenAI API key is configured."""
        return bool(self.openai_api_key and self.openai_api_key.get_secret_value().strip())

    def get_openai_key(self) -> str:
        """Returns the raw OpenAI API key if present, else empty string."""
        if not self.has_openai_key():
            return ""
        return self.openai_api_key.get_secret_value().strip()


# Global settings singleton
settings = Settings()
