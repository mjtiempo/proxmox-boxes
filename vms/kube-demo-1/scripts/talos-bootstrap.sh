#!/usr/bin/env bash
# Take the two Talos VMs from maintenance mode to a working cluster.
#
# Run by Terraform (terraform_data.talos_bootstrap -> local-exec) or by hand:
#   CP_MAC=BC:24:11:.. WORKER_MAC=BC:24:11:.. ./scripts/talos-bootstrap.sh
#
# Steps: find the DHCP addresses by MAC -> gen machine configs (once) ->
# apply-config to both nodes -> wait for install+reboot -> bootstrap etcd ->
# write kubeconfig -> optional CNI -> wait for Ready.
#
# Re-running is safe: if the cluster answers, it prints status and exits 0.
set -euo pipefail

log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[warn]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[fail]\033[0m %s\n' "$*" >&2; exit 1; }

CLUSTER_NAME="${CLUSTER_NAME:-kube-demo-1}"
OUT_DIR="${OUT_DIR:-$(cd "$(dirname "$0")/.." && pwd)/_out}"
INSTALL_DISK="${INSTALL_DISK:-/dev/sda}"
INSTALL_CNI="${INSTALL_CNI:-true}"
INSTALL_CNI_URL="${INSTALL_CNI_URL:-https://github.com/flannel-io/flannel/releases/latest/download/kube-flannel.yml}"
TIMEOUT_SEC="${TIMEOUT_SEC:-900}"
CP_MAC="${CP_MAC:-}"
WORKER_MAC="${WORKER_MAC:-}"
CP_IP="${CP_IP:-}"
WORKER_IP="${WORKER_IP:-}"

TALOSCONFIG="$OUT_DIR/talosconfig"
KUBECONFIG_OUT="$OUT_DIR/kubeconfig"

command -v talosctl >/dev/null || die "talosctl not installed"
command -v kubectl  >/dev/null || die "kubectl not installed"
mkdir -p "$OUT_DIR"

# ---------------------------------------------------------------------------
# 1. locate the nodes (DHCP: MAC -> IP)
# ---------------------------------------------------------------------------
IFACE="$(ip route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}')"
[[ -n $IFACE ]] || die "cannot determine the LAN interface"
SUBNET_BASE="$(ip -o -4 addr show dev "$IFACE" | awk '{print $4}' | head -1 | cut -d/ -f1 | cut -d. -f1-3)"
[[ -n $SUBNET_BASE ]] || die "cannot determine the subnet of $IFACE"

# note: `ip neigh show dev X` drops the "dev" column, so locate the MAC by the
# lladdr keyword instead of a fixed field number.
neigh_ip() {
  ip neigh show dev "$IFACE" | awk -v m="${1,,}" '
    { for (i = 1; i < NF; i++) if ($i == "lladdr" && tolower($(i + 1)) == m) { print $1; exit } }'
}

sweep() { # populate the neighbour table; talosctl cannot help us here
  local i
  for i in $(seq 1 254); do ping -c1 -W1 "$SUBNET_BASE.$i" >/dev/null 2>&1 & done
  wait
}

resolve() { # mac label deadline
  local mac="${1,,}" label="$2" deadline=$((SECONDS + ${3:-120})) ip
  while (( SECONDS < deadline )); do
    sweep
    ip="$(neigh_ip "$mac")"
    [[ -n $ip ]] && { printf '%s' "$ip"; return 0; }
    sleep 5
  done
  return 1
}

if [[ -z $CP_IP ]]; then
  [[ -n $CP_MAC ]] || die "CP_MAC or CP_IP must be set"
  log "looking up control plane by MAC $CP_MAC on $IFACE ($SUBNET_BASE.0/24)"
  CP_IP="$(resolve "$CP_MAC" controlplane 180)" || die "control plane MAC never answered — is the VM running and on $IFACE?"
fi
if [[ -z $WORKER_IP ]]; then
  [[ -n $WORKER_MAC ]] || die "WORKER_MAC or WORKER_IP must be set"
  log "looking up worker by MAC $WORKER_MAC"
  WORKER_IP="$(resolve "$WORKER_MAC" worker 180)" || die "worker MAC never answered"
fi
log "control plane: $CP_IP"
log "worker:        $WORKER_IP"

# talosctl needs an endpoint *and* a node; the generated talosconfig carries
# neither, so set both here (idempotent).
set_endpoint() {
  talosctl --talosconfig "$TALOSCONFIG" config endpoint "$CP_IP" >/dev/null 2>&1 || true
  talosctl --talosconfig "$TALOSCONFIG" config node "$CP_IP" >/dev/null 2>&1 || true
}
tctl() { talosctl --talosconfig "$TALOSCONFIG" -e "$CP_IP" "$@"; }

wait_port() { # ip port label
  local deadline=$((SECONDS + 180)) ip=$1 port=$2 label=$3
  while (( SECONDS < deadline )); do
    nc -z -w2 "$ip" "$port" 2>/dev/null && return 0
    sleep 3
  done
  die "$label at $ip:$port never came up (maintenance mode should expose :50000)"
}

# ---------------------------------------------------------------------------
# 2. machine configs (only generated once: they *are* the cluster identity)
# ---------------------------------------------------------------------------
if [[ ! -f $TALOSCONFIG ]]; then
  log "generating machine configs for $CLUSTER_NAME (endpoint https://$CP_IP:6443)"
  talosctl gen config "$CLUSTER_NAME" "https://$CP_IP:6443" \
    --install-disk "$INSTALL_DISK" \
    --output-dir "$OUT_DIR" >/dev/null
  chmod 600 "$TALOSCONFIG" "$OUT_DIR"/controlplane.yaml "$OUT_DIR"/worker.yaml
  set_endpoint
else
  warn "reusing existing configs in $OUT_DIR (regenerating would create a new cluster identity)"
  baked="$(awk '/^[[:space:]]*endpoints:/{f=1; next} f && /^[[:space:]]*-/{gsub(/[[:space:]-]/, "", $0); print; exit}' "$TALOSCONFIG")"
  [[ $baked == "$CP_IP" ]] || warn "talosconfig endpoint ($baked) != current control plane IP ($CP_IP); the API cert SANs are baked at generation time — reserve the DHCP lease or regenerate and reset the nodes"
  set_endpoint
fi

# ---------------------------------------------------------------------------
# 3. apply config (maintenance mode -> installed, configured node)
# ---------------------------------------------------------------------------
node_configured() { talosctl --talosconfig "$TALOSCONFIG" -e "$1" -n "$1" version >/dev/null 2>&1; }

apply_node() { # ip file label
  local ip=$1 file=$2 label=$3 out
  if node_configured "$ip"; then
    warn "$label ($ip) is already configured, skipping apply"
    return 0
  fi
  log "applying $label config to $ip"
  if ! out="$(talosctl apply-config --insecure -e "$ip" -n "$ip" -f "$file" 2>&1)"; then
    if grep -qiE "already (configured|bootstrapped)|not in maintenance|certificate" <<<"$out"; then
      warn "$label refused insecure apply (already configured?)"
    else
      die "apply-config failed for $label: $out"
    fi
  fi
}

wait_port "$CP_IP" 50000 "control plane maintenance API"
apply_node "$CP_IP" "$OUT_DIR/controlplane.yaml" "control plane"
wait_port "$WORKER_IP" 50000 "worker maintenance API"
apply_node "$WORKER_IP" "$OUT_DIR/worker.yaml" "worker"

# ---------------------------------------------------------------------------
# 4. wait for the install + reboot to settle (the maintenance API on :50000
#    starts demanding a client cert once the node has its machine config) (maintenance API closes, the
#    authenticated API on :50000 reopens only after the node is configured)
# ---------------------------------------------------------------------------
log "waiting for the control plane to finish installing (up to ${TIMEOUT_SEC}s)"
deadline=$((SECONDS + TIMEOUT_SEC))
until tctl -n "$CP_IP" version >/dev/null 2>&1; do
  (( SECONDS < deadline )) || die "control plane never came back after install"
  sleep 5
done
log "control plane is up"

# ---------------------------------------------------------------------------
# 5. bootstrap etcd (exactly once)
# ---------------------------------------------------------------------------
log "bootstrapping etcd on $CP_IP"
if ! out="$(tctl -n "$CP_IP" bootstrap 2>&1)"; then
  if grep -qiE "already|not in a bootstrappable state" <<<"$out"; then
    warn "etcd already bootstrapped"
  else
    die "bootstrap failed: $out"
  fi
fi

# ---------------------------------------------------------------------------
# 6. kubeconfig
# ---------------------------------------------------------------------------
log "writing kubeconfig"
tctl kubeconfig "$KUBECONFIG_OUT" -e "$CP_IP" --force >/dev/null
chmod 600 "$KUBECONFIG_OUT"

# ---------------------------------------------------------------------------
# 7. CNI (Talos ships none: nodes stay NotReady until one is installed)
# ---------------------------------------------------------------------------
if [[ ${INSTALL_CNI,,} == "true" ]]; then
  log "waiting for the Kubernetes API"
  deadline=$((SECONDS + 300))
  until kubectl --kubeconfig "$KUBECONFIG_OUT" get ns kube-system >/dev/null 2>&1; do
    (( SECONDS < deadline )) || die "the Kubernetes API never answered on $CP_IP:6443"
    sleep 5
  done

  if kubectl --kubeconfig "$KUBECONFIG_OUT" get ns kube-flannel >/dev/null 2>&1 \
    || kubectl --kubeconfig "$KUBECONFIG_OUT" get ds -n kube-system --no-headers 2>/dev/null | grep -qi "cilium\|flannel\|calico\|weave"; then
    log "CNI already present"
  else
    log "installing flannel (pod CIDR 10.244.0.0/16 matches the Talos default)"
    kubectl --kubeconfig "$KUBECONFIG_OUT" apply --validate=false -f "$INSTALL_CNI_URL" >/dev/null \
      || warn "CNI apply failed; nodes will stay NotReady until you install one"
  fi
fi

# ---------------------------------------------------------------------------
# 8. wait for nodes
# ---------------------------------------------------------------------------
log "waiting for both nodes to register"
deadline=$((SECONDS + TIMEOUT_SEC))
until [[ "$(kubectl --kubeconfig "$KUBECONFIG_OUT" get nodes --no-headers 2>/dev/null | wc -l)" -ge 2 ]]; do
  (( SECONDS < deadline )) || { kubectl --kubeconfig "$KUBECONFIG_OUT" get nodes -o wide || true; die "the worker never registered"; }
  sleep 5
done

log "waiting for all nodes to be Ready (CNI required)"
if ! kubectl --kubeconfig "$KUBECONFIG_OUT" wait --for=condition=Ready nodes --all --timeout="${TIMEOUT_SEC}s" >/dev/null 2>&1; then
  kubectl --kubeconfig "$KUBECONFIG_OUT" get nodes -o wide || true
  die "nodes did not become Ready (CNI installed? node can pull images?)"
fi

log "cluster is up"
kubectl --kubeconfig "$KUBECONFIG_OUT" get nodes -o wide
cat <<EOF

  export KUBECONFIG=$KUBECONFIG_OUT
  export TALOSCONFIG=$TALOSCONFIG
  kubectl get pods -A

EOF
