# A Talos cluster on Proxmox: VMs from the ISO module, then the bootstrap script
# turns maintenance mode into a working Kubernetes control plane.
#
# Two things make it unattended:
#   * MAC addresses are derived from the VMID, so the node's identity is known
#     before it boots — needed both to pin the NIC and to find the node while it
#     still has a temporary DHCP lease.
#   * Every node gets a STATIC address in its machine config. The control plane
#     address is baked into the API certificate SANs, so it must never change.

locals {
  macs = {
    for k, n in var.nodes : k => coalesce(
      n.mac_address,
      format("BC:24:11:%02X:%02X:%02X", floor(n.vmid / 65536), floor(n.vmid / 256) % 256, n.vmid % 256),
    )
  }

  controlplane_key = [for k, n in var.nodes : k if n.role == "controlplane"][0]
  controlplane_ip  = trimsuffix(var.nodes[local.controlplane_key].ipv4, "/${split("/", var.nodes[local.controlplane_key].ipv4)[1]}")

  # "name|role|mac|cidr" records, parsed by scripts/talos-bootstrap.sh
  nodes_records = join(" ", [
    for k, n in var.nodes : join("|", [n.name == null ? "${var.cluster_name}-${k}" : n.name, n.role, local.macs[k], n.ipv4])
  ])
}

module "vm" {
  source   = "../proxmox-iso-vm"
  for_each = var.nodes

  node_name   = var.node_name
  vm_id       = each.value.vmid
  name        = each.value.name == null ? "${var.cluster_name}-${each.key}" : each.value.name
  description = "Talos ${each.value.role} of ${var.cluster_name} (managed by Terraform)."
  tags        = concat(["talos", var.cluster_name, each.value.role], each.value.tags)

  # The CD is the boot device here, and OVMF/q35 does not enumerate it on this
  # PVE build; seabios does.
  bios    = "seabios"
  os_type = "l26"

  # virtio-scsi-single hangs Talos bootstrap; iothread requires it, so both off.
  scsi_hardware = "virtio-scsi-pci"
  disk_iothread = var.disk_iothread

  cores  = each.value.cores
  memory = each.value.memory

  disk_datastore = var.disk_datastore
  disk_size      = each.value.disk_size

  cdrom_file_id = var.talos_iso_file_id

  # Disk first: an empty disk falls through to the ISO (maintenance mode), and
  # once installed the disk boots itself. No second apply to eject the media.
  boot_order     = ["scsi0", "ide3"]
  serial_console = true

  bridge      = var.bridge
  vlan_id     = var.vlan_id
  mac_address = local.macs[each.key]

  # Talos has no qemu-guest-agent unless the ISO was built with the Image
  # Factory extension.
  agent_enabled = false
}

resource "terraform_data" "bootstrap" {
  count = var.run_bootstrap ? 1 : 0

  triggers_replace = {
    nodes     = jsonencode({ for k, n in var.nodes : k => "${n.vmid}-${n.ipv4}-${local.macs[k]}" })
    bootstrap = local.nodes_records
  }

  provisioner "local-exec" {
    command = "bash ${path.module}/scripts/talos-bootstrap.sh"

    environment = {
      CLUSTER_NAME    = var.cluster_name
      NODES           = local.nodes_records
      GATEWAY         = var.network_gateway
      OUT_DIR         = var.output_dir == null ? "${path.root}/_out" : var.output_dir
      INSTALL_DISK    = var.talos_install_disk
      INSTALL_CNI     = var.install_cni
      INSTALL_CNI_URL = var.install_cni_url
      TIMEOUT_SEC     = var.bootstrap_timeout
    }
  }

  depends_on = [module.vm]
}
