variable "proxmox_endpoint" {
  description = "PVE API endpoint (Caddy on :443)."
  type        = string
  default     = "https://proxmox.balay"
}

variable "proxmox_node" {
  type    = string
  default = "proxmox"
}

variable "talos_iso_file_id" {
  description = "Talos metal ISO already present in PVE."
  type        = string
  default     = "ProxmoxData:iso/talos-v1.14-metal-amd64.iso"
}

variable "controlplane_vmid" {
  type    = number
  default = 110
}

variable "worker_vmid" {
  type    = number
  default = 111
}

variable "controlplane_cores" {
  type    = number
  default = 2
}

variable "controlplane_memory" {
  description = "MiB. Talos wants >= 2048; 4096 recommended for control planes."
  type        = number
  default     = 3072
}

variable "worker_cores" {
  type    = number
  default = 2
}

variable "worker_memory" {
  description = "MiB."
  type        = number
  default     = 3072
}

variable "disk_datastore" {
  description = "Where Talos installs itself (INSTALL target, not a preinstalled image)."
  type        = string
  default     = "local-lvm"
}

variable "disk_size" {
  description = "GiB. Talos uses this for EPHEMERAL (containers, images, etcd)."
  type        = number
  default     = 40
}

variable "bridge" {
  type    = string
  default = "vmbr0"
}
