# Cloud-image VM: import the vendor image as the root disk, let PVE render a
# cloud-init drive, and the guest configures itself on first boot.

resource "proxmox_virtual_environment_file" "vendor_data" {
  count = var.vendor_data == null ? 0 : 1

  node_name    = var.node_name
  datastore_id = var.snippets_datastore
  content_type = "snippets"

  source_raw {
    file_name = coalesce(var.vendor_data_file_name, "vm-${var.vm_id != null ? var.vm_id : "cloudinit"}-vendor-data.yaml")
    data      = var.vendor_data
  }
}

resource "proxmox_virtual_environment_file" "user_data" {
  count = var.user_data == null ? 0 : 1

  node_name    = var.node_name
  datastore_id = var.snippets_datastore
  content_type = "snippets"

  source_raw {
    file_name = coalesce(var.user_data_file_name, "vm-${var.vm_id != null ? var.vm_id : "cloudinit"}-user-data.yaml")
    data      = var.user_data
  }
}

resource "proxmox_virtual_environment_vm" "this" {
  node_name = var.node_name
  vm_id     = var.vm_id
  name      = var.name
  tags      = var.tags
  started   = true
  on_boot   = true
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
    type = "l26"
  }

  cpu {
    cores   = var.cores
    sockets = var.sockets
    type    = var.cpu_type
  }

  memory {
    dedicated = var.memory
  }

  disk {
    datastore_id = var.disk_datastore
    interface    = "scsi0"
    size         = var.disk_size
    import_from  = var.image_file_id
    file_format  = "raw"
    discard      = "on"
    ssd          = true
    iothread     = true
  }

  initialization {
    datastore_id        = var.cloudinit_datastore != null ? var.cloudinit_datastore : var.disk_datastore
    upgrade             = var.upgrade
    vendor_data_file_id = var.vendor_data == null ? null : proxmox_virtual_environment_file.vendor_data[0].id
    user_data_file_id   = var.user_data == null ? null : proxmox_virtual_environment_file.user_data[0].id

    ip_config {
      ipv4 {
        address = var.ipv4
        gateway = var.ipv4 == "dhcp" ? null : var.gateway
      }
    }

    dynamic "dns" {
      for_each = var.dns_servers == null ? [] : [1]
      content {
        servers = var.dns_servers
        domain  = var.dns_domain
      }
    }

    user_account {
      username = var.ci_user
      keys     = var.ssh_keys
      password = var.ci_password
    }
  }

  network_device {
    bridge      = var.bridge
    model       = var.nic_model
    vlan_id     = var.vlan_id
    mac_address = var.mac_address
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
