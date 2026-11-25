"""Schemas for file upload and attachment transport."""

from pydantic import BaseModel, Field


class FileUploadResponse(BaseModel):
    """Metadata returned upon successful file upload."""
    file_id: str = Field(..., description="Unique opaque file identifier")
    filename: str = Field(..., description="Sanitized original filename")
    mime_type: str = Field(..., description="Verified MIME type detected from content")
    byte_size: int = Field(..., description="File size in bytes")
