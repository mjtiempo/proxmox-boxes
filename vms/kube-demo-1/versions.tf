terraform {
  required_version = ">= 1.6"

  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.125"
    }
  }
}

provider "proxmox" {
  endpoint  = var.proxmox_endpoint
  api_token = var.proxmox_api_token != "" ? var.proxmox_api_token : null
  insecure  = false

  ssh {
    agent       = false
    username    = "root"
    private_key = file(pathexpand("~/.ssh/id_rsa")) # root@proxmox authorizes id_rsa only
  }
}

variable "proxmox_api_token" {
  description = "Set via PROXMOX_VE_API_TOKEN (source ../.env); leave empty."
  type        = string
  sensitive   = true
  default     = ""
}
