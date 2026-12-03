output "nodes" {
  description = "Per-node identity: VM, static address, MAC."
  value = {
    for k, n in var.nodes : k => {
      vm_id       = module.vm[k].vm_id
      name        = module.vm[k].name
      role        = n.role
      ipv4        = n.ipv4
      mac_address = local.macs[k]
    }
  }
}

output "controlplane_ip" {
  description = "Kubernetes API endpoint host — static, and baked into the API cert SANs."
  value       = local.controlplane_ip
}

output "kubeconfig_path" {
  description = "Written by the bootstrap step (contains credentials)."
  value       = "${var.output_dir == null ? "${path.root}/_out" : var.output_dir}/kubeconfig"
}

output "talosconfig_path" {
  description = "talosctl config written by the bootstrap step (contains credentials)."
  value       = "${var.output_dir == null ? "${path.root}/_out" : var.output_dir}/talosconfig"
}
