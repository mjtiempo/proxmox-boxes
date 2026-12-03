#!/usr/bin/env bash
# Turn Proxmox-hosted Talos VMs into a working cluster.
#
# Run by modules/talos-cluster (terraform_data -> local-exec) or by hand:
#   NODES="cp-1|controlplane|BC:24:11:00:00:6E|192.168.1.240/24" \
#     CLUSTER_NAME=demo ./scripts/talos-bootstrap.sh
#
# Design notes:
#   * Cluster identity lives in $OUT_DIR/secrets.yaml and is generated exactly
#     once. talosconfig and the per-node machine configs are *derived* from it
#     and re-rendered on every run, so endpoint/address changes stay in sync
#     without ever creating a new cluster.
#   * Each node gets its static address through a generation-time patch. A
#     runtime `apply-config --config-patch` cannot be used: on multi-document
#     configs (Talos 1.14) it fails with ".machine.network.nameservers is
#     already set in v1alpha1 config".
#   * While a node has no config it sits in maintenance mode on a temporary
#     DHCP lease, so nodes are found by MAC before being configured.
set -uo pipefail

log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[warn]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[fail]\033[0m %s\n' "$*" >&2; exit 1; }

CLUSTER_NAME="${CLUSTER_NAME:-talos-cluster}"
NODES="${NODES:-}"
GATEWAY="${GATEWAY:-192.168.1.1}"
OUT_DIR="${OUT_DIR:-$(cd "$(dirname "$0")/.." && pwd)/_out}"
INSTALL_DISK="${INSTALL_DISK:-/dev/sda}"
INSTALL_CNI="${INSTALL_CNI:-false}"
INSTALL_CNI_URL="${INSTALL_CNI_URL:-https://github.com/flannel-io/flannel/releases/latest/download/kube-flannel.yml}"
TIMEOUT_SEC="${TIMEOUT_SEC:-900}"

TALOSCONFIG="$OUT_DIR/talosconfig"
SECRETS="$OUT_DIR/secrets.yaml"
KUBECONFIG_OUT="$OUT_DIR/kubeconfig"

command -v talosctl >/dev/null || die "talosctl not installed"
command -v kubectl  >/dev/null || die "kubectl not installed"
[[ -n $NODES ]] || die "NODES is empty (expected \"name|role|mac|cidr\" records)"
mkdir -p "$OUT_DIR"

strip_cidr() { printf '%s' "${1%%/*}"; }

# ---------------------------------------------------------------------------
# parse nodes, pick the control plane that becomes the API endpoint
# ---------------------------------------------------------------------------
NODE_NAMES=(); NODE_ROLES=(); NODE_MACS=(); NODE_CIDRS=()
read -r -a records <<<"$NODES"
for rec in "${records[@]}"; do
  IFS='|' read -r name role mac cidr <<<"$rec"
  [[ -n ${name:-} && -n ${role:-} && -n ${mac:-} && -n ${cidr:-} ]] || die "malformed NODES record: $rec"
  [[ $role == "controlplane" || $role == "worker" ]] || die "unknown role '$role' for $name"
  NODE_NAMES+=("$name"); NODE_ROLES+=("$role"); NODE_MACS+=("${mac,,}"); NODE_CIDRS+=("$cidr")
done

CP_IP=""
for i in "${!NODE_ROLES[@]}"; do
  if [[ ${NODE_ROLES[$i]} == "controlplane" ]]; then CP_IP="$(strip_cidr "${NODE_CIDRS[$i]}")"; break; fi
done
[[ -n $CP_IP ]] || die "no controlplane node in NODES"
ENDPOINT="https://$CP_IP:6443"

log "cluster $CLUSTER_NAME, endpoint $ENDPOINT"
for i in "${!NODE_NAMES[@]}"; do
  log "  ${NODE_ROLES[$i]}: ${NODE_NAMES[$i]} ${NODE_CIDRS[$i]} (${NODE_MACS[$i]})"
done

# ---------------------------------------------------------------------------
# cluster identity (generated once) + derived configs (re-rendered each run)
# ---------------------------------------------------------------------------
if [[ ! -f $SECRETS ]]; then
  log "generating cluster secrets (the cluster identity)"
  talosctl gen secrets -o "$SECRETS" >/dev/null || die "talosctl gen secrets failed"
  chmod 600 "$SECRETS"
else
  log "reusing cluster identity from $SECRETS"
fi

log "rendering talosconfig for $ENDPOINT"
talosctl gen config "$CLUSTER_NAME" "$ENDPOINT" \
  --with-secrets "$SECRETS" --output-dir "$OUT_DIR" --output-types talosconfig --force >/dev/null \
  || die "talosctl gen config (talosconfig) failed"
chmod 600 "$TALOSCONFIG"

talosctl --talosconfig "$TALOSCONFIG" config endpoint "$CP_IP" >/dev/null 2>&1
talosctl --talosconfig "$TALOSCONFIG" config node "$CP_IP" >/dev/null 2>&1
tctl() { talosctl --talosconfig "$TALOSCONFIG" -e "$CP_IP" "$@"; }

# ---------------------------------------------------------------------------
# static addressing, applied as a generation-time patch
# ---------------------------------------------------------------------------
render_node_config() { # role cidr mac dir
  local role=$1 cidr=$2 mac=$3 dir=$4
  mkdir -p "$dir"
  {
    printf 'machine:\n  network:\n'
    # dhcp stays on: it supplies DNS (machine.network.nameservers cannot be set
    # at all in Talos 1.14 multi-doc configs — the node rejects the config with
    # ".machine.network.nameservers is already set in v1alpha1 config"). The
    # static address is what makes the API endpoint stable.
    cat <<EOF
    interfaces:
      - deviceSelector:
          hardwareAddr: $mac
        dhcp: true
        addresses:
          - $cidr
        routes:
          - network: 0.0.0.0/0
            gateway: $GATEWAY
EOF
    # NOTE: machine.kubelet.* (e.g. nodeIP.validSubnets, to stop the kubelet
    # registering the DHCP address) cannot be set here — Talos 1.14 rejects it
    # with "kubelet config is already set in v1alpha1 config". Pin the node IP
    # with a DHCP reservation instead.
  } >"$dir/patch.yaml"

  talosctl gen config "$CLUSTER_NAME" "$ENDPOINT" \
    --with-secrets "$SECRETS" --output-dir "$dir" --output-types "$role" \
    --config-patch "@$dir/patch.yaml" --force >/dev/null || die "gen config failed for $dir"
  chmod 600 "$dir/$role.yaml"
}

# ---------------------------------------------------------------------------
# discovery: maintenance-mode nodes answer on a temporary DHCP lease.
# `ip neigh show dev X` omits the dev column, so match on the lladdr keyword.
# ---------------------------------------------------------------------------
IFACE="$(ip route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}')"
[[ -n $IFACE ]] || die "cannot determine the LAN interface"
SUBNET_BASE="$(ip -o -4 addr show dev "$IFACE" | awk '{print $4}' | head -1 | cut -d/ -f1 | cut -d. -f1-3)"
[[ -n $SUBNET_BASE ]] || die "cannot determine the subnet of $IFACE"

sweep() {
  local i
  for i in $(seq 1 254); do ping -c1 -W1 "$SUBNET_BASE.$i" >/dev/null 2>&1 & done
  wait
}

neigh_ip() { # mac — every plausible IPv4 seen for this MAC
  ip neigh show dev "$IFACE" | awk -v m="${1,,}" '
    { for (i = 1; i < NF; i++) if ($i == "lladdr" && tolower($(i + 1)) == m) {
        if ($NF != "FAILED" && $NF != "INCOMPLETE") print $1 } }' | sort -u
}

port_open() { # ip port
  timeout 2 bash -c "</dev/tcp/$1/$2" 2>/dev/null
}

discover() { # mac label — returns the node's temporary DHCP address
  local mac="${1,,}" label=$2 deadline=$((SECONDS + 180)) ip
  while (( SECONDS < deadline )); do
    sweep
    # A stale neighbour entry may point at an address this boot does not hold,
    # so the port check decides. Candidates are re-checked on every pass and
    # never blacklisted: after a rebuild the node usually returns on the same
    # DHCP lease, and an address that was down 5s ago is often up now.
    for ip in $(neigh_ip "$mac"); do
      if port_open "$ip" 50000; then printf '%s' "$ip"; return 0; fi
    done
    sleep 5
  done
  warn "$label ($mac) never answered on $IFACE" >&2
  return 1
}

node_configured() { # ip
  timeout 20 talosctl --talosconfig "$TALOSCONFIG" -e "$1" -n "$1" version >/dev/null 2>&1
}

# ---------------------------------------------------------------------------
# configure every node
# ---------------------------------------------------------------------------
for i in "${!NODE_NAMES[@]}"; do
  name="${NODE_NAMES[$i]}"; role="${NODE_ROLES[$i]}"; mac="${NODE_MACS[$i]}"; cidr="${NODE_CIDRS[$i]}"
  static_ip="$(strip_cidr "$cidr")"
  cfgdir="$OUT_DIR/nodes/$name"

  if node_configured "$static_ip"; then
    warn "$name already configured at $static_ip, skipping"
    continue
  fi

  # A node that is mid-install already holds its static address but is not
  # answering the authenticated API yet. Re-applying would fail (it is no
  # longer in maintenance mode) and DHCP discovery would find nothing, so wait.
  if port_open "$static_ip" 50000; then
    log "$name: already at $static_ip, waiting for it to finish configuring"
    deadline=$((SECONDS + TIMEOUT_SEC))
    until node_configured "$static_ip"; do
      (( SECONDS < deadline )) || die "$name never finished configuring at $static_ip"
      sleep 5
    done
    warn "$name configured at $static_ip"
    continue
  fi

  log "$name: rendering machine config (static $cidr)"
  render_node_config "$role" "$cidr" "$mac" "$cfgdir"

  log "$name: locating maintenance-mode address"
  dhcp_ip="$(discover "$mac" "$name")" || die "$name is not reachable — is the VM running and attached to $IFACE?"
  log "$name: applying config via $dhcp_ip"

  if ! out="$(talosctl apply-config --insecure -e "$dhcp_ip" -n "$dhcp_ip" -f "$cfgdir/$role.yaml" 2>&1)"; then
    if grep -qiE "already (configured|bootstrapped)|not in maintenance|certificate" <<<"$out"; then
      warn "$name refused insecure apply (already configured?)"
    else
      die "apply-config failed for $name: $out"
    fi
  fi
done

# ---------------------------------------------------------------------------
# wait for the control plane on its STATIC address (install + reboot)
# ---------------------------------------------------------------------------
log "waiting for the control plane at $CP_IP (up to ${TIMEOUT_SEC}s)"
deadline=$((SECONDS + TIMEOUT_SEC))
until tctl -n "$CP_IP" version >/dev/null 2>&1; do
  (( SECONDS < deadline )) || die "control plane never came back at $CP_IP after install"
  sleep 5
done
log "control plane is up at $CP_IP"

# ---------------------------------------------------------------------------
# bootstrap etcd (once), then kubeconfig
# ---------------------------------------------------------------------------
# The control plane answers on its API before its services are ready to be
# bootstrapped ("bootstrap is not available yet"), so retry until it settles.
log "bootstrapping etcd on $CP_IP"
deadline=$((SECONDS + 300))
while :; do
  if out="$(tctl -n "$CP_IP" bootstrap 2>&1)"; then
    break
  fi
  if grep -qiE "already bootstrapped|not in a bootstrappable state|data directory is not empty|AlreadyExists" <<<"$out"; then
    warn "etcd already bootstrapped"
    break
  fi
  if grep -qiE "not available yet|FailedPrecondition|Unavailable|connection refused" <<<"$out"; then
    (( SECONDS < deadline )) || die "bootstrap never became available: $out"
    sleep 10
    continue
  fi
  die "bootstrap failed: $out"
done

log "writing kubeconfig to $KUBECONFIG_OUT"
tctl kubeconfig "$KUBECONFIG_OUT" -e "$CP_IP" --force >/dev/null || die "kubeconfig write failed"
chmod 600 "$KUBECONFIG_OUT"

kc() { kubectl --kubeconfig "$KUBECONFIG_OUT" "$@"; }

# ---------------------------------------------------------------------------
# CNI (Talos ships none: nodes stay NotReady without it)
# ---------------------------------------------------------------------------
# The API server is a static pod: its image (~35 MB from registry.k8s.io) has
# to land on the node first, which can take minutes on a slow uplink.
log "waiting for the Kubernetes API (image pull included)"
deadline=$((SECONDS + TIMEOUT_SEC))
until kc get ns kube-system >/dev/null 2>&1; do
  (( SECONDS < deadline )) || die "the Kubernetes API never answered on $CP_IP:6443"
  sleep 5
done

if [[ ${INSTALL_CNI,,} == "true" ]]; then
  # namespace-agnostic: flannel's release manifest has moved between
  # kube-system and kube-flannel over time, and a second copy breaks the CNI
  if kc get ds -A --no-headers 2>/dev/null | grep -qiE "cilium|flannel|calico|weave"; then
    log "CNI already present"
  else
    log "installing flannel (pod CIDR 10.244.0.0/16 matches the Talos default)"
    kc apply --validate=false -f "$INSTALL_CNI_URL" >/dev/null \
      || warn "CNI apply failed; nodes stay NotReady until one is installed"
  fi
fi

# ---------------------------------------------------------------------------
# wait for every node to register and go Ready
# ---------------------------------------------------------------------------
expected=${#NODE_NAMES[@]}
log "waiting for $expected node(s) to register"
deadline=$((SECONDS + TIMEOUT_SEC))
until [[ "$(kc get nodes --no-headers 2>/dev/null | wc -l)" -ge $expected ]]; do
  (( SECONDS < deadline )) || { kc get nodes -o wide 2>/dev/null; die "only $(kc get nodes --no-headers 2>/dev/null | wc -l)/$expected nodes registered"; }
  sleep 5
done

log "waiting for all nodes to be Ready"
if ! kc wait --for=condition=Ready nodes --all --timeout="${TIMEOUT_SEC}s" >/dev/null 2>&1; then
  kc get nodes -o wide 2>/dev/null
  die "nodes did not become Ready (CNI installed? nodes able to pull images?)"
fi

log "cluster is up"
kc get nodes -o wide
printf '\n  export KUBECONFIG=%s\n  export TALOSCONFIG=%s\n  kubectl get pods -A\n\n' "$KUBECONFIG_OUT" "$TALOSCONFIG"
