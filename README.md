# Visitor Counter — Local Kubernetes & GKE

This repo deploys a simple Python Flask **visitor counter** web app (`GET /` increments and returns the visitor count in JSON; `GET /health` returns `{"status": "ok"}`).

- **Containerization:** Docker packages the Flask app from [`app/`](app/).
- **Local deployment:** [`local-k8s/create-k8s-node.sh`](local-k8s/create-k8s-node.sh) uses **libvirt** (`virt-install` + `cloud-init`) and **kubeadm** to spin up local Kubernetes nodes.
- **GCP deployment:** **OpenTofu/Terraform** in [`terraform/`](terraform/) provisions a single-node **GKE** cluster, while **gcloud** pushes the image to Artifact Registry and **kubectl** applies [`k8s/manifest.yaml`](k8s/manifest.yaml) to expose it via a `LoadBalancer`.

## Local Kubernetes Quickstart

### 1. Create the master and worker VMs
```bash
# Create master and wait for cloud-init, then print the join command
./local-k8s/create-k8s-node.sh master k8s-master-1 -w
ssh -i ~/.ssh/debian rashid@192.168.122.10 'cloud-init status --wait && sudo kubeadm token create --print-join-command'

# Create worker using the printed join command
./local-k8s/create-k8s-node.sh worker k8s-worker-1 -w --join "<join-command>"
ssh -i ~/.ssh/debian rashid@192.168.122.11 'cloud-init status --wait'
```

### 2. Choose how to provide the image

#### Default — Use the prebuilt GHCR image
[`k8s/manifest.yaml`](k8s/manifest.yaml) already uses `ghcr.io/rashid2g/visitor-counter:latest`, so no build or registry setup is needed. Skip straight to **Step 3**.

#### Optional A — Build locally and copy to master & worker (single command)
Build the image on your host, copy it to both nodes, and import it into `containerd`:
```bash
docker build -t visitor-counter:latest ./app && docker save visitor-counter:latest -o /tmp/visitor-counter.tar && for ip in 192.168.122.10 192.168.122.11; do scp -i ~/.ssh/debian /tmp/visitor-counter.tar rashid@$ip:/tmp/ && ssh -i ~/.ssh/debian rashid@$ip 'sudo ctr -n k8s.io images import /tmp/visitor-counter.tar && rm -f /tmp/visitor-counter.tar'; done && rm -f /tmp/visitor-counter.tar
```
When applying the manifest in Step 3, switch the image to `visitor-counter:latest`.

#### Optional B — Local registry on the master
Run the setup script from your host to deploy the registry on `192.168.122.10:5000` and configure Docker (host) and `containerd` (master & worker) for plain HTTP:
```bash
./local-k8s/setup-registry.sh
```
Then build and push the image:
```bash
docker build -t 192.168.122.10:5000/visitor-counter:latest ./app && docker push 192.168.122.10:5000/visitor-counter:latest
```
When applying the manifest in Step 3, switch the image to `192.168.122.10:5000/visitor-counter:latest`.

### 3. Deploy and verify
```bash
scp -i ~/.ssh/debian k8s/manifest.yaml rashid@192.168.122.10:~/manifest.yaml
ssh -i ~/.ssh/debian rashid@192.168.122.10
```
On the master:
```bash
# Only needed if using Optional A or Optional B:
# sed -i 's|ghcr.io/rashid2g/visitor-counter:latest|visitor-counter:latest|g' ~/manifest.yaml                  # Optional A
# sed -i 's|ghcr.io/rashid2g/visitor-counter:latest|192.168.122.10:5000/visitor-counter:latest|g' ~/manifest.yaml  # Optional B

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
