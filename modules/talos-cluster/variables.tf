variable "cluster_name" {
  description = "Talos cluster name (also used for the kubeconfig context and as a tag prefix)."
  type        = string
}

variable "node_name" {
  description = "Proxmox node to create the VMs on."
  type        = string
}

variable "nodes" {
  description = <<-EOT
    Cluster nodes. `ipv4` is a static CIDR baked into the machine config — the
    control plane address becomes the Kubernetes API endpoint, so it must be
    stable. `mac_address` is derived from `vmid` when null (BC:24:11:xx:yy:zz),
    and is what the bootstrap script uses to find the node while it is still on
    its temporary DHCP lease in maintenance mode.
  EOT
  type = map(object({
    vmid        = number
    ipv4        = string # "192.168.1.130/24"
    role        = optional(string, "worker")
    name        = optional(string, null) # defaults to "<cluster_name>-<key>"
    cores       = optional(number, 2)
    memory      = optional(number, 3072) # MiB
    disk_size   = optional(number, 40)   # GiB
    mac_address = optional(string, null)
    tags        = optional(list(string), [])
  }))

  validation {
    condition     = length([for k, n in var.nodes : k if n.role == "controlplane"]) > 0
    error_message = "At least one node must have role = \"controlplane\"."
  }

  validation {
    condition     = length(distinct([for n in var.nodes : n.vmid])) == length(var.nodes)
    error_message = "Every node needs a unique vmid."
  }
}

variable "talos_iso_file_id" {
  description = "Talos metal ISO volume already present on the node."
  type        = string
  default     = "ProxmoxData:iso/talos-v1.14-metal-amd64.iso"
}

variable "disk_datastore" {
  description = "Datastore for the empty install target (Talos writes itself there)."
  type        = string
}

variable "disk_iothread" {
  description = "Leave false: iothread needs virtio-scsi-single, and Talos bootstrap hangs on that controller."
  type        = bool
  default     = false
}

variable "bridge" {
  type    = string
  default = "vmbr0"
}

variable "vlan_id" {
  type    = number
  default = null
}

variable "network_gateway" {
  description = "Default gateway written into each node's machine config."
  type        = string
  default     = "192.168.1.1"
}

variable "talos_install_disk" {
  description = "Disk inside the guest that Talos installs to."
  type        = string
  default     = "/dev/sda"
}

variable "run_bootstrap" {
  description = "Configure the nodes and bootstrap the cluster after they boot. false = hardware only."
  type        = bool
  default     = true
}

variable "install_cni" {
  description = <<-EOT
    Install a CNI from install_cni_url after bootstrap. Leave false: Talos 1.14
    ships flannel as its built-in CNI (KubeFlannelCNIConfig, owned by
    talos-bootstrap-manifests-inventory). Installing the upstream flannel
    manifest on top creates a second, conflicting DaemonSet.
    Set true only for a different CNI (e.g. Cilium's manifest).
  EOT
  type        = bool
  default     = false
}

variable "install_cni_url" {
  type    = string
  default = "https://github.com/flannel-io/flannel/releases/latest/download/kube-flannel.yml"
}

variable "bootstrap_timeout" {
  description = "Seconds allowed per wait phase (install/reboot, Ready)."
  type        = number
  default     = 900
}

variable "output_dir" {
  description = "Where machine configs, talosconfig and kubeconfig are written. Null = <terraform root>/_out. Contains cluster secrets: keep it gitignored."
  type        = string
  default     = null
}
