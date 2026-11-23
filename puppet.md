# 🛡️ Puppet / OpenVox Implementation Report: Desired State & Self-Healing

---

## 📌 Executive Overview

In the UNO-FLIP DevOps architecture, **Puppet (powered by the OpenVox Master engine)** is the **declarative configuration management and self-healing system**. While Ansible handles one-shot procedural tasks (bootstrapping and deploying releases), Puppet continuously maintains the **steady-state security, configuration, and services** across all nodes.

### Core Responsibilities:
1. **Continuous Drift Correction:** Runs in master-agent mode every 5 minutes. If a file is modified, a service is stopped, or a firewall rule is tampered with, Puppet automatically reverts it to the canonical state.
2. **Reverse Proxy & Network Security:** Owns the Nginx web server, virtual host templates, and UFW firewall rules on all application nodes.
3. **Service Management:** Defines and enforces the systemd unit file (`uno-flip.service`), Node.js environment paths, and dedicated service accounts.
4. **Dynamic Monitoring Configuration:** Reads dynamic cluster metadata via Facter (`$facts['uno_servers']`) and compiles the live Nagios configuration (`uno.cfg.epp`) on the monitoring VM.
5. **OpenVox Master Architecture:** Runs as a containerized Puppetserver on host port `8140`, managing certificate authority (CA) signing and catalog compilation.

---

## 📁 File Structure

All Puppet code, manifests, and modules reside in the [`puppet/`](file:///home/nami/projects/Uno-Flip/puppet) directory:

```
puppet/
├── manifests/
│   └── site.pp                        # Master entry point (routes nodes based on uno_role fact)
└── modules/
    ├── base/                          # Baseline configuration module for all nodes
    │   └── manifests/init.pp          # UFW firewall policies & default package baselines
    ├── uno_app/                       # Application runtime & systemd service module
    │   ├── manifests/init.pp          # Node.js 20 repo, user/group, directories, systemd unit
    │   └── templates/
    │       └── uno-flip.service.epp   # Systemd service unit template (restart=on-failure)
    ├── nginx_proxy/                   # Nginx reverse proxy & access control module
    │   ├── manifests/init.pp          # Nginx installation, vhost symlinks & validation guards
    │   └── templates/
    │       └── uno-flip.nginx.epp     # Reverse proxy vhost template with /metrics ACL
    ├── nrpe/                          # Nagios Remote Plugin Executor (NRPE) agent module
    │   ├── files/
    │   │   ├── check_mem.sh           # Custom Bash probe for accurate RAM percentage checks
    │   │   └── check_systemd.sh       # Custom Bash probe for systemctl service state checks
    │   ├── manifests/init.pp          # NRPE server package, allowed_hosts config & firewall rule
    │   └── templates/
    │       ├── nrpe.cfg.epp           # Main NRPE daemon configuration
    │       └── nrpe_local.cfg.epp     # NRPE custom command definitions
    └── nagios_server/                 # Nagios Core 4 monitoring server module
        ├── files/
        │   ├── check_uno_metrics.py   # Custom Python plugin for game metrics telemetry
        │   └── check_uno_socketio.py  # Custom Python plugin for WebSocket round-trip probes
        ├── manifests/init.pp          # Nagios 4, Apache2, mod_cgi, redirect configs & probes
        └── templates/
            └── uno.cfg.epp            # Dynamic Nagios objects template (hosts, services, groups)
```

---

## 🔍 Detailed File Analysis & Contents

### 1. `puppet/manifests/site.pp` (Node Classifier)
The master manifest evaluated whenever an agent connects to OpenVox:
```puppet
case $facts['uno_role'] {
  'app': {
    include base
    include uno_app
    include nginx_proxy
    include nrpe
  }
  'monitor': {
    include base
    include nagios_server
  }
  default: {
    fail("Unknown uno_role: '${facts['uno_role']}'. Expected 'app' or 'monitor'.")
  }
}
```
- Uses the custom Facter fact `uno_role` injected by Ansible during VM bootstrap.
- Guarantees role separation: application nodes run the app stack; the monitoring node runs Nagios Core.

---

### 2. `puppet/modules/base/manifests/init.pp`
Enforces the baseline security posture on every machine:
- Installs `ufw` and `curl`.
- Ensures SSH (`22/tcp`) is explicitly allowed.
- Sets default firewall policy to `deny incoming` and `allow outgoing`.
- Enables the UFW firewall idempotently using `unless` command guards.

---

### 3. `puppet/modules/uno_app/manifests/init.pp`
Declares the runtime environment for the UNO-FLIP application:
- **NodeSource Repository:** Downloads the official NodeSource GPG signing key and configures the Node.js 20.x APT repository.
- **Service Identity:** Creates the unprivileged system group and user `uno`.
- **Systemd Unit Management:** Deploys `/etc/systemd/system/uno-flip.service` with:
  - `Restart=on-failure`
  - `RestartSec=2s`
  - `User=uno` / `Group=uno`
  - `EnvironmentFile=/opt/uno-flip/.env`
- **Service Enforcement:** Ensures `uno-flip` service is always `running` and `enabled` at boot.

---

### 4. `puppet/modules/nginx_proxy/manifests/init.pp` & `uno-flip.nginx.epp`
Manages the Nginx reverse proxy fronting the application:
- **Default Site Removal:** Removes `/etc/nginx/sites-enabled/default` to prevent default welcome page conflicts.
- **Virtual Host Configuration:** Deploys `/etc/nginx/sites-available/uno-flip` and symlinks it to `sites-enabled`.
- **Pre-flight Syntax Validation:** Includes an `exec` resource that executes `/usr/sbin/nginx -t` before reloading Nginx; if syntax is invalid, Nginx will not attempt reload.
- **Access Control List (ACL) in `uno-flip.nginx.epp`:**
  - Route `/`: Proxied to Node.js backend on `127.0.0.1:3000`.
  - Route `/health`: Publicly accessible for health checks.
  - Route `/socket.io/`: Configured with `Upgrade $http_upgrade` and `Connection "upgrade"` for WebSockets.
  - Route `/metrics` & `/api/games`: Restricted via Nginx `allow` directives so **only** `127.0.0.1` and the Nagios monitor IP (`192.168.122.20`) can access them; external callers receive `403 Forbidden`.

---

### 5. `puppet/modules/nrpe/manifests/init.pp`
Configures the remote execution daemon on application nodes:
- Installs `nagios-nrpe-server` and `monitoring-plugins`.
- Configures `allowed_hosts` in `/etc/nagios/nrpe.cfg` to accept connections **strictly** from `monitor_ip` (`192.168.122.20`).
- Adds a UFW firewall rule allowing `5666/tcp` only from the monitor IP.
- Deploys custom helper scripts:
  - `check_mem.sh`: Accurately parses `/proc/meminfo` and calculates used memory percentages.
  - `check_systemd.sh`: Evaluates systemd service states and returns Nagios-compliant return codes (`0=OK`, `2=CRITICAL`).

---

### 6. `puppet/modules/nagios_server/manifests/init.pp` & `uno.cfg.epp`
Configures the dedicated monitoring server on `uno-monitor` (`192.168.122.20`):
- Installs `nagios4`, `apache2`, and `nagios-nrpe-plugin`.
- Enables Apache CGI module (`a2enmod cgi`) so Nagios web CGIs render dynamically.
- Configures HTTP 302 root redirection (`RedirectMatch ^/$ /nagios4/`).
- **Dynamic Configuration Templating (`uno.cfg.epp`):**
  Iterates over `$app_nodes` from Facter facts to dynamically declare:
  - A `host` block for each VM.
  - The `uno-servers` hostgroup.
  - All 12 service definitions mapped to the hostgroup.

---

## 🧪 Self-Healing Verification

Puppet was tested against simulated real-world failures (`scripts/simulate_failure.sh`):

1. **Service Stopped Scenario (`make fail-stop`):**
   - *Action:* Admin runs `systemctl stop uno-flip`.
   - *Healing:* On the next catalog run (or `make converge`), Puppet notices `Service['uno-flip']` is stopped and executes `systemctl start uno-flip`.
2. **Configuration Drift Scenario (`make fail-drift`):**
   - *Action:* An unauthorized edit corrupts `/etc/nginx/sites-available/uno-flip`.
   - *Healing:* Puppet detects the MD5/SHA checksum mismatch, overwrites the corrupted file with the canonical EPP template, validates syntax with `nginx -t`, and reloads the service.

