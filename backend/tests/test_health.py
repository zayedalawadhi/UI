"""Tests for health and model catalog endpoints."""

import pytest


@pytest.mark.asyncio
async def test_health_endpoint(client):
    """Verifies that GET /health returns 200 OK with expected service payload."""
    response = await client.get("/health")
    assert response.status_code == 200
    data = response.json()
    assert data["status"] == "ok"
    assert data["service"] == "ai-core-gateway"
    assert data["version"] == "1.0.0"


@pytest.mark.asyncio
async def test_list_models_endpoint(client):
    """Verifies that GET /v1/models returns the verified non-fabricated catalog."""
    response = await client.get("/v1/models")
    assert response.status_code == 200
    data = response.json()
    assert "models" in data
    assert isinstance(data["models"], list)
    assert len(data["models"]) >= 4

    # Verify Gemini and OpenAI models are represented with capabilities
    providers = {m["provider"] for m in data["models"]}
    assert "gemini" in providers
    assert "openai" in providers

    for model in data["models"]:
        assert "id" in model
        assert "display_name" in model
        assert "context_window" in model
        assert model["supports_streaming"] is True
