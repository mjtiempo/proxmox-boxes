# kube-demo-1 — 2-node Talos cluster (one apply)

```bash
source ../.env
terraform apply
```

Everything below happens inside that apply — there is no manual talosctl step:

```
talos-cp-1 (110) 192.168.1.240/24    talos-worker-1 (111) 192.168.1.241/24
```

```bash
export KUBECONFIG=$PWD/_out/kubeconfig TALOSCONFIG=$PWD/_out/talosconfig
kubectl get nodes -o wide
talosctl -n 192.168.1.240 get members
```

The machinery lives in [`modules/talos-cluster`](../../modules/talos-cluster/README.md):
VM creation (MACs derived from VMIDs), maintenance-mode discovery by MAC,
per-node machine configs with the static address, `apply-config`, etcd
bootstrap, kubeconfig, flannel, and a wait for `Ready`.

## What this directory actually contains

| File | Purpose |
|---|---|
| `versions.tf` | provider (API token from `../.env`, SSH as `root` with `id_rsa`) |
| `main.tf` | one `module "talos_cluster"` call + the two node definitions |
| `variables.tf` | VMIDs, static addresses, sizes, datastore, bridge |
| `terraform.tfvars` | the values for this deployment (gitignored; mirrors the defaults) |
| `outputs.tf` | node table, endpoint, kubeconfig/talosconfig paths, console URLs |

## Networking

- **Static addresses:** `.240` (control plane = Kubernetes API endpoint) and
  `.241` (worker), outside the 192.168.1.1 DHCP pool.
- **DHCP stays on** for DNS: Talos 1.14 rejects `machine.network.nameservers`
  in multi-document configs, so the module cannot set resolvers explicitly.
- Because of that, `kubectl get nodes` shows the DHCP lease as `INTERNAL-IP`.
  If you care, give the two derived MACs (`bc:24:11:00:00:6e` / `...:6f`, i.e.
  VMID 110/111 in hex) DHCP reservations on 192.168.1.1.
- **No CNI is installed by this deployment**: Talos 1.14 deploys flannel itself
  (`KubeFlannelCNIConfig`). `install_cni` stays false — adding the upstream
  manifest creates a duplicate, crash-looping DaemonSet.
- Boot order `scsi0;ide3`: the empty disk falls through to the ISO, and after
  install the disk boots itself.

## Verified state

Both nodes `Ready` on Kubernetes 1.37.1, flannel running, API served on the
static `192.168.1.240:6443`, and a second `terraform apply` is a no-op that
reports status in ~1s.

## Teardown

```bash
talosctl -n 192.168.1.240 reset --graceful=false --reboot
terraform destroy
rm -rf _out          # contains the cluster secrets
```
