# syntax=docker/dockerfile:1.7

# ---- Build stage ----
FROM python:3.12.8-slim-bookworm AS builder

WORKDIR /build

# Install build dependencies only if needed (none for pure Python wheels here)
RUN apt-get update && apt-get install -y --no-install-recommends \
    gcc \
    && rm -rf /var/lib/apt/lists/*

COPY app/requirements.txt .
RUN pip install --no-cache-dir --prefix=/install -r requirements.txt

# ---- Final stage (minimal) ----
FROM python:3.12.8-slim-bookworm

# OCI labels
LABEL org.opencontainers.image.title="devops-assessment-service" \
      org.opencontainers.image.description="DevOps Engineer Assessment web service" \
      org.opencontainers.image.version="1.0.0" \
      org.opencontainers.image.authors="DevOps Candidate" \
      org.opencontainers.image.source="https://github.com/example/devops-assessment" \
      org.opencontainers.image.licenses="MIT"

# Create non-root user
RUN groupadd --gid 1000 appuser \
    && useradd --uid 1000 --gid 1000 --shell /bin/false --create-home appuser

WORKDIR /app

# Copy installed packages from builder
COPY --from=builder /install /usr/local

# Copy application code
COPY app/main.py .
COPY app/tests ./tests

# Ensure ownership
RUN chown -R appuser:appuser /app

USER appuser

ENV PORT=8080 \
    LOG_LEVEL=INFO \
    ENVIRONMENT=production \
    APP_VERSION=1.0.0 \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1

EXPOSE 8080

# Healthcheck using the /health endpoint
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8080/health')" || exit 1

CMD ["python", "-m", "uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8080", "--no-access-log"]
