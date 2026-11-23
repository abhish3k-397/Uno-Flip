# UNO-FLIP — DevOps Architecture

## Topology

```
Host Machine: Garuda Linux (Arch) — Terraform + Ansible run here
 └── libvirt NAT network: 192.168.100.0/24  (gateway: 192.168.100.1)
      │
      ├── uno-app   192.168.100.10   Debian 12 Bookworm  (1 vCPU, 1 GB RAM, 10 GB disk)
      │     ├── nginx :80  →  uno-flip Node.js service (127.0.0.1:3000)
      │     │     ├── GET /           → game UI (proxied)
      │     │     ├── GET /health     → public (Nagios + LB use this)
      │     │     ├── /socket.io/     → WebSocket upgrade path
      │     │     └── /metrics /api/games → restricted (127.0.0.1 + monitor IP only)
      │     ├── uno-flip.service (systemd, user: uno)
      │     ├── nagios-nrpe-server :5666 (only from 192.168.100.20)
      │     └── puppet apply timer (every 5 min)
      │
      └── uno-monitor  192.168.100.20   Debian 12 Bookworm  (1 vCPU, 1 GB RAM, 10 GB disk)
            ├── nagios4 + apache2 :80  → web UI at /nagios4
            ├── NRPE client (polls uno-app:5666)
            └── puppet apply timer (every 5 min)
```

## Tool Ownership

| Concern | Owner | Notes |
|---|---|---|
| VMs, disks, virtual network, cloud-init | **Terraform** | Generates `ansible/inventory/hosts.ini` and `group_vars/terraform.generated.yml` |
| Bootstrap: packages, install puppet-agent, copy Puppet code, write external facts, first `puppet apply` | **Ansible** (`common`, `puppet_bootstrap`) | One-shot ordered orchestration |
| Application release: git checkout, `npm ci`, `npm run build:assets`, restart, health wait, rollback | **Ansible** (`uno_app`) | Ansible restarts service but never defines it |
| Steady-state config on both nodes: packages, systemd unit, nginx vhost, NRPE config, ufw rules, Nagios objects, directories | **Puppet** | Corrects drift every 5 minutes |
| Secret contents (Nagios htpasswd, etc.) | **Ansible Vault** | Puppet enforces owner/mode only (`replace => false`) |
| Detection and alerting | **Nagios** | Monitors app VM from monitor VM |

> **Single ownership rule:** No resource is defined by more than one tool. Ansible bootstraps and deploys; Puppet enforces steady state; they never fight over the same file, package or service.

## Design Decisions

| Decision | Rationale |
|---|---|
| Native Node.js + systemd (not Docker on VMs) | Makes Puppet service enforcement and Nagios process checks simple and demonstrable |
| Masterless Puppet (`puppet apply` on a timer) | No Puppet Server needed; reduces complexity; still corrects drift every 5 min |
| Two separate VMs | Proper NRPE network isolation demo; Nagios monitoring a separate host is more realistic |
| Debian 12 Bookworm | Smaller cloud image than Ubuntu 24.04; same apt/systemd toolchain; i3 host RAM constraint |
| Nagios from Debian packages | No compile-from-source complexity; nagios4 is in Debian main |
| TLS disabled | Local lab demo on private 192.168.100.x/24 network; no public domain in scope |
| `enable_tls = false` variable kept | Easy to flip for future real deployment |

## Port Map

| Port | VM | Allowed From | Purpose |
|---|---|---|---|
| 22/tcp | both | anywhere | SSH (management) |
| 80/tcp | uno-app | anywhere | nginx → game |
| 3000/tcp | uno-app | localhost only | Node.js (blocked externally by ufw) |
| 5666/tcp | uno-app | 192.168.100.20 only | NRPE (monitor polls app) |
| 80/tcp | uno-monitor | anywhere | Nagios web UI (apache2) |

## Nagios Checks

| Check | Method | Source |
|---|---|---|
| PING | ICMP | Nagios native |
| SSH | TCP connect | Nagios native |
| HTTP /health | check_http | Nagios native |
| HTTP homepage content | check_http | Nagios native |
| Socket.IO probe | check_uno_socketio.py | Custom Python plugin |
| Load / Disk / Memory | NRPE → check_load/disk/mem | Via NRPE on app VM |
| Node.js process count | NRPE → check_procs | Via NRPE on app VM |
| uno-flip systemd state | NRPE → check_systemd | Via NRPE on app VM |
| nginx systemd state | NRPE → check_systemd | Via NRPE on app VM |
| Prometheus metrics | check_uno_metrics.py (optional) | Custom Python plugin |

