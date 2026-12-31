# URL Monitor — Cloud-Native DevOps & GitOps Platform

A production-oriented, containerized URL monitoring platform deployed on **AWS EKS**, leveraging **Terraform, Kubernetes, Helm, GitHub Actions, ArgoCD, and Ansible**.

The platform follows a decoupled microservices architecture with asynchronous task processing to monitor URLs, execute scheduled health checks, and manage monitoring data reliably.

---

## Architecture Overview

The platform uses a GitOps-driven deployment workflow with automated CI/CD, infrastructure provisioning, and Ansible-based Day-2 operations.

```text
                    ┌─────────────────────────────────────┐
                    │          GitHub Repository          │
                    │ App | Terraform | Helm | Ansible    │
                    └──────────┬──────────┬───────────────┘
                               │          │
                  CI/CD        │          │ GitOps
                               ▼          ▼
                      ┌────────────┐  ┌──────────┐
                      │    GHCR    │  │  ArgoCD  │
                      │ Docker Img │  │   Sync   │
                      └─────┬──────┘  └────┬─────┘
                            │              │
                            ▼              ▼
              ┌─────────────────────────────────────────┐
              │              AWS EKS Cluster            │
              │                                         │
              │  ┌──────────┐       ┌──────────────┐     │
              │  │ FastAPI  │──────▶│    Redis     │     │
              │  │ REST API │       │    Broker    │     │
              │  └────┬─────┘       └──────┬───────┘     │
              │       │                    │             │
              │       │             ┌──────▼────────┐    │
              │       │             │ Celery Worker │    │
              │       │             │  & Beat       │    │
              │       │             └──────┬────────┘    │
              │       │                    │             │
              │       ▼                    ▼             │
              │  ┌───────────────────────────────────┐    │
              │  │ PostgreSQL 16 (StatefulSet + EBS) │    │
              │  └───────────────────────────────────┘    │
              └─────────────────────────────────────────┘

                   Ansible → Day-2 Verification
```

## Tech Stack

| Category | Technologies |
|---|---|
| Backend | Python, FastAPI, Uvicorn |
| Database Migrations | Alembic |
| Background Processing | Celery Worker, Celery Beat |
| Database | PostgreSQL 16 |
| Message Broker | Redis |
| Containerization | Docker, Docker Buildx |
| Container Registry | GitHub Container Registry (GHCR) |
| Infrastructure as Code | Terraform |
| Cloud Provider | AWS (VPC, IAM, EKS, EBS) |
| Orchestration | Kubernetes, EKS, kind |
| Deployment | Helm |
| Autoscaling | Kubernetes HPA |
| CI/CD | GitHub Actions |
| GitOps | ArgoCD |
| Configuration Management | Ansible |
| Observability | Prometheus, Grafana |

---

## Project Structure

```text
url-monitor-devops/
├── alembic/                    # Database migrations
├── ansible/
│   ├── ansible.cfg
│   ├── inventory/
│   │   └── hosts.ini
│   ├── playbooks/
│   │   └── verify_cluster.yaml
│   └── roles/
│       └── eks_smoke_test/
├── app/                        # FastAPI application
├── argocd/
│   └── application.yaml
├── charts/
│   └── url-monitor/            # Helm chart
├── docs/
│   └── grafana-dashboard.png
├── k8s/                        # Kubernetes manifests
├── monitoring/
│   └── grafana-dashboard.json
├── terraform/                  # AWS infrastructure
├── tests/                      # Pytest integration tests
├── .github/
│   └── workflows/              # CI/CD pipelines
├── docker-compose.yaml
├── kind-cluster.yaml
├── Dockerfile
└── README.md
```

---

## Deployment Workflow

### 1. Provision AWS Infrastructure with Terraform

Navigate to the Terraform directory:

```bash
cd terraform

terraform init
terraform plan
terraform apply
```

Configure kubectl to access the EKS cluster:

```bash
aws eks update-kubeconfig \
  --region eu-north-1 \
  --name url-monitor-dev
```

### 2. Install ArgoCD

Create the ArgoCD namespace:

```bash
kubectl create namespace argocd
```

Install ArgoCD:

```bash
kubectl apply -n argocd \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
```

Wait for ArgoCD components to become ready:

```bash
kubectl get pods -n argocd
```

### 3. Deploy Application Using GitOps

Apply the ArgoCD Application manifest:

```bash
kubectl apply -f argocd/application.yaml -n argocd
```

ArgoCD continuously monitors the Git repository and reconciles the Kubernetes cluster with the desired configuration.

Configured capabilities include:

- Automated synchronization.
- Self-healing.
- Git-based deployment management.
- Declarative application configuration.

### 4. Verify Kubernetes Workloads

Check the application namespace:

```bash
kubectl get pods -n url-monitor
```

Expected workload states:

| Component | Expected Status |
|---|---|
| PostgreSQL | `1/1 Running` |
| Redis | `1/1 Running` |
| FastAPI | `1/1 Running` |
| Celery Worker | `1/1 Running` |
| Celery Beat | `1/1 Running` |
| Database Migration | `0/1 Completed` |

### 5. Run Ansible Day-2 Verification

Install the required Ansible collections:

```bash
ansible-galaxy collection install \
  kubernetes.core community.general
```

Navigate to the Ansible directory:

```bash
cd ansible
```

Execute the verification playbook:

```bash
ansible-playbook playbooks/verify_cluster.yaml \
  -e "ansible_python_interpreter=$(which python)"
```

The playbook validates:

- Kubernetes pod phases (`Running` / `Succeeded`).
- ArgoCD application synchronization status.
- ArgoCD application health.

### 6. Access the API

Forward the Kubernetes service port:

```bash
kubectl port-forward svc/api-service \
  -n url-monitor 8000:8000
```

Available endpoints:

| Endpoint | Description |
|---|---|
| `http://localhost:8000/health` | API health check |
| `http://localhost:8000/docs` | Interactive Swagger documentation |

---

## CI/CD Pipeline

GitHub Actions automates code validation and container image building.

### Pipeline Stages

**1. Linting and Integration Testing**

- GitHub repository checkout.
- Python environment setup.
- Ruff code linting.
- Pytest integration testing.

**2. Docker Build and Scan**

- Docker Buildx setup.
- Docker metadata generation.
- Multi-stage Docker image building.
- Build cache optimization.
- Container image scanning.
- Image publishing to GHCR.

### Latest Recorded Build Results

| Build ID | Status | Cache Hit | Duration |
|---|---|---|---|
| `3Q9SV0` | Completed | 61% | 7 seconds |
| `MPNHD5` | Completed | 0% | 39 seconds |

BuildKit caching significantly reduced the execution time of subsequent builds.

---

## Key Engineering Challenges & Solutions

### 1. AWS EBS CSI Driver & IMDSv2

**Problem:**

PersistentVolume provisioning and attachment failures caused by the EBS CSI controller being unable to retrieve IAM credentials through EC2 IMDSv2.

**Solution:**

Increased the EC2 instance metadata hop limit:

```hcl
http_put_response_hop_limit = 2
```

This allowed containerized CSI components to access the required instance metadata.

### 2. PostgreSQL Initialization & `lost+found`

**Problem:**

PostgreSQL initialization failed on a newly formatted ext4 EBS volume because of the root-owned `lost+found` directory.

**Solution:**

Configured a dedicated PostgreSQL data directory and filesystem group:

```yaml
env:
  - name: PGDATA
    value: /var/lib/postgresql/data/pgdata

securityContext:
  fsGroup: 70
```

### 3. EKS Pod Density & Availability Zone Affinity

**Problem:**

Pod scheduling failures caused by ENI/IP address limits and EBS volume Availability Zone constraints.

**Solution:**

- Scaled the EKS Managed Node Group to three nodes.
- Aligned PersistentVolume provisioning with node Availability Zones.

### 4. GitOps State Consistency

**Challenge:**

Maintaining consistency between Kubernetes resources and the desired application configuration.

**Solution:**

Implemented Git as the single source of truth through ArgoCD automated synchronization and self-healing.

This allows configuration changes to be reconciled automatically and reduces configuration drift.

### 5. Ansible Role Resolution & Python Virtual Environment

**Problem:**

Two issues occurred during Ansible execution:

- Ansible could not locate the `eks_smoke_test` role.
- Homebrew-installed Ansible used a different Python interpreter from the active virtual environment containing the Kubernetes library.

**Solution:**

Configured the role path in `ansible.cfg`:

```ini
[defaults]
roles_path = roles
```

Explicitly selected the active Python interpreter:

```bash
ansible-playbook playbooks/verify_cluster.yaml \
  -e "ansible_python_interpreter=$(which python)"
```

---

## Roadmap

- [x] Containerize FastAPI, Celery Worker, and Celery Beat.
- [x] Provision AWS VPC and EKS using Terraform.
- [x] Configure AWS EBS CSI Driver.
- [x] Implement persistent PostgreSQL storage.
- [x] Package Kubernetes resources using Helm.
- [x] Implement CI/CD with GitHub Actions.
- [x] Integrate Docker Buildx caching.
- [x] Configure ArgoCD for GitOps continuous delivery.
- [x] Implement Ansible Day-2 verification and smoke testing.

---

## What This Project Demonstrates

- Designing and provisioning cloud infrastructure using Terraform.
- Deploying and managing containerized applications on AWS EKS.
- Implementing CI/CD pipelines with GitHub Actions.
- Building and optimizing Docker images using BuildKit caching.
- Implementing GitOps workflows with ArgoCD.
- Managing persistent workloads using Kubernetes StatefulSets and AWS EBS.
- Automating post-deployment verification using Ansible.
- Troubleshooting real-world Kubernetes scheduling, storage, and infrastructure issues.

---

**Author:** Ahmed Bahnasawy

**GitHub:** [Bahnooos](https://github.com/Bahnooos)
