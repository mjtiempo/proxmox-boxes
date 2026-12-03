# module: proxmox-iso-vm

One Proxmox VM that boots from an ISO: hardware, disk, CD-ROM, NIC. What runs
inside (installer, live OS, Talos, Windows) is not this module's business — it
never talks to the guest.

```hcl
module "debian" {
  source = "./modules/proxmox-iso-vm"

  node_name      = "proxmox"
  vm_id          = 107
  name           = "vm-tf-debian"
  disk_datastore = "local-lvm"
  cdrom_file_id  = "local:iso/debian-12.5.0-amd64-netinst.iso"
}
```

## Inputs

| Name | Type | Default | Notes |
|---|---|---|---|
| `node_name` | string | — | **required** |
| `cdrom_file_id` | string | — | **required**, `storage:iso/file.iso` |
| `disk_datastore` | string | — | **required**, lvmthin → `raw` |
| `vm_id` | number | `null` | PVE picks the next free id when null |
| `name` | string | `null` | |
| `description` | string | `"Managed by Terraform."` | |
| `tags` | list(string) | `["terraform"]` | |
| `started` | bool | `true` | with an installer ISO this boots the installer |
| `on_boot` | bool | `true` | |
| `bios` | string | `"seabios"` | `ovmf` adds `efi_disk` |
| `machine` | string | `null` | `pc` / `q35` |
| `tpm_enabled` | bool | `false` | TPM 2.0 for Win11 |
| `os_type` | string | `"l26"` | `l26`, `win11`, `other` |
| `cores` / `sockets` / `memory` | number | `2` / `1` / `2048` | |
| `cpu_type` | string | `"host"` | native flags, blocks live migration |
| `disk_size` | number | `32` | GiB, grow-only |
| `disk_interface` | string | `"scsi0"` | |
| `disk_file_format` | string | `"raw"` | `qcow2` on file storages |
| `disk_iothread` | bool | `true` | needs `virtio-scsi-single` |
| `scsi_hardware` | string | `"virtio-scsi-single"` | `virtio-scsi-pci` for Talos |
| `cdrom_interface` | string | `"ide3"` | `sata0` if the guest can't see an IDE CD |
| `boot_order` | list(string) | `["ide3","scsi0"]` | flip to `["scsi0"]` after install |
| `bridge` / `vlan_id` / `nic_model` / `mac_address` | | `vmbr0` / `null` / `virtio` / `null` | |
| `serial_console` | bool | `false` | serial device + `vga serial0` (boot logs, Talos) |
| `agent_enabled` | bool | `false` | only once the guest runs the agent |
| `agent_timeout` | string | `"2m"` | |

## Outputs

`vm_id`, `name`, `mac_addresses`, `ipv4_addresses` (agent dependent).

## Notes

- No provider block: configure `provider "proxmox"` in the caller.
- `boot_order` is the caller's job — the module doesn't know when your OS is installed.
- A guest with no ACPI handler (an installer sitting at a prompt) makes PVE's
  graceful shutdown hang and hold the VM's config lock; `qm stop <id>` before
  `terraform destroy`.
