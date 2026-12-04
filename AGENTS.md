# AGENTS.md

Instructions for coding agents working in **proxmox-boxes** — Terraform building
blocks for the homelab Proxmox VE node at `https://proxmox.balay`.

Read this before touching anything. The repo is small; the failure modes are not.

## Layout

```
modules/                     reusable, never deployed directly
├── proxmox-iso-vm/          VM that boots an ISO (installer, live OS, Talos)
├── proxmox-cloudinit-vm/    cloud image + cloud-init, no installer
└── talos-cluster/           Talos VMs + bootstrap script (kubectl-ready cluster)
vms/                         one Terraform ROOT module per deployed VM
├── .env                     PROXMOX_VE_API_TOKEN (gitignored, local only)
├── .env.example             committed template
└── kube-demo-1/             2-node Talos cluster (VMIDs 110/111)
.pi/skills/                  agent skills for the workflows below
```

## Hard rules

1. **One root module per VM.** Everything under `vms/<name>/` has its own state.
   Never add a `resource` to the repo root; there is no root configuration.
2. **Modules stay reusable.** No `provider` block inside `modules/`, open
   `required_providers` ranges (`>= 0.120, < 1.0`), and no shared volumes: the
   *caller* owns image downloads and snippet names.
3. **Secrets never enter git.** `vms/.env` is the only place a token lives.
   `.gitignore` covers `.env*` (except `.env.example`), `*.tfvars`, `*.tfstate*`,
   `.terraform/`, key material, and Talos artifacts (`_out/`, `talosconfig`,
   `kubeconfig`, `controlplane.yaml`, `worker.yaml`).
4. **Destroy before structural changes.** Rebuild the affected `vms/<name>/`
   deployment (`terraform destroy`, change code, `terraform apply`) — do not
   mutate running infrastructure with ad-hoc `qm`/`pvesh` calls and leave
   Terraform's state drifting. Ad-hoc host commands are for *diagnosis* only,
   and must be reported.
5. **Verify by applying, not by reading.** A change is done when `plan` is
   clean and the thing actually works (nodes `Ready`, pod scheduled, VM boots).
   If something fails, say so with the exact error — no optimistic summaries.

## Commands

```bash
cd vms/<name>
source ../.env                          # PROXMOX_VE_API_TOKEN
terraform init
terraform plan
terraform apply -auto-approve
terraform destroy -auto-approve
```

```bash
# module hygiene (no credentials needed)
terraform fmt -recursive -check
cd modules/<mod> && terraform init -backend=false && terraform validate
```

```bash
# host diagnostics (root over SSH, id_rsa only)
ssh proxmox-balay 'qm list'                     # VMs
ssh proxmox-balay 'qm config <vmid>'            # include the boot order!
ssh proxmox-balay 'lvs -o lv_name,data_percent /dev/pve'
ssh proxmox-balay 'pvesh get /nodes/<node>/storage --output-format json'
ssh proxmox-balay 'qm terminal <vmid>'          # serial console, Ctrl+O to exit
```

Cluster access after a Talos apply:

```bash
cd vms/kube-demo-1
export KUBECONFIG=$PWD/_out/kubeconfig TALOSCONFIG=$PWD/_out/talosconfig
kubectl get nodes -o wide
talosctl -n 192.168.1.240 get members
```

## Environment facts (verified, PVE 9.2.5 / node `proxmox`)

| Item | Value |
|---|---|
| API | `https://proxmox.balay` — Caddy on **:443**; `:8006` is not reachable from the LAN |
| Auth | API token `terraform-prov@pve!tf`, secret in `vms/.env`; PVE user/role `TerraformProv` |
| Node SSH | `ssh proxmox-balay` → `root@192.168.1.20`, key `~/.ssh/id_rsa` (id_ed25519 is NOT authorized) |
| Datastores | `local-lvm` (lvmthin → `raw` only), `local` (iso), `ProxmoxData` (NFS: images, iso, snippets, **import**) |
| Bridge | `vmbr0`, 192.168.1.0/24; DHCP + DNS on 192.168.1.1, pool ~.100–.200 |
| Node DNS | Tailscale MagicDNS — unreachable from guests, never inherit it |

## Traps that cost real time here

- **PVE 9 / QEMU 11 does not enumerate an IDE CD under OVMF/q35** (`bios = "ovmf"`):
  no `/dev/sr0` in the guest. Both cloud-init and Talos boot media depend on it.
  Use `bios = "seabios"`, or move the drive to `sata`.
- **`virtio-scsi-single` hangs Talos bootstrap.** Talos needs `virtio-scsi-pci`,
  which also means `disk_iothread = false` (iothread requires `-single`).
- **Talos 1.14 multi-document configs reject fields**: `machine.network.nameservers`
  and `machine.kubelet.*` fail with "… is already set in v1alpha1 config".
  DHCP stays enabled to supply DNS; per-node patches are applied at
  `gen config` time, never via `apply-config --config-patch`.
- **Talos 1.14 ships flannel** (`KubeFlannelCNIConfig`). Installing the upstream
  manifest creates a second, crash-looping DaemonSet — keep `install_cni = false`.
- **A guest with no ACPI handler (installer at a prompt) makes PVE's graceful
  shutdown hang** and hold `lock-<vmid>.conf`, which blocks every later
  Terraform run. `qm stop <vmid>` first.
- **`agent.enabled = true` with no agent in the guest blocks provider reads**
  (`terraform plan` hangs on `/agent/network-get-interfaces`).
- **`import_from` needs `import`/`images` content and a real image extension**
  (`.qcow2`); `iso` content and `.img` names are rejected.
- **Provider `ssh` block ignores `~/.ssh/config`** and needs `id_rsa`.

## Style

- Comments explain *why*, especially the traps above; link them to the code that
  depends on them. No commented-out code.
- Terraform: `snake_case`, `this` for a module's single resource, inputs and
  outputs with `description`.
- Commits: imperative subject, blank line, then the reason and the traps found.
  Push to `git@github.com:mjtiempo/proxmox-boxes.git` (repo-local
  `core.sshCommand` uses `id_rsa`, so pushes authenticate as `mjtiempo`).

## Skills

`.pi/skills/` holds the procedures for the common jobs:

- `proxmox-tf-vm` — add or change a VM deployment in `vms/`
- `talos-proxmox-cluster` — build, rebuild, operate and debug the Talos cluster
- `proxmox-host-ops` — inspect the PVE host without breaking Terraform's state
