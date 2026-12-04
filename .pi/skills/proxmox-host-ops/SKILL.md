---
name: proxmox-host-ops
description: Inspect and diagnose the Proxmox VE host behind this repo (proxmox.balay / 192.168.1.20) over SSH and pvesh/qm — VMs, storage, tasks, serial consoles, locks — without breaking Terraform state. Use when a Terraform apply misbehaves, a VM will not boot, a disk/task looks stuck, or you need to confirm what PVE actually has.
---

# Working on the PVE host

Terraform owns the desired state; the host is for **diagnosis**. Never fix a
problem with `qm set`/`pvesh set` and leave it that way — either make the change
in Terraform and re-apply, or report the manual step explicitly.

## Access

```bash
ssh proxmox-balay                # root@192.168.1.20, key ~/.ssh/id_rsa only
pveversion                       # pve-manager/9.2.5
```

API (what Terraform uses): `https://proxmox.balay` on **:443** through Caddy.
`:8006` is only reachable on the node itself.

## Useful commands

```bash
qm list                                   # VMs + status
qm config <vmid>                          # boot order, disks, cloudinit drive, agent
qm status <vmid>
qm terminal <vmid>                        # serial console (Ctrl+O to exit) — needs serial0
lvs -o lv_name,lv_size,data_percent /dev/pve
pvesh get /nodes/proxmox/storage --output-format json
pvesh get /nodes/proxmox/tasks --limit 10 --output-format json
cat /etc/pve/storage.cfg                  # content types per datastore
grep -i "cidata\|talos" /var/lib/vz/template/iso/* 2>/dev/null | head
```

Cloud images/ISOs live in `ProxmoxData` (`/mnt/pve/ProxmoxData/{import,snippets,template/iso}`)
and `local` (`/var/lib/vz/template/iso`); volids look like
`ProxmoxData:iso/x.iso` or `local:iso/y.iso`.

## Failure modes seen on this host

- **Boots but nothing runs (cloud-init / installer):** with `bios = "ovmf"`
  (q35) the guest does not see the IDE CD — no `/dev/sr0`, `cloud-init` never
  starts, boot hangs on `systemd-networkd-wait-online`. Confirm inside the guest
  (`ls /var/lib/cloud`, `dmesg | grep -i atapi`); fix with `bios = "seabios"` or a
  `sata` CD-ROM.
- **Terraform hangs / "can't lock file lock-\<vmid\>.conf":** a `qmshutdown` task
  is stuck because the guest has no ACPI handler (an OS installer at a prompt).
  Find it with `ps -eo pid,etime,cmd | grep qmshutdown`, `kill` it, then
  `qm stop <vmid>`. Verify with `fuser -v /var/lock/qemu-server/lock-<vmid>.conf`.
- **`plan` blocks on `/agent/network-get-interfaces`:** the VM has
  `agent: enabled=1` but no `qemu-guest-agent` in the guest. Disable the agent
  (or install it) until it answers.
- **Disk `data_percent 0.00`** after an "install": the guest never wrote to the
  disk — it is still on the ISO/installer, not installed.

## Safe diagnostic recipes

```bash
# what is this VM actually booting?
ssh proxmox-balay 'qm config 110 | grep -E "^boot|^ide|^scsi|^agent"'

# is the guest alive on the network (MAC → IP), avoiding stale entries?
for i in $(seq 1 254); do ping -c1 -W1 192.168.1.$i >/dev/null 2>&1 & done; wait
ip neigh | grep -i bc:24:11

# follow a guest's boot output
ssh proxmox-balay 'qm terminal 110'      # then Ctrl+O to leave
```

Report what you changed on the host, even for cleanups like deleting a
duplicate CNI DaemonSet or killing a stuck task.
