# ⚙️ Ansible Implementation Report: UNO-FLIP Orchestration & Deployment

---

## 📌 Executive Overview

In the UNO-FLIP architecture, **Ansible** serves as the **procedural orchestrator and release automation engine**. Operating in an agentless manner over SSH, Ansible bridges the gap between raw hardware provisioning (Terraform) and ongoing steady-state configuration enforcement (Puppet).

### Core Responsibilities:
1. **Base System Bootstrapping:** Updates package caches, sets system timezones, and installs baseline utilities (`curl`, `rsync`, `ufw`).
2. **Puppet Bootstrap & CSR Submission:** Installs Puppet 8 packages, configures `puppet.conf`, injects custom Facter external facts, and submits Certificate Signing Requests (CSR) to the OpenVox CA master.
3. **Application Release Lifecycle:** Deploys application code via `rsync`, installs production dependencies (`npm ci`), builds frontend assets (`npm run build:assets`), and restarts the systemd service.
4. **Automated Rollback Protection:** Tests the `/health` endpoint post-deployment; if it fails to respond `200 OK`, Ansible automatically reverts the app directory to the previous working git commit and restores the service.
5. **Multi-Node Smoke Testing:** Validates end-to-end functionality across all provisioned app nodes and the Nagios monitoring dashboard.

---

## 📁 File Structure

All Ansible configurations and playbooks reside in the [`ansible/`](file:///home/nami/projects/Uno-Flip/ansible) directory:

```
ansible/
├── ansible.cfg                        # Global Ansible settings, SSH tuning & path configs
├── inventory/
│   └── hosts.ini                      # Dynamically generated host inventory from Terraform
├── group_vars/
│   ├── all.yml                        # Global environment variables and vaulted secrets
│   └── vault.yml.example              # Example template for secret management
├── playbooks/
│   ├── site.yml                       # Master end-to-end bootstrap & deploy playbook
│   ├── deploy.yml                     # Dedicated application deployment & release playbook
│   ├── converge.yml                   # Forces immediate Puppet convergence across all VMs
│   └── verify.yml                     # Standalone verification and smoke test execution
└── roles/
    ├── common/                        # Baseline OS preparation role
    │   └── tasks/main.yml             # Cloud-init wait, apt update, timezone, baseline tools
    ├── puppet_bootstrap/              # OpenVox / Puppet agent installation & CSR setup
    │   ├── files/                     # Local debian package cache (puppet8-release-bookworm.deb)
    │   ├── handlers/main.yml          # Puppet agent service restart handlers
    │   └── tasks/main.yml             # Repo install, facts injection, CSR submit & cert healing
    ├── uno_app/                       # Application release, build & rollback automation
    │   └── tasks/main.yml             # Rsync code, npm build, service reload, health check
    └── smoke_tests/                   # Post-deployment end-to-end testing
        └── tasks/main.yml             # HTTP, WebSocket, security boundary, and Nagios tests
```

---

## 🔍 Detailed File Analysis & Contents

### 1. `ansible/ansible.cfg`
Configures Ansible execution parameters for speed, reliability, and security:
```ini
[defaults]
inventory = inventory/hosts.ini
host_key_checking = False
retry_files_enabled = False
timeout = 30
stdout_callback = default

[ssh_connection]
pipelining = True
ssh_args = -o ControlMaster=auto -o ControlPersist=60s -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null
```
- **`pipelining = True`:** Dramatically speeds up task execution by reducing the number of SSH connections required to transfer Python modules.
- **`host_key_checking = False`:** Allows new KVM instances with fresh host keys to connect automatically without manual confirmation prompts.

---

### 2. `ansible/inventory/hosts.ini`
Generated dynamically by Terraform whenever the cluster is provisioned:
```ini
[app]
debian-1 ansible_host=192.168.122.17 ansible_user=debian-1 node_id=1
debian-2 ansible_host=192.168.122.18 ansible_user=debian-2 node_id=2

[monitor]
uno-monitor ansible_host=192.168.122.20 ansible_user=debian-monitor

[all:vars]
ansible_python_interpreter=/usr/bin/python3
monitor_ip=192.168.122.20
```

---

### 3. `ansible/group_vars/all.yml`
Stores cluster-wide parameters, system paths, and vaulted credentials:
- `app_port: 3000`: Internal Node.js listening port.
- `app_dir: /opt/uno-flip`: Canonical production directory on app nodes.
- `app_user: uno`: Dedicated unprivileged system user.
- `nagios_admin_user: nagiosadmin`: Web login username for Nagios.
- `nagios_admin_password`: Stored encrypted using **Ansible Vault** (`$ANSIBLE_VAULT;1.1;AES256`).

---

### 4. `ansible/playbooks/site.yml` (Master Orchestrator)
The core playbook executed during `make up`. It coordinates multiple plays in a strict dependency sequence:
1. **Play 1 (All Nodes):** Runs `common` role to wait for cloud-init completion and apply system baselines.
2. **Play 2 (All Nodes):** Runs `puppet_bootstrap` to configure Puppet agent, inject facts, and achieve initial catalog convergence.
3. **Play 3 (App Nodes):** Runs `uno_app` to deploy the Node.js application, build frontend bundles, and start the service.
4. **Play 4 (All Nodes):** Re-runs `puppet agent --test` to ensure configuration steady-state.
5. **Play 5 (Control Host):** Runs `smoke_tests` to verify application and monitoring health.

---

### 5. `ansible/roles/puppet_bootstrap/tasks/main.yml`
One of the most critical roles in the project. It handles:
- **Puppet 8 Repository Setup:** Installs the official `puppet8-release-bookworm.deb` package.
- **`/etc/hosts` Resolution:** Ensures `192.168.122.1 puppet` is mapped in `/etc/hosts`.
- **`puppet.conf` Generation:** Sets `certname = debian-N` and points to server `puppet`.
- **Facter External Facts Injection:** Writes `/etc/puppetlabs/facter/facts.d/uno.yaml`:
  ```yaml
  uno_role: app  # or monitor
  monitor_ip: 192.168.122.20
  uno_servers:
    - { name: debian-1, ip: 192.168.122.17 }
    - { name: debian-2, ip: 192.168.122.18 }
  ```
- **Self-Healing SSL Block:** Executes initial `puppet agent --test`. If an SSL certificate mismatch occurs (e.g. from an uncleaned prior run), the `rescue` block automatically runs:
  ```bash
  rm -rf /etc/puppetlabs/puppet/ssl
  podman exec openvox-master /opt/puppetlabs/bin/puppetserver ca clean --certname {{ certname }}
  ```
  and retries the check-in immediately.

---

### 6. `ansible/roles/uno_app/tasks/main.yml`
Handles the application release cycle and zero-downtime safety checks:
- **Pre-Deploy Snapshot:** Records the current git SHA into `previous_rev` for rollback readiness.
- **Code Synchronization:** Uses Ansible's `synchronize` module (rsync) to sync codebase files while excluding `.git`, `node_modules`, and local cache files.
- **Production Dependencies:** Runs `npm install --omit=dev --no-audit --no-fund`.
- **Asset Compilation:** Runs `npm run build:assets` so `bundle.js` is updated.
- **Service Restart:** Restarts `systemctl restart uno-flip`.
- **Health Verification:** Uses `uri` module to poll `http://127.0.0.1:3000/health` with retries.
- **Automated Rollback Block:** If `/health` fails, Ansible catches the error, rolls back the working directory to `previous_rev`, rebuilds assets, restarts the previous version, and fails the play with detailed diagnostic logs.

---

### 7. `ansible/roles/smoke_tests/tasks/main.yml`
Automated validation executed from the host machine:
- Probes `http://{{ app_ip }}/health` (verifies HTTP 200 and `"status":"OK"`).
- Probes `http://{{ app_ip }}/` (verifies HTML contains `"UNO FLIP"`).
- Probes `http://{{ app_ip }}/metrics` (verifies external callers receive HTTP 403 Forbidden).
- Probes `http://192.168.122.20/nagios4` (verifies HTTP 200 with HTTP Basic Auth).

---

## ⚡ How Ansible Integrates with the Pipeline

```
[ Terraform outputs inventory ]
               │
               ▼
   [ ansible/playbooks/site.yml ]
         ├─► Installs base dependencies
         ├─► Configures & auto-registers with OpenVox Puppet Server
         ├─► Deploys Node.js codebase & runs Webpack/asset builds
         ├─► Restarts systemd units & tests /health endpoint
         └─► Triggers smoke tests across all nodes
```
Ansible guarantees that regardless of how many VMs Terraform creates, every single VM is brought to a fully operational and validated state in minutes.

