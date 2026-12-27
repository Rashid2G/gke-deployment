#!/usr/bin/env bash
set -euo pipefail

# Create a Kubernetes master or worker VM in libvirt from the Ubuntu cloud image
# with containerd (SystemdCgroup=true), sysctl/kernel modules, and kubeadm/kubelet/kubectl.

BASE_IMG="/var/lib/libvirt/images/ubuntu26-resolute-server-cloudimg-amd64.img"
IMG_DIR="/var/lib/libvirt/images"
OS_VARIANT="ubuntu24.04"
SSH_PUB_KEY="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPEonajmKXlfqa4zV0mS8Qi6lTGO+bYopyf9eqUz+Mzo"
# Password: "password"
PASSWD_HASH='$6$h.wz0gLbb0/Mhurf$lBHwyU0J8wct0buitjpYTKQah8COUR34H9YX7vUIyUSi8MsjXT5T3ElLeBEYssJqGZAx00CgMoErVElv5oY4c1'

MEMORY=2048
VCPUS=2
DISK_SIZE="30G"
K8S_VERSION="1.32"
POD_CIDR="10.244.0.0/16"
MASTER_DEFAULT_IP="192.168.122.10"
WORKER_DEFAULT_IP="192.168.122.11"
GATEWAY="192.168.122.1"
DNS_SERVER="192.168.122.1"
STATIC_IP=""
INIT_CLUSTER=""
JOIN_CMD=""
WAIT_IP=false
FORCE=false

usage() {
  cat <<EOF
Usage: $(basename "$0") <master|worker> [vm-name] [options]

Arguments:
  master|worker          Node role (required)
  vm-name                VM and disk name (default: k8s-master-1 or k8s-worker-1)

Options:
  -m, --memory MB        RAM in MB (default: ${MEMORY})
  -c, --vcpus N          vCPU count (default: ${VCPUS})
  -d, --disk SIZE        Disk size (default: ${DISK_SIZE})
  -k, --k8s-version VER  Kubernetes minor version (default: ${K8S_VERSION})
      --ip IP            Static IPv4 address (default: ${MASTER_DEFAULT_IP} for master, ${WORKER_DEFAULT_IP} for worker)
      --init             (master only) Run kubeadm init, copy admin.conf, and install Flannel (default for master)
      --no-init          (master only) Skip kubeadm init and Flannel installation
      --join "CMD"       (worker only) Run the given kubeadm join command after setup
  -w, --wait             Wait for VM to get an IP address via DHCP
  -f, --force            Destroy existing VM and disk with the same name before creating
  -h, --help             Show this help

Examples:
  $(basename "$0") master k8s-master-1 -w
  $(basename "$0") worker k8s-worker-1 -w
  $(basename "$0") worker k8s-worker-2 --join "kubeadm join 192.168.122.10:6443 --token ... --discovery-token-ca-cert-hash ..." -w
EOF
}

if [[ $# -lt 1 ]]; then
  usage
  exit 1
fi

if [[ "$1" == "-h" || "$1" == "--help" ]]; then
  usage
  exit 0
fi

ROLE="$1"
shift

if [[ "$ROLE" != "master" && "$ROLE" != "worker" ]]; then
  echo "Error: first argument must be 'master' or 'worker' (got '$ROLE')." >&2
  usage
  exit 1
fi

VM_NAME=""
if [[ $# -gt 0 && "$1" != -* ]]; then
  VM_NAME="$1"
  shift
fi

if [[ -z "$VM_NAME" ]]; then
  if [[ "$ROLE" == "master" ]]; then
    VM_NAME="k8s-master-1"
  else
    VM_NAME="k8s-worker-1"
  fi
fi

while [[ $# -gt 0 ]]; do
  case "$1" in
    -m|--memory)
      MEMORY="$2"; shift 2 ;;
    -c|--vcpus)
      VCPUS="$2"; shift 2 ;;
    -d|--disk)
      DISK_SIZE="$2"; shift 2 ;;
    -k|--k8s-version)
      K8S_VERSION="$2"; shift 2 ;;
    --ip)
      STATIC_IP="$2"; shift 2 ;;
    --init)
      INIT_CLUSTER=true; shift ;;
    --no-init)
      INIT_CLUSTER=false; shift ;;
    --join)
      JOIN_CMD="$2"; shift 2 ;;
    -w|--wait)
      WAIT_IP=true; shift ;;
    -f|--force)
      FORCE=true; shift ;;
    -h|--help)
      usage; exit 0 ;;
    *)
      echo "Unknown option: $1" >&2
      usage
      exit 1 ;;
  esac
done

if [[ -z "$STATIC_IP" ]]; then
  if [[ "$ROLE" == "master" ]]; then
    STATIC_IP="$MASTER_DEFAULT_IP"
  else
    STATIC_IP="$WORKER_DEFAULT_IP"
  fi
fi

if [[ -z "$INIT_CLUSTER" ]]; then
  if [[ "$ROLE" == "master" ]]; then
    INIT_CLUSTER=true
  else
    INIT_CLUSTER=false
  fi
elif [[ "$INIT_CLUSTER" == true && "$ROLE" != "master" ]]; then
  echo "Error: --init is only valid for 'master' nodes." >&2
  exit 1
fi

if [[ -n "$JOIN_CMD" && "$ROLE" != "worker" ]]; then
  echo "Error: --join is only valid for 'worker' nodes." >&2
  exit 1
fi

if [[ ! -f "$BASE_IMG" ]]; then
  echo "Error: base image not found at $BASE_IMG" >&2
  exit 1
fi

DISK_PATH="${IMG_DIR}/${VM_NAME}.qcow2"
HOSTNAME="${VM_NAME#k8s-}"

if sudo virsh dominfo "$VM_NAME" &>/dev/null; then
  if [[ "$FORCE" == true ]]; then
    echo "Removing existing VM '$VM_NAME'..."
    sudo virsh destroy "$VM_NAME" &>/dev/null || true
    sudo virsh undefine "$VM_NAME" --remove-all-storage &>/dev/null || sudo virsh undefine "$VM_NAME"
  else
    echo "Error: VM '$VM_NAME' already exists. Use --force to replace it." >&2
    exit 1
  fi
fi

if [[ -e "$DISK_PATH" ]]; then
  if [[ "$FORCE" == true ]]; then
    echo "Removing existing disk '$DISK_PATH'..."
    sudo rm -f "$DISK_PATH"
  else
    echo "Error: disk '$DISK_PATH' already exists. Use --force to replace it or choose another name." >&2
    exit 1
  fi
fi

USER_DATA_FILE="$(mktemp --suffix=-cloud-init.yaml)"
NETWORK_CONFIG_FILE="$(mktemp --suffix=-network-config.yaml)"
trap 'rm -f "$USER_DATA_FILE" "$NETWORK_CONFIG_FILE"' EXIT

cat > "$NETWORK_CONFIG_FILE" <<EOF
version: 2
ethernets:
  default-nic:
    match:
      driver: virtio*
    dhcp4: false
    addresses:
      - ${STATIC_IP}/24
    routes:
      - to: default
        via: ${GATEWAY}
    nameservers:
      addresses:
        - ${DNS_SERVER}
EOF

cat > "$USER_DATA_FILE" <<EOF
#cloud-config
hostname: ${HOSTNAME}
manage_etc_hosts: true

users:
  - name: rashid
    groups: [sudo]
    shell: /bin/bash
    sudo: ['ALL=(ALL) NOPASSWD:ALL']
    lock_passwd: false
    passwd: "${PASSWD_HASH}"
    ssh_authorized_keys:
      - ${SSH_PUB_KEY}

ssh_pwauth: true

packages:
  - curl
  - vim
  - ufw
  - containerd
  - apt-transport-https
  - ca-certificates
  - gpg

write_files:
  - path: /etc/modules-load.d/k8s.conf
    permissions: "0644"
    content: |
      overlay
      br_netfilter
  - path: /etc/sysctl.d/99-k8s.conf
    permissions: "0644"
    content: |
      net.bridge.bridge-nf-call-iptables  = 1
      net.bridge.bridge-nf-call-ip6tables = 1
      net.ipv4.ip_forward                 = 1

runcmd:
  - modprobe overlay
  - modprobe br_netfilter
  - sysctl --system
  - swapoff -a
  - sed -i '/\sswap\s/d' /etc/fstab
  - mkdir -p /etc/containerd
  - containerd config default > /etc/containerd/config.toml
  - sed -i 's/SystemdCgroup = false/SystemdCgroup = true/g' /etc/containerd/config.toml
  - systemctl restart containerd
  - systemctl enable containerd
  - mkdir -p -m 755 /etc/apt/keyrings
  - curl -fsSL https://pkgs.k8s.io/core:/stable:/v${K8S_VERSION}/deb/Release.key | gpg --dearmor -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
  - echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v${K8S_VERSION}/deb/ /" > /etc/apt/sources.list.d/kubernetes.list
  - apt-get update
  - apt-get install -y kubelet kubeadm kubectl
  - apt-mark hold kubelet kubeadm kubectl
  - systemctl enable --now kubelet
EOF

if [[ "$INIT_CLUSTER" == true ]]; then
  cat >> "$USER_DATA_FILE" <<EOF
  - kubeadm init --pod-network-cidr=${POD_CIDR}
  - mkdir -p /home/rashid/.kube
  - cp /etc/kubernetes/admin.conf /home/rashid/.kube/config
  - chown -R rashid:rashid /home/rashid/.kube
  - su - rashid -c "kubectl apply -f https://github.com/flannel-io/flannel/releases/latest/download/kube-flannel.yml"
EOF
fi

if [[ -n "$JOIN_CMD" ]]; then
  cat >> "$USER_DATA_FILE" <<EOF
  - ${JOIN_CMD}
EOF
fi

echo "Creating qcow2 disk: $DISK_PATH ($DISK_SIZE)..."
sudo qemu-img create -f qcow2 -F qcow2 -b "$BASE_IMG" "$DISK_PATH" "$DISK_SIZE"

echo "Creating VM: $VM_NAME (role=$ROLE, hostname=$HOSTNAME, ip=$STATIC_IP, mem=${MEMORY}MB, vcpus=$VCPUS, k8s=v${K8S_VERSION})..."
sudo virt-install \
  --name "$VM_NAME" \
  --memory "$MEMORY" \
  --vcpus "$VCPUS" \
  --cpu host-passthrough \
  --disk "path=${DISK_PATH},format=qcow2" \
  --os-variant "$OS_VARIANT" \
  --import \
  --cloud-init "user-data=${USER_DATA_FILE},network-config=${NETWORK_CONFIG_FILE}" \
  --network network=default \
  --graphics none \
  --noautoconsole

if [[ "$WAIT_IP" == true ]]; then
  echo "VM '$VM_NAME' static IP: $STATIC_IP"
  echo "SSH: ssh -i ~/.ssh/debian rashid@${STATIC_IP}"
fi

echo "Done! Cloud-init is finishing package installation inside '$VM_NAME'."
echo "Check cloud-init progress after SSH with: cloud-init status --wait"
if [[ "$ROLE" == "master" && "$INIT_CLUSTER" == false ]]; then
  cat <<EOF

Next steps on the master once cloud-init finishes:
  sudo kubeadm init --pod-network-cidr=${POD_CIDR}
  mkdir -p \$HOME/.kube
  sudo cp -i /etc/kubernetes/admin.conf \$HOME/.kube/config
  sudo chown \$(id -u):\$(id -g) \$HOME/.kube/config
  kubectl apply -f https://github.com/flannel-io/flannel/releases/latest/download/kube-flannel.yml
EOF
fi

