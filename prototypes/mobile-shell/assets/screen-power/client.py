#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-only
"""App-owned bounded IPC bridge. Weston remains the sole screen-power owner.

stdin/stdout are JSON lines. One Python process polls the private compositor
socket; no shell, privileged device access, backlight emulation or suspend.
"""
import argparse
import collections
import json
import os
from pathlib import Path
import selectors
import socket
import stat
import struct
import time

IDLE_SECONDS = (0, 30, 60, 120, 300, 600, 900, 1800)
MAX_LINE = 4096
POLL_SECONDS = 0.2
HEARTBEAT_SECONDS = 1.0


def integer(value):
    return isinstance(value, int) and not isinstance(value, bool)


def validate_snapshot(value):
    if not isinstance(value, dict):
        raise ValueError("invalid_snapshot")
    if not isinstance(value.get("available"), bool) or not isinstance(value.get("screen_off"), bool):
        raise ValueError("invalid_snapshot")
    if not integer(value.get("idle_seconds")) or value["idle_seconds"] not in IDLE_SECONDS:
        raise ValueError("invalid_snapshot")
    if not integer(value.get("revision")) or not 0 <= value["revision"] < 2**53:
        raise ValueError("invalid_snapshot")
    result = {key: value[key] for key in ("available", "screen_off", "idle_seconds", "revision")}
    if "error" in value:
        if not isinstance(value["error"], str) or len(value["error"]) > 80:
            raise ValueError("invalid_snapshot")
        result["error"] = value["error"]
    return result


def request(path, command):
    # The socket is private to this login. The peer check also prevents a
    # replaced pathname from turning arbitrary same-machine JSON into status.
    info = path.lstat()
    if not stat.S_ISSOCK(info.st_mode) or info.st_uid != os.getuid() or stat.S_IMODE(info.st_mode) != 0o600:
        raise ValueError("unsafe_socket")
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as connection:
        connection.settimeout(0.15)
        connection.connect(str(path))
        if hasattr(socket, "SO_PEERCRED"):
            _, peer_uid, _ = struct.unpack("3i", connection.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, 12))
            if peer_uid != os.getuid():
                raise ValueError("wrong_peer")
        elif hasattr(connection, "getpeereid") and connection.getpeereid()[0] != os.getuid():
            raise ValueError("wrong_peer")
        connection.sendall((json.dumps(command, separators=(",", ":")) + "\n").encode("ascii"))
        received = bytearray()
        while b"\n" not in received:
            chunk = connection.recv(min(1024, MAX_LINE + 1 - len(received)))
            if not chunk:
                raise ValueError("truncated_snapshot")
            received.extend(chunk)
            if len(received) > MAX_LINE:
                raise ValueError("oversized_snapshot")
        line, _, trailing = received.partition(b"\n")
        if trailing.strip():
            raise ValueError("extra_snapshot")
        return validate_snapshot(json.loads(line))


def main():
    parser = argparse.ArgumentParser()
    # The application does not override this path. --socket supports isolated
    # protocol tests without a running Weston compositor or physical device.
    runtime = os.environ.get("XDG_RUNTIME_DIR", "/run/user/%d" % os.getuid())
    parser.add_argument("--socket", default=str(Path(runtime) / "plyra-screen-power.sock"))
    args = parser.parse_args()
    path = Path(args.socket)
    if not path.is_absolute():
        return 2
    os.set_blocking(0, False)
    os.set_blocking(1, False)
    selector = selectors.DefaultSelector()
    selector.register(0, selectors.EVENT_READ)
    commands = collections.deque(maxlen=8)
    incoming = bytearray()
    outgoing = bytearray()
    previous = None
    emitted_at = 0.0
    desired = None
    applied = None
    due = 0.0
    alive = True
    while alive:
        now = time.monotonic()
        # The command pipe wakes the selector immediately. Sleep until the
        # next status poll unless a partial reply still needs a write retry.
        wait = max(0.0, due - now)
        events = selector.select(min(wait, 0.05) if outgoing else wait)
        for _, _ in events:
            try:
                data = os.read(0, MAX_LINE)
            except BlockingIOError:
                continue
            if not data:
                alive = False
                break
            incoming.extend(data)
            if len(incoming) > MAX_LINE:
                return 2
            while b"\n" in incoming:
                line, _, remaining = incoming.partition(b"\n")
                incoming = bytearray(remaining)
                try:
                    command = json.loads(line)
                except (ValueError, UnicodeError):
                    return 2
                if not isinstance(command, dict):
                    return 2
                action = command.get("action")
                if action == "config" and set(command) == {"action", "idle_seconds"} and integer(command.get("idle_seconds")) and command["idle_seconds"] in IDLE_SECONDS:
                    desired = command["idle_seconds"]
                    applied = None
                elif action in ("status", "sleep", "wake") and set(command) == {"action"}:
                    if len(commands) == commands.maxlen:
                        return 2
                    commands.append(command)
                else:
                    return 2
                due = 0.0
        if not alive:
            break
        if time.monotonic() >= due:
            command = commands.popleft() if commands else ({"action": "config", "idle_seconds": desired} if desired is not None and applied != desired else {"action": "status"})
            try:
                snapshot = request(path, command)
                if snapshot["available"] and desired is not None:
                    applied = desired if snapshot["idle_seconds"] == desired else None
            except (OSError, ValueError, UnicodeError):
                snapshot = {"available": False, "screen_off": False, "idle_seconds": desired if desired is not None else 0, "revision": 0, "error": "provider_unavailable"}
                applied = None
            if snapshot != previous or time.monotonic() - emitted_at >= HEARTBEAT_SECONDS:
                encoded = (json.dumps(snapshot, separators=(",", ":")) + "\n").encode("ascii")
                # An unread parent can never grow unbounded helper memory.
                if len(outgoing) + len(encoded) > 32768:
                    return 2
                outgoing.extend(encoded)
                previous = snapshot
                emitted_at = time.monotonic()
            # Drain an already queued wake before returning to idle polling.
            interval = POLL_SECONDS if snapshot["available"] else HEARTBEAT_SECONDS
            due = 0.0 if commands else time.monotonic() + interval
        if outgoing:
            try:
                count = os.write(1, outgoing)
                del outgoing[:count]
            except BlockingIOError:
                pass
            except BrokenPipeError:
                break
    selector.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
