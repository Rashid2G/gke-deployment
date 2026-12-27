# Visitor Counter — Local Kubernetes & GKE

This repo deploys a simple Python Flask **visitor counter** web app (`GET /` increments and returns the visitor count in JSON; `GET /health` returns `{"status": "ok"}`).

- **Containerization:** Docker packages the Flask app from [`app/`](app/).
- **Local deployment:** [`local-k8s/create-k8s-node.sh`](local-k8s/create-k8s-node.sh) uses **libvirt** (`virt-install` + `cloud-init`) and **kubeadm** to spin up local Kubernetes nodes (or Docker to run the app directly).
- **GCP deployment:** **OpenTofu/Terraform** in [`terraform/`](terraform/) provisions a single-node **GKE** cluster, while **gcloud** pushes the image to Artifact Registry and **kubectl** applies [`k8s/manifest.yaml`](k8s/manifest.yaml) to expose it via a `LoadBalancer`.

## Local Kubernetes Quickstart

### 1. Create the master and worker VMs
```bash
# Create master and get the join command
./local-k8s/create-k8s-node.sh master k8s-master-1 -w
ssh -i ~/.ssh/debian rashid@192.168.122.10 'cloud-init status --wait && kubeadm token create --print-join-command'

# Create worker using the printed join command
./local-k8s/create-k8s-node.sh worker k8s-worker-1 -w --join "<join-command>"
ssh -i ~/.ssh/debian rashid@192.168.122.11 'cloud-init status --wait'
```

### 2. Deploy the image (pick one option)

#### Option A — Local registry on the master (single command)
Deploy the registry on `192.168.122.10:5000`:
```bash
scp -i ~/.ssh/debian local-k8s/registry.yaml rashid@192.168.122.10:~/registry.yaml && ssh -i ~/.ssh/debian rashid@192.168.122.10 'kubectl apply -f ~/registry.yaml && kubectl rollout status deployment/local-registry'
```
*(One-time setup for plain HTTP: add `"insecure-registries": ["192.168.122.10:5000"]` to host `/etc/docker/daemon.json` and restart Docker; on both nodes add `/etc/containerd/certs.d/192.168.122.10:5000/hosts.toml` and set `config_path = '/etc/containerd/certs.d'` in `/etc/containerd/config.toml`.)*

Then build & push from host:
```bash
docker build -t 192.168.122.10:5000/visitor-counter:latest ./app && docker push 192.168.122.10:5000/visitor-counter:latest
```

#### Option B — GitHub Container Registry (GHCR, no local registry needed)
**Via GitHub Actions** (pushes to `master` touching `app/` publish `ghcr.io/rashid2g/visitor-counter:latest` automatically via [`.github/workflows/docker-publish.yml`](.github/workflows/docker-publish.yml)):
```bash
gh workflow run docker-publish.yml
```

**Via your host machine** (using `gh` CLI):
```bash
gh auth refresh -s write:packages
gh auth token | docker login ghcr.io -u Rashid2G --password-stdin
docker build -t ghcr.io/rashid2g/visitor-counter:latest ./app
docker push ghcr.io/rashid2g/visitor-counter:latest
```

### 3. Update the manifest, apply, and verify
```bash
scp -i ~/.ssh/debian k8s/manifest.yaml rashid@192.168.122.10:~/manifest.yaml
ssh -i ~/.ssh/debian rashid@192.168.122.10
sed -i "s|YOUR_IMAGE_URI|192.168.122.10:5000/visitor-counter:latest|g" ~/manifest.yaml  # or ghcr.io/rashid2g/visitor-counter:latest
kubectl apply -f ~/manifest.yaml
kubectl rollout status deployment/visitor-counter
kubectl get pods,svc -o wide
```

### 4. Test the app
Because local `kubeadm` has no cloud `LoadBalancer`, `EXTERNAL-IP` stays `<pending>`. Test using the allocated NodePort shown in `kubectl get svc` (e.g. `80:32572/TCP`):
```bash
curl http://192.168.122.11:<NODE_PORT>/health
curl http://192.168.122.11:<NODE_PORT>/
```
