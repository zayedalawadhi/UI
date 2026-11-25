"""FastAPI application entrypoint for the AI Core Unified Model Gateway."""

import logging
from typing import AsyncIterator, Optional

from fastapi import Depends, FastAPI, HTTPException, Request, status
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from sse_starlette.sse import EventSourceResponse

from .config import settings
from .providers.base import ProviderError, sanitize_error_message
from .schemas.chat import ChatRequest, ChatResponse
from .schemas.events import ErrorEvent, format_sse_chunk
from .schemas.files import FileUploadResponse
from .schemas.models import ModelCatalogResponse
from .schemas.readiness import GatewayReadinessResponse, ProviderReadinessInfo
from .services.file_storage_service import FileStorageService, default_file_storage
from .services.gateway_service import GatewayService, default_gateway

# Configure minimal, safe logger (no prompt or credential logging)
logging.basicConfig(level=logging.INFO, format="%(asctime)s [%(levelname)s] %(name)s: %(message)s")
logger = logging.getLogger("ai_core_gateway")

app = FastAPI(
    title="AI Core - Unified Model Gateway",
    version="1.0.0",
    description="Provider-neutral model gateway and streaming event normalizer for AI Core.",
)

# Apply CORS middleware using explicitly configured development origins
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origins,
    allow_credentials=True,
    allow_methods=["GET", "POST", "OPTIONS"],
    allow_headers=["*"],
)


def get_gateway_service() -> GatewayService:
    """Dependency provider returning the active GatewayService instance."""
    return default_gateway


@app.exception_handler(ProviderError)
async def provider_error_handler(request: Request, exc: ProviderError) -> JSONResponse:
    """Standardized JSON error response for provider failures without leaking secrets."""
    logger.warning("Provider error (%d): %s", exc.status_code, exc.message)
    return JSONResponse(
        status_code=exc.status_code,
        content={"error": {"message": exc.message, "code": exc.status_code}},
    )


@app.exception_handler(RequestValidationError)
async def validation_error_handler(request: Request, exc: RequestValidationError) -> JSONResponse:
    """Standardized JSON error response for schema validation failures."""
    errors = exc.errors()
    sanitized_errors = []
    for err in errors:
        loc = ".".join(str(l) for l in err.get("loc", []))
        msg = sanitize_error_message(err.get("msg", "Invalid value"))
        sanitized_errors.append(f"{loc}: {msg}")

    summary = "; ".join(sanitized_errors)
    logger.info("Request validation failed: %s", summary)
    return JSONResponse(
        status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
        content={"error": {"message": f"Validation error: {summary}", "code": 422}},
    )


@app.exception_handler(Exception)
async def generic_error_handler(request: Request, exc: Exception) -> JSONResponse:
    """Fallback exception handler ensuring zero secrets or raw internal stack traces leak."""
    safe_msg = sanitize_error_message(str(exc))
    logger.error("Unhandled server exception: %s", safe_msg)
    return JSONResponse(
        status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
        content={"error": {"message": "Internal gateway error occurred.", "code": 500}},
    )


@app.get("/health", status_code=status.HTTP_200_OK)
async def health_check():
    """Service health inspection endpoint."""
    return {
        "status": "ok",
        "service": "ai-core-gateway",
        "version": "1.0.0",
    }


@app.get("/v1/readiness", response_model=GatewayReadinessResponse, status_code=status.HTTP_200_OK)
async def get_readiness(gateway: GatewayService = Depends(get_gateway_service)):
    """Reports detailed gateway and provider readiness without leaking keys."""
    return gateway.get_readiness()


@app.get("/v1/providers/{provider_id}/readiness", response_model=ProviderReadinessInfo, status_code=status.HTTP_200_OK)
async def get_provider_readiness(
    provider_id: str,
    gateway: GatewayService = Depends(get_gateway_service),
):
    """Reports readiness for a specific provider identifier."""
    readiness = gateway.get_readiness()
    normalized = provider_id.strip().lower()
    if normalized not in readiness.providers:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Provider '{provider_id}' is not registered in the gateway.",
        )
    return readiness.providers[normalized]


@app.post("/v1/providers/{provider_id}/test", status_code=status.HTTP_200_OK)
async def test_provider_connectivity(
    provider_id: str,
    gateway: GatewayService = Depends(get_gateway_service),
):
    """Lightweight connectivity test for a specific provider."""
    is_healthy = await gateway.test_provider_connectivity(provider_id)
    return {
        "provider": provider_id,
        "healthy": is_healthy,
    }


@app.post("/v1/files/upload", response_model=FileUploadResponse, status_code=status.HTTP_201_CREATED)
async def upload_file(
    request: Request,
    filename: Optional[str] = None,
):
    """Uploads and validates a multimodal attachment file via binary body or JSON base64."""
    content_type = request.headers.get("content-type", "")
    fname = filename or request.headers.get("x-filename") or "upload.bin"

    if content_type.startswith("application/json"):
        import base64
        body_json = await request.json()
        fname = body_json.get("filename") or fname
        b64_data = body_json.get("data") or body_json.get("data_base64")
        if not b64_data:
            raise HTTPException(status_code=400, detail="Missing 'data' base64 field in JSON payload.")
        try:
            content = base64.b64decode(b64_data)
        except Exception:
            raise HTTPException(status_code=400, detail="Invalid base64 encoding.")
    else:
        content = await request.body()

    return default_file_storage.save_bytes(content=content, filename=fname)


@app.delete("/v1/files/{file_id}", status_code=status.HTTP_200_OK)
async def delete_file(
    file_id: str,
):
    """Deletes an uploaded temporary attachment file."""
    deleted = default_file_storage.delete_file(file_id)
    return {
        "file_id": file_id,
        "deleted": deleted,
    }


@app.get("/v1/models", response_model=ModelCatalogResponse, status_code=status.HTTP_200_OK)
async def list_models(gateway: GatewayService = Depends(get_gateway_service)):
    """Returns verified catalog of models supported by registered adapters."""
    return gateway.get_catalog()


@app.post("/v1/chat/completions")
async def chat_completions(
    request: ChatRequest,
    raw_request: Request,
    gateway: GatewayService = Depends(get_gateway_service),
):
    """Unified chat completions endpoint supporting non-streaming JSON and streaming SSE."""
    if not request.stream:
        # Non-streaming JSON response
        response = await gateway.execute_chat(request)
        return response

    # Streaming SSE response
    async def sse_event_generator() -> AsyncIterator[dict]:
        try:
            async for event in gateway.execute_chat_stream(request):
                # Terminate upstream stream if client has disconnected
                if await raw_request.is_disconnected():
                    logger.info("Client disconnected; aborting SSE stream generator.")
                    break
                yield format_sse_chunk(event)
        except ProviderError as pe:
            logger.warning("Streaming provider error: %s", pe.message)
            err_event = ErrorEvent(message=pe.message, code=pe.status_code)
            yield format_sse_chunk(err_event)
        except Exception as e:
            safe_msg = sanitize_error_message(str(e))
            logger.error("Streaming unexpected error: %s", safe_msg)
            err_event = ErrorEvent(message="Streaming generation failed unexpectedly.", code=500)
            yield format_sse_chunk(err_event)

    return EventSourceResponse(sse_event_generator())
