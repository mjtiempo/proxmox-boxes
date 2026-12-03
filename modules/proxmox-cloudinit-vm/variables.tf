variable "node_name" {
  description = "PVE node the VM is created on."
  type        = string
}

variable "vm_id" {
  description = "VM ID (must be unused)."
  type        = number
  default     = null
}

variable "name" {
  description = "VM name; also the cloud-init hostname when `hostname` is null."
  type        = string
}

variable "description" {
  type    = string
  default = "Managed by Terraform. Cloud image + cloud-init."
}

variable "tags" {
  type    = list(string)
  default = ["terraform", "cloud-init"]
}

variable "image_file_id" {
  description = "Volume id of an already-present cloud image, e.g. the id of a proxmox_download_file (content_type = \"import\"). Keep image acquisition in the caller so several VMs share one download."
  type        = string
}

variable "disk_datastore" {
  description = "Datastore for the imported root disk (lvmthin -> raw)."
  type        = string
}

variable "disk_size" {
  description = "Root disk GiB. The image is grown to this on import; shrinking is impossible without recreating the VM."
  type        = number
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
  type    = string
  default = "host"
}

variable "memory" {
  description = "Dedicated RAM in MiB (ballooning stays off: cloud images and Talos alike ignore hot-added RAM)."
  type        = number
  default     = 2048
}

variable "bios" {
  description = "seabios or ovmf. Note: on PVE 9 / QEMU 11 the cloud-init CD on ide2 is not enumerated under OVMF/q35, so the seed never reaches the guest and cloud-init never runs."
  type        = string
  default     = "seabios"
}

variable "machine" {
  description = "QEMU machine type; null lets PVE choose."
  type        = string
  default     = null
}

variable "scsi_hardware" {
  description = "virtio-scsi-single (iothread capable) or virtio-scsi-pci."
  type        = string
  default     = "virtio-scsi-single"
}

variable "bridge" {
  type    = string
  default = "vmbr0"
}

variable "vlan_id" {
  type    = number
  default = null
}

variable "nic_model" {
  type    = string
  default = "virtio"
}

variable "mac_address" {
  description = "Pin the MAC so a DHCP reservation survives recreation."
  type        = string
  default     = null
}

variable "ipv4" {
  description = "\"dhcp\" or a static CIDR such as \"192.168.1.150/24\"."
  type        = string
  default     = "dhcp"
}

variable "gateway" {
  description = "Gateway, used only when ipv4 is static."
  type        = string
  default     = null
}

variable "dns_servers" {
  description = "Resolver list pushed via cloud-init. Null inherits the PVE node's resolv.conf, which may point at Tailscale MagicDNS and be unreachable from the guest LAN."
  type        = list(string)
  default     = null
}

variable "dns_domain" {
  type    = string
  default = null
}

variable "ci_user" {
  description = "Default cloud-init user."
  type        = string
  default     = "ubuntu"
}

variable "ssh_keys" {
  description = "Authorized keys for ci_user (public key contents, not paths)."
  type        = list(string)
  default     = []
}

variable "ci_password" {
  description = "Optional password for ci_user (lands in Terraform state)."
  type        = string
  default     = null
  sensitive   = true
}

variable "upgrade" {
  description = "Run apt full-upgrade on first boot. Default false: it adds minutes and buys nothing on a disposable node."
  type        = bool
  default     = false
}

variable "cloudinit_datastore" {
  description = "Datastore for the cloud-init drive. Null reuses disk_datastore."
  type        = string
  default     = null
}

variable "vendor_data" {
  description = "cloud-init vendor-data YAML (merged with PVE's generated user-data, so ci_user/ssh_keys/network stay intact). Null disables the snippet."
  type        = string
  default     = null
}

variable "user_data" {
  description = "Full cloud-init user-data YAML. Replaces PVE's generated user-data, so you must repeat users/ssh keys yourself. Null disables."
  type        = string
  default     = null
}

variable "snippets_datastore" {
  description = "Datastore with the 'snippets' content type, required when vendor_data or user_data is set."
  type        = string
  default     = null
}

variable "agent_enabled" {
  description = "qemu-guest-agent channel + ipv4_addresses output. Only enable when the image (or your vendor_data) provides the agent."
  type        = bool
  default     = true
}

variable "agent_timeout" {
  type    = string
  default = "2m"
}

variable "serial_console" {
  description = "Attach a serial device and point VGA at it (console = serial terminal instead of noVNC)."
  type        = bool
  default     = true
}

variable "vendor_data_file_name" {
  description = "Snippet file name for vendor_data. Must be unique per VM on the snippets datastore; changing it replaces the VM (vendor_data_file_id is ForceNew)."
  type        = string
  default     = null
}

variable "user_data_file_name" {
  description = "Snippet file name for user_data. Same uniqueness/replacement rules as vendor_data_file_name."
  type        = string
  default     = null
}
