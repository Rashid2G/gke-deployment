# Visitor Counter — Local Kubernetes & GKE

Flask visitor counter app (`GET /`, `GET /health`) containerized with Docker and deployed to local Kubernetes or GKE via OpenTofu/Terraform.

## Structure
- `app/` — Flask app, `requirements.txt`, `Dockerfile`
- `k8s/manifest.yaml` — Kubernetes `Deployment` and `LoadBalancer` `Service`
- `terraform/` — OpenTofu/Terraform config for a single-node GKE cluster
- `local-k8s/` — Libvirt Kubernetes node bootstrap script

## Run Locally
```bash
docker build -t visitor-counter ./app
docker run -p 8080:8080 visitor-counter
```

## Deploy to GKE
```bash
gcloud auth application-default login
gcloud services enable container.googleapis.com artifactregistry.googleapis.com --project YOUR_PROJECT_ID
gcloud artifacts repositories create visitor-counter --repository-format=docker --location=europe-west3 --project=YOUR_PROJECT_ID
gcloud auth configure-docker europe-west3-docker.pkg.dev

IMAGE="europe-west3-docker.pkg.dev/YOUR_PROJECT_ID/visitor-counter/visitor-counter:v1"
docker build --platform linux/amd64 -t "$IMAGE" ./app && docker push "$IMAGE"

cp terraform/terraform.tfvars.example terraform/terraform.tfvars
# Set project_id in terraform/terraform.tfvars

cd terraform && tofu init && tofu apply
$(tofu output -raw get_credentials_command)
sed "s|YOUR_IMAGE_URI|$IMAGE|g" ../k8s/manifest.yaml | kubectl apply -f -
```

## Destroy
```bash
sed "s|YOUR_IMAGE_URI|$IMAGE|g" ../k8s/manifest.yaml | kubectl delete -f -
cd terraform && tofu destroy
gcloud artifacts repositories delete visitor-counter --location=europe-west3 --project=YOUR_PROJECT_ID
```
