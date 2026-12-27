# Visitor Counter — Local Kubernetes & GKE

This repo deploys a simple Python Flask **visitor counter** web app (`GET /` increments and returns the visitor count in JSON; `GET /health` returns `{"status": "ok"}`).

- **Containerization:** Docker packages the Flask app from [`app/`](app/).
- **Local deployment:** [`local-k8s/create-k8s-node.sh`](local-k8s/create-k8s-node.sh) uses **libvirt** (`virt-install` + `cloud-init`) and **kubeadm** to spin up local Kubernetes nodes (or Docker to run the app directly).
- **GCP deployment:** **OpenTofu/Terraform** in [`terraform/`](terraform/) provisions a single-node **GKE** cluster, while **gcloud** pushes the image to Artifact Registry and **kubectl** applies [`k8s/manifest.yaml`](k8s/manifest.yaml) to expose it via a `LoadBalancer`.

## Local Kubernetes Quickstart

### 1. Create the master VM and get the join command
```bash
./local-k8s/create-k8s-node.sh master k8s-master-1 -w
ssh -i ~/.ssh/debian rashid@<MASTER_IP>
cloud-init status --wait
kubeadm token create --print-join-command
```

### 2. Create the worker VM
```bash
./local-k8s/create-k8s-node.sh worker k8s-worker-1 -w --join "<join-command>"
ssh -i ~/.ssh/debian rashid@<WORKER_IP> 'cloud-init status --wait'
```

### 3. Host a local registry on the master (port `5000`)
Copy [`local-k8s/registry.yaml`](local-k8s/registry.yaml) to the master and apply it:
```bash
scp -i ~/.ssh/debian local-k8s/registry.yaml rashid@<MASTER_IP>:~/registry.yaml
```
On the master:
```bash
kubectl apply -f ~/registry.yaml
kubectl rollout status deployment/local-registry
```

### 4. Allow the insecure HTTP registry (local only)
On the **host**, edit `/etc/docker/daemon.json` and add:
```json
{
  "insecure-registries": ["<MASTER_IP>:5000"]
}
```
Then restart Docker:
```bash
sudo systemctl restart docker
```

On the **master and worker**, create `/etc/containerd/certs.d/<MASTER_IP>:5000/hosts.toml` with:
```toml
server = "http://<MASTER_IP>:5000"

[host."http://<MASTER_IP>:5000"]
  capabilities = ["pull", "resolve"]
```
In `/etc/containerd/config.toml`, change `config_path = ''` to `config_path = '/etc/containerd/certs.d'` (under `[plugins.'io.containerd.cri.v1.images'.registry]`), then restart `containerd`:
```bash
sudo systemctl restart containerd
```

### 5. Build, push, and verify the image (from host)
```bash
docker build -t <MASTER_IP>:5000/visitor-counter:latest ./app
docker push <MASTER_IP>:5000/visitor-counter:latest
curl http://<MASTER_IP>:5000/v2/_catalog
```

### 6. Update the manifest, apply, and verify
```bash
scp -i ~/.ssh/debian k8s/manifest.yaml rashid@<MASTER_IP>:~/manifest.yaml
ssh -i ~/.ssh/debian rashid@<MASTER_IP>
sed -i "s|YOUR_IMAGE_URI|<MASTER_IP>:5000/visitor-counter:latest|g" ~/manifest.yaml
kubectl apply -f ~/manifest.yaml
kubectl rollout status deployment/visitor-counter
kubectl get pods,svc -o wide
```

### 7. Test the app
Because local `kubeadm` has no cloud `LoadBalancer`, `EXTERNAL-IP` stays `<pending>`. Test using the allocated NodePort shown in `kubectl get svc` (e.g. `80:32572/TCP`):
```bash
curl http://<WORKER_IP>:<NODE_PORT>/health
curl http://<WORKER_IP>:<NODE_PORT>/
```
