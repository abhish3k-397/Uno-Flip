#!/usr/bin/env bash
# scripts/smoke_test.sh — Quick smoke test run from the host.
# Tests the app VM endpoints from the control host.
# Usage: ./scripts/smoke_test.sh [APP_IP]

set -euo pipefail

APP_IP="${1:-192.168.100.10}"
PASS=0
FAIL=0
ERRORS=()

check() {
    local desc="$1"
    local result="$2"
    local expected="$3"
    if echo "${result}" | grep -q "${expected}"; then
        echo "  ✅ ${desc}"
        PASS=$((PASS + 1))
    else
        echo "  ❌ ${desc}"
        echo "     Expected to find: ${expected}"
        echo "     Got: ${result}"
        FAIL=$((FAIL + 1))
        ERRORS+=("${desc}")
    fi
}

echo "=== UNO-FLIP Smoke Tests (APP_IP=${APP_IP}) ==="
echo ""

# Test 1: Health endpoint
echo "1. GET /health"
health=$(curl -sf --max-time 5 "http://${APP_IP}/health" 2>&1 || echo "CONNECT_FAILED")
check "/health returns status OK" "${health}" '"status":"OK"'
check "/health returns application field" "${health}" '"application":"UNO-FLIP"'

# Test 2: Homepage
echo "2. GET / (homepage)"
homepage=$(curl -sf --max-time 5 "http://${APP_IP}/" 2>&1 || echo "CONNECT_FAILED")
check "/ returns UNO FLIP string" "${homepage}" "UNO FLIP"

# Test 3: /metrics is 403 from host (nginx restriction)
echo "3. GET /metrics (expect 403)"
metrics_status=$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 "http://${APP_IP}/metrics" 2>/dev/null || echo "000")
if [ "${metrics_status}" = "403" ]; then
    echo "  ✅ /metrics returns 403 (nginx restriction working)"
    PASS=$((PASS + 1))
else
    echo "  ❌ /metrics returned ${metrics_status} (expected 403)"
    FAIL=$((FAIL + 1))
    ERRORS+=("/metrics not restricted (got ${metrics_status})")
fi

# Test 4: /api/games is 403 from host
echo "4. GET /api/games (expect 403)"
apigames_status=$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 "http://${APP_IP}/api/games" 2>/dev/null || echo "000")
if [ "${apigames_status}" = "403" ]; then
    echo "  ✅ /api/games returns 403 (nginx restriction working)"
    PASS=$((PASS + 1))
else
    echo "  ❌ /api/games returned ${apigames_status} (expected 403)"
    FAIL=$((FAIL + 1))
    ERRORS+=("/api/games not restricted (got ${apigames_status})")
fi

# Test 5: Port 3000 is blocked externally
echo "5. Port 3000 blocked externally (expect refused/timeout)"
if ! nc -w 2 -zv "${APP_IP}" 3000 2>/dev/null; then
    echo "  ✅ Port 3000 is not accessible from host (ufw working)"
    PASS=$((PASS + 1))
else
    echo "  ❌ Port 3000 is accessible from host (ufw not blocking!)"
    FAIL=$((FAIL + 1))
    ERRORS+=("Port 3000 exposed externally")
fi

# Summary
echo ""
echo "=== Results: ${PASS} passed, ${FAIL} failed ==="
if [ "${FAIL}" -gt 0 ]; then
    echo "Failed checks:"
    for err in "${ERRORS[@]}"; do
        echo "  - ${err}"
    done
    exit 1
fi
echo "All smoke tests passed ✅"

