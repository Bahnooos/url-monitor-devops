# URL Monitor — Cloud-Native DevOps & GitOps Platform

A production-oriented, containerized URL monitoring and health-checking platform deployed on **AWS EKS** using **Terraform, Kubernetes, Helm, GitHub Actions, and ArgoCD**.

The platform uses a decoupled microservices architecture with asynchronous task processing to monitor URLs, execute scheduled health checks, and manage monitoring data reliably.

---

## Architecture Overview

The system follows a decoupled microservices and asynchronous task-processing architecture, managed declaratively through GitOps.

```text
                        ┌─────────────────────────────────────────┐
                        │           GitHub Repository             │
                        │  (App Code, Terraform, Helm Charts)     │
                        └──────────────┬──────────────┬───────────┘
                                       │              │
                        CI (Build/Push)│              │ GitOps Sync
                                       ▼              ▼
                        ┌──────────────────┐   ┌──────────────────┐
                        │   GitHub GHCR    │   │     ArgoCD       │
                        │ (Docker Images)  │   │  (Self-Healing)  │
                        └────────┬─────────┘   └────────┬─────────┘
                                 │                      │
                                 ▼                      ▼
┌────────────────────────────────────────────────────────────────────────────┐
│                        AWS EKS Cluster (url-monitor-dev)                   │
│                                                                            │
│   ┌──────────────┐      ┌──────────────┐      ┌────────────────────────┐   │
│   │  FastAPI     │─────▶│    Redis     │◀─────│    Celery Worker &     │   │
│   │  (REST API)  │      │   (Broker)   │      │    Celery Beat         │   │
│   └──────┬───────┘      └──────────────┘      └───────────┬────────────┘   │
│          │                                                │                │
│          ▼                                                ▼                │
│   ┌────────────────────────────────────────────────────────────────────┐   │
│   │              PostgreSQL 16 (StatefulSet + AWS EBS CSI)             │   │
│   └────────────────────────────────────────────────────────────────────┘   │
└────────────────────────────────────────────────────────────────────────────┘
```

## Tech Stack

| Category | Technologies |
|---|---|
| Backend | Python, FastAPI, Uvicorn |
| Background Processing | Celery Worker, Celery Beat |
| Database | PostgreSQL 16 |
| Message Broker | Redis |
| Containerization | Docker, GitHub Container Registry (GHCR) |
| Infrastructure as Code | Terraform |
| Cloud Provider | AWS (VPC, Subnets, IAM, EKS, Managed Node Groups, EBS CSI Driver) |
| Container Orchestration | Kubernetes |
| Packaging & Deployment | Helm Charts |
| Autoscaling | Kubernetes Horizontal Pod Autoscaler (HPA) |
| CI/CD | GitHub Actions |
| GitOps | ArgoCD |

## Project Structure

```text
url-monitor-devops/
├── app/                        # FastAPI application, models, migrations & Celery tasks
├── charts/
│   └── url-monitor/            # Helm chart for API, Worker, Beat, Redis & PostgreSQL
├── terraform/                  # AWS infrastructure provisioning
├── k8s/                        # ArgoCD Application manifests & cluster configurations
├── .github/
│   └── workflows/              # CI/CD pipelines
├── Dockerfile                  # Multi-stage production Docker image
└── README.md
```

## Deployment Workflow

### 1. Provision AWS Infrastructure with Terraform

Navigate to the Terraform directory and initialize the working environment:

```bash
cd terraform

terraform init
terraform plan
terraform apply
```

Configure `kubectl` to connect to the EKS cluster:

```bash
aws eks update-kubeconfig \
  --region eu-north-1 \
  --name url-monitor-dev
```

### 2. Deploy the Application Using ArgoCD

Apply the ArgoCD Application manifest to enable continuous synchronization of the Helm chart from the GitHub repository's `main` branch.

```bash
kubectl apply -f k8s/argocd-app.yaml -n argocd
```

ArgoCD continuously monitors the Git repository and reconciles the cluster's actual state with the desired state defined in Git.

### 3. Verify Kubernetes Workloads

Check the application pods:

```bash
kubectl get pods -n url-monitor
```

Expected steady-state workloads:

| Component | Expected Status |
|---|---|
| PostgreSQL (`postgres-0`) | `1/1 Running` |
| Redis (`redis-deployment-*`) | `1/1 Running` |
| FastAPI (`api-*`) | `1/1 Running` |
| Celery Worker (`worker-*`) | `1/1 Running` |
| Celery Beat (`beat-*`) | `1/1 Running` |
| Database Migration (`migrate-*`) | `0/1 Completed` |

PostgreSQL uses an AWS EBS-backed PersistentVolume for data persistence.

### 4. Access the API Locally

Forward the Kubernetes service port to your local machine:

```bash
kubectl port-forward svc/api-service -n url-monitor 8000:8000
```

Available endpoints:

- **Health Check:** http://localhost:8000/health
- **Interactive API Documentation (Swagger):** http://localhost:8000/docs

---

## Key Engineering Solutions & Lessons Learned

During deployment on AWS EKS, several infrastructure and Kubernetes challenges were identified, investigated, and resolved.

### 1. AWS EBS CSI Driver & IMDSv2 Hop Limit

**Problem:** PersistentVolume provisioning and attachment failures caused by the EBS CSI controller being unable to retrieve the required IAM credentials through EC2 Instance Metadata Service (IMDSv2).

**Solution:** Increased the EC2 instance metadata `http_put_response_hop_limit` to `2`, allowing containerized CSI components to access IMDSv2 and retrieve the required credentials.

### 2. PostgreSQL Initialization & `lost+found` Directory

**Problem:** PostgreSQL `initdb` failed when initializing a newly formatted ext4 EBS volume because the filesystem contained a root-owned `lost+found` directory.

**Solution:**
- Configured `PGDATA=/var/lib/postgresql/data/pgdata` to initialize PostgreSQL inside a dedicated subdirectory.
- Configured the pod-level `securityContext.fsGroup: 70` to provide the necessary filesystem permissions.

### 3. EKS Pod Density & Availability Zone Affinity

**Problem:** Kubernetes encountered pod scheduling failures due to EC2 instance ENI/IP address limits (`Too many pods`), alongside EBS volume Availability Zone scheduling constraints.

**Solution:**
- Scaled the EKS Managed Node Group to three nodes.
- Addressed pod capacity limitations.
- Aligned EBS PersistentVolumeClaim provisioning with Availability Zone scheduling requirements.

### 4. GitOps State Consistency

**Challenge:** Maintaining consistency between the desired Kubernetes configuration in Git and the actual cluster state.

**Solution:** Established Git as the single source of truth and leveraged ArgoCD automated synchronization and self-healing to reconcile StatefulSet and ConfigMap changes, reducing configuration drift.

---

## Roadmap

- [x] Containerize FastAPI, Celery Worker, and Celery Beat services.
- [x] Provision AWS VPC and EKS infrastructure using Terraform.
- [x] Configure AWS EBS CSI Driver for persistent storage.
- [x] Package Kubernetes resources into a parameterized Helm chart.
- [x] Implement automated CI/CD pipelines using GitHub Actions.
- [x] Configure ArgoCD for GitOps-based continuous delivery.
- [ ] Automate node configuration, OS hardening, and operational tasks using **Ansible**.
- [ ] Integrate **Prometheus and Grafana** for infrastructure monitoring and observability.
- [ ] Implement cluster and application-level metrics, including endpoint response times and health-check success rates.

---

## Key Takeaways

This project demonstrates practical experience with:

- Designing and deploying cloud-native applications on AWS EKS.
- Infrastructure provisioning and management using Terraform.
- Containerization and Kubernetes workload orchestration.
- Stateful application deployment and persistent storage management.
- CI/CD automation with GitHub Actions.
- GitOps workflows using ArgoCD.
- Troubleshooting AWS IAM, IMDSv2, EBS CSI, Kubernetes scheduling, and storage permissions.

**Project Focus:** Cloud Infrastructure | DevOps | Kubernetes | AWS | Terraform | CI/CD | GitOps