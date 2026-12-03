# kube-demo-1 — 2-node Talos cluster (one apply)

```bash
source ../.env
terraform apply
```

That is the whole thing: creates two VMs, boots the Talos ISO, installs Talos to
disk, bootstraps etcd, writes a kubeconfig and installs a CNI.

```
module.talos["cp-1"]        talos-cp-1     VMID 110   192.168.1.129
module.talos["worker-1"]    talos-worker-1 VMID 111   192.168.1.128
terraform_data.talos_bootstrap -> scripts/talos-bootstrap.sh
```

```bash
export KUBECONFIG=$PWD/_out/kubeconfig TALOSCONFIG=$PWD/_out/talosconfig
kubectl get nodes -o wide
talosctl -n 192.168.1.129 get members
```

## What Terraform does, and what the script does

Terraform owns the hardware only: it does not talk to the guest. Talos has no
cloud-init, no SSH and no agent, so `scripts/talos-bootstrap.sh` runs as a
`local-exec` provisioner after the VMs boot:

1. **find the nodes** — DHCP, so it resolves the IPs from the MAC addresses the
   VMs were created with (ping sweep + `ip neigh`).
2. **generate machine configs once** — `talosctl gen config kube-demo-1
   https://<cp-ip>:6443 --install-disk /dev/sda` into `_out/`. These files *are*
   the cluster identity; they are gitignored and never regenerated silently.
3. **apply-config** to both nodes (`--insecure`, maintenance mode) → each node
   installs Talos to `/dev/sda` and reboots.
4. **wait** for the authenticated API to answer.
5. **bootstrap** etcd on the control plane (once).
6. **write kubeconfig**, wait for the Kubernetes API.
7. **install flannel** unless a CNI is already present, then wait for `Ready`.

Every step is idempotent: re-running `terraform apply`, or the script by hand,
skips what is already done and just reports status. Force a re-run by changing a
VMID (the provisioner's `triggers_replace`) or `tfu taint terraform_data.talos_bootstrap`.

Run it manually (useful when debugging):

```bash
CP_MAC=BC:24:11:B6:F3:78 WORKER_MAC=BC:24:11:43:77:15 \
  CLUSTER_NAME=kube-demo-1 OUT_DIR=$PWD/_out INSTALL_CNI=true \
  ./scripts/talos-bootstrap.sh
```

Knobs in `terraform.tfvars` / variables: `run_bootstrap = false` (hardware only),
`install_cni = false`, `cluster_name`, `talos_install_disk`,
`bootstrap_timeout`, and `controlplane_ip` / `worker_ip` to skip MAC discovery.

## Two decisions that make it work unattended

- **Boot order `scsi0;ide3`** (disk first, ISO second). The empty disk falls
  through to the ISO → maintenance mode; after the install, the disk boots on
  its own. No second apply to "eject" the installer.
- **`virtio-scsi-pci`, not `-single`**, plus `disk_iothread = false` — Talos
  bootstrap hangs on `virtio-scsi-single`, and iothread requires it.
- `bios = "seabios"`: on this PVE build OVMF/q35 does not enumerate the IDE CD,
  and here the CD is the boot device. `serial_console = true` puts Talos logs and
  the maintenance banner on `ttyS0`.

## Caveats

- **The DHCP lease must not change.** The control plane IP is baked into the API
  certificate SANs when the configs are generated; a new lease breaks TLS. For
  anything longer-lived than a demo, add a DHCP reservation, or regenerate
  (`talosctl gen config` again + `talosctl reset` both nodes → new cluster).
- **`_out/` holds cluster secrets** (`talosconfig`, `controlplane.yaml`,
  `worker.yaml`, kubeconfig). It is gitignored; do not copy it into the repo.
- **flannel** is the cheapest CNI to install with plain `kubectl`. Cilium is the
  better default if you want kube-proxy replacement or network policy:
  `helm install cilium cilium/cilium --set kubeProxyReplacement=true ...` with
  `install_cni = false`.
- Node hostnames (`talos-nw2-54a`, `talos-zbb-5lo`) are Talos-generated. Set
  `machine.network.hostname` via a config patch if you want stable names.

## Teardown

```bash
talosctl -n 192.168.1.129 reset --graceful=false --reboot   # optional: leave etcd
terraform destroy                                            # VMs + disks
rm -rf _out                                                  # cluster secrets
```
