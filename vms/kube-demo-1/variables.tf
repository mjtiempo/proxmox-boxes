variable "proxmox_endpoint" {
  description = "PVE API endpoint (Caddy on :443)."
  type        = string
  default     = "https://proxmox.balay"
}

variable "proxmox_node" {
  type    = string
  default = "proxmox"
}

variable "cluster_name" {
  type    = string
  default = "kube-demo-1"
}

variable "talos_iso_file_id" {
  type    = string
  default = "ProxmoxData:iso/talos-v1.14-metal-amd64.iso"
}

# --- network (static, no DHCP at runtime) ---

variable "controlplane_ipv4" {
  description = "Static address of the control plane — also the Kubernetes API endpoint baked into the cert SANs."
  type        = string
  default     = "192.168.1.240/24"
}

variable "worker_ipv4" {
  type    = string
  default = "192.168.1.241/24"
}

variable "network_gateway" {
  type    = string
  default = "192.168.1.1"
}

# --- sizing ---

variable "controlplane_vmid" {
  type    = number
  default = 110
}

variable "controlplane_cores" {
  type    = number
  default = 2
}

variable "controlplane_memory" {
  description = "MiB (Talos minimum is 2048)."
  type        = number
  default     = 3072
}

variable "worker_vmid" {
  type    = number
  default = 111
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
  type    = string
  default = "local-lvm"
}

variable "bridge" {
  type    = string
  default = "vmbr0"
}

# --- bootstrap ---

variable "run_bootstrap" {
  description = "Run talosctl config/apply/bootstrap after the VMs boot. false = hardware only."
  type        = bool
  default     = true
}

variable "install_cni" {
  description = "Install a CNI from a manifest. Keep false: Talos 1.14 ships flannel built in."
  type        = bool
  default     = false
}
