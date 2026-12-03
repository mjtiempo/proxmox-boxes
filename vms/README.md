# vms/

One directory per deployed VM. Each directory is its **own Terraform root
module** with its own state — so a broken VM never blocks another one, and
`terraform destroy` in one directory cannot take out the others.

```
vms/
├── vm-tf-debian/          # ISO VM            (107)
│   ├── versions.tf        # provider config + backend
│   ├── main.tf            # calls ../../modules/proxmox-iso-vm
│   ├── terraform.tfvars   # values for this VM (gitignored)
│   └── README.md          # what this VM is for
└── vm-tf-ubuntu/          # cloud image VM    (108)
    └── ...
```

Credentials live one level up, in `vms/.env` (gitignored):

```bash
source ../.env   # exports PROXMOX_VE_API_TOKEN
```

## Scaffold a new VM

```bash
mkdir -p vms/vm-tf-ubuntu && cd vms/vm-tf-ubuntu
cp ../../.gitignore .            # or keep the repo-level one, it globs
```

`versions.tf`:

```hcl
terraform {
  required_version = ">= 1.6"

  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.125"
    }
  }

  # Local state is fine for a single operator; uncomment for a shared backend.
  # backend "s3" {
  #   bucket         = "tfstate"
  #   key            = "proxmox/vm-tf-ubuntu.tfstate"
  #   region         = "us-east-1"
  #   dynamodb_table = "tfstate-lock"
  # }
}

provider "proxmox" {
  endpoint  = "https://proxmox.balay" # Caddy on :443, not :8006
  api_token = var.proxmox_api_token != "" ? var.proxmox_api_token : null
  insecure  = false # the CA chain is trusted locally

  ssh {
    agent       = false
    username    = "root"
    # root@proxmox only authorizes id_rsa, and ~/.ssh/config is ignored here.
    private_key = file(pathexpand("~/.ssh/id_rsa"))
  }
}

variable "proxmox_api_token" {
  type      = string
  sensitive = true
  default   = ""
}
```

`main.tf` — cloud image VM:

```hcl
resource "proxmox_download_file" "ubuntu_cloud" {
  node_name    = "proxmox"
  datastore_id = "ProxmoxData"
  content_type = "import"
  url          = "https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img"
  file_name    = "noble-server-cloudimg-amd64.qcow2"
  overwrite    = false
}

module "vm" {
  source = "../../modules/proxmox-cloudinit-vm"

  node_name          = "proxmox"
  vm_id              = 108
  name               = "vm-tf-ubuntu"
  image_file_id      = proxmox_download_file.ubuntu_cloud.id
  disk_datastore     = "local-lvm"
  disk_size          = 20
  ssh_keys           = [trimspace(file("~/.ssh/id_ed25519.pub"))]
  snippets_datastore = "ProxmoxData"
  vendor_data        = <<-EOT
    #cloud-config
    packages: [qemu-guest-agent]
    runcmd: [[systemctl, enable, --now, qemu-guest-agent]]
  EOT
}
```

`main.tf` — ISO VM:

```hcl
module "vm" {
  source = "../../modules/proxmox-iso-vm"

  node_name      = "proxmox"
  vm_id          = 107
  name           = "vm-tf-debian"
  disk_datastore = "local-lvm"
  disk_size      = 32
  cdrom_file_id  = "local:iso/debian-12.5.0-amd64-netinst.iso"
  boot_order     = ["ide3", "scsi0"]
}
```

`terraform.tfvars` (gitignored — put only non-secret values):

```hcl
# keep secrets in ../.env, not here
```

Then:

```bash
cd vms/vm-tf-ubuntu
source ../.env
terraform init && terraform plan && terraform apply
```

## Post-install automation

When a VM needs more than hardware, add a script and call it from a
`terraform_data` resource so `terraform apply` is the whole workflow:

```hcl
resource "terraform_data" "bootstrap" {
  count            = var.run_bootstrap ? 1 : 0
  triggers_replace = { for k, m in module.vm : k => m.vm_id }

  provisioner "local-exec" {
    command = "bash ${path.module}/scripts/bootstrap.sh"
    environment = { OUT_DIR = "${path.module}/_out" /* ... */ }
  }
  depends_on = [module.vm]
}
```

Two rules that keep this sane: the script must be **idempotent** (re-running
`apply` is normal), and anything secret it produces goes in a gitignored `_out/`.
`vms/kube-demo-1/` is the reference implementation (Talos: config, bootstrap,
kubeconfig, CNI).

## Conventions

- **VMIDs are unique per directory.** `terraform state list` in one directory
  knows nothing about another; two directories with the same `vm_id` will fight.
- **Never edit `modules/` to fix a single VM** — use the module inputs, and put
  one-off config in that VM's `main.tf`/patches.
- **Secrets**: `PROXMOX_VE_API_TOKEN` in `vms/.env` only. Anything in
  `terraform.tfvars` ends up in plaintext; state always does.
- **Image downloads belong to the VM that needs them** (or to a shared
  `vms/_images/` root if you want several VMs on one download — then reference
  the `proxmox_download_file.id` via `terraform_remote_state` or a hardcoded volid).
