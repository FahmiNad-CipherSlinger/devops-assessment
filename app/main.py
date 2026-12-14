"""
DevOps Assessment Web Service
A small production-ready FastAPI application with metrics, structured logging,
and graceful shutdown.
"""

import os
import signal
import sys
import time
import logging
from contextlib import asynccontextmanager
from typing import Any

from fastapi import FastAPI, Request, Response
from fastapi.responses import JSONResponse, PlainTextResponse
from prometheus_client import (
    Counter,
    Histogram,
    generate_latest,
    CONTENT_TYPE_LATEST,
    CollectorRegistry,
    multiprocess,
    REGISTRY,
)
from pydantic_settings import BaseSettings
import uvicorn


class Settings(BaseSettings):
    """Application configuration loaded from environment variables."""

    port: int = 8080
    log_level: str = "INFO"
    environment: str = "development"
    app_version: str = "1.0.0"
    host: str = "0.0.0.0"

    class Config:
        env_prefix = ""
        case_sensitive = False


settings = Settings()

# Configure structured JSON logging
class JSONFormatter(logging.Formatter):
    def format(self, record: logging.LogRecord) -> str:
        import json
        from datetime import datetime, timezone

        log_record = {
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "level": record.levelname,
            "logger": record.name,
            "message": record.getMessage(),
            "environment": settings.environment,
            "version": settings.app_version,
        }
        if hasattr(record, "path"):
            log_record["path"] = record.path
        if hasattr(record, "method"):
            log_record["method"] = record.method
        if hasattr(record, "status_code"):
            log_record["status_code"] = record.status_code
        if hasattr(record, "duration_ms"):
            log_record["duration_ms"] = record.duration_ms
        if record.exc_info:
            log_record["exception"] = self.formatException(record.exc_info)
        return json.dumps(log_record)


def setup_logging() -> logging.Logger:
    logger = logging.getLogger("app")
    logger.setLevel(getattr(logging, settings.log_level.upper(), logging.INFO))
    handler = logging.StreamHandler(sys.stdout)
    handler.setFormatter(JSONFormatter())
    logger.handlers.clear()
    logger.addHandler(handler)
    logger.propagate = False
    return logger


logger = setup_logging()

# Prometheus metrics
REQUEST_COUNT = Counter(
    "http_requests_total",
    "Total HTTP requests",
    ["method", "endpoint", "status"],
)
REQUEST_LATENCY = Histogram(
    "http_request_duration_seconds",
    "HTTP request latency in seconds",
    ["method", "endpoint"],
    buckets=(0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1.0, 2.5, 5.0, 10.0),
)
ERROR_COUNT = Counter(
    "http_errors_total",
    "Total HTTP errors (4xx and 5xx)",
    ["method", "endpoint", "status"],
)

# Graceful shutdown flag
shutdown_event = False


def handle_sigterm(signum: int, frame: Any) -> None:
    global shutdown_event
    logger.info("Received SIGTERM, initiating graceful shutdown...")
    shutdown_event = True


signal.signal(signal.SIGTERM, handle_sigterm)
signal.signal(signal.SIGINT, handle_sigterm)


@asynccontextmanager
async def lifespan(app: FastAPI):
    logger.info(
        "Starting application",
        extra={"version": settings.app_version, "environment": settings.environment},
    )
    yield
    logger.info("Application shutdown complete")


app = FastAPI(
    title="DevOps Assessment Service",
    version=settings.app_version,
    lifespan=lifespan,
)


@app.middleware("http")
async def metrics_middleware(request: Request, call_next):
    start_time = time.perf_counter()
    method = request.method
    path = request.url.path

    # Normalize path for metrics to avoid high cardinality
    endpoint = path
    if path.startswith("/metrics"):
        endpoint = "/metrics"
    elif path == "/":
        endpoint = "/"
    elif path == "/health":
        endpoint = "/health"

    try:
        response = await call_next(request)
        status = response.status_code
    except Exception:
        status = 500
        raise
    finally:
        duration = time.perf_counter() - start_time
        REQUEST_COUNT.labels(method=method, endpoint=endpoint, status=str(status)).inc()
        REQUEST_LATENCY.labels(method=method, endpoint=endpoint).observe(duration)
        if status >= 400:
            ERROR_COUNT.labels(method=method, endpoint=endpoint, status=str(status)).inc()

        # Structured access log
        log_extra = {
            "path": path,
            "method": method,
            "status_code": status,
            "duration_ms": round(duration * 1000, 2),
        }
        if status >= 500:
            logger.error("Request failed", extra=log_extra)
        elif status >= 400:
            logger.warning("Client error", extra=log_extra)
        else:
            logger.info("Request completed", extra=log_extra)

    return response


@app.get("/")
async def root() -> dict:
    """Root endpoint returning service status."""
    return {
        "message": "Hello from DevOps Task!",
        "status": "running",
        "version": settings.app_version,
    }


@app.get("/health")
async def health() -> dict:
    """Liveness and readiness probe endpoint."""
    if shutdown_event:
        return JSONResponse(
            status_code=503,
            content={"status": "shutting_down"},
        )
    return {"status": "healthy", "version": settings.app_version}


@app.get("/metrics")
async def metrics() -> Response:
    """Prometheus metrics endpoint."""
    return Response(
        content=generate_latest(REGISTRY),
        media_type=CONTENT_TYPE_LATEST,
    )


if __name__ == "__main__":
    uvicorn.run(
        "main:app",
        host=settings.host,
        port=settings.port,
        log_level=settings.log_level.lower(),
        access_log=False,  # We handle logging in middleware
    )
