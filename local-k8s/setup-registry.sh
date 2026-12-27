#!/usr/bin/env bash
set -euo pipefail

# Deploy a local container registry on the master node (192.168.122.10:5000)
# and configure Docker (host) + containerd (master & worker VMs) to allow HTTP access.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MASTER_IP="${MASTER_IP:-192.168.122.10}"
WORKER_IPS=(${WORKER_IPS:-192.168.122.11})
SSH_USER="${SSH_USER:-rashid}"
SSH_KEY="${SSH_KEY:-$HOME/.ssh/debian}"
REGISTRY="${MASTER_IP}:5000"
SSH_OPTS=(-i "$SSH_KEY" -o StrictHostKeyChecking=accept-new)

echo "==> 1/3 Deploying local registry on master (${MASTER_IP})..."
scp "${SSH_OPTS[@]}" "${SCRIPT_DIR}/registry.yaml" "${SSH_USER}@${MASTER_IP}:~/registry.yaml"
ssh "${SSH_OPTS[@]}" "${SSH_USER}@${MASTER_IP}" \
  "kubectl apply -f ~/registry.yaml && kubectl rollout status deployment/local-registry"

echo "==> 2/3 Configuring host Docker for insecure registry (${REGISTRY})..."
sudo python3 - "$REGISTRY" <<'PY'
import json, os, sys

registry = sys.argv[1]
path = "/etc/docker/daemon.json"
data = {}
if os.path.exists(path) and os.path.getsize(path) > 0:
    with open(path, "r") as f:
        data = json.load(f)

registries = data.setdefault("insecure-registries", [])
if registry not in registries:
    registries.append(registry)

os.makedirs(os.path.dirname(path), exist_ok=True)
with open(path, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
PY
sudo systemctl restart docker

echo "==> 3/3 Configuring containerd on cluster nodes (${MASTER_IP} ${WORKER_IPS[*]})..."
for ip in "$MASTER_IP" "${WORKER_IPS[@]}"; do
  echo "  -> Configuring ${ip}..."
  ssh "${SSH_OPTS[@]}" "${SSH_USER}@${ip}" bash -s -- "$REGISTRY" <<'EOF'
set -euo pipefail
REGISTRY="$1"

sudo mkdir -p "/etc/containerd/certs.d/${REGISTRY}"
sudo tee "/etc/containerd/certs.d/${REGISTRY}/hosts.toml" >/dev/null <<TOML
server = "http://${REGISTRY}"

[host."http://${REGISTRY}"]
  capabilities = ["pull", "resolve", "push"]
  skip_verify = true
TOML

sudo sed -i 's|config_path = ""|config_path = "/etc/containerd/certs.d"|g; s|config_path = '\'''\''|config_path = "/etc/containerd/certs.d"|g' /etc/containerd/config.toml
sudo systemctl restart containerd
EOF
done

echo "Done! Local registry is ready at ${REGISTRY}."
echo "You can now build and push:"
echo "  docker build -t ${REGISTRY}/visitor-counter:latest ./app && docker push ${REGISTRY}/visitor-counter:latest"
