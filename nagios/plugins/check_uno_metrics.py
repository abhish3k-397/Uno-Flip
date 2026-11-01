#!/usr/local/lib/nagios-plugins/venv/bin/python
"""
check_uno_metrics.py — Optional Nagios plugin for UNO-FLIP Prometheus metrics.

Fetches /metrics from the app VM (allowed from monitor IP by nginx), parses
uno_active_games and uno_connected_players, and emits perfdata.

Note: This endpoint is restricted to 127.0.0.1 and monitor_ip in nginx config,
so this plugin must run on the monitor VM.

Exit codes: 0=OK, 1=WARNING, 2=CRITICAL, 3=UNKNOWN
"""

import argparse
import sys
import re

try:
    import urllib.request
    import urllib.error
except ImportError:
    print("UNKNOWN - urllib not available")
    sys.exit(3)


def parse_args():
    parser = argparse.ArgumentParser(description="Nagios metrics check for UNO-FLIP")
    parser.add_argument("--url", required=True, help="Base URL of the game server (e.g. http://192.168.100.10)")
    parser.add_argument("--timeout", type=float, default=10.0, help="HTTP timeout in seconds")
    parser.add_argument("-w", "--players-warn", type=int, default=None, help="Warn if connected players exceeds this")
    parser.add_argument("-c", "--players-crit", type=int, default=None, help="Critical if connected players exceeds this")
    return parser.parse_args()


def fetch_metrics(url, timeout):
    metrics_url = url.rstrip("/") + "/metrics"
    try:
        with urllib.request.urlopen(metrics_url, timeout=timeout) as resp:
            return resp.read().decode("utf-8")
    except urllib.error.HTTPError as exc:
        raise RuntimeError("HTTP {} from {}".format(exc.code, metrics_url))
    except Exception as exc:
        raise RuntimeError(str(exc))


def parse_gauge(text, name):
    """Extract the current value of a Prometheus gauge by name."""
    pattern = r"^{}\s+([\d.]+)".format(re.escape(name))
    for line in text.splitlines():
        m = re.match(pattern, line)
        if m:
            return float(m.group(1))
    return None


def main():
    args = parse_args()

    try:
        body = fetch_metrics(args.url, args.timeout)
    except Exception as exc:
        print("UNKNOWN - Could not fetch metrics: {}".format(exc))
        sys.exit(3)

    active_games = parse_gauge(body, "uno_active_games")
    connected_players = parse_gauge(body, "uno_connected_players")

    if active_games is None or connected_players is None:
        print("UNKNOWN - Expected metrics not found in /metrics response")
        sys.exit(3)

    perfdata = "active_games={:.0f};;;0 connected_players={:.0f};;;0".format(
        active_games, connected_players)

    # Check player thresholds if specified
    if args.players_crit is not None and connected_players >= args.players_crit:
        print("CRITICAL - {} active games, {} connected players | {}".format(
            int(active_games), int(connected_players), perfdata))
        sys.exit(2)

    if args.players_warn is not None and connected_players >= args.players_warn:
        print("WARNING - {} active games, {} connected players | {}".format(
            int(active_games), int(connected_players), perfdata))
        sys.exit(1)

    print("OK - {} active games, {} connected players | {}".format(
        int(active_games), int(connected_players), perfdata))
    sys.exit(0)


if __name__ == "__main__":
    main()

