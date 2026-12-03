# Bootable VM: creates the hardware and attaches an ISO. Whatever runs inside
# (installer, live OS, Talos) is out of scope for Terraform — for a guest that
# configures itself on first boot see the proxmox-cloudinit-vm module.

resource "proxmox_virtual_environment_vm" "this" {
  node_name = var.node_name
  vm_id     = var.vm_id
  name      = var.name
  tags      = var.tags
  started   = var.started
  on_boot   = var.on_boot
  bios      = var.bios
  machine   = var.machine

  scsi_hardware = var.scsi_hardware
  description   = var.description

  agent {
    enabled = var.agent_enabled
    timeout = var.agent_timeout
    trim    = var.agent_enabled
  }

  operating_system {
    type = var.os_type
  }

  cpu {
    cores   = var.cores
    sockets = var.sockets
    type    = var.cpu_type
  }

  memory {
    dedicated = var.memory
  }

  boot_order = var.boot_order

  disk {
    datastore_id = var.disk_datastore
    interface    = var.disk_interface
    size         = var.disk_size
    file_format  = var.disk_file_format
    discard      = "on"
    ssd          = true
    iothread     = var.disk_iothread
  }

  cdrom {
    file_id   = var.cdrom_file_id
    interface = var.cdrom_interface
  }

  network_device {
    bridge      = var.bridge
    model       = var.nic_model
    vlan_id     = var.vlan_id
    mac_address = var.mac_address
  }

  dynamic "efi_disk" {
    for_each = var.bios == "ovmf" ? [1] : []
    content {
      datastore_id = var.disk_datastore
      type         = "4m"
    }
  }

  dynamic "tpm_state" {
    for_each = var.tpm_enabled ? [1] : []
    content {
      datastore_id = var.disk_datastore
      version      = "v2.0"
    }
  }

  dynamic "serial_device" {
    for_each = var.serial_console ? [1] : []
    content {
      device = "socket"
    }
  }

  vga {
    type = var.serial_console ? "serial0" : "std"
  }
}
