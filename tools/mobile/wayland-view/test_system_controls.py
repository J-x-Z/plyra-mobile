# SPDX-License-Identifier: GPL-3.0-only
"""Unit exercises using test files and an in-memory command dispatcher only."""
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from system_controls import Devices, Supplicant, respond

KEY = "01234567-89ab-cdef-0123-456789abcdef"
SECOND = "fedcba98-7654-3210-1234-56789abcdef0"
OWNER = "1234" * 8


class AudioWifi:
    def __init__(self):
        self.log = []
        self.radio = "enabled"
        self.network = KEY
        self.sink = "speakers"
        self.percent = 40
        self.muted = False
        self.accept_volume = True

    def __call__(self, tool, *args, **kw):
        self.log.append((tool, *args))
        if tool == "nmcli":
            if args[-1] == "general":
                return self.radio
            if args[-1] == "show":
                return "\n".join(f"{key}:802-11-wireless:{'wlan0' if self.network==key else '--'}:{name}"
                                 for key, name in [(KEY, "家:Wi-Fi"), (SECOND, "Cafe")])
            if "list" in args:
                return ""
            if "radio" in args:
                self.radio = {"off": "disabled", "on": "enabled"}[args[-1]]
            else:
                self.network = args[-1]
            return ""
        if tool == "pactl":
            if args[0] == "-f":
                return json.dumps([dict(name=name, description=name.title(), mute=self.muted,
                                 volume={"left": dict(value=round(65536*self.percent/100))})
                                   for name in ("speakers", "headphones")])
            if args[0] == "get-default-sink":
                return self.sink
            if args[0] == "set-default-sink":
                self.sink = args[1]
            elif args[0] == "set-sink-volume" and self.accept_volume:
                self.percent = int(args[-1].rstrip("%"))
            elif args[0] == "set-sink-mute":
                self.muted = bool(int(args[-1]))
            return ""
        return None


def synthetic(base, run=None):
    for name, text in [("power_supply/BAT/type", "Battery"), ("power_supply/BAT/capacity", "83"),
                       ("power_supply/BAT/status", "Charging"), ("backlight/lcd/max_brightness", "255"),
                       ("backlight/lcd/brightness", "153")]:
        path = base/name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
    return Devices(base, run or AudioWifi())


class SystemTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.run_tool = AudioWifi()
        self.local = synthetic(Path(self.temp.name), self.run_tool)
        self.data = self.local.sample()

    def request(self, capability, value, seq=5, owner=OWNER, last=6):
        req = dict(schema="plyra.mobile.system-control", version=2, owner_epoch=owner,
                   request_id=7, request_sequence=seq, capability=capability, value=value)
        return respond(self.local, req, OWNER, 5, last)

    def test_power_and_bounds(self):
        self.assertEqual(self.data["values"]["battery"], {"charging": True, "percent": 83})
        self.assertFalse(self.data["capabilities"]["battery"]["write"])
        self.assertFalse(self.request("battery", 0)[0]["ok"])
        for val in [None, "1", True, -20, 108, .0, 79]:
            self.assertEqual(self.request("brightness", val)[0]["ok"], val in (.0, 79))
            self.assertGreater(int((self.local.root/"backlight/lcd/brightness").read_text()), 0)

    def test_sequence_owner_and_reply(self):
        with self.assertRaises(ValueError):
            self.request("volume", 90, owner="unrelated")
        with self.assertRaises(ValueError):
            self.request("volume", 90, last=7)
        self.assertEqual(self.request("volume", 80, seq=4)[0]["reason"], "expired")
        self.run_tool.accept_volume = False
        self.assertFalse(self.request("volume", 80)[0]["ok"])
        self.assertEqual(self.run_tool.percent, 40)
        self.run_tool.accept_volume = True
        reply, sample = self.request("volume", 75)
        self.assertTrue(reply["ok"])
        self.assertEqual(sample["values"]["volume"]["percent"], 75)
        self.assertTrue(self.request("volume", {"muted": True})[0]["ok"])

    def test_selectors(self):
        self.assertEqual(self.data["values"]["network"]["label"], "家:Wi-Fi")
        self.assertFalse(self.request("network_selection", "other")[0]["ok"])
        self.assertTrue(self.request("network_selection", SECOND)[0]["ok"])
        self.assertEqual(self.run_tool.network, SECOND)
        self.assertTrue(self.request("network", False)[0]["ok"])
        self.assertNotIn("network_selection", self.local.values)
        self.assertFalse(self.request("audio_output", "not-a-device")[0]["ok"])
        target = self.data["values"]["audio_output"]["items"][1]["id"]
        self.assertTrue(self.request("audio_output", target)[0]["ok"])
        self.assertEqual(self.run_tool.sink, "headphones")

    def test_absence_and_fallback(self):
        empty = Devices(self.local.root/"empty", lambda *_: None)
        self.assertEqual(empty.sample(), {"values": {}, "capabilities": {}})
        wire = Devices(self.local.root/"empty", lambda tool, *_: "Volume: 0.67 [MUTED]" if tool == "wpctl" else None)
        self.assertEqual(wire.sample()["values"]["volume"], {"percent": 67, "muted": True})


    def test_wireless_profiles_supplicant(self):
        class Station(Supplicant):
            def __init__(self):
                self.commands = []

            def send(self, text):
                self.commands.append(text)
                return {
                    "STATUS": "wpa_state=COMPLETED\nssid=Example\nid=7",
                    "LIST_NETWORKS": "network id / ssid / bssid / flags\n7\tExample\tany\t[CURRENT]",
                    "SCAN_RESULTS": "bssid / frequency / signal level / flags / ssid\n"
                        "a\t2412\t-60\t[WPA2-PSK-CCMP][ESS]\tExample\n"
                        "b\t2432\t-78\t[WPA2-PSK-CCMP][ESS]\tCaf\\xc3\\xa9\n"
                        "c\t2432\t-52\t[WPA2-PSK-CCMP][ESS]\tCaf\\xc3\\xa9\n"
                        "d\t2432\t-52\t[WPA2-EAP-CCMP][ESS]\tEnterprise",
                    "GET_CAPABILITY key_mgmt": "WPA-PSK NONE",
                    "ADD_NETWORK": "10",
                    "SELECT_NETWORK 10": "FAIL",
                }.get(text, "OK")
        station = Station()
        with patch.object(Supplicant, "find", return_value=station):
            snapshot = self.local.sample()["values"]
            self.assertEqual(snapshot["network"]["label"], "Example")
            self.assertTrue(snapshot["wifi_nearby"]["temporary"])
            nearby = snapshot["wifi_nearby"]["items"]
            self.assertEqual(len(nearby), 2)
            cafe = next(v for v in nearby if v["label"] == "Café")
            self.assertEqual(cafe["signal"], 96)
            unknown = next(v for v in nearby if v["label"] == "Enterprise")
            self.assertFalse(self.local.apply("wifi_nearby", dict(id=unknown["id"], passphrase="test-fixture")))
            self.assertNotIn("ADD_NETWORK", station.commands)
            arg = dict(id=cafe["id"], passphrase="test-fixture")
            req = dict(schema="plyra.mobile.system-control", version=3, owner_epoch=OWNER,
                       request_id=7, request_sequence=5, capability="wifi_nearby", value=arg)
            reply, state = respond(self.local, req, OWNER, 5, 6)
            self.assertFalse(reply["ok"])
            self.assertNotIn("test-fixture", json.dumps([reply, state, station.commands]))
            self.assertIn("REMOVE_NETWORK 10", station.commands)
            self.assertIn("SELECT_NETWORK 7", station.commands)
            self.assertFalse(any(x.startswith(("SAVE_CONFIG", "GET_NETWORK", "SET_NETWORK 7"))
                                 for x in station.commands))

    def test_nearby_secrets_never_in_argv(self):
        calls = []
        ssid = "Cafe:5G"
        def run(tool, *args, **kw):
            if tool == "nmcli":
                if "list" in args:
                    return "02:00:00:00:00:05:42:WPA2:" + ssid
                if "connect" in args:
                    calls.append((args, kw["private_input"]))
                    return ""
            return self.run_tool(tool, *args, **kw)
        self.local.run = run
        row = self.local.sample()["values"]["wifi_nearby"]["items"][0]
        self.assertEqual(row["label"], ssid)
        self.assertFalse(self.local.apply("wifi_nearby", dict(id=row["id"], passphrase="bad\nentry")))
        self.assertFalse(self.local.apply("wifi_nearby", dict(id="stale", passphrase="test-fixture")))
        self.assertTrue(self.local.apply("wifi_nearby", dict(id=row["id"], passphrase="test-fixture")))
        self.assertEqual(len(calls), 1)
        self.assertNotIn("test-fixture", str(calls[0][0]))
        self.assertEqual(calls[0][1], b"test-fixture\n")

    def test_bluez_lifetime_and_observed_targets(self):
        (self.local.root / "bluetooth" / "hci0").mkdir(parents=True)
        path = "/org/bluez/hci0"
        device = path+"/dev_02_00_00_00_00_01"
        objects = {path: {"org.bluez.Adapter1": {"Powered": {"data": True}}},
                   device: {"org.bluez.Device1": {"Alias": {"data": "Speaker"},
                              "Paired": {"data": True}, "Connected": {"data": False}}}}
        self.assertFalse(self.local.sample()["values"]["bluetooth"]["available"])
        calls = []
        def run(tool, *args, **kw):
            if tool == "busctl":
                self.assertIn("--auto-start=no", args)
                if args[-1] == "GetManagedObjects":
                    return json.dumps({"data": [objects]})
                calls.append(args)
                return ""
            return self.run_tool(tool, *args, **kw)
        self.local.run = run
        row = self.local.sample()["values"]["bluetooth_devices"]["items"][0]
        self.assertNotIn("02_00", str(row))
        for op in ["pair", "disconnect", "trust"]:
            self.assertFalse(self.local.apply("bluetooth_devices", dict(id=row["id"], action=op)))
        self.assertTrue(self.local.apply("bluetooth_devices", dict(id=row["id"], action="connect")))
        self.assertEqual([x[-1] for x in calls], ["Connect"])
        self.local.run = self.run_tool
        state = self.local.sample()
        self.assertNotIn("bluetooth_devices", state["values"])
        self.assertFalse(self.local.apply("bluetooth_devices", dict(id=row["id"], action="connect")))

    def test_backlight_access_revoked(self):
        self.local.run = lambda *args, **kw: "b true" if "get-property" in args else None
        with patch("system_controls.os.access", return_value=False):
            self.assertTrue(self.local.sample()["capabilities"]["brightness"]["write"])
            self.assertFalse(self.local.apply("brightness", 47))
            self.assertFalse(self.local.sample()["capabilities"]["brightness"]["write"])
            self.assertEqual((self.local.root / "backlight/lcd/brightness").read_text(), "153")


if __name__ == "__main__":
    unittest.main()

# FVPROV1 11221 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJlMWI4NWYxOTlhZjYzYTJjZDA2ZjQxYTY4YTg1MGFkNGFlNTUzYzhkYjlkMjcwNDJhN2FiMWYyYTcwY2EyZjEwIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjZUMTI6MDI6NTJaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjI2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS90b29scy9tb2JpbGUvd2F5bGFuZC12aWV3L3Rlc3Rfc3lzdGVtX2NvbnRyb2xzLnB5In0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiMTY3MjNlODYzMmE4YWU3MTRlM2VlNGRlOTQ4NWU4NzMxYjA3MmNjN2UxNGM2YzM4ZTNhMGY3ZGM4MmQxNDlmZGY0YTNjNDczYzUzMjgyN2QxZTZhOTYxZTY0NTY0YmI5YmRjM2ZhMWMzNTk4YjU2NDkzZmI0YjdiZTJhN2M3MDUifV19XQ== FVPROV1-END
