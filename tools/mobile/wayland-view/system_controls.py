# SPDX-License-Identifier: GPL-3.0-only
"""Unprivileged local controls for the mobile shell, never a login daemon.

No Wi-Fi scan, pairing or credentials. Only NetworkManager's existing profiles
and the current native audio service are considered. Status reads and command
timeouts stay in this child, off the Godot input and rendering threads.
"""
import hashlib
import json
import math
import os
from pathlib import Path
import re
import select
import subprocess
import sys
import time

UUID = re.compile(r"[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}")
TOOLS = frozenset({"nmcli", "pactl", "wpctl"})


def command(tool, *args, timeout=.6):
    binary = "/usr/bin/" + tool
    if tool not in TOOLS or not os.access(binary, os.X_OK):
        return None
    env = dict(os.environ, LC_ALL="C", LANG="C")
    env.pop("LD_LIBRARY_PATH", None)
    try:
        run = subprocess.run([binary, *args], stdin=subprocess.DEVNULL,
                             stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                             timeout=timeout, env=env, check=False)
    except (OSError, subprocess.TimeoutExpired):
        return None
    if run.returncode or len(run.stdout) > 1024 * 1024:
        return None
    return run.stdout.decode("utf-8", "replace").strip()


def label(text):
    if not isinstance(text, str):
        return ""
    return "".join(x for x in text if x.isprintable())[:64].strip()


def attribute(path):
    try:
        with path.open("r", encoding="ascii") as f:
            return f.read(128).strip()
    except (OSError, UnicodeError):
        return ""


def percentage(number):
    return (type(number) in (int, float) and math.isfinite(number)
            and 0 <= number <= 100)


def nodes(directory):
    try:
        return sorted(directory.iterdir())[:32]
    except OSError:
        return []


class Devices:
    def __init__(self, root=Path("/sys/class"), run=command):
        self.root, self.run = root, run
        self.targets = {}

    def sample(self):
        self.values, self.flags, self.targets = {}, {}, {}
        self.power()
        self.wifi()
        self.sound()
        return {"values": self.values, "capabilities": self.flags}

    def add(self, name, data, target=None, **extra):
        self.values[name] = data
        self.flags[name] = dict(read=True, write=target is not None, **extra)
        if target is not None:
            self.targets[name] = target

    def power(self):
        for path in nodes(self.root / "power_supply"):
            if attribute(path / "type") != "Battery" or attribute(path / "scope") == "Device":
                continue
            capacity = attribute(path / "capacity")
            if capacity.isdigit() and int(capacity) <= 100:
                self.add("battery", dict(percent=int(capacity),
                                        charging=attribute(path / "status") == "Charging"))
                break
        for path in nodes(self.root / "backlight"):
            maximum = attribute(path / "max_brightness")
            raw = attribute(path / "brightness")
            if not maximum.isdigit() or not raw.isdigit() or not 0 <= int(raw) <= int(maximum) or not int(maximum):
                continue
            target = (path / "brightness", int(maximum))
            self.add("brightness", dict(percent=round(100 * int(raw) / int(maximum))),
                     target if os.access(target[0], os.W_OK) else None)
            break

    def wifi(self):
        radio = self.run("nmcli", "-t", "-f", "WIFI", "general")
        if radio not in ("enabled", "disabled"):
            for link in nodes(self.root / "net"):
                if not (link / "wireless").is_dir():
                    continue
                state = attribute(link / "operstate")
                if state in ("up", "dormant", "down"):
                    self.add("network", dict(enabled=state != "down",
                                             connected=state == "up", label="Wi-Fi"))
                    break
            return
        enabled = radio == "enabled"
        # NAME is the final field. Embedded colons never affect the UUID.
        saved = self.run("nmcli", "-t", "-e", "no", "-f",
                         "UUID,TYPE,DEVICE,NAME", "connection", "show") if enabled else None
        options, active = {}, ""
        for line in (saved or "").splitlines():
            fields = line.split(":", 3)
            if len(fields) != 4:
                continue
            uuid, kind, interface, name = fields
            if kind not in ("802-11-wireless", "wifi") or not UUID.fullmatch(uuid) or not label(name):
                continue
            options[uuid] = label(name)
            if interface not in ("", "--") and not active:
                active = uuid
        self.add("network", dict(enabled=enabled, connected=bool(active),
                                 label=options.get(active, "")), "wifi")
        if options:
            self.selection("network_selection", options, active, 16)

    def selection(self, capability, options, selected, limit):
        ids = sorted(options, key=lambda k: (k != selected, options[k].casefold(), k))[:limit]
        self.add(capability, dict(items=[dict(id=k, label=options[k]) for k in ids],
                                  selected=selected if selected in ids else ""), set(ids))

    def sound(self):
        # PipeWire's pulse server and PulseAudio expose both sink identity
        # and state. A bare WirePlumber install can still provide volume.
        sinks = self.run("pactl", "-f", "json", "list", "sinks")
        if sinks:
            try:
                devices = json.loads(sinks)
            except ValueError:
                devices = []
            default = self.run("pactl", "get-default-sink")
            outputs, names, chosen = {}, {}, ""
            for sink in (devices[:128] if isinstance(devices, list) else []):
                name = sink.get("name") if isinstance(sink, dict) else None
                if not isinstance(name, str) or not re.fullmatch(r"[\w.][\w:.+-]{0,254}", name):
                    continue
                key = "sink." + hashlib.sha256(name.encode()).hexdigest()[:24]
                names[key] = name
                outputs[key] = label(sink.get("description")) or label(name)
                if name != default:
                    continue
                chosen = key
                channels = sink.get("volume")
                if not isinstance(channels, dict) or type(sink.get("mute")) is not bool:
                    continue
                levels = [v["value"] for v in channels.values() if isinstance(v, dict)
                          and type(v.get("value")) is int and 0 <= v["value"] <= 0xffffffff]
                if levels:
                    self.add("volume", dict(percent=min(100, round(100 * max(levels) / 65536)),
                                            muted=sink["mute"]), ("pulse", name), write_mute=True)
            if chosen:
                self.selection("audio_output", outputs, chosen, 8)
                self.sinks = names
        if "volume" not in self.values:
            response = self.run("wpctl", "get-volume", "@DEFAULT_SINK@")
            match = re.fullmatch(r"Volume:\s*(\d+(?:\.\d+)?)\s*(\[MUTED\])?", response or "")
            if match and len(match.group(1)) < 12:
                self.add("volume", dict(percent=min(100, round(100 * float(match.group(1)))),
                                        muted=bool(match.group(2))),
                         ("pipewire", "@DEFAULT_SINK@"), write_mute=True)

    def apply(self, name, value):
        target = self.targets.get(name)
        if target is None:
            return False
        if name == "brightness" and percentage(value):
            path, maximum = target
            # Never write the power/blank control or a zero backlight value.
            level = max(1, round(maximum * value / 100))
            try:
                path.write_text(str(level) + "\n", encoding="ascii")
            except OSError:
                return False
            return attribute(path) == str(level)
        if name == "network" and type(value) is bool:
            return self.run("nmcli", "-w", "1", "radio", "wifi", "on" if value else "off",
                            timeout=1.35) is not None
        if name == "network_selection" and type(value) is str and value in target:
            return self.run("nmcli", "-w", "2", "connection", "up", "uuid", value,
                            timeout=2.3) is not None
        if name == "audio_output" and type(value) is str and value in target:
            return self.run("pactl", "set-default-sink", self.sinks[value]) is not None
        if name == "volume":
            pulse, sink = target
            mute = type(value) is dict and set(value) == {"muted"} and type(value["muted"]) is bool
            if not mute and not percentage(value):
                return False
            arg = str(int(value["muted"])) if mute else f"{round(value)}%"
            if pulse == "pulse":
                return self.run("pactl", "set-sink-mute" if mute else "set-sink-volume", sink, arg) is not None
            return self.run("wpctl", "set-mute" if mute else "set-volume", sink, arg) is not None
        return False

    def matches(self, name, desired):
        state = self.values.get(name, {})
        if name == "network":
            return state.get("enabled") is desired
        if name in ("audio_output", "network_selection"):
            return state.get("selected") == desired
        if name == "brightness":
            # apply already checked the raw step, which can be very coarse.
            return "percent" in state
        if name == "volume":
            if type(desired) is dict:
                return state.get("muted") is desired["muted"]
            return abs(state.get("percent", -100) - desired) <= 1.1
        return False


def emit(event):
    print(json.dumps(event, ensure_ascii=True, separators=(",", ":")), flush=True)


def respond(devices, entry, epoch, sequence, seen_id):
    fields = {"schema", "version", "owner_epoch", "request_id", "request_sequence", "capability", "value"}
    if (not isinstance(entry, dict) or set(entry) != fields or entry["owner_epoch"] != epoch
            or entry["schema"] != "plyra.mobile.system-control" or entry["version"] != 2
            or type(entry["request_id"]) is not int or not seen_id < entry["request_id"] <= 2147483647
            or type(entry["request_sequence"]) is not int
            or not 1 <= entry["request_sequence"] <= 2147483647
            or not isinstance(entry["capability"], str)):
        raise ValueError("invalid request")
    capability, value = entry["capability"], entry["value"]
    reply = {k: entry[k] for k in fields - {"schema", "value"}}
    reply.update(schema="plyra.mobile.system-control-result", version=2, ok=False, reason="expired")
    if entry["request_sequence"] == sequence:
        accepted = devices.apply(capability, value)
        snapshot = devices.sample()
        reply["ok"] = accepted and devices.matches(capability, value)
        reply["reason"] = "" if reply["ok"] else "backend_error"
    else:
        snapshot = devices.sample()
    return reply, snapshot


def serve(epoch):
    if not re.fullmatch(r"[a-f0-9]{32}", epoch):
        return 2
    devices = Devices()
    sequence = last_id = 0
    pending = b""
    snapshot = devices.sample()
    while sequence < 2147483647:
        sequence += 1
        emit(dict(schema="plyra.mobile.system-status", version=2, owner_epoch=epoch,
                  sequence=sequence, valid_for_ms=24000, **snapshot))
        due = time.monotonic() + 10
        while b"\n" not in pending:
            if not select.select([sys.stdin], [], [], max(0, due-time.monotonic()))[0]:
                break
            block = os.read(0, 1024)
            if not block:
                return 0
            pending += block
            if len(pending) > 4096:
                return 2
        if b"\n" in pending:
            raw, pending = pending.split(b"\n", 1)
            if len(raw) > 1024:
                return 2
            reply, snapshot = respond(devices, json.loads(raw), epoch, sequence, last_id)
            last_id = reply["request_id"]
            emit(reply)
        else:
            snapshot = devices.sample()
    return 0


if __name__ == "__main__":
    try:
        if len(sys.argv) != 3 or sys.argv[1] != "--serve" or os.geteuid() == 0:
            sys.exit(2)
        sys.exit(serve(sys.argv[2]))
    except (ValueError, OSError, OverflowError):
        sys.exit(1)
