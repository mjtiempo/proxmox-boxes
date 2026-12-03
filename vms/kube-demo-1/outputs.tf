output "nodes" {
  description = "VM, static address and MAC per node."
  value       = module.talos_cluster.nodes
}

output "controlplane_ip" {
  description = "Kubernetes API endpoint (static)."
  value       = module.talos_cluster.controlplane_ip
}

output "kubeconfig" {
  value = module.talos_cluster.kubeconfig_path
}

output "talosconfig" {
  value = module.talos_cluster.talosconfig_path
}

output "console_urls" {
  description = "noVNC console per node; the useful view is 'Serial 0'."
  value = {
    for k, n in module.talos_cluster.nodes :
    k => "${var.proxmox_endpoint}/?console=kvm&vmid=${n.vm_id}&node=${var.proxmox_node}&resize=off"
  }
}

output "usage" {
  value = [
    "export KUBECONFIG=${module.talos_cluster.kubeconfig_path}",
    "export TALOSCONFIG=${module.talos_cluster.talosconfig_path}",
    "kubectl get nodes -o wide",
    "talosctl -n ${module.talos_cluster.controlplane_ip} get members",
  ]
}
