"""Unit tests for the DevOps Assessment web service."""

import os

import pytest
from fastapi.testclient import TestClient

# Ensure test environment
os.environ["ENVIRONMENT"] = "test"
os.environ["APP_VERSION"] = "1.0.0-test"
os.environ["LOG_LEVEL"] = "WARNING"

from main import app, settings


@pytest.fixture
def client():
    with TestClient(app) as c:
        yield c


def test_root_endpoint(client: TestClient):
    response = client.get("/")
    assert response.status_code == 200
    data = response.json()
    assert data["message"] == "Hello from DevOps Task!"
    assert data["status"] == "running"
    assert "version" in data
    assert data["version"] == settings.app_version


def test_health_endpoint(client: TestClient):
    response = client.get("/health")
    assert response.status_code == 200
    data = response.json()
    assert data["status"] == "healthy"
    assert "version" in data


def test_metrics_endpoint(client: TestClient):
    # Make a request first to generate metrics
    client.get("/")
    response = client.get("/metrics")
    assert response.status_code == 200
    content = response.text
    assert "http_requests_total" in content
    assert "http_request_duration_seconds" in content
    assert "http_errors_total" in content
    assert "HELP" in content
    assert "TYPE" in content


def test_metrics_increment(client: TestClient):
    # Generate some traffic
    client.get("/")
    client.get("/health")
    after = client.get("/metrics").text
    # Basic sanity: metrics endpoint should still work and contain our counters
    assert "http_requests_total" in after
    assert 'endpoint="/"' in after or 'endpoint="/health"' in after
    assert "http_request_duration_seconds" in after



def test_not_found(client: TestClient):
    response = client.get("/nonexistent")
    assert response.status_code == 404


def test_config_from_env():
    assert settings.environment == "test"
    assert settings.app_version == "1.0.0-test"
