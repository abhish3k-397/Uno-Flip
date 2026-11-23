# UNO-FLIP — Installation & Prerequisites

## Host Requirements

The control machine (your Garuda Linux / Arch host) needs the following tools.

### 1. KVM / libvirt

Verify KVM is working:
```bash
ls /dev/kvm            # must exist
grep -cE '(vmx|svm)' /proc/cpuinfo  # must be > 0
```

Add your user to the libvirt group (log out and back in after):
```bash
sudo usermod -aG libvirt $USER
```

Start and enable libvirtd:
```bash
sudo systemctl enable --now libvirtd
```

### 2. QEMU

```bash
sudo pacman -S qemu-base qemu-img
```

### 3. xorriso (cloud-init ISO builder used by libvirt provider)

```bash
sudo pacman -S libisoburn   # provides xorriso
```

### 4. Terraform

Install from AUR:
```bash
yay -S terraform-bin
# or: paru -S terraform-bin
```

Verify:
```bash
terraform -version   # must be >= 1.6.0
```

### 5. Ansible

```bash
sudo pacman -S ansible
```

Verify:
```bash
ansible --version   # must be >= 2.15
```

Install required collections:
```bash
cd ansible
ansible-galaxy collection install -r requirements.yml
```

### 6. Puppet-lint (host-side, for CI validation only)

The Arch host does not run puppet-agent directly. Install puppet-lint for linting manifests:

```bash
sudo pacman -S ruby
gem install puppet-lint
```

> **Note:** On the Debian 12 VMs, `puppet-agent` from Puppet Inc's official apt repository is installed by Ansible. OpenVox (the community fork) is 100% CLI-compatible if you prefer it.

### 7. Node.js 20 (for Phase 0 lockfile regeneration and local testing)

```bash
sudo pacman -S nodejs npm
node --version   # should be v20.x or later
```

### 8. SSH Keypair

Generate if not already present:
```bash
ssh-keygen -t ed25519 -C "uno-flip-deploy"
# saves to ~/.ssh/id_ed25519 and ~/.ssh/id_ed25519.pub
```

### 9. git, make

```bash
sudo pacman -S git make
```

---

## First-Time Setup

```bash
# 1. Clone the repo (if not already done)
git clone https://github.com/abhish3k-397/Uno-Flip.git
cd Uno-Flip

# 2. Regenerate the lockfile (one-time, requires Node.js)
npm install --package-lock-only

# 3. Create Ansible Vault for secrets
cp ansible/group_vars/vault.yml.example ansible/group_vars/vault.yml
# Edit vault.yml, then encrypt it:
ansible-vault encrypt ansible/group_vars/vault.yml
# Save your vault password to ansible/.vault_pass (gitignored)
echo "your-vault-password" > ansible/.vault_pass
chmod 600 ansible/.vault_pass

# 4. Copy and review Terraform variables
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
# Edit terraform.tfvars: set ssh_public_key_path, review defaults

# 5. Provision everything
make up
```

---

## Remote State (Terraform)

This setup uses **local state** (`terraform/terraform.tfstate`). This is fine for a single-operator lab.

For team use, migrate to remote state (S3, GCS, Terraform Cloud, etc.):
```hcl
# terraform/versions.tf — add backend block
terraform {
  backend "s3" {
    bucket = "your-tf-state-bucket"
    key    = "uno-flip/terraform.tfstate"
    region = "us-east-1"
  }
}
```

---

## Troubleshooting

### `terraform init` fails: provider download error
- The libvirt provider binary must be downloaded. Ensure you have internet access during `terraform init`.
- If behind a proxy: `export HTTPS_PROXY=http://...`

### `terraform apply` fails: `Cannot access storage pool`
- Ensure libvirtd is running: `sudo systemctl start libvirtd`
- Ensure your user is in the libvirt group and you have started a new shell session.

### SSH connection refused after `terraform apply`
- Cloud-init takes 1–3 minutes to complete on first boot.
- Wait and retry: `ssh deploy@192.168.100.10 hostname`

### `ansible-playbook` fails: `Host key verification failed`
- Expected on fresh VMs. `ansible.cfg` sets `host_key_checking = False` for this reason.

### Puppet apply fails with exit code 1 (hard error)
- Check the log: `sudo journalctl -u puppet-apply.service -n 100`
- Common cause: apt package not found — ensure the VM has internet access through the NAT network.

