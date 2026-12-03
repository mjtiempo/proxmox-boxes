# kube-demo-1 — 2-node Talos cluster

Terraform creates two VMs that boot the Talos ISO into **maintenance mode**:
`talos-cp-1` (VMID 110) and `talos-worker-1` (VMID 111).

Terraform stops there on purpose. Talos has no cloud-init, no SSH and no agent —
the cluster is created by talking to the node API:

```
ISO boot → maintenance mode → talosctl apply-config → installs to /dev/sda,
reboots → talosctl bootstrap (once, etcd) → kubeconfig → kubectl
```

## 1. Create the VMs

```bash
source ../.env
terraform init
terraform apply
```

Both nodes install to `/dev/sda` (the empty `scsi0` disk, 40 GiB on `local-lvm`).
The ISO stays attached; boot order is `ide3` then `scsi0`, so after install the
disk boots normally and the CD is ignored.

## 2. Find the node IPs

The nodes take DHCP leases from 192.168.1.1. Either check the router's lease
table (match the MACs from `terraform output mac_addresses`), or read the
maintenance-mode banner directly:

```bash
ssh proxmox-balay 'qm terminal 110'   # ctrl-O to exit; banner shows the IP
ssh proxmox-balay 'qm terminal 111'
```

```bash
export CP=192.168.1.x WORKER=192.168.1.y
```

## 3. Generate machine configs (local, contains secrets)

```bash
talosctl gen config kube-demo-1 https://$CP:6443 --output-dir _out
```

`_out/` holds `controlplane.yaml`, `worker.yaml`, `talosconfig` — gitignored,
never commit it. Regenerating creates a **new cluster identity**: existing
machines must be wiped (`talosctl reset`) to rejoin.

## 4. Apply and bootstrap

```bash
talosctl apply-config --insecure -n $CP     -f _out/controlplane.yaml
talosctl apply-config --insecure -n $WORKER -f _out/worker.yaml

export TALOSCONFIG=_out/talosconfig
talosctl config endpoints $CP
talosctl bootstrap -n $CP          # exactly once, on the control plane
talosctl kubeconfig -e $CP
kubectl get nodes -w               # waits for etcd + kubelet
```

Confirm the install target before applying if the disk layout differs:

```bash
talosctl get disks --insecure -n $CP     # expect /dev/sda
```

## 5. CNI — nodes stay `NotReady` until you add one

Talos ships no CNI. Minimal:

```bash
helm repo add cilium https://helm.cilium.io && helm repo update
helm install cilium cilium/cilium --namespace kube-system \
  --set ipam.mode=kubernetes --set kubeProxyReplacement=true
```

## Why these settings (hard-won on this box)

| Setting | Value | Reason |
|---|---|---|
| `scsi_hardware` | `virtio-scsi-pci` | `virtio-scsi-single` **hangs Talos bootstrap** (Sidero docs) |
| `disk_iothread` | `false` | iothread is only valid with `virtio-scsi-single` |
| `bios` | `seabios` | OVMF/q35 doesn't enumerate the IDE CD on this PVE build — and the CD is the boot device here |
| `serial_console` | `true` | Talos logs and the maintenance banner are on `ttyS0` |
| `agent_enabled` | `false` | stock metal ISO has no qemu-guest-agent (build one via Image Factory if you want clean PVE shutdowns) |
| `cpu_type` | `host` (module default) | Talos needs x86-64-v2 |
| memory | 3 GiB each | Talos floor is 2 GiB; 4 GiB recommended for control planes — raise it if the host has headroom |

## Teardown

```bash
talosctl -n $CP reset --graceful=false --reboot   # optional: leave etcd cleanly
terraform destroy
```
