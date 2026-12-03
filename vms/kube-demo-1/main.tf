# Two-node Talos Linux cluster: 1 control plane + 1 worker.
#
# Terraform only creates the hardware and attaches the Talos ISO. Talos boots
# into maintenance mode from the ISO, and `talosctl apply-config` (see README)
# installs it to the empty disk and configures the node. Nothing here talks to
# the guest — no cloud-init, no SSH, no agent.

locals {
  nodes = {
    cp-1 = {
      vmid   = var.controlplane_vmid
      role   = "controlplane"
      cores  = var.controlplane_cores
      memory = var.controlplane_memory
    }
    worker-1 = {
      vmid   = var.worker_vmid
      role   = "worker"
      cores  = var.worker_cores
      memory = var.worker_memory
    }
  }
}

module "talos" {
  source   = "../../modules/proxmox-iso-vm"
  for_each = local.nodes

  node_name   = var.proxmox_node
  vm_id       = each.value.vmid
  name        = "talos-${each.key}"
  description = "Talos Linux v1.14 ${each.value.role} of kube-demo-1 (managed by Terraform)."
  tags        = ["talos", "kube-demo-1", each.value.role]

  # seabios/pc: with OVMF/q35 this PVE build does not enumerate the IDE CD, and
  # here the CD *is* the boot device.
  bios    = "seabios"
  os_type = "l26"

  # Talos bootstrap hangs on virtio-scsi-single, so no single-queue controller
  # — and therefore no iothread either (it requires virtio-scsi-single).
  scsi_hardware = "virtio-scsi-pci"
  disk_iothread = false

  cores  = each.value.cores
  memory = each.value.memory

  # Empty install target: Talos writes itself here (/dev/sda) on apply-config.
  disk_datastore = var.disk_datastore
  disk_size      = var.disk_size

  cdrom_file_id  = var.talos_iso_file_id
  boot_order     = ["ide3", "scsi0"]
  serial_console = true # Talos logs + maintenance-mode banner land on ttyS0

  bridge = var.bridge

  # Talos has no qemu-guest-agent unless the ISO was built with the Image
  # Factory extension, so agent reads must stay off.
  agent_enabled = false
}
