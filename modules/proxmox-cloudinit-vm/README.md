# module: proxmox-cloudinit-vm

One Proxmox VM built from a vendor cloud image, configured on first boot by
cloud-init. No installer, no console interaction.

```hcl
module "ubuntu" {
  source = "./modules/proxmox-cloudinit-vm"

  node_name      = "proxmox"
  vm_id          = 108
  name           = "vm-tf-ubuntu"
  image_file_id  = proxmox_download_file.ubuntu_cloud.id
  disk_datastore = "local-lvm"
  disk_size      = 20

  ssh_keys           = [trimspace(file("~/.ssh/id_ed25519.pub"))]
  snippets_datastore = "ProxmoxData"
  vendor_data        = <<-EOT
    #cloud-config
    packages: [qemu-guest-agent]
    runcmd: [[systemctl, enable, --now, qemu-guest-agent]]
  EOT
}
```

## Inputs (highlights)

| Name | Type | Default | Notes |
|---|---|---|---|
| `node_name` | string | — | **required** |
| `name` | string | — | **required**, also the cloud-init hostname |
| `image_file_id` | string | — | **required**, an imported cloud image volume |
| `disk_datastore` / `disk_size` | string / number | — | **required** |
| `vm_id` | number | `null` | |
| `cores` / `memory` | number | `2` / `2048` | ballooning always off |
| `bios` | string | `"seabios"` | see the OVMF/IDE-CD warning below |
| `scsi_hardware` | string | `"virtio-scsi-single"` | |
| `ipv4` / `gateway` | string | `"dhcp"` / `null` | static: `"192.168.1.150/24"` |
| `dns_servers` / `dns_domain` | list(string) / string | `null` | null inherits PVE node resolvers |
| `ci_user` / `ssh_keys` / `ci_password` | | `ubuntu` / `[]` / `null` | |
| `upgrade` | bool | `false` | apt full-upgrade on first boot |
| `vendor_data` | string | `null` | merged with PVE's user-data; keeps user/keys/network |
| `user_data` | string | `null` | replaces PVE's user-data — re-add users/keys yourself |
| `snippets_datastore` | string | `null` | required when any `*_data` is set |
| `vendor_data_file_name` / `user_data_file_name` | string | `null` | must be unique per VM; **changing it replaces the VM** |
| `agent_enabled` | bool | `true` | off → no `ipv4_address` output |
| `serial_console` | bool | `true` | console becomes a serial terminal |

## Outputs

`vm_id`, `name`, `ipv4_addresses`, `ipv4_address` (first non-loopback, handy for
`ssh $(terraform output -raw ipv4_address)`), `mac_addresses`,
`vendor_data_file_id`, `user_data_file_id`.

## Notes

- **Image acquisition belongs to the caller.** One `proxmox_download_file` shared
  by N VMs; the module only references the volume. Uploading per-VM would collide
  on the file name and re-download for every node.
- **`vendor_data_file_id` / `user_data_file_id` are ForceNew** in the provider:
  renaming a snippet recreates the VM. Keep the name stable (that's why it is an
  input rather than always derived from `vm_id`).
- Snippets need `snippets` content type *and* working SSH from the Terraform host
  to `root@<node>` (the provider's `ssh` block ignores `~/.ssh/config`).
- Cloud-init runs **once**. Changing the `initialization` block rewrites the
  cloud-init drive, but the guest only re-reads it when the instance-id changes —
  in practice: recreate the VM, or `cloud-init clean && reboot` inside.
- **OVMF/q35 caveat (PVE 9 / QEMU 11):** the cloud-init CD on `ide2` is not
  enumerated by the guest under OVMF, so no seed → cloud-init never runs. Stay on
  `seabios`, or move the drive to `sata`.
