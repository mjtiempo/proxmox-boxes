---
name: talos-proxmox-cluster
description: Build, rebuild, upgrade or debug the Talos Linux Kubernetes cluster that modules/talos-cluster creates on Proxmox. Use when asked to create a Talos cluster, rebuild or destroy one, diagnose nodes that never register or stay NotReady, or use talosctl/kubectl against it.
---

# Talos on Proxmox, end to end

`modules/talos-cluster` creates the VMs (nested `proxmox-iso-vm`), then runs
`scripts/talos-bootstrap.sh` from a `terraform_data` + `local-exec`. One
`terraform apply` produces a `kubectl`-ready cluster; the deployable example is
`vms/kube-demo-1/` (2 nodes, static `.240`/`.241`).

## The flow the script implements

1. Resolve each node's temporary **DHCP** address by MAC (`ping` sweep +
   `ip neigh`, verified by an open port 50000). MACs are derived from the VMID:
   `BC:24:11:<hi>:<mid>:<lo>`.
2. `talosctl gen secrets` **once** → `_out/secrets.yaml` is the cluster identity.
3. Render `talosconfig` and a per-node machine config with the node's **static**
   address, via `gen config --with-secrets … --config-patch @patch`.
4. `talosctl apply-config --insecure -e <dhcp-ip>` → Talos installs to `/dev/sda`
   and reboots onto its static address.
5. Wait for the control plane's static address, `bootstrap` etcd (retrying while
   it reports "not available yet"), write the kubeconfig, wait for the K8s API
   (image pull included), wait for all nodes `Ready`.

Every step is idempotent: configured nodes are skipped, an existing bootstrap or
CNI is tolerated, and a node answering on its static IP is treated as
"installing", not "needs a lease".

## Commands

```bash
cd vms/kube-demo-1
source ../.env
terraform apply -auto-approve            # ~2.5–3 min on this host
export KUBECONFIG=$PWD/_out/kubeconfig TALOSCONFIG=$PWD/_out/talosconfig
kubectl get nodes -o wide
talosctl -n 192.168.1.240 get members
```

Full rebuild (the accepted way to change anything structural):

```bash
cd vms/kube-demo-1
source ../.env
terraform destroy -auto-approve          # ~2.5 s, removes VMs and disks
rm -rf _out                              # optional: also discards cluster identity
terraform apply -auto-approve
```

Keep `_out/` to preserve the cluster identity across a rebuild (same CA, same
kubeconfig/API certs); delete it to start a brand-new cluster.

## Debugging order that actually works

| Symptom | Check |
|---|---|
| "`<node>` never answered on `<iface>`" | VM running? `ssh proxmox-balay 'qm status <vmid>'`; check the `boot:` line in `qm config <vmid>`; read the console with `qm terminal <vmid>` |
| apply-config "`.machine.network.nameservers` / `kubelet config is already set`" | do not set those fields — 1.14 multi-doc configs reject them; DNS must come from DHCP |
| bootstrap "not available yet" / "data directory is not empty" | both are expected; the script retries and treats them as done |
| control plane up but `:6443` refuses | static pod images still pulling: `talosctl -n <cp> image list`, `talosctl -n <cp> logs kubelet` |
| nodes `NotReady` | list DaemonSets with `kubectl get ds -A` and look for flannel; Talos ships flannel itself — never install the upstream manifest on top (`install_cni = false`) |
| node registered with a `.1xx` InternalIP | expected: the DHCP lease, because `machine.kubelet.nodeIP` is unusable on 1.14. Pin it with a DHCP reservation on the MAC if it matters |

## Do not

- Install a second CNI; Talos 1.14 already runs `kube-system/kube-flannel`
  (owner: `talos-bootstrap-manifests-inventory`).
- Run `apply-config --config-patch` against a multi-document config — patch at
  `gen config` time instead.
- Change a node's static address without re-applying config: the API certificate
  SANs are baked at generation time.
- Hand-edit cluster state with `talosctl` and then expect `terraform plan` to be
  clean; the module only owns the VMs and the bootstrap record.
