# kube-demo-1 — a 2-node Talos cluster, one `terraform apply`.
#
# All the machinery lives in modules/talos-cluster: VMs from the ISO module,
# static addressing, talosctl config/apply/bootstrap, kubeconfig and CNI.

locals {
  nodes = {
    cp-1 = {
      vmid   = var.controlplane_vmid
      role   = "controlplane"
      ipv4   = var.controlplane_ipv4 # static: this is the Kubernetes API endpoint
      cores  = var.controlplane_cores
      memory = var.controlplane_memory
    }
    worker-1 = {
      vmid   = var.worker_vmid
      role   = "worker"
      ipv4   = var.worker_ipv4
      cores  = var.worker_cores
      memory = var.worker_memory
    }
  }
}

module "talos_cluster" {
  source = "../../modules/talos-cluster"

  cluster_name = var.cluster_name
  node_name    = var.proxmox_node
  nodes        = local.nodes

  talos_iso_file_id = var.talos_iso_file_id
  disk_datastore    = var.disk_datastore
  bridge            = var.bridge

  network_gateway = var.network_gateway

  run_bootstrap = var.run_bootstrap
  install_cni   = var.install_cni
}
