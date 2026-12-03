output "vm_id" {
  value = proxmox_virtual_environment_vm.this.vm_id
}

output "name" {
  value = proxmox_virtual_environment_vm.this.name
}

output "ipv4_addresses" {
  description = "Guest IPs as reported by the QEMU agent."
  value       = proxmox_virtual_environment_vm.this.ipv4_addresses
}

output "ipv4_address" {
  description = "First non-loopback IPv4, the address to ssh to. Null when the agent is off or not yet up."
  value = try(
    [for addrs in proxmox_virtual_environment_vm.this.ipv4_addresses : [for a in addrs : a if a != "127.0.0.1"]][0][0],
    null
  )
}

output "mac_addresses" {
  description = "MACs of the VM NICs, for DHCP reservations."
  value       = [for k, v in proxmox_virtual_environment_vm.this.network_device : v.mac_address]
}

output "vendor_data_file_id" {
  value = var.vendor_data == null ? null : proxmox_virtual_environment_file.vendor_data[0].id
}

output "user_data_file_id" {
  value = var.user_data == null ? null : proxmox_virtual_environment_file.user_data[0].id
}
