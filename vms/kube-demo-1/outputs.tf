output "nodes" {
  description = "VMID and name per node."
  value = {
    for k, m in module.talos : k => {
      vm_id = m.vm_id
      name  = m.name
    }
  }
}

output "mac_addresses" {
  description = "MACs to look up in the DHCP lease table when hunting for node IPs."
  value       = { for k, m in module.talos : k => m.mac_addresses }
}

output "console_urls" {
  description = "noVNC console per node; with serial_console the useful view is 'Serial 0'."
  value = {
    for k, m in module.talos :
    k => "${var.proxmox_endpoint}/?console=kvm&vmid=${m.vm_id}&node=${var.proxmox_node}&resize=off"
  }
}

output "next_steps" {
  description = "The cluster does not exist until Talos is configured."
  value = [
    "find each node IP:  ssh proxmox-balay \"qm terminal ${var.controlplane_vmid}\"  (maintenance-mode banner)",
    "talosctl gen config kube-demo-1 https://<cp-ip>:6443 --output-dir _out",
    "talosctl apply-config --insecure -n <cp-ip> -f _out/controlplane.yaml",
    "talosctl apply-config --insecure -n <worker-ip> -f _out/worker.yaml",
    "talosctl bootstrap -n <cp-ip>   # once",
    "talosctl kubeconfig -e <cp-ip> && kubectl get nodes",
  ]
}
