# fleet-ansible

Ansible playbooks with two jobs. `provision.yml` configures and hardens Proxmox hosts (VE, PBS and PMG) and other Debian-based hosts. `site.yml` builds the fleet's NixOS VMs: it creates each VM, installs NixOS on it, and deploys its stacks through Komodo.

`provision.yml` runs as it is against the included example inventory, `hosts.yml`, which holds placeholder data only: no real hostnames, keys, certificates or credentials. `site.yml` does not: it needs the generated files in a private repo, and the repo's root has no `nixos/` folder, so it stops at its first check. `nixos-sync.yml` can be tried against `hosts.yml`, and [private-repo.example](private-repo.example/) shows the whole private repo. To layer your real data on top, see [Using your own environment](#using-your-own-environment).

## What the control node needs

The control node is the machine `ansible-playbook` runs on. What it needs depends on the playbook.

| Tool | Needed by | What for |
| --- | --- | --- |
| ansible-core >= 2.15 | Every playbook | `ansible.builtin.deb822_repository` |
| The collections in `requirements.yml` | Every playbook | Installed with `ansible-galaxy` |
| Python's netaddr and jmespath | `provision.yml` | The `ansible.utils.ipaddr` and `json_query` filters |
| sshpass | `provision.yml` | Password logins with `--ask-pass` |
| nix, with flakes enabled | `site.yml`, and `provision.yml` on a Proxmox VE host | Installing and deploying NixOS, and building the installer ISO |
| sops, with the age key | Every playbook, once the inventory has a sops file | Decrypting `group_vars/all/secrets.sops.yaml` |
| OpenTofu | `site.yml` | Creating the VMs |

netaddr and jmespath run on the control node, so whichever Python `ansible-playbook` runs under has to be able to import them. `provision.yml` uses `json_query` in its own target prompt, so it needs both on every run, not only for a Proxmox VE host.

Flakes are enabled by this line in `/etc/nix/nix.conf` or `~/.config/nix/nix.conf`:

```ini
experimental-features = nix-command flakes
```

sops reads the age key from `SOPS_AGE_KEY` or `SOPS_AGE_KEY_FILE` in the environment. The example inventory has no sops file, so it needs neither sops nor a key.

With nix on the control node, the other tools can come from it, with nothing installed:

```bash
nix shell nixpkgs#ansible nixpkgs#sops nixpkgs#opentofu -c \
  ansible-playbook -i ../fleet-private/hosts.yml site.yml -e target=ex01
```

## Quick start

This provisions the machine you run it on, as the example host `ubuntu`, on a current Debian or Ubuntu release.

```bash
sudo apt install git ansible sudo python3-netaddr python3-jmespath sshpass figlet

git clone https://github.com/myah-mitchell/fleet-ansible /tmp/fleet-ansible
cd /tmp/fleet-ansible

ansible-galaxy install -r requirements.yml

ansible-playbook -i hosts.yml -c local provision.yml \
  -e '{"target":"ubuntu", "server_password":"", "short_name":"", "abbr_name":"", "location_abbr":"", "domain_name":""}'
```

`provision.yml` needs `server_password` and four identity values: `short_name`, `abbr_name`, `location_abbr` and `domain_name`. The commands here pass them with `-e`, which sets them for the whole run. They can also live in the inventory, per host, per group, or fleet-wide under `all: vars:` in `hosts.yml`, but only when `-e` leaves them out, since `-e` always wins.

Whatever neither sets is asked for once at the start of the run. Without a terminal, as under Semaphore, nothing can be asked. A missing identity value then stops the run, and a missing `server_password` counts as empty, which leaves every password as it is.

### Running from a virtualenv instead

The quick start installs into the system's Python. To keep this repo's dependencies apart, use a virtualenv for the Python side. `figlet` and `sudo` stay system packages either way.

```bash
sudo apt install git python3-venv sshpass figlet

git clone https://github.com/myah-mitchell/fleet-ansible /tmp/fleet-ansible
cd /tmp/fleet-ansible

python3 -m venv .venv
source .venv/bin/activate
pip install ansible-core netaddr jmespath

ansible-galaxy install -r requirements.yml

ansible-playbook -i hosts.yml -c local provision.yml \
  -e '{"target":"ubuntu", "server_password":"", "short_name":"", "abbr_name":"", "location_abbr":"", "domain_name":""}'
```

Run `source .venv/bin/activate` again in any new shell before using `ansible-playbook` or `ansible-galaxy`.

### Running against a remote host

The quick start uses `-c local`, so everything runs on the machine you call `ansible-playbook` from. To provision a remote host over SSH instead:

1. Set the host's `ansible_host` to its real address, in `hosts.yml` or in your private repo's inventory.
2. Drop `-c local`, so Ansible connects over SSH.
3. Connect as `root`, or as an existing account that can use sudo, for the first run. A new host has no `ansible` account yet, since the `users` role creates it on that run.

```bash
ansible-playbook -i hosts.yml provision.yml \
  -e '{"target":"pve_host", "server_password":"", "short_name":"", "abbr_name":"", "location_abbr":"", "domain_name":""}' \
  -u root --ask-pass --ask-become-pass
```

| Option | What it does |
| --- | --- |
| `-u root` | Picks the connecting user, in place of `ansible_account` |
| `--ask-pass` | Asks for the SSH password. Use `--private-key` with a path instead for key authentication |
| `--ask-become-pass` | Asks for the password that privilege escalation needs. Drop it when the account has passwordless sudo, or when you connect as `root` |

On later runs, drop `-u root` and the password options. The `users` role has created the `ansible` account and installed your `ansible_ssh_public_keys` on it, so Ansible connects as that account with its key.

`provision.yml` never runs against a NixOS VM. Those are built by `site.yml`, and `provision.yml` stops at a host with `NIXOS: true` or one that is not Debian-based.

## A quick Ubuntu VM with Docker

For a VM outside the NixOS fleet, the `pve` role can build an Ubuntu cloud-init template on a Proxmox VE host. A clone of it provisions itself on its first boot: it clones this repo and runs `provision.yml` on itself as the `ubuntu_docker` host in [hosts.yml](hosts.yml), which installs Docker. The template is off by default, and `site.yml` never touches it or its clones.

### Set up the template

1. On the Proxmox VE host in your private repo's `hosts.yml`, set `pve_ubuntu_template: true`, and `pve_template_storage` when its VM disks are not on `local-zfs`. The other `pve_template_*` settings, such as the VLAN and disk sizes, are in [roles/pve/defaults/main.yml](roles/pve/defaults/main.yml).
2. Build the template:

   ```bash
   ansible-playbook -i ../fleet-private/hosts.yml provision.yml \
     -e target=pve_host --tags pve-cloudinit
   ```

A cron job rebuilds the template every week from the current Ubuntu image.

A clone never reads your private repo. Step 2 copies the names and domain, SSH public keys, client account name, dotfiles variables, CA certificates and Komodo Core address and key from it into the cloud-init file. Run step 2 again after changing any of them, so that new clones get the change.

A clone skips the dotfiles unless you set `github_public_read_token`, because GitHub allows only 60 API calls an hour without a token and the dotfiles take about 50. Every clone gets a copy of the token, so [create a fine-grained token](https://github.com/settings/personal-access-tokens/new) with access to public repositories only and no permissions. Set it in your private repo's `group_vars/all/secrets.sops.yaml`. When it expires, replace it and run step 2 again, or new clones fail to install the dotfiles.

To change what a clone installs, edit the `ubuntu_docker` host in [hosts.yml](hosts.yml) and push it, since a clone reads that file from GitHub.

### Create a VM

On the Proxmox VE host, clone the template and start the clone. The VM's name becomes its hostname.

```bash
qm clone 2604001 <vmid> --name <vm-name> --full
qm start <vmid>
```

Use a full clone, because a linked clone stops the weekly rebuild. The VM takes its address from DHCP unless you set one with `qm set <vmid> --ipconfig0` before the first start.

Provisioning takes several minutes, and the VM reboots at the end when an upgraded package needs it. Log in as the `ansible` account, the only one with sudo and no password, to check that it worked:

```bash
sudo cloud-init status --long
sudo less /var/log/cloud-init-output.log
```

If the run failed before the `ssh` role, that account may not work yet. Log in as `root` with an admin key instead.

The VM's volumes are on its OS disk and go when the VM does. To keep them on a disk of their own, see `docker_persist_disk` in [roles/docker/defaults/main.yml](roles/docker/defaults/main.yml).

## From nothing to running stacks: site.yml

`site.yml` builds the NixOS VMs, which are the inventory's hosts with `NIXOS: true`. For each host in `target` it runs five stages, and each one has a tag of the same name. The wait stage carries the `vms` tag as well, so a run limited to `vms` still waits for the VM.

| Stage | What it does |
| --- | --- |
| `vms` | Creates the Proxmox VM through the [fleet-opentofu](https://github.com/myah-mitchell/fleet-opentofu) repo, when the private repo's `opentofu/prod.tfvars` describes one. The VM is blank and boots the installer ISO |
| `wait` | Waits for the host to answer on its SSH port |
| `nixos` | Installs NixOS when the host is running the installer, then deploys the host's configuration |
| `komodo` | Has Komodo deploy the host's Stacks through a Resource Sync |
| `dotfiles` | Logs in to a host with `DOTFILES: true` as the deploy account and runs the `dotfiles` role, which has dfutil set up the client account's dotfiles |

```bash
ansible-playbook -i ../fleet-private/hosts.yml site.yml -e target=ex01
```

A host that already runs NixOS is never installed again, so a second run only deploys what changed. With `--check`, nothing is installed, and for a host that already runs NixOS the deploy evaluates its configuration on the control node and prints what would be built, without building it or reaching the host. The komodo stage checks the committed sync file, and reaches neither Periphery nor the Resource Sync. The dotfiles stage logs in to a host the nixos stage found installed, and lists what dfutil would change.

The komodo stage needs Komodo's API key and secret, in `KOMODO_API_KEY` and `KOMODO_API_SECRET`. When they are not set, the stage says so and skips the deploy, and the run still ends without a failure. That is how the first run of the first host goes: km01, the host that runs Komodo Core, has no Core yet to make a key. The run creates km01's VM, installs and deploys NixOS, and deploys no Stacks. Once Core is running and has a service user, run the komodo stage again with the key set:

```bash
ansible-playbook -i ../fleet-private/hosts.yml site.yml -e target=km01 --tags komodo
```

### What builds the host

Ansible does not configure a NixOS host. The host's whole system is a NixOS configuration, built by the [fleet-nixos](https://github.com/myah-mitchell/fleet-nixos) flake from two kinds of file in the private repo:

| File | Holds |
| --- | --- |
| `nixos/fleet.json` | The values every host shares: names, domain, accounts, SSH keys |
| `nixos/hosts/<host>.json` | One host's network, features, and the folders, files and ports its stacks need |

`nixos-sync.yml` writes both from the inventory, and `komodo-sync.yml` writes the files Komodo's Resource Sync reads. Run both after any change to a NixOS host in the inventory, then commit what they wrote. `site.yml` stops at a host whose committed files are out of date, and when anything under the private repo's `nixos/` or `secrets/` is not committed, since the flake reads only what git tracks.

```bash
ansible-playbook -i ../fleet-private/hosts.yml nixos-sync.yml
ansible-playbook -i ../fleet-private/hosts.yml komodo-sync.yml
```

Up to the dotfiles stage, nothing in `site.yml` runs on the host itself. Every task runs on the control node, where the `nixos` role clones the flake and calls its `host-state`, `install-host` and `deploy-host` commands, which do the SSH. The dotfiles stage is the one that logs in, as the deploy account, and trusts only the host key in the private repo's `secrets/host-keys/<host>.yaml`. It needs Python on the host, which the host's `dotfiles` feature provides, along with nix-ld for the glibc builds dfutil downloads. The stage comes last, so a failure there never keeps a host's Stacks from being deployed.

### The installer ISO

A new VM boots from the installer ISO on its Proxmox host's `local` storage. `provision.yml` puts it there: the `pve` role builds the ISO once on the control node and copies it to every Proxmox VE host. To do only that:

```bash
ansible-playbook -i ../fleet-private/hosts.yml provision.yml \
  -e target=pve_host --tags pve-installer-iso
```

The ISO holds no secret. Its sshd makes a new host key at every boot, and `install-host` reads that key through the VM's guest agent before it sends a host its keys. To do that, the `nixos` role logs in to the VM's Proxmox VE host as the `ansible` account and runs `qm`, so each Proxmox VE host needs `pve_ssh_host_key` in the inventory: its ed25519 SSH host key, as `ssh-ed25519 AAAA...`. Read it at the host's console, not over the network:

```bash
cat /etc/ssh/ssh_host_ed25519_key.pub
```

`site.yml` stops before an install when the VM's Proxmox host has no such key.

The ISO is built from the files git tracks in the private repo, so commit `nixos/fleet.json` before building, and build again after the SSH keys in it change. The role stops when the file is untracked or has uncommitted changes, and skips the build when the private repo has no `nixos/fleet.json`. In check mode it checks the file and neither builds nor copies the ISO.

The setup `site.yml` needs, the environment variables it reads, and what it overwrites are in [How a host is built](https://fleet-docs.myah-mitchell.com/fleet-bootstrap/concepts/how-a-host-is-built/).

## Using your own environment

Everything real and private lives in a private repo: hostnames, addresses, SSH public keys, CA certificates, the login banner, the account names, and the secrets.

| File | Holds |
| --- | --- |
| `hosts.yml` | The inventory: every host, with its variables |
| `group_vars/all/private.yml` | Fleet values that are not secret, loaded for every host |
| `group_vars/all/secrets.sops.yaml` | The secrets Ansible needs, encrypted with sops |
| `opentofu/prod.tfvars` | The Proxmox servers and the VMs, for `site.yml` |
| `komodo/stacks/<host>.toml` | Each host's Komodo Stacks, written by `komodo-sync.yml` |
| `nixos/` | Each NixOS host's data, written by `nixos-sync.yml` |
| `secrets/` | The secrets the NixOS hosts read, encrypted with sops |

Everything in this repo is generic automation with empty or generic defaults, so it never changes per environment.

To use your own data, build a private repo with those files. [private-repo.example](private-repo.example/) is a skeleton to copy, with full instructions. Check it out next to this repo:

```text
src/
  ansible/          this repo
  fleet-private/    yours
```

Then point Ansible at its inventory:

```bash
cd ansible
ansible-playbook -i ../fleet-private/hosts.yml provision.yml -e target=vh01
```

Ansible loads the `group_vars/` folder next to an inventory file, and the roles find the other files next to it too, so nothing is copied between the two repos. Each stays an ordinary git checkout. Semaphore does the same by reading the inventory from the private repo.

## Forking

The GitHub user or organisation these repos live under is one variable: `github_user` in [group_vars/all/vars.yml](group_vars/all/vars.yml). Change it to your own, and every clone URL in the roles follows.

## Structure

| Path | What it is |
| --- | --- |
| `hosts.yml` | The example inventory, with placeholder data |
| `provision.yml` | Configures an existing Debian-based host. Its roles can be picked by tag |
| `site.yml` | Builds the NixOS VMs: creates them, installs and deploys NixOS, deploys their Komodo Stacks, and sets up the client account's dotfiles |
| `nixos-sync.yml` | Writes the private repo's `nixos/` files from the inventory |
| `komodo-sync.yml` | Writes the private repo's `komodo/stacks/<host>.toml` files from the inventory |
| `group_vars/all/vars.yml` | Shared defaults to edit in a fork, which is `github_user` only |
| `group_vars/all/stacks.yml` | `runs_stacks`, the one test of whether a host runs stacks, which the roles and the sync playbooks share |
| `roles/` | One role per concern |
| `private-repo.example/` | A worked example of the private repo |

Most roles configure a Debian-based host and run from `provision.yml`. Four belong to `site.yml` and the two sync playbooks. They run on the control node, except for the `nixos` role's dotfiles tasks, which log in to a NixOS host and run the `dotfiles` role there, as `provision.yml` does on a Debian-based host:

| Role | What it does |
| --- | --- |
| `vms` | Creates the VMs through OpenTofu |
| `nixos` | Writes a host's NixOS data, installs and deploys NixOS, and logs in to a host for the `dotfiles` role |
| `stacks` | Works out which stacks a host runs |
| `komodo_stacks` | Writes a host's Komodo sync file, and deploys its Stacks |

## License

Copyright (C) 2026 Myah Mitchell. Licensed under the [GNU Affero General Public License v3.0 or later](LICENSE). You can use, modify, and share this code, but any modified version you distribute or offer over a network must be released under the same license with this notice kept.

The audit rules in `roles/auditd/files/rules/` come from [linux-audit/audit-userspace](https://github.com/linux-audit/audit-userspace/tree/master/rules) and keep their original license.
