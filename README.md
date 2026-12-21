# Visitor Counter — Local Kubernetes & GKE

Simple Python (Flask) visitor counter containerized with Docker, deployable to local Kubernetes and Google Kubernetes Engine (GKE) using OpenTofu/Terraform.

## Structure

- `app/` — Flask app (`GET /`, `GET /health`), `requirements.txt`, and `Dockerfile`
- `k8s/manifest.yaml` — Kubernetes `Deployment` and `LoadBalancer` `Service`
- `terraform/` — OpenTofu/Terraform config to create and destroy a single-node GKE cluster
- `local-k8s/` — Helper script to bootstrap a local libvirt Kubernetes node

## 1. Run Locally with Docker

```bash
docker build -t visitor-counter ./app
docker run -p 8080:8080 visitor-counter
curl http://localhost:8080/
```

## 2. Deploy to GKE (OpenTofu)

### Prerequisites
- `gcloud`, `tofu` (or `terraform`), `docker`, and `kubectl`
- Authenticated GCP account with billing enabled:
  ```bash
  gcloud auth application-default login
  gcloud services enable container.googleapis.com artifactregistry.googleapis.com --project YOUR_PROJECT_ID
  ```

### Build & Push Image
```bash
gcloud artifacts repositories create visitor-counter \
  --repository-format=docker --location=europe-west3 --project=YOUR_PROJECT_ID

gcloud auth configure-docker europe-west3-docker.pkg.dev

IMAGE="europe-west3-docker.pkg.dev/YOUR_PROJECT_ID/visitor-counter/visitor-counter:v1"
docker build --platform linux/amd64 -t "$IMAGE" ./app
docker push "$IMAGE"
```

### Provision GKE & Deploy
```bash
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
# Set project_id in terraform/terraform.tfvars

cd terraform
tofu init
tofu apply

# Configure kubectl
$(tofu output -raw get_credentials_command)

# Deploy the app
sed "s|YOUR_IMAGE_URI|$IMAGE|g" ../k8s/manifest.yaml | kubectl apply -f -
kubectl get svc visitor-counter-svc --watch
```

Test the external IP:
```bash
curl http://<EXTERNAL_IP>/health
curl http://<EXTERNAL_IP>/
```

## 3. Destroy Everything

Delete the Kubernetes `LoadBalancer` first so GCP removes the forwarding rule cleanly, then destroy the cluster and image repository:

```bash
sed "s|YOUR_IMAGE_URI|$IMAGE|g" ../k8s/manifest.yaml | kubectl delete -f -
cd terraform && tofu destroy
gcloud artifacts repositories delete visitor-counter --location=europe-west3 --project=YOUR_PROJECT_ID
```
