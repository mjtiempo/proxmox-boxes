output "vm_id" {
  value = proxmox_virtual_environment_vm.this.vm_id
}

output "name" {
  value = proxmox_virtual_environment_vm.this.name
}

output "mac_addresses" {
  description = "MACs of the VM NICs, for DHCP reservations."
  value       = [for k, v in proxmox_virtual_environment_vm.this.network_device : v.mac_address]
}

output "ipv4_addresses" {
  description = "Guest IPs via the QEMU agent (empty until the agent runs)."
  value       = proxmox_virtual_environment_vm.this.ipv4_addresses
}
