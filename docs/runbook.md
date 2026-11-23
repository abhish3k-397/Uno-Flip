# UNO-FLIP — Runbook

## Overview

UNO-FLIP is a Node.js WebSocket game server managed by Terraform (infra), Ansible (deploy/bootstrap), Puppet (steady-state config) and Nagios (monitoring).

---

## Restart Procedure

### Normal restart (Puppet-managed)
```bash
# On the app VM
sudo systemctl restart uno-flip
# Puppet will confirm it is running within 5 minutes
```

### Force Puppet convergence now
```bash
# From the Ansible control machine
ansible-playbook ansible/playbooks/converge.yml
```

### Manual service status
```bash
ssh deploy@192.168.100.10 "systemctl status uno-flip nginx nagios-nrpe-server"
ssh deploy@192.168.100.20 "systemctl status nagios4 apache2"
```

---

## Deployment (Application Release)

```bash
# Full deploy with smoke tests
cd ansible && ansible-playbook playbooks/deploy.yml

# Or via Makefile
make deploy
```

The deploy role:
1. Records current git SHA for rollback
2. `git pull` to `uno_repo_version`
3. `npm ci --omit=dev`
4. `npm run build:assets` (always — bundle.js can be stale)
5. Restarts `uno-flip` service
6. Polls `/health` for up to 30 seconds
7. On failure: reverts to previous SHA, rebuilds, restarts

---

## Rollback

Rollback is automatic on deploy failure. For manual rollback:

```bash
ssh deploy@192.168.100.10
cd /opt/uno-flip/app
git log --oneline -10        # find the target SHA
git checkout <sha>
npm ci --omit=dev
npm run build:assets
sudo systemctl restart uno-flip
```

---

## Full Environment Rebuild

```bash
make down    # terraform destroy (prompts for confirmation)
make up      # terraform apply + ansible site.yml
```

Rebuild time: ~5–10 minutes depending on image download cache.

---

## Failure Recovery

### Scenario A — Process crash (systemd self-heals)
`uno-flip.service` has `Restart=on-failure`. If the process crashes, systemd restarts it within 2 seconds. No manual action needed.

### Scenario B — Service stopped (Puppet heals)
If `sudo systemctl stop uno-flip` is run, systemd will **not** restart it (manual stop). Puppet's 5-minute timer will detect `ensure => running` is violated and restart it. Nagios will show CRITICAL on the service check briefly.

### Scenario C — Config drift (Puppet heals)
If nginx config is manually edited, Puppet will overwrite it with the template and reload nginx within 5 minutes.

---

## Nagios Web UI

URL: `http://192.168.100.20/nagios4`
User: `nagiosadmin`
Password: set via `vault_nagios_admin_password` in Ansible Vault

---

## Known Limitations

1. **In-memory game state**: `GameManager` holds all game rooms in Node.js memory. Any restart (deploy, crash recovery, Puppet convergence) drops all active game rooms and disconnects players.

2. **Single instance**: No horizontal scaling. Do not attempt to run multiple `uno-flip` instances or add a load balancer without first adding a Redis adapter for Socket.IO and externalising game state.

3. **No session persistence**: Player reconnection after a server restart returns to the lobby, not the game in progress.

---

## Known Issues Observed (Phase 0)

These are pre-existing issues documented but not fixed, as they do not affect correctness:

1. **`public/js/game.js` is a copy of server game logic** — it is bundled into the browser build by esbuild (`public/js/index.js` imports it). If server game logic diverges from this file, client-side rendering will be incorrect.

2. **`public/js/bundle.js` is committed to the repository** — it is the compiled output of `npm run build:assets`. It can silently become stale if JS sources change without running the build step. Ansible's deploy role always runs `npm run build:assets` to mitigate this, but a manual `git push` of JS changes without rebuilding will serve stale assets until the next deploy.

---

## Useful Commands

```bash
# Check Puppet apply log
ssh deploy@192.168.100.10 "sudo journalctl -u puppet-apply.service -n 50"

# Force Puppet apply immediately
ssh deploy@192.168.100.10 "sudo systemctl start puppet-apply.service"

# Check health endpoint
curl -s http://192.168.100.10/health | python3 -m json.tool

# Check metrics
curl -s http://192.168.100.10/metrics | grep uno_

# List active games (internal only)
ssh deploy@192.168.100.10 "curl -s http://127.0.0.1:3000/api/games"

# Nagios config validation
ssh deploy@192.168.100.20 "sudo nagios4 -v /etc/nagios4/nagios.cfg"
```

