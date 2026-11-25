"""Secure local temporary file storage and validation for attachments."""

import os
import re
import tempfile
import time
from pathlib import Path
from typing import Optional, Tuple

from fastapi import UploadFile

from ..config import settings
from ..providers.base import ProviderError
from ..schemas.files import FileUploadResponse


class FileValidationError(ProviderError):
    """Thrown when an uploaded file fails format or size validation."""
    def __init__(self, message: str, status_code: int = 400):
        super().__init__(message, status_code=status_code)


class FileStorageService:
    """Manages temporary storage, magic-byte inspection, and safe access to uploaded attachments."""

    # Default 20 MB size limit
    DEFAULT_MAX_SIZE_BYTES = 20 * 1024 * 1024

    # Magic byte signatures for supported binary formats
    MAGIC_SIGNATURES = [
        (b"\x89PNG\r\n\x1a\n", "image/png"),
        (b"\xff\xd8\xff", "image/jpeg"),
        (b"GIF87a", "image/gif"),
        (b"GIF89a", "image/gif"),
        (b"%PDF-", "application/pdf"),
    ]

    SUPPORTED_TEXT_EXTENSIONS = {
        "txt": "text/plain",
        "md": "text/markdown",
        "csv": "text/csv",
        "json": "application/json",
        "dart": "text/plain",
        "py": "text/plain",
        "js": "text/plain",
        "ts": "text/plain",
        "html": "text/html",
        "xml": "text/xml",
        "yaml": "text/plain",
        "yml": "text/plain",
    }

    def __init__(self, storage_dir: Optional[str] = None, max_size_bytes: Optional[int] = None):
        """Initializes storage service with a secure managed directory."""
        if storage_dir is not None:
            self._storage_dir = Path(storage_dir).resolve()
        elif settings.upload_temp_dir:
            self._storage_dir = Path(settings.upload_temp_dir).resolve()
        else:
            self._storage_dir = Path(tempfile.gettempdir()).resolve() / "aicore_gw_uploads"

        self._storage_dir.mkdir(parents=True, exist_ok=True)
        self._max_size_bytes = max_size_bytes or settings.max_upload_size_bytes or self.DEFAULT_MAX_SIZE_BYTES

    @property
    def storage_dir(self) -> Path:
        return self._storage_dir

    @classmethod
    def sanitize_filename(cls, filename: Optional[str]) -> str:
        """Sanitizes filename removing control chars and directory traversal sequences."""
        if not filename or not filename.strip():
            return f"attachment_{int(time.time())}"
        base = os.path.basename(filename.strip())
        sanitized = re.sub(r"[^\w\.\-\s_]", "_", base)
        return sanitized or f"attachment_{int(time.time())}"

    @classmethod
    def detect_mime_type(cls, data: bytes, filename: str) -> str:
        """Detects verified MIME type by checking magic bytes and text decode validation."""
        if not data:
            raise FileValidationError("File is empty (0 bytes).")

        # 1. Check binary signatures
        for magic, mime in cls.MAGIC_SIGNATURES:
            if data.startswith(magic):
                return mime

        # 2. Check WebP: starts with RIFF and has WEBP at offset 8
        if len(data) >= 12 and data[:4] == b"RIFF" and data[8:12] == b"WEBP":
            return "image/webp"

        # 3. Check text-based formats
        ext = filename.lower().split(".")[-1] if "." in filename else ""
        if ext in cls.SUPPORTED_TEXT_EXTENSIONS:
            try:
                data.decode("utf-8")
                return cls.SUPPORTED_TEXT_EXTENSIONS[ext]
            except UnicodeDecodeError:
                raise FileValidationError(
                    f"File '{filename}' claimed text extension but contains invalid non-UTF-8 binary bytes."
                )

        # Unsupported format
        raise FileValidationError(
            f"Unsupported file format for '{filename}'. Allowed formats: images (PNG, JPEG, GIF, WEBP), PDF documents, and text files (TXT, CSV, JSON, MD)."
        )

    def save_bytes(self, content: bytes, filename: Optional[str] = None) -> FileUploadResponse:
        """Validates and securely stores raw attachment bytes."""
        sanitized_name = self.sanitize_filename(filename)

        if len(content) > self._max_size_bytes:
            raise FileValidationError(
                f"File '{sanitized_name}' exceeds maximum allowed size of {self._max_size_bytes // (1024 * 1024)} MB.",
                status_code=413,
            )

        detected_mime = self.detect_mime_type(content, sanitized_name)

        # Generate unique internal file ID (hex UUID)
        import uuid
        file_id = f"file_{uuid.uuid4().hex}"

        # Write to secure path
        target_path = (self._storage_dir / f"{file_id}.dat").resolve()
        if not str(target_path).startswith(str(self._storage_dir)):
            raise FileValidationError("Invalid file path.", status_code=400)

        with open(target_path, "wb") as f:
            f.write(content)

        # Save metadata companion file
        meta_path = (self._storage_dir / f"{file_id}.meta").resolve()
        with open(meta_path, "w", encoding="utf-8") as f:
            import json
            json.dump({
                "file_id": file_id,
                "filename": sanitized_name,
                "mime_type": detected_mime,
                "byte_size": len(content),
                "created_at": time.time(),
            }, f)

        return FileUploadResponse(
            file_id=file_id,
            filename=sanitized_name,
            mime_type=detected_mime,
            byte_size=len(content),
        )

    async def save_upload(self, upload_file: UploadFile) -> FileUploadResponse:
        """Reads, validates, and securely stores an uploaded file."""
        sanitized_name = self.sanitize_filename(upload_file.filename)
        content = await upload_file.read()
        return self.save_bytes(content=content, filename=sanitized_name)

    def get_file(self, file_id: str) -> Tuple[bytes, dict]:
        """Retrieves verified bytes and metadata for [file_id], preventing path traversal."""
        # Sanitize file_id to alphanumeric + underscore only
        safe_id = re.sub(r"[^\w]", "", file_id)
        target_path = (self._storage_dir / f"{safe_id}.dat").resolve()
        meta_path = (self._storage_dir / f"{safe_id}.meta").resolve()

        if not str(target_path).startswith(str(self._storage_dir)) or not target_path.exists():
            raise FileValidationError(f"File '{file_id}' not found or has expired.", status_code=404)

        with open(target_path, "rb") as f:
            data = f.read()

        metadata = {"file_id": safe_id, "filename": safe_id, "mime_type": "application/octet-stream"}
        if meta_path.exists():
            try:
                import json
                with open(meta_path, "r", encoding="utf-8") as f:
                    metadata = json.load(f)
            except Exception:
                pass

        return data, metadata

    def delete_file(self, file_id: str) -> bool:
        """Deletes file and metadata by file_id."""
        safe_id = re.sub(r"[^\w]", "", file_id)
        target_path = (self._storage_dir / f"{safe_id}.dat").resolve()
        meta_path = (self._storage_dir / f"{safe_id}.meta").resolve()

        deleted = False
        if str(target_path).startswith(str(self._storage_dir)) and target_path.exists():
            try:
                target_path.unlink()
                deleted = True
            except OSError:
                pass

        if str(meta_path).startswith(str(self._storage_dir)) and meta_path.exists():
            try:
                meta_path.unlink()
            except OSError:
                pass

        return deleted

    def cleanup_expired_files(self, max_age_seconds: int = 3600) -> int:
        """Removes temporary files older than [max_age_seconds]."""
        now = time.time()
        count = 0
        try:
            for item in self._storage_dir.iterdir():
                if item.is_file():
                    try:
                        mtime = item.stat().st_mtime
                        if now - mtime > max_age_seconds:
                            item.unlink()
                            count += 1
                    except OSError:
                        pass
        except OSError:
            pass
        return count


# Global default file storage instance
default_file_storage = FileStorageService()
