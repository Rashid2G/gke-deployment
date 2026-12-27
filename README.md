# Visitor Counter — Local Kubernetes & GKE

This repo deploys a simple Python Flask **visitor counter** web app (`GET /` increments and returns the visitor count in JSON; `GET /health` returns `{"status": "ok"}`).

- **Containerization:** Docker packages the Flask app from [`app/`](app/).
- **Local deployment:** [`local-k8s/create-k8s-node.sh`](local-k8s/create-k8s-node.sh) uses **libvirt** (`virt-install` + `cloud-init`) and **kubeadm** to spin up local Kubernetes nodes (or Docker to run the app directly).
- **GCP deployment:** **OpenTofu/Terraform** in [`terraform/`](terraform/) provisions a single-node **GKE** cluster, while **gcloud** pushes the image to Artifact Registry and **kubectl** applies [`k8s/manifest.yaml`](k8s/manifest.yaml) to expose it via a `LoadBalancer`.
