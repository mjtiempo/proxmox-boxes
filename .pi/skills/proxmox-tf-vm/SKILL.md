---
name: proxmox-tf-vm
description: Add, change or remove a VM deployment in the proxmox-boxes repo (vms/<name>/) using the modules in modules/. Use when asked to create a new VM, switch a VM's image/ISO, resize one, or wire a new Terraform root module against this Proxmox host.
---

# Add or change a VM deployment

One root module per VM under `vms/<name>/`, own state, provider configured there.
Pick the module by *how the guest gets configured*:

| Goal | Module |
|---|---|
| Interactive OS install (Debian netinst, Windows) | `modules/proxmox-iso-vm` |
| Fully automated Linux with SSH, no installer | `modules/proxmox-cloudinit-vm` |
| Talos / Kubernetes appliance | `modules/talos-cluster` (wraps the ISO module) |

## Procedure

1. `mkdir -p vms/<name> && cd vms/<name>`
2. `versions.tf` — copy from `vms/kube-demo-1/versions.tf` (provider with
   `endpoint = "https://proxmox.balay"`, `api_token` via env, `ssh` block with
   `id_rsa`).
3. `main.tf` — one `module` block. Always set explicitly: `node_name`,
   `vm_id` (unique!), `disk_datastore`, and the module's required inputs.
4. `variables.tf` + `terraform.tfvars` — non-secret values only.
5. `outputs.tf` — VM id, IPs, console URL.
6. `source ../.env && terraform init && terraform plan`, show the plan, then
   `terraform apply -auto-approve`.
7. Verify on the host, not just in state:
   `ssh proxmox-balay 'qm config <vmid>'` (check `boot:` order), plus the
   guest-level check for that module (installer banner, cloud-init login, cluster
   `Ready`).

## Values that matter

- VMIDs must be free: `ssh proxmox-balay 'qm list'`, `pvesh get /cluster/nextid`.
- `local-lvm` is lvmthin → `disk_file_format = "raw"`.
- Cloud images: download with `content_type = "import"` onto `ProxmoxData`, name
  the file `.qcow2`. Keep `proxmox_download_file` in the *caller*.
- Static addresses must be outside the DHCP pool (`.100`–`.200` used here).
- Serial console (`serial_console = true`) is what makes `qm terminal` useful.

## Destroy before structural changes

When changing boot mode, image, disk size or addressing of an existing
deployment: `terraform destroy -auto-approve` first, then edit, then apply. Keep
`terraform plan` clean at the end (`No changes`) and report any manual host
command you had to run.
