# UNO-FLIP — Testing & Verification Log

> Real command output is appended here after each phase is executed.
> Placeholder sections are pre-populated; fill with actual output after running.

---

## Phase 0 — Application Preparation

### Lockfile regeneration
```
# Command: npm install --package-lock-only && npm ci && npm run build:assets && npm run lint
# Output: (paste here after running)
```

### Health endpoint check
```
# Command: curl -s localhost:3000/health | python3 -m json.tool
# Expected: JSON with status=OK, application=UNO-FLIP, uptime, timestamp
# Output: (paste here after running)
```

### Metrics check
```
# Command: curl -s localhost:3000/metrics | grep uno_
# Expected: lines for uno_active_games and uno_connected_players
# Output: (paste here after running)
```

---

## Phase 1 — Terraform Infrastructure

### terraform validate
```
# Command: cd terraform && terraform validate
# Expected: Success! The configuration is valid.
# Output: (paste here after running)
```

### terraform apply (first run)
```
# Command: terraform apply tfplan
# Expected: Apply complete! Resources: N added, 0 changed, 0 destroyed.
# Output: (paste here after running)
```

### terraform apply (second run — idempotency)
```
# Command: terraform apply
# Expected: No changes. Your infrastructure matches the configuration.
# Output: (paste here after running)
```

### VM SSH reachability
```
# Command: ssh deploy@192.168.100.10 hostname && ssh deploy@192.168.100.20 hostname
# Expected: uno-app  /  uno-monitor
# Output: (paste here after running)
```

---

## Phase 2 — Ansible Bootstrap

### site.yml first run
```
# Command: ansible-playbook playbooks/site.yml --tags bootstrap
# Output: (paste here after running)
```

### site.yml second run (idempotency)
```
# Command: ansible-playbook playbooks/site.yml --tags bootstrap
# Expected: changed=0 on all tasks except intentional always-run tasks
# Output: (paste here after running)
```

### Puppet timer check
```
# Command: ssh deploy@192.168.100.10 "systemctl list-timers puppet-apply.timer"
# Expected: timer listed, next trigger within 5 minutes
# Output: (paste here after running)
```

---

## Phase 3 — Puppet Modules

### puppet parser validate
```
# Command: puppet parser validate puppet/manifests/site.pp puppet/modules/*/manifests/*.pp
# Expected: no output (no errors)
# Output: (paste here after running)
```

### puppet-lint
```
# Command: puppet-lint puppet/
# Expected: no errors
# Output: (paste here after running)
```

### puppet apply --noop (second run idempotency)
```
# Command (on uno-app VM): sudo puppet apply /etc/uno-puppet/manifests/site.pp --modulepath=/etc/uno-puppet/modules --noop --detailed-exitcodes
# Expected: exit code 0 (no changes)
# Output: (paste here after running)
```

---

## Phase 4 — Application Deployment

### Full deploy
```
# Command: ansible-playbook playbooks/site.yml
# Output: (paste here after running)
```

### Smoke tests
```
# curl http://192.168.100.10/health
# curl http://192.168.100.10/ | grep -o 'UNO FLIP'
# curl -i http://192.168.100.10/metrics (expect 403)
# nc -zv 192.168.100.10 3000 (expect refused)
# Output: (paste here after running)
```

### 2-player game test
```
# Manual test: open http://192.168.100.10 in two browser tabs
# Tab 1: Create game → note room code
# Tab 2: Join with room code → start game → play cards
# Result: (pass/fail + notes)
```

---

## Phase 5 — Nagios Monitoring

### nagios4 config validation
```
# Command (on uno-monitor VM): sudo nagios4 -v /etc/nagios4/nagios.cfg
# Expected: Total Errors: 0
# Output: (paste here after running)
```

### check_uno_socketio.py manual run
```
# Command (on uno-monitor VM): /usr/local/lib/nagios-plugins/check_uno_socketio.py --url http://192.168.100.10; echo "Exit: $?"
# Expected: OK - Socket.IO round trip ...s | time=...;1;3;0  /  Exit: 0
# Output: (paste here after running)
```

### All Nagios services OK
```
# Screenshot or text dump from http://192.168.100.20/nagios4
# Expected: all services GREEN within 5 minutes of deploy
# Output: (paste here after running)
```

---

## Phase 6 — Failure & Recovery Scenarios

### Scenario A — Process crash (systemd self-heals)

```
Timestamp: [FILL]
Command: ssh deploy@192.168.100.10 "sudo pkill -9 -f 'node server/app.js'"

systemctl status output immediately after:
[FILL]

systemctl status output 5 seconds after:
[FILL]

Nagios state during:
[FILL — may show brief SOFT CRITICAL or none at all]

Result: PASS / FAIL
```

### Scenario B — Service stopped (Puppet heals)

```
Timestamp: [FILL]
Step 1 — stop service:
  Command: ssh deploy@192.168.100.10 "sudo systemctl stop uno-flip"

Nagios state after soft→hard transition (3 checks × 1 min = ~3 min):
[FILL — expect CRITICAL on HTTP /health, Socket.IO probe, uno-flip systemd]

Step 2 — Puppet timer fires (≤5 min):
  journalctl output:
  [FILL — expect: Service[uno-flip]/ensure: ensure changed 'stopped' to 'running']

Nagios state after recovery:
[FILL — expect: all services OK]

Result: PASS / FAIL
```

### Scenario C — Config drift (Puppet heals)

```
Timestamp: [FILL]
Step 1 — corrupt nginx config:
  Command: ssh deploy@192.168.100.10 "sudo sed -i '/location \\/socket.io\\//,/}/d' /etc/nginx/sites-available/uno-flip && sudo nginx -s reload"

Socket.IO probe result immediately:
[FILL — expect: CRITICAL]

Step 2 — Puppet timer fires (≤5 min):
  journalctl output:
  [FILL — expect: File[/etc/nginx/sites-available/uno-flip]: content changed]

Nagios state after recovery:
[FILL — expect: Socket.IO probe OK]

Result: PASS / FAIL
```

---

## Master Validation Checklist

| # | Check | Result |
|---|---|---|
| 1 | 2-player game via http://192.168.100.10 works | PENDING |
| 2 | `terraform apply` twice → 2nd: No changes | PENDING |
| 3 | `make down && make up` → working site | PENDING |
| 4 | `site.yml` twice → 2nd: changed=0 | PENDING |
| 5 | `puppet apply --detailed-exitcodes` twice → 2nd: exit 0 | PENDING |
| 6 | No resource owned by both Ansible and Puppet | PENDING |
| 7 | Socket.IO probe → exit 0 | PENDING |
| 8 | `curl http://192.168.100.10/metrics` from host → 403 | PENDING |
| 9 | `nc -zv 192.168.100.10 3000` from host → refused | PENDING |
| 10 | `nc -zv 192.168.100.10 5666` from host → refused | PENDING |
| 11 | `nagios4 -v` → 0 errors, all OK | PENDING |
| 12 | Failure scenarios A/B/C documented | PENDING |
| 13 | No secrets in git | PENDING |
| 14 | Existing workflows untouched | PENDING |

