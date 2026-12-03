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

# --- bootstrap (talosctl, run by terraform_data.talos_bootstrap) ---

variable "run_bootstrap" {
  description = "Configure the nodes and bootstrap the cluster after the VMs boot. Set false to create bare VMs and drive talosctl yourself."
  type        = bool
  default     = true
}

variable "cluster_name" {
  type    = string
  default = "kube-demo-1"
}

variable "talos_install_disk" {
  description = "Disk Talos installs itself onto (the module's scsi0)."
  type        = string
  default     = "/dev/sda"
}

variable "install_cni" {
  description = "Install flannel after bootstrap. Talos ships no CNI; without one nodes stay NotReady."
  type        = bool
  default     = true
}

variable "bootstrap_timeout" {
  description = "Seconds to wait for install/reboot and for nodes to become Ready."
  type        = number
  default     = 900
}

variable "controlplane_ip" {
  description = "Skip MAC-based discovery by pinning the control plane IP (it is baked into the API cert SANs — a changing DHCP lease breaks TLS)."
  type        = string
  default     = ""
}

variable "worker_ip" {
  description = "Pin the worker IP instead of discovering it by MAC."
  type        = string
  default     = ""
}
