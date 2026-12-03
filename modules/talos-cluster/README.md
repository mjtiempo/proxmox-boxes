# module: talos-cluster

A working Talos Kubernetes cluster on Proxmox from one `terraform apply`:
creates the VMs, installs Talos to disk, bootstraps etcd, writes a kubeconfig
and installs a CNI.

```hcl
module "talos_cluster" {
  source = "./modules/talos-cluster"

  cluster_name   = "demo"
  node_name      = "proxmox"
  disk_datastore = "local-lvm"

  nodes = {
    cp-1     = { vmid = 110, role = "controlplane", ipv4 = "192.168.1.240/24" }
    worker-1 = { vmid = 111, role = "worker",       ipv4 = "192.168.1.241/24" }
  }
}
```

## How it works

| Phase | Who | What |
|---|---|---|
| hardware | `proxmox-iso-vm` (nested module) | VM, disk, NIC, Talos ISO attached, MAC derived from the VMID |
| boot | Talos | ISO → maintenance mode on a temporary DHCP lease |
| discover | `scripts/talos-bootstrap.sh` | finds each node by MAC (ping sweep + `ip neigh`), verified by an open port 50000 |
| config | same | `talosctl gen secrets` once, then a per-node machine config with the **static address** baked in |
| install | `talosctl apply-config --insecure` | Talos writes itself to `/dev/sda`, reboots onto the static IP |
| cluster | same | bootstrap etcd (once), kubeconfig, flannel, wait for Ready |

Cluster identity is `$OUT_DIR/secrets.yaml` — generated once, never regenerated.
`talosconfig` and the per-node configs are derived from it and re-rendered on
every run, so changing an address or the endpoint does not create a new cluster.
The script is idempotent: configured nodes are skipped, an existing etcd
bootstrap is tolerated, and the CNI is only installed when none is present.

Boot order is `scsi0;ide3`: an empty disk falls through to the ISO, and after
the install the disk boots itself — no second apply to eject the media.

## Inputs (highlights)

| Name | Type | Default | Notes |
|---|---|---|---|
| `cluster_name` | string | — | **required** |
| `node_name` | string | — | **required**, PVE node |
| `nodes` | map(object) | — | **required**, `vmid`, `ipv4`(CIDR), `role` (`controlplane`/`worker`), `cores`, `memory`, `disk_size`, `mac_address`, `name`, `tags` |
| `disk_datastore` | string | — | **required** |
| `talos_iso_file_id` | string | `ProxmoxData:iso/talos-v1.14-metal-amd64.iso` | |
| `network_gateway` | string | `192.168.1.1` | |
| `bridge` / `vlan_id` | | `vmbr0` / `null` | |
| `talos_install_disk` | string | `/dev/sda` | |
| `install_cni` / `install_cni_url` | bool/string | `false` / flannel manifest | see note 5 |
| `run_bootstrap` | bool | `true` | false = hardware only |
| `bootstrap_timeout` | number | `900` | per wait phase |
| `output_dir` | string | `<root>/_out` | holds cluster secrets |

At least one node must be `controlplane`; VMIDs must be unique (validated).

## Outputs

`nodes` (vm_id, name, role, ipv4, mac_address), `controlplane_ip`,
`kubeconfig_path`, `talosconfig_path`.

## Constraints found on Talos 1.14 (multi-document configs)

1. **`machine.network.nameservers` cannot be set.** Any config carrying it is
   rejected with `.machine.network.nameservers is already set in v1alpha1
   config`. So the module keeps `dhcp: true` on the interface purely to obtain
   DNS, and adds the static address alongside it.
2. **`machine.kubelet.*` cannot be set either** (`kubelet config is already set
   in v1alpha1 config`), so the kubelet cannot be pinned to the static address.
   Consequence: `kubectl get nodes` shows the DHCP lease as `INTERNAL-IP`, while
   the API endpoint is the static control-plane address. Pin the node IP with a
   **DHCP reservation** for the derived MAC if that matters.
3. **Static addresses must be outside the DHCP pool** — the control plane
   address is baked into the API certificate SANs at generation time.
4. Config patches applied with `apply-config --config-patch` fail on
   multi-document configs, so per-node patches are applied at *generation* time
   (`gen config --config-patch @file`), never at apply time.

5. **Talos 1.14 already ships a CNI.** `KubeFlannelCNIConfig` in the machine
   config makes Talos deploy flannel itself (`kube-system/kube-flannel`, owned by
   `talos-bootstrap-manifests-inventory`). Installing the upstream flannel
   manifest on top creates a second, conflicting DaemonSet that crash-loops.
   That is why `install_cni` defaults to false; set it only for a different CNI.

Preview of the private key handling: `secrets.yaml`, `talosconfig`, the machine
configs and the kubeconfig all land in `output_dir` with mode 600. Keep it out
of git.

## Teardown

```bash
talosctl -n <cp-ip> reset --graceful=false --reboot   # optional, leaves etcd clean
terraform destroy
rm -rf _out                                          # cluster secrets
```
