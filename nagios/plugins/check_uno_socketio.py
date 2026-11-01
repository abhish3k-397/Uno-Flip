#!/usr/local/lib/nagios-plugins/venv/bin/python
"""
check_uno_socketio.py — Nagios plugin for UNO-FLIP Socket.IO probe.

Performs a synthetic WebSocket transaction:
  1. Connect to the server using WebSocket transport (forces nginx upgrade path).
  2. Emit 'createGame' with playerName='nagios-probe'.
  3. Wait for 'gameCreated' event (confirms full stack is working).
  4. Disconnect cleanly (server removes the empty room automatically).

Exit codes: 0=OK, 1=WARNING, 2=CRITICAL, 3=UNKNOWN
Output format: "STATUS - message | time=Xs;warn;crit;0"
"""

import argparse
import sys
import time
import threading

try:
    import socketio
except ImportError:
    print("UNKNOWN - python-socketio not installed in venv")
    sys.exit(3)


def parse_args():
    parser = argparse.ArgumentParser(description="Nagios Socket.IO probe for UNO-FLIP")
    parser.add_argument("--url", required=True, help="Base URL of the game server (e.g. http://192.168.100.10)")
    parser.add_argument("--timeout", type=float, default=10.0, help="Connection timeout in seconds (default: 10)")
    parser.add_argument("-w", "--warning", type=float, default=1.0, help="Warning threshold in seconds (default: 1)")
    parser.add_argument("-c", "--critical", type=float, default=3.0, help="Critical threshold in seconds (default: 3)")
    return parser.parse_args()


def run_probe(url, timeout):
    """
    Returns (elapsed_seconds, error_message).
    error_message is None on success.
    """
    result = {"done": False, "error": None, "elapsed": None}
    event = threading.Event()

    sio = socketio.Client(logger=False, engineio_logger=False)

    @sio.event
    def connect():
        pass  # connection established — emit the test event

    @sio.on("gameCreated")
    def on_game_created(data):
        result["elapsed"] = time.monotonic() - result["start"]
        result["done"] = True
        event.set()

    @sio.on("joinError")
    def on_join_error(data):
        result["error"] = "joinError received: {}".format(data)
        event.set()

    @sio.on("error")
    def on_error(data):
        result["error"] = "error event received: {}".format(data)
        event.set()

    @sio.event
    def connect_error(data):
        result["error"] = "Connection error: {}".format(data)
        event.set()

    try:
        result["start"] = time.monotonic()
        sio.connect(
            url,
            transports=["websocket"],  # force WebSocket (tests nginx upgrade path)
            wait_timeout=timeout,
        )
        sio.emit("createGame", {"playerName": "nagios-probe"})
        event.wait(timeout=timeout)

        if not event.is_set():
            result["error"] = "Timeout waiting for gameCreated event after {:.1f}s".format(timeout)

    except Exception as exc:
        result["error"] = str(exc)
    finally:
        try:
            sio.disconnect()
        except Exception:
            pass

    return result.get("elapsed"), result.get("error")


def main():
    args = parse_args()

    try:
        elapsed, error = run_probe(args.url, args.timeout)
    except Exception as exc:
        # Unexpected exception — UNKNOWN, no stack trace to stdout
        print("UNKNOWN - Unexpected exception: {}".format(exc))
        sys.exit(3)

    if error is not None:
        print("CRITICAL - Socket.IO probe failed: {} | time=U;{};{};0".format(
            error, args.warning, args.critical))
        sys.exit(2)

    perfdata = "time={:.3f}s;{};{};0".format(elapsed, args.warning, args.critical)

    if elapsed >= args.critical:
        print("CRITICAL - Socket.IO round trip {:.3f}s | {}".format(elapsed, perfdata))
        sys.exit(2)
    elif elapsed >= args.warning:
        print("WARNING - Socket.IO round trip {:.3f}s | {}".format(elapsed, perfdata))
        sys.exit(1)
    else:
        print("OK - Socket.IO round trip {:.3f}s | {}".format(elapsed, perfdata))
        sys.exit(0)


if __name__ == "__main__":
    main()

