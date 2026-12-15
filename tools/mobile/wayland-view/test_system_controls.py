# SPDX-License-Identifier: GPL-3.0-only
"""Unit exercises using test files and an in-memory command dispatcher only."""
import json
from pathlib import Path
import tempfile
import unittest
from system_controls import Devices, respond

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


if __name__ == "__main__":
    unittest.main()
