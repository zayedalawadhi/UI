"""Tests covering file upload, multimodal request handling, and provider readiness."""

import base64
import pytest
from app.providers.gemini_provider import GeminiProvider
from app.providers.openai_provider import OpenAiProvider
from app.schemas.chat import AttachmentReference, ChatMessage, ChatRequest, Role
from app.services.file_storage_service import default_file_storage


@pytest.mark.asyncio
async def test_file_upload_valid_png(client):
    """Verifies uploading a valid PNG file via binary body with X-Filename header."""
    png_bytes = b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x01\x00\x00\x00\x01"
    response = await client.post(
        "/v1/files/upload",
        content=png_bytes,
        headers={"Content-Type": "application/octet-stream", "X-Filename": "sample.png"},
    )
    assert response.status_code == 201
    data = response.json()
    assert data["file_id"].startswith("file_")
    assert data["filename"] == "sample.png"
    assert data["mime_type"] == "image/png"
    assert data["byte_size"] == len(png_bytes)


@pytest.mark.asyncio
async def test_file_upload_valid_pdf(client):
    """Verifies uploading a valid PDF file via binary body."""
    pdf_bytes = b"%PDF-1.4\n1 0 obj\n<<>>\nendobj\ntrailer\n<<>>\n%%EOF"
    response = await client.post(
        "/v1/files/upload",
        content=pdf_bytes,
        headers={"Content-Type": "application/octet-stream", "X-Filename": "document.pdf"},
    )
    assert response.status_code == 201
    data = response.json()
    assert data["mime_type"] == "application/pdf"


@pytest.mark.asyncio
async def test_file_upload_valid_json_base64(client):
    """Verifies uploading a file via JSON base64 body."""
    jpeg_bytes = b"\xff\xd8\xff\xe0\x00\x10JFIF\x00\x01\x01"
    b64_str = base64.b64encode(jpeg_bytes).decode("ascii")
    payload = {
        "filename": "photo.jpg",
        "data": b64_str,
    }
    response = await client.post(
        "/v1/files/upload",
        json=payload,
        headers={"Content-Type": "application/json"},
    )
    assert response.status_code == 201
    data = response.json()
    assert data["mime_type"] == "image/jpeg"
    assert data["filename"] == "photo.jpg"


@pytest.mark.asyncio
async def test_file_upload_rejects_unsupported_binary(client):
    """Verifies that arbitrary binary or executable files are rejected with 400."""
    exe_bytes = b"MZ\x90\x00\x03\x00\x00\x00\x04\x00\x00\x00\xff\xff"
    response = await client.post(
        "/v1/files/upload",
        content=exe_bytes,
        headers={"Content-Type": "application/octet-stream", "X-Filename": "malware.exe"},
    )
    assert response.status_code == 400
    assert "Unsupported file format" in response.json()["error"]["message"]


@pytest.mark.asyncio
async def test_file_upload_rejects_empty_file(client):
    """Verifies that 0-byte uploads are rejected with 400."""
    response = await client.post(
        "/v1/files/upload",
        content=b"",
        headers={"Content-Type": "application/octet-stream", "X-Filename": "empty.txt"},
    )
    assert response.status_code == 400
    assert "empty" in response.json()["error"]["message"]


@pytest.mark.asyncio
async def test_gateway_readiness_endpoint(client):
    """Verifies that /v1/readiness returns structured provider readiness without secrets."""
    response = await client.get("/v1/readiness")
    assert response.status_code == 200
    data = response.json()
    assert data["gateway_connected"] is True
    assert "gemini" in data["providers"]
    assert "openai" in data["providers"]

    gemini_info = data["providers"]["gemini"]
    assert "has_credentials" in gemini_info
    assert "is_ready" in gemini_info
    assert gemini_info["is_supported"] is True


@pytest.mark.asyncio
async def test_single_provider_readiness_endpoint(client):
    """Verifies querying readiness for an individual provider."""
    response = await client.get("/v1/providers/gemini/readiness")
    assert response.status_code == 200
    data = response.json()
    assert data["provider"] == "gemini"

    # Querying unsupported provider returns 404
    err_resp = await client.get("/v1/providers/claude/readiness")
    assert err_resp.status_code == 404


@pytest.mark.asyncio
async def test_gemini_multimodal_request_construction(monkeypatch):
    """Verifies Gemini provider constructs multimodal Content parts from uploaded files."""
    png_bytes = b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x01\x00\x00\x00\x01"
    upload = default_file_storage.save_bytes(png_bytes, "test.png")

    provider = GeminiProvider(api_key="fake-test-key")

    request = ChatRequest(
        provider="gemini",
        model="gemini-2.5-flash",
        messages=[
            ChatMessage(
                role=Role.USER,
                content="What is in this image?",
                attachments=[
                    AttachmentReference(
                        file_id=upload.file_id,
                        filename=upload.filename,
                        mime_type=upload.mime_type,
                    )
                ],
            )
        ],
    )

    contents, config = provider._build_contents_and_config(request)
    assert len(contents) == 1
    assert contents[0].role == "user"
    assert len(contents[0].parts) == 2  # Text + Image part


@pytest.mark.asyncio
async def test_openai_multimodal_image_request_construction():
    """Verifies OpenAI provider constructs image_url message parts."""
    png_bytes = b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x01\x00\x00\x00\x01"
    upload = default_file_storage.save_bytes(png_bytes, "test.png")

    provider = OpenAiProvider(api_key="fake-test-key")

    request = ChatRequest(
        provider="openai",
        model="gpt-4o-mini",
        messages=[
            ChatMessage(
                role=Role.USER,
                content="Analyze this chart",
                attachments=[
                    AttachmentReference(
                        file_id=upload.file_id,
                        filename=upload.filename,
                        mime_type=upload.mime_type,
                    )
                ],
            )
        ],
    )

    wire_messages = provider._build_openai_messages(request.messages)
    assert len(wire_messages) == 1
    assert wire_messages[0]["role"] == "user"
    content_parts = wire_messages[0]["content"]
    assert len(content_parts) == 2
    assert content_parts[0]["type"] == "text"
    assert content_parts[1]["type"] == "image_url"
    assert "data:image/png;base64," in content_parts[1]["image_url"]["url"]


@pytest.mark.asyncio
async def test_openai_rejects_direct_pdf_attachment():
    """Verifies OpenAI provider explicitly rejects direct binary PDF attachment."""
    pdf_bytes = b"%PDF-1.4\n1 0 obj\n<<>>\nendobj\ntrailer\n<<>>\n%%EOF"
    upload = default_file_storage.save_bytes(pdf_bytes, "manual.pdf")

    provider = OpenAiProvider(api_key="fake-test-key")

    request = ChatRequest(
        provider="openai",
        model="gpt-4o",
        messages=[
            ChatMessage(
                role=Role.USER,
                content="Read this pdf",
                attachments=[
                    AttachmentReference(
                        file_id=upload.file_id,
                        filename=upload.filename,
                        mime_type=upload.mime_type,
                    )
                ],
            )
        ],
    )

    with pytest.raises(Exception) as exc_info:
        provider._build_openai_messages(request.messages)
    assert "Direct PDF binary input is not supported" in str(exc_info.value)
