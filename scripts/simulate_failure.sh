#!/usr/bin/env bash
# scripts/simulate_failure.sh — UNO-FLIP failure simulation scenarios.
# Runs from the HOST over SSH to the app VM.
# Usage: ./scripts/simulate_failure.sh <scenario>
#   Scenarios: crash | stop | drift

set -euo pipefail

APP_IP="${APP_IP:-192.168.122.17}"
SSH_USER="${SSH_USER:-debian-1}"
SSH_OPTS="-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"

usage() {
    echo "Usage: $0 <scenario>"
    echo "  crash  — kill -9 the node process (systemd Restart=on-failure heals it)"
    echo "  stop   — systemctl stop uno-flip (Puppet heals within 5 min)"
    echo "  drift  — corrupt nginx config (Puppet restores within 5 min)"
    exit 1
}

ssh_app() {
    ssh ${SSH_OPTS} "${SSH_USER}@${APP_IP}" "$@"
}

wait_for_health() {
    local url="http://${APP_IP}/health"
    local max_wait="${1:-60}"
    local elapsed=0
    echo "⏳ Waiting for ${url} to return OK (max ${max_wait}s)..."
    while [ "${elapsed}" -lt "${max_wait}" ]; do
        if curl -sf "${url}" 2>/dev/null | grep -q '"status":"OK"'; then
            echo "✅ Service is UP (elapsed: ${elapsed}s)"
            return 0
        fi
        sleep 2
        elapsed=$((elapsed + 2))
    done
    echo "❌ Service did not recover within ${max_wait}s"
    return 1
}

# ─── Scenario A: Process crash ────────────────────────────────────────────────
scenario_crash() {
    echo "=== Scenario A: Process crash (systemd self-heals) ==="
    echo "Timestamp: $(date -Iseconds)"
    echo ""
    echo "Step 1 — Killing Node.js process with SIGKILL..."
    ssh_app "sudo systemctl kill -s SIGKILL uno-flip"
    echo ""
    echo "Step 2 — Checking systemd status immediately after kill..."
    sleep 1
    ssh_app "systemctl status uno-flip --no-pager" || true
    echo ""
    echo "Step 3 — Waiting for systemd Restart=on-failure to bring it back..."
    sleep 3
    ssh_app "systemctl status uno-flip --no-pager" || true
    echo ""
    wait_for_health 30
    echo ""
    echo "Step 4 — Puppet apply journal (to show no changes needed):"
    ssh_app "sudo journalctl -u puppet.service -n 20 --no-pager" || true
}

# ─── Scenario B: Service stopped (Puppet heals) ───────────────────────────────
scenario_stop() {
    echo "=== Scenario B: Service stopped — Puppet heals within 5 min ==="
    echo "Timestamp: $(date -Iseconds)"
    echo ""
    echo "Step 1 — Stopping uno-flip service (manual stop — systemd will NOT restart)..."
    ssh_app "sudo systemctl stop uno-flip"
    echo ""
    echo "Step 2 — Confirming service is stopped..."
    ssh_app "systemctl is-active uno-flip || true"
    echo ""
    echo "Service is stopped. Nagios will show CRITICAL after 3 failed checks (~3 min)."
    echo "Puppet timer fires every 5 min from last run."
    echo ""
    echo "Step 3 — Waiting up to 6 minutes for Puppet to restore service..."
    local elapsed=0
    while [ "${elapsed}" -lt 360 ]; do
        if ssh_app "systemctl is-active uno-flip" 2>/dev/null | grep -q "^active"; then
            echo "✅ Service is active again (elapsed: ${elapsed}s)"
            break
        fi
        echo "  [${elapsed}s] still stopped..."
        sleep 15
        elapsed=$((elapsed + 15))
    done
    echo ""
    echo "Step 4 — Puppet apply journal showing the heal:"
    ssh_app "sudo journalctl -u puppet.service -n 40 --no-pager" || true
    echo ""
    wait_for_health 30
}

# ─── Scenario C: Config drift (Puppet heals) ─────────────────────────────────
scenario_drift() {
    echo "=== Scenario C: Config drift — corrupt nginx, Puppet restores within 5 min ==="
    echo "Timestamp: $(date -Iseconds)"
    echo ""
    echo "Step 1 — Removing socket.io location block from nginx config..."
    ssh_app "sudo sed -i '/location \/socket.io\//,/^    }/d' /etc/nginx/sites-available/uno-flip"
    ssh_app "sudo nginx -s reload || sudo systemctl reload nginx"
    echo ""
    echo "Step 2 — Confirming nginx config is broken (no socket.io block):"
    ssh_app "grep -c 'socket.io' /etc/nginx/sites-available/uno-flip || echo '0 occurrences — config is corrupted'"
    echo ""
    echo "Socket.IO probe will now fail (HTTP check on / still passes)."
    echo "Waiting up to 6 minutes for Puppet to restore the config..."
    echo ""
    local elapsed=0
    while [ "${elapsed}" -lt 360 ]; do
        count=$(ssh_app "grep -c 'socket.io' /etc/nginx/sites-available/uno-flip 2>/dev/null || echo 0")
        if [ "${count}" -gt 0 ]; then
            echo "✅ nginx config restored by Puppet (elapsed: ${elapsed}s)"
            break
        fi
        echo "  [${elapsed}s] config still corrupted..."
        sleep 15
        elapsed=$((elapsed + 15))
    done
    echo ""
    echo "Step 3 — Puppet apply journal showing the restore:"
    ssh_app "sudo journalctl -u puppet.service -n 40 --no-pager" || true
    echo ""
    wait_for_health 30
}

# ─── Main ─────────────────────────────────────────────────────────────────────
if [ "${#}" -lt 1 ]; then
    usage
fi

case "${1}" in
    crash) scenario_crash ;;
    stop)  scenario_stop  ;;
    drift) scenario_drift ;;
    *)     usage ;;
esac

echo ""
echo "=== Simulation complete: $(date -Iseconds) ==="

