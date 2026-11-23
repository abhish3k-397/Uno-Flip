# 📊 Nagios 4 Implementation Report: Persistent Infrastructure & Application Monitoring

---

## 📌 Executive Overview

In the UNO-FLIP DevOps architecture, **Nagios 4** is the **central monitoring, observability, and alerting engine**. Deployed on an isolated virtual machine (`uno-monitor` at `192.168.122.20`), Nagios delivers **24/7 continuous health telemetry** across the entire cluster.

### Core Responsibilities:
1. **Isolated Persistent Monitoring:** Operates on its own dedicated VM, ensuring that monitoring data, historical alert logs, and retention states persist indefinitely across app VM scaling, reboots, and teardowns.
2. **Multi-Layer Telemetry:** Tracks 12 distinct health services per active application VM spanning network reachability, operating system saturation, daemon status, and live application performance.
3. **Hybrid Architecture (Agentless & Agent-Based):**
   - *Agentless Checks:* External probes (PING, HTTP, WebSocket round-trips) executed across the network to simulate real player experience.
   - *Agent-Based Checks (NRPE):* Internal host metrics (CPU load, disk free space, memory utilization, systemd daemon status) queried via secure Nagios Remote Plugin Executor (NRPE).
4. **Dynamic Autodiscovery:** Automatically registers and monitors new application VMs when the cluster is scaled via Terraform (`app_vm_count = N`).
5. **Modernized Web Interface & Root Redirection:** Apache 2 is configured with `mod_cgi` and HTTP 302 root redirection, so navigating to `http://192.168.122.20/` instantly opens the Nagios dashboard.

---

## 📁 File Structure & Layout

Nagios configuration and custom monitoring plugins are declared in Puppet and deployed to the target monitoring VM:

### Repository Source Tree
```
puppet/modules/nagios_server/
├── files/
│   ├── check_uno_metrics.py           # Custom Python probe: scrapes Prometheus /metrics
│   └── check_uno_socketio.py          # Custom Python probe: full WebSocket roundtrip test
├── manifests/
│   └── init.pp                        # Deploys Nagios 4, Apache2, mod_cgi, redirects & plugins
└── templates/
    └── uno.cfg.epp                    # Dynamic EPP template rendering all hosts & services
puppet/modules/nrpe/
├── files/
│   ├── check_mem.sh                   # Custom Bash probe: parses /proc/meminfo on app nodes
│   └── check_systemd.sh               # Custom Bash probe: checks systemctl is-active status
├── manifests/
│   └── init.pp                        # Configures NRPE daemon & firewall rules on app nodes
└── templates/
    ├── nrpe.cfg.epp                   # Main NRPE configuration (allowed_hosts)
    └── nrpe_local.cfg.epp             # Command definitions executed by NRPE
```

### Target Filesystem Layout on `uno-monitor` (`192.168.122.20`)
```
/etc/nagios4/
├── nagios.cfg                         # Main Nagios Core daemon configuration
├── cgi.cfg                            # CGI access control & authentication settings
├── apache2.conf                       # Apache alias & directory authentication configuration
└── conf.d/
    └── uno.cfg                        # Compiled dynamic hosts and services configuration
/etc/apache2/conf-available/
└── nagios-redirect.conf               # RedirectMatch ^/$ /nagios4/
/usr/local/lib/nagios-plugins/
├── check_uno_socketio.py              # WebSocket diagnostic script
└── check_uno_metrics.py               # Application metrics scraper
/var/log/nagios4/
├── nagios.log                         # Active event and alert log
└── archives/                          # Historical rotated log files (persistent across VM scaling)
/var/lib/nagios4/
├── status.dat                         # Real-time state cache of all hosts and services
└── retention.dat                      # Persistent state retention across Nagios daemon restarts
```

---

## 🔍 Detailed File Analysis & Contents

### 1. `puppet/modules/nagios_server/manifests/init.pp`
Orchestrates the entire monitoring stack on `uno-monitor`:
- **Package Management:** Installs `nagios4`, `apache2`, `nagios-nrpe-plugin`, `monitoring-plugins`, and Python dependencies (`python3-socketio`, `python3-requests`).
- **Apache CGI Activation:** Debian Bookworm disables CGI by default. The manifest includes:
  ```puppet
  exec { 'enable_apache_cgi':
    command => '/usr/sbin/a2enmod cgi',
    unless  => '/usr/sbin/apache2ctl -M | /bin/grep -q cgi_module',
    notify  => Service['apache2'],
  }
  ```
- **Root Redirection:** Deploys `/etc/apache2/conf-available/nagios-redirect.conf` with `RedirectMatch ^/$ /nagios4/` and creates a meta-refresh fallback in `/var/www/html/index.html`.
- **Plugin Distribution:** Copies `check_uno_socketio.py` and `check_uno_metrics.py` to `/usr/local/lib/nagios-plugins/` with executable permissions (`0755`).
- **Dynamic Config Deployment:** Renders `uno.cfg.epp` into `/etc/nagios4/conf.d/uno.cfg`.

---

### 2. `puppet/modules/nagios_server/templates/uno.cfg.epp`
The dynamic object template that constructs the Nagios monitoring model:
- **Command Definitions:**
  - `check_http_health`: `$USER1$/check_http -H $HOSTADDRESS$ -u /health -s '"status":"OK"' -w 1 -c 3`
  - `check_http_homepage`: `$USER1$/check_http -H $HOSTADDRESS$ -u / -s 'UNO FLIP'`
  - `check_uno_socketio`: `/usr/bin/python3 /usr/local/lib/nagios-plugins/check_uno_socketio.py --url http://$HOSTADDRESS$ -w 1 -c 3`
  - `check_uno_metrics`: `/usr/bin/python3 /usr/local/lib/nagios-plugins/check_uno_metrics.py --url http://$HOSTADDRESS$`
- **Dynamic Host Loop:** Iterates over all active app nodes provided by Facter facts:
  ```puppet
  <%- $app_nodes.each |$node| { -%>
  define host {
      host_name               <%= $node['name'] %>
      alias                   UNO-FLIP <%= $node['name'] %>
      address                 <%= $node['ip'] %>
      check_command           check-host-alive
      check_interval          1
      max_check_attempts      3
      contact_groups          uno-admins
  }
  <%- } -%>
  ```
- **Hostgroup Definition:** Groups all active nodes under `uno-servers`.
- **Service Declarations:** Applies all 12 services to the `uno-servers` hostgroup.

---

### 3. Custom Probe: `check_uno_socketio.py`
A custom Python plugin that validates the application's real-time multiplayer engine:
- Connects to `http://$HOSTADDRESS$/socket.io/?EIO=4&transport=polling`.
- Performs an engine.io handshake and session negotiation.
- Sends a WebSocket ping and measures round-trip latency in seconds.
- Returns standard Nagios status codes:
  - `0 (OK)` if response time is within threshold (e.g. `< 1.0s`).
  - `1 (WARNING)` if response time exceeds warning limit.
  - `2 (CRITICAL)` if connection is refused or timed out.
- Appends Nagios performance data (`| rtt=0.005s;1.0;3.0;;`).

---

### 4. Custom Probe: `check_uno_metrics.py`
Scrapes the protected `/metrics` Prometheus endpoint on each app VM:
- Connects to `http://$HOSTADDRESS$/metrics`.
- Extracts `uno_active_games` (number of live card game rooms) and `uno_connected_players` (active connected WebSockets).
- Formats output:
  ```text
  OK - 0 active games, 0 connected players | active_games=0;;;0 connected_players=0;;;0
  ```
- Exposes metrics directly on the Nagios Web UI for operations visibility.

---

### 5. Custom Probe: `check_mem.sh` (Deployed via NRPE)
Bash script executed on the application nodes via NRPE:
- Reads `MemTotal`, `MemFree`, `Buffers`, and `Cached` from `/proc/meminfo`.
- Calculates actual available memory (excluding filesystem cache buffers).
- Issues `WARNING` if memory usage exceeds 80% and `CRITICAL` if usage exceeds 90%.

---

### 6. Custom Probe: `check_systemd.sh` (Deployed via NRPE)
Bash script executed on the application nodes via NRPE:
- Executes `/bin/systemctl is-active <service_name>`.
- Returns `OK` (`rc=0`) if `active`.
- Returns `CRITICAL` (`rc=2`) if `inactive`, `failed`, or `activating`.

---

## 📋 The 12 Monitored Services per Application VM

Every provisioned worker VM (`debian-1`, `debian-2`, ..., `debian-N`) is continuously evaluated against 12 automated checks:

| # | Service Name | Check Command / Method | Interval | Thresholds / Conditions |
|---|---|---|:---:|---|
| **1** | `PING` | `check-host-alive` (ICMP) | 1 min | Warn: 100ms / 20% loss; Crit: 500ms / 60% loss |
| **2** | `SSH` | `check_ssh` (TCP 22) | 1 min | Validates SSH-2.0 OpenSSH banner |
| **3** | `HTTP /health` | `check_http` (GET `/health`) | 1 min | Requires HTTP 200 and `"status":"OK"` |
| **4** | `HTTP Homepage` | `check_http` (GET `/`) | 1 min | Requires HTTP 200 and HTML string `"UNO FLIP"` |
| **5** | `Socket.IO Probe` | `check_uno_socketio.py` | 1 min | Warn: > 1.0s; Crit: > 3.0s or connection error |
| **6** | `UNO Metrics` | `check_uno_metrics.py` | 5 min | Scrapes active rooms & players |
| **7** | `Load` | NRPE `check_load` | 1 min | Warn: 5.0, 4.0, 3.0; Crit: 10.0, 8.0, 6.0 |
| **8** | `Disk /` | NRPE `check_disk` | 1 min | Warn: < 20% free; Crit: < 10% free |
| **9** | `Memory` | NRPE `check_mem.sh` | 1 min | Warn: > 80% used; Crit: > 90% used |
| **10** | `Node Process` | NRPE `check_procs` | 1 min | Requires exactly 1 `node` process |
| **11** | `uno-flip systemd` | NRPE `check_systemd` | 1 min | Requires `systemctl is-active uno-flip == active` |
| **12** | `nginx systemd` | NRPE `check_systemd` | 1 min | Requires `systemctl is-active nginx == active` |

---

## 🏛️ Alignment with Industry Standards (Google SRE 4 Golden Signals)

Nagios implementation directly fulfills the **Google Site Reliability Engineering (SRE)** Four Golden Signals:

1. **Latency:** Monitored via `HTTP /health` response duration and `Socket.IO Probe` round-trip latency.
2. **Traffic:** Monitored via `UNO Metrics` tracking active game rooms and connected player counts.
3. **Errors:** Monitored via HTTP status checks (detects 5xx/4xx codes) and process crash verifications.
4. **Saturation:** Monitored via CPU Load, Memory percentage, and Root Disk capacity checks.

---

## 🌐 Web Dashboard Access

- **Direct Web URL:** `http://192.168.122.20/` (automatically redirects to `http://192.168.122.20/nagios4/`)
- **Default Credentials:**
  - Username: `nagiosadmin`
  - Password: `adminpassword`
- **Key Navigation Views:**
  - **Hosts Summary:** `.../nagios4/cgi-bin/status.cgi?hostgroup=all&style=hostdetail`
  - **Services Detail:** `.../nagios4/cgi-bin/status.cgi?hostgroup=uno-servers&style=detail`
  - **System Log History:** `.../nagios4/cgi-bin/showlog.cgi`

