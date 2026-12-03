variable "node_name" {
  description = "PVE node the VM is created on."
  type        = string
}

variable "vm_id" {
  description = "VM ID (must be unused, or the ID of a VM you are adopting)."
  type        = number
  default     = null
}

variable "name" {
  description = "VM name shown in PVE. Defaults to `<iso>-<vm_id>` when null."
  type        = string
  default     = null
}

variable "description" {
  type    = string
  default = "Managed by Terraform."
}

variable "tags" {
  type    = list(string)
  default = ["terraform"]
}

variable "started" {
  description = "Start the VM after creation (with an installer ISO this boots the installer)."
  type        = bool
  default     = true
}

variable "on_boot" {
  description = "Start the VM when the node boots."
  type        = bool
  default     = true
}

variable "bios" {
  description = "seabios (default) or ovmf (UEFI). With ovmf, efi_disk and tpm_state are added."
  type        = string
  default     = "seabios"
}

variable "machine" {
  description = "QEMU machine type (pc, q35). null lets PVE pick (pc for seabios, q35 for ovmf)."
  type        = string
  default     = null
}

variable "tpm_enabled" {
  description = "Add an emulated TPM 2.0 (needed by Windows 11)."
  type        = bool
  default     = false
}

variable "os_type" {
  description = "PVE guest type: l26, win11, other."
  type        = string
  default     = "l26"
}

variable "cores" {
  type    = number
  default = 2
}

variable "sockets" {
  type    = number
  default = 1
}

variable "cpu_type" {
  description = "host for native flags (blocks live migration), or a named model."
  type        = string
  default     = "host"
}

variable "memory" {
  description = "Dedicated RAM in MiB."
  type        = number
  default     = 2048
}

variable "disk_datastore" {
  description = "Datastore for the system disk. lvmthin storages accept raw only."
  type        = string
}

variable "disk_size" {
  description = "Disk size in GiB (grow-only after creation)."
  type        = number
  default     = 32
}

variable "disk_interface" {
  type    = string
  default = "scsi0"
}

variable "disk_file_format" {
  description = "raw for lvmthin/local, qcow2 for file based storages."
  type        = string
  default     = "raw"
}

variable "disk_iothread" {
  description = "iothread requires scsi_hardware virtio-scsi-single."
  type        = bool
  default     = true
}

variable "scsi_hardware" {
  description = "virtio-scsi-single (iothread capable) or virtio-scsi-pci."
  type        = string
  default     = "virtio-scsi-single"
}

variable "cdrom_file_id" {
  description = "ISO volume id, e.g. local:iso/debian-12.5.0-amd64-netinst.iso"
  type        = string
}

variable "cdrom_interface" {
  description = "Bus for the CD-ROM. ide3 keeps ide2 free for a cloud-init drive; use sata0 on q35/OVMF if the guest does not see the CD."
  type        = string
  default     = "ide3"
}

variable "boot_order" {
  description = "Boot device order. Installer first, then the disk."
  type        = list(string)
  default     = ["ide3", "scsi0"]
}

variable "bridge" {
  type    = string
  default = "vmbr0"
}

variable "vlan_id" {
  description = "VLAN tag, null for untagged."
  type        = number
  default     = null
}

variable "nic_model" {
  type    = string
  default = "virtio"
}

variable "mac_address" {
  description = "Pin the MAC (needed for stable DHCP reservations)."
  type        = string
  default     = null
}

variable "agent_enabled" {
  description = "qemu-guest-agent channel. Keep false until the agent runs inside the guest."
  type        = bool
  default     = false
}

variable "serial_console" {
  description = "Attach a serial device and point VGA at it (console becomes a serial terminal; needed to read boot logs from xterm/QEMU consoles, e.g. Talos)."
  type        = bool
  default     = false
}

variable "agent_timeout" {
  type    = string
  default = "2m"
}
