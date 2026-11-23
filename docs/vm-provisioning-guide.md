# UNO-FLIP — Automated VM Provisioning & Dynamic Scaling Guide

This guide documents the single-variable scaling configuration for the UNO-FLIP DevOps stack (**Terraform + Ansible + OpenVox/Puppet**).

---

## ⚡ The 1-Step Scaling Workflow

You do **not** need to manually copy-paste VM definitions or configure individual IPs. 

### How to Scale VMs (e.g. from 1 to 2, 3, or more)

1. Open `terraform/terraform.tfvars`:
   ```hcl
   app_vm_count = 2      # <--- Just change this number!
   vm_password  = "kalki"
   ```

2. Run the deployment:
   ```bash
   make up
   ```
   *(Or run `cd terraform && terraform apply`, then `cd ../ansible && ansible-playbook playbooks/site.yml`)*

---

## 🔄 What Happens Automatically

When you set `app_vm_count = 2`:

| Component | Automated Action |
|---|---|
| **Naming** | Automatically generates `debian-1`, `debian-2`, `debian-3`... |
| **Static IPs** | Automatically calculates consecutive IPs: `192.168.122.17`, `192.168.122.18`... |
| **User & Password** | Each VM gets a user matching its hostname (`debian-1`, `debian-2`) with password `kalki` and NOPASSWD sudo. |
| **Ansible Inventory** | Terraform dynamically regenerates `ansible/inventory/hosts.ini` with all active VMs. |
| **Puppet Auto-Signing** | OpenVox Master (`port 8140`) automatically accepts and signs certificate requests for all `debian-*` nodes (`autosign.conf = *`). |
| **Parallel Provisioning** | Ansible bootstraps and configures all VMs simultaneously. |
| **App Deployment** | Node.js 20, Nginx reverse proxy (:80 -> :3000), UFW firewall, and the UNO game are deployed and running on all VMs. |

---

## 🌐 Accessing the Provisioned Game VMs

Once provisioned, each VM runs an independent instance of the UNO game accessible directly on port 80:

- **VM 1**: `http://192.168.122.17/` (SSH: `ssh debian-1@192.168.122.17`, pass: `kalki`)
- **VM 2**: `http://192.168.122.18/` (SSH: `ssh debian-2@192.168.122.18`, pass: `kalki`)
- **VM 3**: `http://192.168.122.19/` (SSH: `ssh debian-3@192.168.122.19`, pass: `kalki`)

---

## 🖥️ Dedicated Persistent Nagios Monitoring Server

A dedicated virtual machine (`uno-monitor`) is deployed permanently alongside the app VMs:
- **IP:** `192.168.122.20`
- **User:** `debian-monitor` (password: `kalki`)
- **Web UI:** `http://192.168.122.20/nagios4` (credentials: `nagiosadmin` / `adminpassword`)

### Dynamic Reflection & Log Persistence
- When `app_vm_count` changes (e.g., from 1 to 2, or 2 to 1), Ansible updates the monitor's Facter facts (`app_nodes`), and Puppet compiles `/etc/nagios4/conf.d/uno.cfg`.
- The `uno-servers` hostgroup and its 12 service checks (HTTP /health, Homepage, Socket.IO probe, NRPE load, disk, memory, Node process, systemd unit checks, metrics) automatically adapt to match active VMs.
- **Log Persistence:** `uno-monitor` has its own dedicated disk (`uno-monitor.qcow2`). Scaling up, down, or destroying app VMs never touches `uno-monitor`. Historical logs (`/var/log/nagios4/nagios.log` and `/var/log/nagios4/archives/`) and retention state (`/var/lib/nagios4/retention.dat`) are preserved indefinitely.

---

## 📉 Fast Scale-Down Workflow

To remove extra VMs without running unnecessary provisioning steps:

1. Set `app_vm_count = 1` in `terraform/terraform.tfvars`.
2. Run:
   ```bash
   make scale-down
   ```
   - Terraform invokes the destroy provisioner to revoke and clean the OpenVox CA certificate (`puppetserver ca clean --certname debian-X`).
   - The extra VM domain and disk are deleted in seconds.
   - Run `make converge` to update Nagios objects on `uno-monitor`.

---

## 🛠️ Verification Commands

```bash
# Check all app VMs responding to ping
cd ansible && LC_ALL=C.UTF-8 ANSIBLE_CONFIG=ansible.cfg ansible app -m ping

# Verify health endpoint on all VMs
curl -s http://192.168.122.17/health
curl -s http://192.168.122.18/health

# Run host smoke tests
make verify

# Re-deploy game code to all VMs at once
make deploy

# Trigger failure scenarios
make fail-crash  # Scenario A: Node process crash -> systemd self-heals
make fail-stop   # Scenario B: Service stopped -> Puppet restores
make fail-drift  # Scenario C: Config drift -> Puppet restores
```
