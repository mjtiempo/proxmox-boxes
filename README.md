# proxmox-boxes

Terraform building blocks for VMs on the homelab Proxmox (`https://proxmox.balay`).
Two halves:

- **`modules/`** — reusable, never deployed directly.
- **`vms/`** — one directory per deployed VM, each its own Terraform root module
  with its own state. See [`vms/README.md`](vms/README.md) for the convention and
  a copy-paste scaffold.

```
modules/
├── proxmox-iso-vm/          # VM that boots an ISO (installer, live OS, Talos)
├── proxmox-cloudinit-vm/    # cloud image + cloud-init, no installer
└── talos-cluster/           # Talos VMs + bootstrap script (kubectl-ready cluster)
vms/
├── .env                     # PROXMOX_VE_API_TOKEN (gitignored)
└── README.md                # layout + scaffold for a new VM
```

Agent instructions live in [`AGENTS.md`](AGENTS.md); the recurring procedures are
skills in [`.pi/skills/`](.pi/skills) (`proxmox-tf-vm`, `talos-proxmox-cluster`,
`proxmox-host-ops`).

## Which module for which job

| Goal | Use | Guest config arrives via |
|---|---|---|
| Install an OS interactively (Debian netinst, Win11) | `proxmox-iso-vm` | you, in the console |
| Fully automated Linux box, SSH access needed | `proxmox-cloudinit-vm` | cloud-init drive (user, keys, network, packages) |
| Talos / K3s appliance | `talos-cluster` (or `proxmox-iso-vm` if you drive talosctl yourself) | machine config over the Talos API, applied by the module's script |
| Clone an existing template | neither (add a `clone` block) | whatever the template carries |

Each module has its own README with the full input list:
[iso](modules/proxmox-iso-vm/README.md) · [cloud-init](modules/proxmox-cloudinit-vm/README.md).

## Environment facts (verified, PVE 9.2.5)

| What | Value |
|---|---|
| API endpoint | `https://proxmox.balay` — Caddy on **:443**, proxies PVE. `:8006` is not exposed to the LAN |
| Node | `proxmox` (192.168.1.20) |
| Bridge / subnet | `vmbr0`, 192.168.1.0/24, DHCP + DNS served by 192.168.1.1 |
| Datastores | `local-lvm` (lvmthin → `raw` only), `local` (iso/backup/templates), `ProxmoxData` (NFS: images, iso, snippets, **import**), `ProxmoxBackup` (NFS, backup) |
| ISO dir | `/var/lib/vz/template/iso` → volid `local:iso/<file>.iso` |
| TLS | Signed by the PVE cluster CA and trusted locally → `insecure = false` |
| Node DNS | Tailscale MagicDNS (`100.100.100.100`) — unreachable from guests, don't inherit it |

Available ISOs: `debian-12.5.0-amd64-netinst`, `ubuntu-24.04-desktop-amd64`,
`Win11_23H2_EnglishInternational_x64v2`, `virtio-win-0.1.262`, plus
`ProxmoxData:iso/{debian-13.2.0-amd64-DVD-1,ubuntu-24.04.2-live-server-amd64,ubuntu-26.04-desktop-amd64,talos-v1.14-metal-amd64}.iso`.

## Auth: API token

```bash
pveum role add TerraformProv -privs "Datastore.Allocate Datastore.AllocateSpace Datastore.AllocateTemplate \
  Datastore.Audit Pool.Allocate SDN.Use Sys.Audit Sys.Console Sys.Modify VM.Allocate VM.Audit VM.Clone \
  VM.Config.CDROM VM.Config.CPU VM.Config.Cloudinit VM.Config.Disk VM.Config.HWType VM.Config.Memory \
  VM.Config.Network VM.Config.Options VM.Console VM.GuestAgent.Audit VM.GuestAgent.Unrestricted \
  VM.Migrate VM.PowerMgmt"
pveum user add terraform-prov@pve --comment "Terraform automation"
pveum acl modify / --users terraform-prov@pve --roles TerraformProv
pveum user token add terraform-prov@pve tf --privsep 0
```

The secret is shown once; it lives in `vms/.env` (chmod 600, gitignored) as
`PROXMOX_VE_API_TOKEN="terraform-prov@pve!tf=<uuid>"`. `source ../.env` from a VM
directory before running Terraform. `vms/.env.example` documents the format and
is the only `.env*` file that is committed.

## Secrets policy

Nothing secret is tracked. `.gitignore` excludes `.env*` (except `.env.example`),
`*.tfvars`/`*.auto.tfvars`, `*.tfstate*`, `.terraform/`, and private-key patterns
(`*.pem`, `*.key`, `id_rsa*`, `id_ed25519*`, `*.p12`, `*.pfx`). `.terraform.lock.hcl`
is deliberately *not* ignored — commit it per `vms/<name>/` root.

Every claim in this repo about the environment was verified against the live
node; the API token that verified it is not part of the repository.

## Gotchas found the hard way

1. **`api_token` default must be `null`, not `""`.** An explicit empty string
   defeats `PROXMOX_VE_API_TOKEN` → "must provide either username and password,
   an API token, or a ticket".
2. **No `:8006` in the endpoint.** That port is closed from the LAN; Caddy fronts
   the API on 443.
3. **Provider `ssh` block ignores `~/.ssh/config`**, and `root@proxmox` authorizes
   `~/.ssh/id_rsa` only — `id_ed25519` gives `attempted methods [none password]`.
4. **`agent.enabled = true` with no agent in the guest blocks every read**
   (`terraform plan` hangs on `/agent/network-get-interfaces`). Enable it only
   after the agent exists — that is why both modules default to off/false-safe.
5. **`iothread` needs `scsi_hardware = "virtio-scsi-single"`**; PVE silently drops
   it otherwise. But **Talos bootstrap hangs** on that controller — use
   `virtio-scsi-pci` for Talos.
6. **The cloud-init CD is invisible under OVMF/q35** on this PVE/QEMU build (no
   `/dev/sr0`, so `ds-identify` finds no seed and cloud-init never runs: empty
   `/var/lib/cloud`, no DHCP, boot stuck on `systemd-networkd-wait-online`). Use
   `seabios`, or move the drive to `sata`.
7. **`import_from` rejects `iso` content and `.img` names.** Download cloud images
   with `content_type = "import"` onto a storage that has the `import` content
   type, and name the file `.qcow2`.
8. **`initialization.upgrade` defaults to true** → an `apt full-upgrade` on first
   boot, before cloud-init reports done. Set `false`.
9. **A guest with no ACPI handler (an installer at a prompt) makes PVE's graceful
   shutdown hang** and hold `lock-<vmid>.conf` — every later Terraform run then
   blocks. `qm stop <id>` first, or kill the stuck `qmshutdown` task.
10. **`initialization.vendor_data_file_id` is ForceNew** — renaming a snippet
    recreates the VM. Hence `vendor_data_file_name` is a module input.
11. **Cloud-init runs once.** Changing the `initialization` block rewrites the
    drive, but the guest only re-reads it when the instance-id changes:
    recreate, or `cloud-init clean && reboot` inside.
12. **Role privileges needed beyond the docs:** `Datastore.Allocate` (delete
    volumes), `SDN.Use` (create a VM on a bridge).

## Uploading a new ISO

```bash
scp some.iso proxmox-balay:/var/lib/vz/template/iso/
# iso_file_id = "local:iso/some.iso"
```

Or via the API into `ProxmoxData` (has `iso` content) using
`proxmox_download_file` — `content_type = "iso"`.

## Windows 11 / UEFI

`proxmox-iso-vm` wires `efi_disk` automatically when `bios = "ovmf"`; add
`tpm_enabled = true` and `os_type = "win11"`, and attach the `virtio-win` ISO as
a second CD-ROM for the drivers.
