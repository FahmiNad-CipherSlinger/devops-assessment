# DevOps Engineer Candidate Assessment

Production-ready end-to-end delivery of a small web service: containerization, CI/CD with security gates, Infrastructure as Code (Terraform on AWS), Kubernetes deployment, full observability stack, and operational automation.

**Target level:** DevOps Engineer (2+ years)  
**Timebox:** 72 hours  
**Status:** CI tests, security scan, and multi-architecture image build verified; live AWS deployment requires account-specific setup.

---

## Table of Contents

1. [Prerequisites](#1-prerequisites)
2. [Quick Start – Local App + Observability](#2-quick-start--local-app--observability)
3. [Application](#3-application)
4. [Containerization](#4-containerization)
5. [CI/CD Pipeline](#5-cicd-pipeline)
6. [Infrastructure as Code (Terraform)](#6-infrastructure-as-code-terraform)
7. [Kubernetes Deployment](#7-kubernetes-deployment)
8. [Observability Stack](#8-observability-stack)
9. [Linux Automation Script](#9-linux-automation-script)
10. [Architecture](#10-architecture)
11. [Design Decisions](#11-design-decisions)
12. [Deployment & Rollback Strategy](#12-deployment--rollback-strategy)
13. [Security Considerations](#13-security-considerations)
14. [Rough Monthly AWS Cost Estimate](#14-rough-monthly-aws-cost-estimate)
15. [What I Would Improve With More Time](#15-what-i-would-improve-with-more-time)
16. [AI Tools Usage](#16-ai-tools-usage)
17. [Secrets & Variables Reference](#17-secrets--variables-reference)

---

## 1. Prerequisites

For AWS OIDC and EC2 deployment setup, follow [docs/AWS_OIDC_SETUP.md](docs/AWS_OIDC_SETUP.md).

- Docker Engine 24+ and Docker Compose v2
- Python 3.12+ (for local testing)
- `kubectl` and a local Kubernetes cluster (`kind`, `minikube`, or `k3d`)
- Terraform >= 1.5
- AWS CLI v2 (for Terraform / deploy)
- Optional: `shellcheck`, `hadolint`, `jq`

```bash
# Clone
git clone <this-repo-url>
cd devops-assessment
```

---

## 2. Quick Start – Local App + Observability

```bash
# 1. Start the application only
docker compose up -d --build

# Verify
curl http://localhost:8080/
curl http://localhost:8080/health
curl http://localhost:8080/metrics

# 2. Start the full observability stack (Prometheus, Grafana, Loki, Alloy, Node Exporter, cAdvisor)
export GRAFANA_ADMIN_USER=admin
export GRAFANA_ADMIN_PASSWORD=changeme
docker compose -f docker-compose.yml -f docker-compose.monitoring.yml --profile monitoring up -d

# Access Grafana
open http://localhost:3000
# Login with the credentials above
# Dashboards are provisioned under "DevOps Assessment":
#   - Application (request rate, error rate, latency + Loki logs panel)
#   - Host (CPU, memory, disk, network)
#   - Containers (CPU/memory + memory vs limit)
```

Only Grafana is exposed on the host (`:3000`). All other components communicate on an internal Docker network.

---

## 3. Application

**Stack:** Python 3.12 + FastAPI + Uvicorn + prometheus-client

| Endpoint | Description |
|----------|-------------|
| `GET /` | `{"message": "Hello from DevOps Task!", "status": "running", "version": "..."}` |
| `GET /health` | Liveness / readiness (`{"status": "healthy"}`) |
| `GET /metrics` | Prometheus metrics (request count, error count, latency histogram) |

Configuration is read exclusively from environment variables:

| Variable | Default | Description |
|----------|---------|-------------|
| `PORT` | `8080` | Listen port |
| `LOG_LEVEL` | `INFO` | Logging level |
| `ENVIRONMENT` | `development` | Environment name |
| `APP_VERSION` | `1.0.0` | Application version |

- Structured JSON logs to stdout
- Graceful shutdown on `SIGTERM` / `SIGINT`
- Unit tests with coverage

```bash
cd app
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
pytest tests/ -v --cov=. --cov-report=term-missing
```

---

## 4. Containerization

**Dockerfile highlights:**

- Multi-stage build (builder → slim final image)
- Base image pinned: `python:3.12.16-slim-bookworm`
- Runs as non-root user (`uid=1000`)
- `HEALTHCHECK` against `/health`
- OCI labels present
- Proper `.dockerignore`

**Approximate final image size:** ~150–180 MB (slim Python + dependencies). Distroless was evaluated but the healthcheck and simplicity of a slim image were preferred for this assessment; see Design Decisions.

```bash
docker build -t devops-assessment-service:local .
docker images devops-assessment-service:local
```

**docker-compose.yml** runs the app on port 8080 with healthcheck, restart policy, and resource limits.

---

## 5. CI/CD Pipeline

Workflows live under `.github/workflows/`.

### On every Pull Request

1. Code linting (`ruff`) + unit tests + coverage (fail under 70%)
2. Dockerfile linting (`hadolint`) + shell script linting (`shellcheck`)
3. Build image + Trivy scan – **pipeline fails on CRITICAL vulnerabilities**

### On push to `main`

1. Multi-architecture build (`linux/amd64` + `linux/arm64`) with GitHub Actions cache
2. Tags: git SHA, semantic version (when tagged), `latest` on main
3. Push to **GHCR** (GitHub Container Registry)
4. Deploy to the EC2 instance provisioned by Terraform via **SSM** (no SSH keys required)
5. Smoke test against `/health`; automatic rollback to previous container if the health check fails

**No secrets are hardcoded.** See [Secrets & Variables Reference](#17-secrets--variables-reference).

---

## 6. Infrastructure as Code (Terraform)

Location: `terraform/`

Provisions:

- EC2 instance (Amazon Linux 2023, Free-Tier eligible `t3.micro`) in the default VPC
- Security group exposing only the application port
- IAM instance profile with **least-privilege** permissions (CloudWatch Logs, ECR pull, SSM)
- User-data bootstrap that installs Docker and runs the container
- Container logs shipped to CloudWatch Logs with configurable retention
- Variables + separate `staging.tfvars` / `production.tfvars`
- Remote state design (S3 + DynamoDB locking) – see `backend-bootstrap.md`

```bash
cd terraform
terraform init
terraform plan -var-file=staging.tfvars
# terraform apply -var-file=staging.tfvars
# After testing: terraform destroy -var-file=staging.tfvars
```

A clean `terraform plan` plus evidence of a successful apply (or destroy) is acceptable. Resources should be destroyed after testing to avoid ongoing cost.

---

## 7. Kubernetes Deployment

Manifests under `k8s/` (plain YAML + Kustomize).

Includes:

- Namespace
- Deployment (2 replicas, rolling update `maxUnavailable: 0`, liveness + readiness probes on `/health`)
- CPU / memory requests & limits
- Service + Ingress (or documented `kubectl port-forward`)
- ConfigMap + Secret (no plaintext secrets committed; creation command documented)
- `securityContext`: non-root, read-only root filesystem, dropped capabilities
- HorizontalPodAutoscaler (CPU target 70%)

### Local demo

```bash
# Start a local cluster (example with kind)
kind create cluster --name devops-assessment

# Build & load image into kind
docker build -t devops-assessment-service:1.0.0 .
kind load docker-image devops-assessment-service:1.0.0 --name devops-assessment

# Update image reference in kustomization or deployment if needed
kubectl apply -k k8s/

# Wait and verify
kubectl -n devops-assessment get pods
kubectl -n devops-assessment port-forward svc/devops-app 8080:80
curl http://localhost:8080/health
```

### Zero-downtime rolling update & rollback

```bash
# Update image
kubectl -n devops-assessment set image deployment/devops-app app=devops-assessment-service:1.0.1
kubectl -n devops-assessment rollout status deployment/devops-app

# Rollback
kubectl -n devops-assessment rollout undo deployment/devops-app
kubectl -n devops-assessment rollout status deployment/devops-app
```

### Production notes (EKS)

- Use an Ingress controller (AWS Load Balancer Controller or nginx)
- Secrets: AWS Secrets Manager + External Secrets Operator (or Sealed Secrets)
- Node autoscaling: Cluster Autoscaler or Karpenter
- IAM Roles for Service Accounts (IRSA) instead of instance profiles
- Prefer Bottlerocket or Amazon Linux 2023 node groups with CIS hardening

---

## 8. Observability Stack

All six mandatory components:

| Component | Role |
|-----------|------|
| **Prometheus** | Metrics storage & alerting rules (15d retention) |
| **Grafana** | Visualization (provisioned datasources + dashboards) |
| **Loki** | Log aggregation (7d retention) |
| **Grafana Alloy** | Log collection via Docker service discovery + JSON parsing |
| **Node Exporter** | Host metrics |
| **cAdvisor** | Container metrics |

### Dashboards (provisioned as code)

1. **Application** – request rate, error rate, latency (p50/p95/p99) + Loki logs panel for correlated investigation
2. **Host** – CPU, memory, disk, network (Node Exporter)
3. **Containers** – per-container CPU/memory and memory usage relative to limit (cAdvisor)

### Alerting rules (4+)

| Alert | Threshold / for | Reasoning |
|-------|-----------------|-----------|
| `AppInstanceDown` | `up == 0` for 1m | Immediate detection of total outage; 1m avoids flapping on brief restarts |
| `HighErrorRate` | >5% for 2m | 5% is a clear signal of degradation; 2m filters transient spikes |
| `HostDiskUsageHigh` | <20% free for 5m | Disk pressure builds slowly; 5m reduces noise from temporary files |
| `ContainerMemoryNearLimit` | >85% of limit for 3m | Early warning before OOMKill; 3m balances sensitivity and noise |

### Hygiene

- Grafana admin credentials from environment variables
- Only Grafana exposed to the host
- All images pinned to specific versions
- Node Exporter & cAdvisor: documented host mounts and (for cAdvisor) privileged mode required for accurate metrics

### Walkthrough: “An error spike appears on the Application dashboard. How do you find the cause?”

1. On the **Application** dashboard observe the Error Rate panel rising and the Request Rate / Latency panels for context.
2. Immediately look at the **Loki logs panel** on the same dashboard (filtered to `level=~"ERROR|WARNING"`). Because Alloy parses the structured JSON logs, you can filter further by `path`, `status_code`, or message content.
3. Correlate the timestamp of the spike with Host dashboard (CPU/memory pressure?) and Containers dashboard (memory approaching limit?).
4. If needed, open Explore in Grafana with the Loki datasource and refine the LogQL query.
5. Check recent deployments (CI/CD logs or `kubectl rollout history`) to see whether a new version coincides with the spike.

---

## 9. Linux Automation Script

`scripts/system_health.sh`

- Collects CPU, memory, disk (all mounts), load average, top-5 processes by memory
- Appends timestamped entry to `health_log.txt`
- `--json` output option
- Configurable thresholds (`--disk`, `--cpu`, `--mem`) with sensible defaults
- Exit codes: 0 = healthy, 1 = warning, 2 = critical
- Basic log rotation (keeps last 1000 lines)
- `set -euo pipefail`, passes `shellcheck`, includes `--help`

```bash
./scripts/system_health.sh --help
./scripts/system_health.sh --disk 80 --cpu 90 --mem 85
./scripts/system_health.sh --json
```

### Scheduling

**Cron (every 5 minutes):**
```cron
*/5 * * * * /opt/scripts/system_health.sh --disk 80 --cpu 90 --mem 85 >> /var/log/system_health.cron.log 2>&1
```

**systemd timer (recommended):**
```ini
# /etc/systemd/system/system-health.service
[Unit]
Description=System Health Check

[Service]
Type=oneshot
ExecStart=/opt/scripts/system_health.sh --disk 80 --cpu 90 --mem 85
```

```ini
# /etc/systemd/system/system-health.timer
[Unit]
Description=Run system health check every 5 minutes

[Timer]
OnBootSec=2min
OnUnitActiveSec=5min
AccuracySec=1s

[Install]
WantedBy=timers.target
```

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now system-health.timer
```

---

## 10. Architecture

```
Code Commit (GitHub)
        │
        ▼
┌───────────────────────┐
│  CI (GitHub Actions)  │
│  • lint / test / cov  │
│  • hadolint / shellcheck │
│  • Trivy (fail on CRITICAL) │
└───────────┬───────────┘
            │ push to main
            ▼
┌───────────────────────┐
│  Multi-arch build     │
│  (amd64 + arm64)      │
│  Tag: SHA + semver    │
└───────────┬───────────┘
            │
            ▼
┌───────────────────────┐
│  GHCR (Container      │
│  Registry)            │
└───────────┬───────────┘
            │
            ▼
┌───────────────────────┐     ┌──────────────────────┐
│  Deploy to EC2        │     │  Kubernetes (local)  │
│  via SSM + smoke test │     │  Deployment / HPA /  │
│  + automatic rollback │     │  Ingress / probes    │
└───────────────────────┘     └──────────────────────┘

Observability flow:
  App ──/metrics──► Prometheus ◄── Node Exporter
       │                  │
       │                  ▼
       │               Grafana ◄── Loki ◄── Alloy (Docker logs)
       │
  cAdvisor ──────────► Prometheus
```

---

## 11. Design Decisions

| Decision | Choice | Rationale / Trade-off |
|----------|--------|-----------------------|
| Language | Python + FastAPI | Fast to implement correct metrics/logging; excellent ecosystem for the assessment scope. Go would give a smaller binary but longer development time. |
| Final image | `python:3.12-slim` | Good balance of size (~150-180 MB) and operational simplicity (healthcheck, debugging). Distroless is more secure but complicates healthchecks and local debugging; Alpine has musl quirks with some wheels. |
| Registry | GHCR | Native GitHub integration, free for public repos, no extra credentials beyond `GITHUB_TOKEN`. |
| Deploy target | EC2 + Docker | Matches the task requirement; simpler than ECS/EKS for a single service while still demonstrating IAM, SSM, CloudWatch. |
| Secrets in K8s | Placeholder Secret + documented creation | Avoids committing secrets; in production would use External Secrets / Sealed Secrets. |
| Log labels | Only `level` + `environment` | Keeps cardinality low. Path/method are available as parsed fields for filtering but not promoted to labels. |
| Multi-arch | amd64 + arm64 | Future-proofs for Graviton and Apple Silicon runners/developers. |
| State | S3 + DynamoDB (documented) | Standard, durable, lockable remote state. Bootstrap script provided. |

---

## 12. Deployment & Rollback Strategy

**Happy path (main branch):**

1. PR → CI (lint, test, coverage, hadolint, shellcheck, Trivy)
2. Merge to main → multi-arch build → push to GHCR with SHA + semver tags
3. CD job assumes AWS role via OIDC → SSM Run Command on the target EC2
4. On the instance: pull new image, rename current container to `*-prev`, start new container, smoke-test `/health`
5. On success: remove previous container. On failure: stop new container, rename previous back, start it → job fails

**Kubernetes:**

- Rolling update with `maxUnavailable: 0` (surge then replace)
- `kubectl rollout undo` for instant rollback to previous ReplicaSet

**Further improvements:** blue/green or canary with traffic shifting, automated canary analysis based on error-rate metrics.

---

## 13. Security Considerations

- **Secrets:** Never hardcoded. GitHub Actions secrets / OIDC for AWS, environment variables for Grafana, Kubernetes Secrets created out-of-band.
- **Image scanning:** Trivy fails the PR pipeline on CRITICAL findings.
- **IAM:** Instance profile with scoped CloudWatch + ECR + SSM permissions only. No static access keys.
- **Network:** Security group exposes only the application port. Monitoring stack: only Grafana published to the host.
- **Container:** Non-root user, read-only root filesystem (K8s), dropped capabilities, HEALTHCHECK.
- **IMDSv2** required on EC2.
- **Supply chain:** Pinned base images and action versions; multi-stage build reduces attack surface.

---

## 14. Rough Monthly AWS Cost Estimate

Assumptions: single `t3.micro` (or Free Tier), us-east-1, light traffic, 14-day log retention.

| Item | Estimate |
|------|----------|
| EC2 t3.micro (730 h) | ~$7.50 (or $0 under Free Tier) |
| EBS 20 GB gp3 | ~$1.60 |
| Elastic IP (attached) | $0 |
| CloudWatch Logs (low volume) | <$1 |
| Data transfer | negligible for this scale |
| **Total** | **≈ $0–11 / month** |

Production with higher availability (multi-AZ, larger instance, longer retention, ALB) would be higher; the Free Tier is sufficient for the assessment.

---

## 15. What I Would Improve With More Time

- Full end-to-end deploy evidence with real AWS account screenshots
- Alertmanager + Slack/Discord routing (bonus)
- Helm chart with staging/production values (bonus)
- OpenTelemetry + Tempo for distributed tracing (bonus)
- Cosign image signing + SBOM generation in the pipeline (bonus)
- Ansible playbook for server hardening + health-script deployment (bonus)
- NetworkPolicy objects and tighter securityContext (AppArmor/seccomp profiles)
- More sophisticated canary analysis and progressive delivery (Argo Rollouts / Flagger)
- Automated Terraform plan on PR with `terraform-plan` comment
- Distroless final image experiment with a custom healthcheck binary

---

## 16. AI Tools Usage

AI assistance (including large language models) was used for:

- Accelerating boilerplate generation (Dockerfile structure, Terraform resource scaffolding, Grafana dashboard JSON skeletons)
- Cross-checking shell script best practices and Prometheus alert expressions
- Reviewing completeness against the assessment checklist

Every component was reviewed, adapted, tested, and can be fully explained. Design decisions and trade-offs above reflect deliberate engineering judgment rather than unexamined generated output.

---

## 17. Secrets & Variables Reference

### GitHub Actions Secrets / Variables

| Name | Type | Purpose |
|------|------|---------|
| `AWS_ROLE_ARN` | Secret | IAM role ARN for OIDC assume-role |
| `EC2_INSTANCE_ID` | Secret | Target instance for SSM deploy |
| `PREVIOUS_IMAGE_TAG` | Secret (optional) | For explicit rollback tracking |
| `AWS_REGION` | Variable | e.g. `us-east-1` |
| `GITHUB_TOKEN` | Automatic | Used for GHCR push |

### Local / Compose

| Name | Purpose |
|------|---------|
| `GRAFANA_ADMIN_USER` | Grafana admin username |
| `GRAFANA_ADMIN_PASSWORD` | Grafana admin password |

### Terraform

See `terraform/variables.tf` and the `*.tfvars` files. No secrets required in the Terraform configuration itself when using instance profiles and OIDC.

---

## Evaluation Mapping

| Criterion | How addressed |
|-----------|---------------|
| Containerization | Multi-stage, pinned base, non-root, HEALTHCHECK, OCI labels, size documented, resource limits |
| CI/CD Design | PR gates (lint/test/scan), multi-arch + cache, SHA+semver tags, OIDC, SSM deploy + smoke + rollback |
| IaC | Least-privilege IAM, variables for staging/prod, remote state design, Free-Tier friendly |
| Kubernetes | Probes, resources, securityContext, HPA, rolling update + undo demo |
| Observability | All 6 components, provisioned dashboards, structured log parsing, 4 justified alerts, correlated logs panel |
| Scripting | Robust flags, exit codes, rotation, shellcheck-clean, scheduling examples |
| Git Practices | Clear structure ready for atomic commits / PR flow |
| Documentation & Judgment | Full README with architecture, decisions, cost, security, AI note |

---

*Built for the DevOps Engineer Candidate Assessment. Destroy AWS resources after evaluation.*
