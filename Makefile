.PHONY: help build up down test lint scan k8s-apply health-script

help:
	@echo "Targets:"
	@echo "  build         - Build the application image"
	@echo "  up            - Start app with docker compose"
	@echo "  up-monitoring - Start app + full observability stack"
	@echo "  down          - Stop everything"
	@echo "  test          - Run unit tests with coverage"
	@echo "  lint          - Run ruff + shellcheck (if available)"
	@echo "  health-script - Run the system health script"

build:
	docker compose build

up:
	docker compose up -d --build

up-monitoring:
	GRAFANA_ADMIN_USER=admin GRAFANA_ADMIN_PASSWORD=admin \
	docker compose -f docker-compose.yml -f docker-compose.monitoring.yml --profile monitoring up -d --build

down:
	docker compose -f docker-compose.yml -f docker-compose.monitoring.yml --profile monitoring down -v || true
	docker compose down -v || true

test:
	cd app && python -m pytest tests/ -v --cov=. --cov-report=term-missing

lint:
	ruff check app/ || true
	shellcheck scripts/system_health.sh || true

health-script:
	./scripts/system_health.sh --disk 80 --cpu 90 --mem 85
