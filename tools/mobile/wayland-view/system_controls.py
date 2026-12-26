# SPDX-License-Identifier: GPL-3.0-only
"""Unprivileged local controls for the mobile shell, never a login daemon.

Wi-Fi and Bluetooth commands target only the most recent observed devices.
Power, network and sound I/O stays in this child, off the rendering thread.
"""
import hashlib
import json
import math
import os
from pathlib import Path
import re
import select
import socket
import tempfile
import subprocess
import sys
import time

UUID = re.compile(r"[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}")
TOOLS = frozenset({"nmcli", "pactl", "wpctl", "busctl", "bluetoothctl"})


def command(tool, *args, timeout=.6, private_input=None):
    binary = "/usr/bin/" + tool
    if tool not in TOOLS or not os.access(binary, os.X_OK):
        return None
    env = dict(os.environ, LC_ALL="C.UTF-8", LANG="C.UTF-8")
    env.pop("LD_LIBRARY_PATH", None)
    try:
        run = subprocess.run([binary, *args], stdin=None if private_input is not None else subprocess.DEVNULL,
                             input=private_input,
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


def opaque(kind, key):
    return kind + "." + hashlib.sha256(key).hexdigest()[:24]


def unescape_ssid(text):
    # The control interface escapes even plain UTF-8 as a series of hex bytes.
    escapes = {"e": b"\x1b", "n": b"\n", "r": b"\r", "t": b"\t",
               "\\": b"\\", '"': b'"'}
    def replace(m):
        key = m.group(1).decode("ascii")
        return bytes.fromhex(key[1:]) if key.startswith("x") else escapes[key]
    return re.sub(rb'\\(x[0-9a-fA-F]{2}|[enrt\\"])', replace, text.encode())


def auth_kind(flags):
    if any(s in flags for s in ("EAP", "802.1X", "WEP", "OWE", "DPP", "WAPI", "SUITE-B")):
        return "other"
    if "PSK" in flags or "WPA2" in flags and "[" not in flags:
        return "psk"
    if "SAE" in flags or "WPA3" in flags:
        return "sae"
    if flags in ("", "--") or ("[ESS]" in flags and not any(s in flags for s in ("WPA", "RSN", "PRIVACY"))):
        return "open"
    return "other"


def credential_ok(kind, text):
    if not isinstance(text, str) or not all(c.isprintable() for c in text):
        return False
    size = len(text.encode())
    return (kind == "open" and not size or kind == "psk" and 8 <= size <= 63
            or kind == "sae" and 1 <= size <= 63 and not any(c in text for c in '"\\'))


class Supplicant:
    """One existing, user-accessible control socket. No driver/service changes."""
    def __init__(self, path):
        self.path = path

    @staticmethod
    def find(root):
        # Never probe the host's sockets when given a synthetic sysfs tree.
        if root != Path("/sys/class"):
            return None
        for link in nodes(root / "net"):
            if not (link / "phy80211").exists() or not re.fullmatch(r"[\w.-]{1,15}", link.name):
                continue
            path = Path("/run/warsaw-wifi") / link.name / "control" / link.name
            try:
                if (path.is_socket() and path.resolve() == path and path.stat().st_uid == 0
                        and path.parent.stat().st_uid == 0):
                    return Supplicant(path)
            except OSError:
                pass
        return None

    def send(self, message):
        # No credentials in argv, environment, persisted config, logs or stdout.
        try:
            with tempfile.TemporaryDirectory(dir="/tmp") as tmp, socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as sock:
                sock.settimeout(.36)
                sock.bind(tmp + "/p")
                sock.connect(str(self.path))
                if self.path.stat().st_uid != 0:
                    return ""
                sock.send(message.encode())
                return sock.recv(65536).decode("utf-8", "replace").rstrip("\n")
        except (OSError, UnicodeError):
            return ""

    def status(self):
        return dict(line.split("=", 1) for line in self.send("STATUS").splitlines() if "=" in line)

    def profiles(self):
        result = {}
        for line in self.send("LIST_NETWORKS").splitlines()[1:]:
            parts = line.split("\t")
            if len(parts) != 4 or not re.fullmatch(r"[0-9]{1,9}", parts[0]):
                continue
            ssid = unescape_ssid(parts[1])
            if 1 <= len(ssid) <= 32:
                result[opaque("wifi", parts[0].encode()+b"/"+ssid)] = (parts[0], ssid)
        return result

    def nearby(self):
        for line in self.send("SCAN_RESULTS").splitlines()[1:]:
            parts = line.split("\t")
            if len(parts) != 5 or not re.fullmatch(r"-?[0-9]{1,4}", parts[2]):
                continue
            raw = unescape_ssid(parts[4])
            if not 1 <= len(raw) <= 32:
                continue
            yield raw, auth_kind(parts[3]), max(0, min(100, (int(parts[2])+100)*2)), ""

    def select(self, number):
        if self.send("SELECT_NETWORK " + number) != "OK":
            return False
        until = time.monotonic() + 6
        while time.monotonic() < until:
            state = self.status()
            if state.get("wpa_state") == "COMPLETED" and state.get("id") == number:
                return True
            if not state:
                break
            time.sleep(.18)
        return False

    def join(self, raw, security, secret):
        if not credential_ok(security, secret):
            return False
        old = self.status().get("id", "")
        if self.send("GET_CAPABILITY key_mgmt").startswith("FAIL"):
            return False
        number = self.send("ADD_NETWORK")
        if not re.fullmatch(r"[0-9]{1,9}", number):
            return False
        accepted = False
        try:
            fields = [("ssid", raw.hex()), ("key_mgmt", {"open": "NONE", "psk": "WPA-PSK", "sae": "SAE"}[security])]
            if security == "psk":
                # Standard WPA2 passphrase handling. Operate only on a new,
                # explicitly chosen profile. Never read another profile's key.
                fields.append(("psk", hashlib.pbkdf2_hmac("sha1", secret.encode(), raw, 4096, 32).hex()))
            elif security == "sae":
                fields += [("ieee80211w", "2"), ("sae_password", '"' + secret + '"')]
            for field, value in fields:
                if self.send(f"SET_NETWORK {number} {field} {value}") != "OK":
                    return False
            accepted = self.select(number)
            return accepted
        finally:
            if not accepted:
                self.send("REMOVE_NETWORK " + number)
                if re.fullmatch(r"[0-9]{1,9}", old):
                    self.send("SELECT_NETWORK " + old)


class Devices:
    def __init__(self, root=Path("/sys/class"), run=command):
        self.root, self.run = root, run
        self.targets = {}
        self.denied_backlights = set()
        self.wpa = None
        self.refresh_soon = False

    def sample(self):
        self.values, self.flags, self.targets = {}, {}, {}
        self.power()
        self.wifi()
        self.bluetooth()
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
            raw_path = path / "brightness"
            direct = os.access(raw_path, os.W_OK)
            # systemd-logind enforces the active session and seat. Never
            # adjust sysfs permissions, DPMS or run the shell as root.
            via_login = (not direct and raw_path not in self.denied_backlights
                         and re.fullmatch(r"[\w.-]{1,63}", path.name)
                         and self.run("busctl", "--system", "--auto-start=no", "get-property",
                                      "org.freedesktop.login1", "/org/freedesktop/login1/session/self",
                                      "org.freedesktop.login1.Session", "Active") == "b true")
            target = (raw_path, int(maximum), direct)
            self.add("brightness", dict(percent=round(100 * int(raw) / int(maximum))),
                     target if direct or via_login else None)
            break

    def _wireless_list(self, rows, saved):
        chosen = {}
        for raw, security, signal, bssid in rows:
            if raw in saved or len(raw) > 32:
                continue
            text = label(raw.decode("utf-8", "replace"))
            if not text:
                continue
            key = opaque("ap", security.encode()+b"/"+raw)
            if key in chosen and signal <= chosen[key][0]["signal"]:
                continue
            chosen[key] = (dict(id=key, label=text, security=security, signal=signal), (raw, security, bssid))
        ids = sorted(chosen, key=lambda k: -chosen[k][0]["signal"])[:16]
        self.nearby = {key: chosen[key][1] for key in ids}
        self.add("wifi_nearby", dict(items=[chosen[key][0] for key in ids], temporary=bool(self.wpa)), "scan")

    def _wpa_read(self):
        state = self.wpa.status()
        if "wpa_state" not in state:
            return False
        connected = state["wpa_state"] == "COMPLETED"
        # DISCONNECT pauses reassociation. It never powers down the radio.
        paused = state["wpa_state"] in ("INACTIVE", "DISCONNECTED", "INTERFACE_DISABLED")
        name = label(unescape_ssid(state.get("ssid", "")).decode("utf-8", "replace"))
        self.add("network", dict(connected=connected, enabled=not paused, label=name if connected else ""),
                 "supplicant" if state["wpa_state"] != "INTERFACE_DISABLED" else None)
        self.profiles = self.wpa.profiles()
        items = {}
        active = ""
        for key, (number, raw) in self.profiles.items():
            text = label(raw.decode("utf-8", "replace"))
            if text:
                items[key] = text
                if connected and number == state.get("id"):
                    active = key
        if items:
            self.selection("network_selection", items, active, 16)
        self._wireless_list(self.wpa.nearby(), {item[1] for item in self.profiles.values()})
        return True

    def _nm_nearby(self):
        result = self.run("nmcli", "-t", "-e", "no", "-f", "BSSID,SIGNAL,SECURITY,SSID",
                          "device", "wifi", "list", "--rescan", "no")
        for line in (result or "").splitlines():
            m = re.fullmatch(r"((?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}):([0-9]{1,3}):([^:]*):(.+)", line)
            if m and int(m[2]) <= 100:
                yield m[4].encode(), auth_kind(m[3]), int(m[2]), m[1]

    def wireless_action(self, action):
        if action == "scan":
            if self.wpa:
                if self.wpa.send("SCAN") not in ("OK", "FAIL-BUSY"):
                    return False
                time.sleep(.45)
                for _ in range(10):
                    if self.wpa.status().get("wpa_state") != "SCANNING":
                        break
                    time.sleep(.15)
            else:
                if self.run("nmcli", "-w", "3", "device", "wifi", "rescan", timeout=3.4) is None:
                    return False
                time.sleep(.7)
            self.refresh_soon = True
            return True
        if not isinstance(action, dict) or set(action) != {"id", "passphrase"} or not isinstance(action["id"], str):
            return False
        target = self.nearby.get(action["id"])
        if not target or not credential_ok(target[1], action["passphrase"]):
            return False
        raw, kind, bssid = target
        self.last_join = raw
        if self.wpa:
            return self.wpa.join(raw, kind, action["passphrase"])
        if not any(raw == row[0] and kind == row[1] and bssid == row[3] for row in self._nm_nearby()):
            return False
        # nmcli reads --ask on its private stdin, never on the terminal.
        return self.run("nmcli", "-w", "8", "--ask", "device", "wifi", "connect", bssid,
                        private_input=(action["passphrase"]+"\n").encode(), timeout=8.4) is not None

    def _bluez(self, *args, timeout=.6):
        return self.run("busctl", "--system", "--auto-start=no", "--allow-interactive-authorization=no",
                        "--json=short", *args, timeout=timeout)

    def bluetooth(self):
        # Observations must not activate a disabled service, start discovery
        # or load vendor firmware. An absent owner leaves a visible offline page.
        adapters = [d.name for d in nodes(self.root / "bluetooth") if re.fullmatch(r"hci[0-9]+", d.name)]
        if not adapters:
            return
        info = self._bluez("call", "org.bluez", "/", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects")
        if not info:
            self.add("bluetooth", dict(available=False, enabled=False, label="", connected=False))
            return
        try:
            objects = json.loads(info)["data"][0]
            if not isinstance(objects, dict):
                return
        except (ValueError, TypeError, KeyError, IndexError):
            return
        def prop(entry, name):
            field = entry.get(name) if isinstance(entry, dict) else None
            return field.get("data") if isinstance(field, dict) else None
        path = next((f"/org/bluez/{h}" for h in adapters
                     if type(prop(objects.get(f"/org/bluez/{h}", {}).get("org.bluez.Adapter1"), "Powered")) is bool), None)
        if not path:
            self.add("bluetooth", dict(available=False, enabled=False, label="", connected=False))
            return
        powered = prop(objects[path]["org.bluez.Adapter1"], "Powered")
        items, targets = [], {}
        for name, interfaces in objects.items():
            if not powered or not re.fullmatch(path + r"/dev_(?:[0-9A-Fa-f]{2}_){5}[0-9A-Fa-f]{2}", name):
                continue
            dev = interfaces.get("org.bluez.Device1", {})
            text = label(prop(dev, "Alias")) or label(prop(dev, "Name"))
            # Do not surface raw hardware addresses in UI or accessibility labels.
            if not text or re.fullmatch(r"[0-9a-fA-F:-]{17}", text):
                continue
            key = opaque("bt", name.encode())
            paired, connected = prop(dev, "Paired") is True, prop(dev, "Connected") is True
            items.append(dict(id=key, label=text, paired=paired, connected=connected))
            targets[key] = (name, paired, connected)
        items = sorted(items, key=lambda d: (not d["connected"], not d["paired"], d["label"].casefold()))[:16]
        self.bt_devices = {d["id"]: targets[d["id"]] for d in items}
        active = next((d for d in items if d["connected"]), None)
        self.add("bluetooth", dict(available=True, enabled=powered, connected=bool(active),
                                   label=active["label"] if active else ""), path)
        if powered:
            scan = os.access("/usr/bin/bluetoothctl", os.X_OK)
            self.add("bluetooth_devices", dict(items=items, scan=scan), path)

    def blue_action(self, action):
        if action == "scan" and self.values["bluetooth_devices"]["scan"]:
            # Discovery ends with this client. Don't stop other clients' scans.
            result = self.run("bluetoothctl", "--timeout", "4", "scan", "on", timeout=5.5)
            return result is not None and "Failed to start discovery" not in result
        if not isinstance(action, dict) or set(action) != {"id", "action"} or not isinstance(action["id"], str):
            return False
        target = self.bt_devices.get(action["id"])
        if not target:
            return False
        path, paired, connected = target
        method = "Disconnect" if connected else "Connect" if paired else "Pair"
        if action["action"] != method.lower():
            return False
        # Pairing confirmation is delegated to the system agent. Do not
        # register an auto-accept agent or mark an unknown device trusted.
        return self._bluez("call", "org.bluez", path, "org.bluez.Device1", method,
                           timeout=11 if method == "Pair" else 7) is not None

    def wifi(self):
        self.wpa = Supplicant.find(self.root)
        if self.wpa and self._wpa_read():
            return
        self.wpa = None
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
        if enabled:
            self._wireless_list(self._nm_nearby(), {s.encode() for s in options.values()})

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
            path, maximum, direct = target
            if any(attribute(p) != "On" for p in self.root.glob("drm/card*-DSI-*/dpms")):
                return False
            # Never write the power/blank control or a zero backlight value.
            level = max(1, round(maximum * value / 100))
            if not direct:
                level = max(level, round(maximum * .01))
                result = self.run("busctl", "--system", "--allow-interactive-authorization=no",
                                  "call", "org.freedesktop.login1", "/org/freedesktop/login1/session/self",
                                  "org.freedesktop.login1.Session", "SetBrightness",
                                  "ssu", "backlight", path.parent.name, str(level), timeout=1.2)
                if result is None:
                    self.denied_backlights.add(path)
                    return False
                for _ in range(8):
                    if attribute(path) == str(level):
                        return True
                    time.sleep(.025)
                return False
            try:
                path.write_text(str(level) + "\n", encoding="ascii")
            except OSError:
                return False
            return attribute(path) == str(level)
        if name == "bluetooth" and type(value) is bool:
            return self._bluez("set-property", "org.bluez", target, "org.bluez.Adapter1",
                               "Powered", "b", str(value).lower(), timeout=2) is not None
        if name == "bluetooth_devices":
            return self.blue_action(value)
        if name == "wifi_nearby":
            return self.wireless_action(value)
        if name == "network" and type(value) is bool:
            if self.wpa:
                if not value:
                    return self.wpa.send("DISCONNECT") == "OK"
                if self.wpa.send("RECONNECT") != "OK":
                    return False
                self.refresh_soon = True
                time.sleep(.15)
                return True
            return self.run("nmcli", "-w", "1", "radio", "wifi", "on" if value else "off",
                            timeout=1.35) is not None
        if name == "network_selection" and type(value) is str and value in target:
            if self.wpa:
                fresh = self.wpa.profiles()
                if not fresh.get(value) or fresh.get(value) != self.profiles.get(value):
                    return False
                old = self.values["network_selection"]["selected"]
                if self.wpa.select(fresh[value][0]):
                    return True
                if old in fresh:
                    self.wpa.send("SELECT_NETWORK " + fresh[old][0])
                return False
            return self.run("nmcli", "-w", "7", "connection", "up", "uuid", value,
                            timeout=7.4) is not None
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
        if name in ("network", "bluetooth"):
            return state.get("enabled") is desired
        if name == "wifi_nearby":
            if desired == "scan":
                return "items" in state
            raw = self.last_join
            return bool(raw and self.values.get("network", {}).get("connected")
                        and self.values["network"]["label"] == label(raw.decode("utf-8", "replace")))
        if name == "bluetooth_devices":
            if desired == "scan":
                return "items" in state
            for row in state.get("items", []):
                if row["id"] == desired["id"]:
                    if desired["action"] == "pair":
                        return row["paired"]
                    return row["connected"] == (desired["action"] == "connect")
            return False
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
    print(json.dumps(event, ensure_ascii=False, separators=(",", ":")), flush=True)


def respond(devices, entry, epoch, sequence, seen_id):
    fields = {"schema", "version", "owner_epoch", "request_id", "request_sequence", "capability", "value"}
    if (not isinstance(entry, dict) or set(entry) != fields or entry["owner_epoch"] != epoch
            or entry["schema"] != "plyra.mobile.system-control" or type(entry["version"]) is not int or entry["version"] not in (2, 3)
            or type(entry["request_id"]) is not int or not seen_id < entry["request_id"] <= 2147483647
            or type(entry["request_sequence"]) is not int
            or not 1 <= entry["request_sequence"] <= 2147483647
            or not isinstance(entry["capability"], str)):
        raise ValueError("invalid request")
    capability, value = entry["capability"], entry["value"]
    reply = {k: entry[k] for k in fields - {"schema", "value"}}
    reply.update(schema="plyra.mobile.system-control-result", version=entry["version"], ok=False, reason="expired")
    if entry["request_sequence"] == sequence:
        allowed = entry["version"] == 3 or capability not in ("bluetooth", "bluetooth_devices", "wifi_nearby")
        accepted = allowed and devices.apply(capability, value)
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
        emit(dict(schema="plyra.mobile.system-status", version=3, owner_epoch=epoch,
                  sequence=sequence, valid_for_ms=24000, **snapshot))
        due = time.monotonic() + (2 if devices.refresh_soon else 10)
        devices.refresh_soon = False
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
            del raw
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

# FVPROV1 30389 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJhYzAxNGVkNzlkYmFiYWFkMGM3MWIzMTQzMzBkZmRlYjc4OTgxOTI2YTkyMTUwNWE3MjEyODYwN2VkZjg4MmVlIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjZUMTI6MDI6NTJaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjI2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS90b29scy9tb2JpbGUvd2F5bGFuZC12aWV3L3N5c3RlbV9jb250cm9scy5weSJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjM4ZTJhYWUwNmQ1YjE1NDViYzdjMzA5ZGRkMzJhNDliODM1NjEzMWQyZTA3YWVlODc1ZTRhNzU2MzI0ZmFiZjViYmFkMGUwNmM3ODlkMjQzY2Y2NWQzYjdmMmQwMjAxODE4ZWI2YWQxMWFmZGQ4ZmEzNjc2MDk0OTk1NzhlNzA0In1dfV0= FVPROV1-END
