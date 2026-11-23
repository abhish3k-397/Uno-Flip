# 🚀 UNO-FLIP DevOps Engineering Report
## Infrastructure as Code, Configuration Management, Deployment Automation & Persistent Monitoring

---

## 📌 Executive Summary

This report documents the end-to-end DevOps engineering pipeline designed and implemented for the **UNO-FLIP** distributed multiplayer web application. 

The objective of this architecture is to achieve **zero-touch automation**, **high availability**, **horizontal elasticity**, and **continuous self-healing** on local KVM/libvirt virtualization using industry-standard DevOps tools:

```
+───────────────────────────────────────────────────────────────────────────────────+
│                                 DEVOPS TOOLCHAIN                                  │
│                                                                                   │
│   [ Terraform ]        [ Ansible ]           [ Puppet / OpenVox ]     [ Nagios 4 ] │
│   Infrastructure       Orchestration &       Desired State &          Persistent   │
│   Provisioning         App Deployment        Self-Healing Drift       Monitoring   │
+───────────────────────────────────────────────────────────────────────────────────+
```

### Key Capabilities Delivered:
- **1-Command Cluster Provisioning (`make up`):** Fully automates VM creation, network configuration, Puppet CA signing, application deployment, and monitoring registration.
- **Elastic Multi-Node Scaling:** Change `app_vm_count = N` in `terraform.tfvars`, and VMs are automatically provisioned, bootstrapped, deployed, and registered into Nagios.
- **Dedicated Persistent Monitoring Node (`uno-monitor`):** Operates on an isolated VM (`192.168.122.20`), preserving all historical alerts, logs, and metrics across scaling and VM destruction.
- **Master-Agent Configuration Management (OpenVox):** Continuous drift enforcement every 5 minutes; automatically repairs crashed services, stopped daemons, and corrupted configurations.
- **Self-Healing SSL Lifecycle:** Dynamic certificate request, auto-signing, and automated revocation upon VM destruction, preventing SSL private-key mismatches on rebuilds.

---

## 🏗️ System Architecture & Network Topology

The architecture runs on a private libvirt NAT network (`192.168.122.0/24`) with strict network boundaries and dedicated host roles:

```
                        ┌──────────────────────────────────────────────┐
                        │              Host Machine (KVM)              │
                        │   Terraform  |  Ansible  |  OpenVox Master   │
                        └──────────────────────┬───────────────────────┘
                                               │ libvirt default NAT
                                               │ (192.168.122.1 / gateway)
                     ┌─────────────────────────┴────────────────────────┐
                     │                                                  │
       ┌─────────────▼─────────────┐                      ┌─────────────▼─────────────┐
       │   App Nodes (debian-N)    │                      │  Monitoring (uno-monitor) │
       │  192.168.122.17, .18, ... │                      │      192.168.122.20       │
       ├───────────────────────────┤                      ├───────────────────────────┤
       │ • Nginx Reverse Proxy (:80)│◄─── NRPE (:5666) ───┤ • Nagios 4 Core Engine    │
       │ • Node.js UNO-FLIP (:3000)│◄─── HTTP / Metrics ─┤ • Apache 2 (CGI / Web UI) │
       │ • Socket.IO WebSockets    │                      │ • Custom Python Probes    │
       │ • NRPE Daemon (:5666)     │                      │ • Persistent Log Storage  │
       │ • OpenVox Puppet Agent    │                      │ • OpenVox Puppet Agent    │
       │ • UFW Strict Firewall     │                      │ • UFW Strict Firewall     │
       └───────────────────────────┘                      └───────────────────────────┘
```

### Virtual Machine Directory

| VM Hostname | IP Address | vCPU | RAM | Role & Exposed Services |
|---|---|:---:|:---:|---|
| **`debian-1`** | `192.168.122.17` | 1 | 1 GB | App Node 1: Nginx (`:80`), Node.js (`:3000`), NRPE (`:5666`) |
| **`debian-2`** | `192.168.122.18` | 1 | 1 GB | App Node 2: Nginx (`:80`), Node.js (`:3000`), NRPE (`:5666`) |
| **`uno-monitor`**| `192.168.122.20` | 1 | 1 GB | Dedicated Monitor: Nagios 4, Apache2 (`:80`), Monitoring storage |
| **`openvox-master`**| Host (`:8140`) | Container | 1 GB | Puppet CA & Catalog Master (OpenVox Server) |

---

## 🛠️ Tool Ownership & Responsibility Matrix

To prevent tool conflicts and race conditions, the architecture strictly adheres to the **Single Ownership Principle**: *no configuration file, package, or service is owned by more than one tool.*

```
+─────────────────+─────────────────────────────────────────────────────────────────+
| Tool            | Exact Scope & Responsibility                                    |
+─────────────────+─────────────────────────────────────────────────────────────────+
| 🌍 Terraform    | • Provisions KVM volumes, networks, and cloud-init definitions. |
|                 | • Dynamically renders Ansible inventory & Puppet external facts.|
|                 | • Manages CA cleanups on VM destruction.                        |
+─────────────────+─────────────────────────────────────────────────────────────────+
| ⚙️ Ansible      | • One-shot system bootstrapping (apt updates, baseline tools).  |
|                 | • Injects OpenVox agent and submits initial signed CSRs.        |
|                 | • Application deployment (rsync, npm build, systemd restarts).  |
|                 | • Automated post-deployment smoke testing & rollback.           |
+─────────────────+─────────────────────────────────────────────────────────────────+
| 🛡️ Puppet /     | • Enforces continuous steady-state configuration every 5 mins.  |
|    OpenVox      | • Owns Nginx vhost files, UFW rules, systemd service units.     |
|                 | • Dynamically compiles Nagios host definitions via EPP template.|
|                 | • Self-heals service drift, unauthorized edits, or crashes.     |
+─────────────────+─────────────────────────────────────────────────────────────────+
| 📊 Nagios 4     | • 24/7 persistent active and passive health checks.             |
|                 | • Monitors 12 distinct health metrics per app VM.               |
|                 | • Retains alert history and logs across app VM lifecycles.      |
+─────────────────+─────────────────────────────────────────────────────────────────+
```

---

## 🔄 The Complete DevOps Pipeline

The following flowchart illustrates how the tools hand off responsibilities sequentially from infrastructure initialization to monitoring verification:

```
[ Developer / CI/CD ]
         │
         ▼
   `make up` (Makefile)
         │
         ├─► [ Step 1: OpenVox Master Validation ]
         │     └─ Checks container status, port 8140 readiness, /etc/hosts resolution.
         │
         ├─► [ Step 2: Terraform Apply ]
         │     ├─ Creates Debian 12 KVM virtual disks from base cloud image.
         │     ├─ Attaches cloud-init network & user configs (debian-1, debian-2, uno-monitor).
         │     └─ Dynamically renders:
         │          ├── ansible/inventory/hosts.ini
         │          └── ansible/group_vars/all.yml
         │
         ├─► [ Step 3: Ansible Bootstrap (playbooks/site.yml) ]
         │     ├─ Common Role: Sets timezones, installs prerequisites.
         │     ├─ Puppet Bootstrap Role:
         │     │    ├─ Configures puppet.conf with certname & server IP.
         │     │    ├─ Writes Facter facts (`uno_servers`, `role`).
         │     │    ├─ Executes `puppet agent --test` (CSR auto-signed by OpenVox).
         │     │    └─ Enables background puppet agent daemon.
         │     │
         │     ├─ App Deployment (uno_app role):
         │     │    ├─ Rsyncs UNO-FLIP application to target nodes.
         │     │    ├─ Runs `npm install --omit=dev` & `npm run build:assets`.
         │     │    └─ Restarts `uno-flip.service` & verifies HTTP 200 on `/health`.
         │     │
         │     └─ Puppet Convergence:
         │          └─ Runs Puppet agent to ensure systemd and Nginx vhosts are locked.
         │
         └─► [ Step 4: Verification & Output ]
               ├─ Runs automated HTTP, WebSocket, security & metrics smoke tests.
               └─ Displays active game endpoints & Nagios dashboard URL.
```

---

## 🔬 In-Depth Tool Integration

### 1. Terraform (Infrastructure as Code)
- **Location:** `terraform/`
- **Mechanism:** Uses the `dmacvicar/libvirt` provider to define immutable cloud infrastructure.
- **Dynamic Variable:** `app_vm_count` drives `count = var.app_vm_count` on all VM resources.
- **Automation Tie-In:** Uses `templatefile()` inside `terraform/outputs.tf` to generate the Ansible inventory file dynamically:
  ```hcl
  resource "local_file" "ansible_inventory" {
    content  = templatefile("${path.module}/templates/inventory.tftpl", { ... })
    filename = "${path.module}/../ansible/inventory/hosts.ini"
  }
  ```
- **Lifecycle Cleanups:** When a VM is destroyed, a `destroy` provisioner runs `puppetserver ca clean --certname ${self.name}` inside the OpenVox container, preventing future SSL collision errors.

### 2. Ansible (Orchestration & Deployment)
- **Location:** `ansible/`
- **Mechanism:** Agentless automation over SSH using YAML playbooks and modular roles.
- **Idempotent Deployment:** Application deployment compiles frontend bundles (`npm run build:assets`), restarts the Node.js unit, and probes `/health`. If the health check fails, an automated rollback restores the previous working revision.
- **Multi-Host Vault Encryption:** Sensitive credentials (such as the Nagios `nagiosadmin` password) are securely encrypted with Ansible Vault (`ansible/group_vars/all.yml`).

### 3. Puppet / OpenVox (Continuous Desired-State Configuration)
- **Location:** `puppet/`
- **Mechanism:** Master-agent configuration management architecture communicating over TLS port 8140.
- **Dynamic Nagios Templating (`uno.cfg.epp`):**
  The monitor node's Puppet manifest reads the external fact `$facts['uno_servers']` (populated with all currently active VM IPs) and iterates over it to declare:
  - Nagios `host` definitions for each app node.
  - Nagios `service` definitions (HTTP, /health, Sockets, Metrics, NRPE, Systemd).
  - The `uno-servers` hostgroup.
- **Self-Healing Loop:** OpenVox agent runs every 5 minutes. If an engineer manually alters an Nginx configuration, stops a required service, or deletes a directory, Puppet automatically reverts the system to canonical state.

### 4. Nagios 4 (Persistent Monitoring & Telemetry)
- **Location:** `puppet/modules/nagios_server/`
- **Mechanism:** Dedicated Nagios Core daemon on `192.168.122.20` paired with Apache 2.
- **Root Redirection & UX:** Apache is configured with `RedirectMatch ^/$ /nagios4/` and `a2enmod cgi` so browsing to `http://192.168.122.20` immediately lands on the active Nagios console.
- **12 Comprehensive Health Checks per Node:**
  1. `PING` (ICMP latency & packet loss)
  2. `SSH` (port 22 responsiveness)
  3. `HTTP /health` (probes JSON response: `{"status":"OK"}`)
  4. `HTTP Homepage` (verifies HTML markup integrity)
  5. `Socket.IO Probe` (custom Python script completing a full WebSocket roundtrip)
  6. `UNO Metrics` (custom Python probe tracking active rooms and connected players)
  7. `Node Process` (NRPE verification of node process count)
  8. `uno-flip systemd` (NRPE verification of service active state)
  9. `nginx systemd` (NRPE verification of proxy active state)
  10. `Disk /` (root partition utilization)
  11. `Load` (CPU load averages)
  12. `Memory` (RAM consumption)

---

## 🧪 Self-Healing & Drift Scenarios

The infrastructure was subjected to failure injection simulations (`scripts/simulate_failure.sh`):

| Incident Scenario | Injection Method | Detecting Agent | Self-Healing Mechanism | Recovery Time |
|---|---|---|---|:---:|
| **Node.js Process Crash** | `kill -9 <node_pid>` | systemd | `Restart=on-failure` unit configuration | `< 1 second` |
| **Service Unintentionally Stopped** | `systemctl stop uno-flip` | Puppet Agent / Nagios | Puppet catalog run detects stopped state and starts service | `< 5 minutes` |
| **Nginx Configuration Drift** | Corrupt `/etc/nginx/sites-available/uno-flip.conf` | Puppet Agent / Nagios | Puppet restores canonical template and reloads Nginx | `< 5 minutes` |
| **Scale-Down & Re-Scale Up** | Reduced `app_vm_count` then restored | Terraform / CA | Terraform cleans revoked certs; OpenVox issues fresh CSR without conflict | Instant |

---

## 📊 Verification & Smoke Test Output

Running `make verify` tests all provisioned instances simultaneously across all security boundaries:

```bash
$ make verify
=== UNO-FLIP Smoke Tests (APP_IP=192.168.122.17) ===
  ✅ /health returns status OK
  ✅ /health returns application field
  ✅ / (homepage) returns UNO FLIP string
  ✅ /metrics returns 403 (nginx restriction working)
  ✅ /api/games returns 403 (nginx restriction working)
  ✅ Port 3000 is not accessible from host (ufw working)
=== Results: 6 passed, 0 failed ===

=== UNO-FLIP Smoke Tests (APP_IP=192.168.122.18) ===
  ✅ /health returns status OK
  ✅ /health returns application field
  ✅ / (homepage) returns UNO FLIP string
  ✅ /metrics returns 403 (nginx restriction working)
  ✅ /api/games returns 403 (nginx restriction working)
  ✅ Port 3000 is not accessible from host (ufw working)
=== Results: 6 passed, 0 failed ===
```

---

## 📽️ Presentation Slide Deck (Ready to Present)

Copy and paste the sections below directly into presentation slides:

```markdown
<!-- SLIDE 1: Title Slide -->
# UNO-FLIP DevOps Architecture
### Automated Infrastructure, Desired-State Configuration & Elastic Monitoring
- **Stack:** Terraform, Ansible, OpenVox (Puppet 8), Nagios 4, Libvirt/KVM
- **Goal:** Zero-touch automation, continuous self-healing, dynamic horizontal scaling

---

<!-- SLIDE 2: The Core DevOps Matrix -->
# The Four Pillars of the Pipeline
- **1. Terraform (The Foundation):**
  - Provisions KVM VMs, cloud-init user data, and dynamic inventories
- **2. Ansible (The Orchestrator):**
  - Bootstraps base packages, configures CA agents, builds & deploys app
- **3. Puppet / OpenVox (The Enforcer):**
  - Enforces desired steady-state; continuously fixes configuration drift
- **4. Nagios 4 (The Guardian):**
  - Dedicated persistent monitoring node; tracks 12 metrics per VM

---

<!-- SLIDE 3: System Topology -->
# High-Availability & Isolated Monitoring
- **NAT Network:** 192.168.122.0/24 on private KVM bridge
- **App Cluster:** debian-1 (192.168.122.17), debian-2 (192.168.122.18)...
  - Nginx (:80) -> Node.js (:3000), Socket.IO WebSockets, NRPE (:5666)
- **Monitoring Node:** uno-monitor (192.168.122.20)
  - Dedicated Nagios 4 + Apache 2 web dashboard
  - Persistent alert history retained across all app VM lifecycles

---

<!-- SLIDE 4: Elastic Scaling & Automation -->
# Dynamic Scaling Made Simple
- **Change `app_vm_count = 2` in `terraform.tfvars`**
- Run `make up`:
  1. Terraform builds VM disks & network definitions
  2. OpenVox signs new agent certificate requests
  3. Ansible deploys app and builds assets
  4. Nagios auto-detects new node and starts monitoring immediately
- **Scale Down:** `make scale-down` removes VMs and revokes certificates instantly

---

<!-- SLIDE 5: Resilience & Self-Healing -->
# Drift Detection & Instant Recovery
- **Scenario A (Process Crash):** Systemd restarts Node.js in < 1 second
- **Scenario B (Service Stopped):** Puppet restarts stopped service in < 5 minutes
- **Scenario C (Config Corruption):** Puppet overwrites bad Nginx configs
- **Results:** 100% automated recovery with zero manual administrator intervention
```

---

## 🏁 Quick Reference: Operator Commands

All everyday operations are managed through the project [Makefile](file:///home/nami/projects/Uno-Flip/Makefile):

| Command | Action |
|---|---|
| `make up` | Provisions all VMs, executes OpenVox/Ansible pipeline, prints active URLs |
| `make scale-down` | Applies reduced VM count via Terraform without touching untouched nodes |
| `make deploy` | Deploys new application code, builds frontend assets, tests health endpoint |
| `make converge` | Forces immediate Puppet catalog run on all nodes to fix drift |
| `make verify` | Runs smoke tests against all active game endpoints |
| `make fail-crash` | Simulates Scenario A: kills Node.js process to test systemd restart |
| `make fail-stop` | Simulates Scenario B: stops service to test Puppet self-healing |
| `make fail-drift` | Simulates Scenario C: corrupts nginx config to test Puppet restoration |
| `make down` | Cleanly destroys all VMs and revokes all Puppet CA certificates |

