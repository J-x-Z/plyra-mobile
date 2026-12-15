#!/usr/bin/env python3
"""Import the trusted local Android AI MCP assistant UI. JDK required only for a refresh.

python3 tools/mobile/assistantproof/sync.py /path/to/proof/android [--check]
Only the allowlisted visual sources are used. Do not point this at untrusted code:
the build runs their Java draw methods. No APK, endpoint or account is imported.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile
import xml.etree.ElementTree as ET

HERE = Path(__file__).resolve().parent
DEST = HERE.parents[2] / "prototypes/mobile-shell/assets/assistantproof"
MARK = "assistant_fallenstar_mark.jpg"


def between(text, start, end):
    i = text.index(start)
    return text[i:text.index(end, i)].strip()


def find(text, regex):
    match = re.search(regex, text, re.S)
    if not match:
        raise ValueError("Check Android drawing API " + regex)
    return match[1]


def motion(source):
    light = source["Light"]
    java = (HERE / "Export.java.in").read_text()
    pieces = {
        "Orbit": "static " + source["Orbit"][source["Orbit"].index("final class AssistantOrbit"):],
        "Timing": "static " + source["MotionTiming"][source["MotionTiming"].index("final class AssistantMotionTiming"):],
        "TimeConstants": between(light, "private static final long WAKE_NS", "private static final float[]"),
        "Progress": between(light, "float orbitProgress()", "\n    }") + "\n    }",
        "Light": between(light, "public void draw(Canvas canvas)", "private void drawWave"),
        "DockCenter": between(light, "float wake = wakeAt(now);\n                float center", "float width"),
        "DockStrength": between(light, "float strength = wake <", "drawStroke"),
    }
    for label, body in pieces.items():
        java = java.replace("// @" + label, body)
    with tempfile.TemporaryDirectory() as d:
        program = Path(d) / "Export.java"
        program.write_text(java)
        out = subprocess.check_output(["java", str(program)], text=True, cwd=d, timeout=30)
    frames = [json.loads(line) for line in out.splitlines()]
    timing = [round(n / 1e9, 9) for n in frames.pop(0)]
    start, loop = [], []
    for phase, light, orbit in frames:
        (loop if phase else start).append(light if phase else light + orbit)
    if len(start) < 2 or len(loop) < 2 or loop[0] != loop[-1] or start[-1][:7] != loop[0]:
        raise ValueError("Android animation is no longer cyclic")
    valid = [i for i, row in enumerate(start) if row[-1] > 0]
    if not valid or max(row[-1] for row in start) != 1:
        raise ValueError("Missing orbit")
    # Android elides zero-alpha commands. Keep their transform valid while fading.
    for i, row in enumerate(start):
        if not row[-1]:
            row[7:-1] = start[min(valid, key=lambda k: abs(k - i))][7:-1]
        if not row[1]:
            row[0], row[2] = next(r[0:3:2] for r in start if r[1])
    return {"seconds": timing, "startup": start, "drift": loop}


def gradient(colors, stops):
    colors = [s[4:] + s[2:4] for s in re.findall(r"0x[0-9a-fA-F]{8}", colors)]
    stops = [float(s.strip().rstrip("f")) for s in stops.split(",") if s.strip()]
    if len(colors) != len(stops) or sorted(stops) != stops or stops[0] != 0 or stops[-1] != 1:
        raise ValueError("Bad gradient")
    return [colors, stops]


def pair(text, key):
    section = text[text.index(key):]
    return gradient(find(section, r"new int\[\]\s*\{([^}]+)"), find(section, r"new float\[\]\s*\{([^}]+)"))


def program(android):
    hashes = {}
    def load(rel):
        raw = (android / rel).read_bytes()
        hashes[rel] = hashlib.sha256(raw).hexdigest()
        return raw
    names = ("Orbit", "MotionTiming", "Artwork", "Light", "Surface", "Session")
    source = {name: load("src/org/example/assistantproof/Assistant" + name + ".java").decode() for name in names}
    material = load("src/org/example/assistantproof/AcrylicMaterial.java").decode()
    mark = load("res/drawable-nodpi/" + MARK)
    surface, session, art, light = (source[n] for n in ("Surface", "Session", "Artwork", "Light"))
    icons = {}
    for name in ("screen_scope", "mic", "arrow_up", "more"):
        button = ET.fromstring(load("res/drawable/ic_" + name + ".xml"))
        attr = "{http://schemas.android.com/apk/res/android}"
        if (len(button) != 1 or button[0].tag != "path" or
                any(button.attrib[attr + "viewport" + axis] != "24" for axis in ("Width", "Height"))):
            raise ValueError("Check vector drawable " + name)
        icons[name] = button[0].attrib[attr + "pathData"]
    gradients = [pair(source["Orbit"], n + " = new ") for n in ("metal", "shadow", "depth")]
    gradients += [pair(art, "RadialGradient feather"), pair(light, "ambient = new LinearGradient"),
                  pair(light, "reflection = new LinearGradient"),
                  gradient(find(light, r"int\[\] colors = dark\s*\? new int\[\]\{([^}]+)"),
                           find(light, r"SPECTRUM_POSITIONS = \{([^}]+)")),
                  gradient(find(light, r"WAVE_MASK = \{([^}]+)"), find(light, r"WAVE_POSITIONS = \{([^}]+)"))]
    layout = {
        "hint": find(surface, r'input.setHint\("([^"]+)"'),
        "ink": find(surface, r"ink=dark\?0xff([0-9a-f]{6})"),
        "secondary": find(surface, r"secondary=dark\?0xff([0-9a-f]{6})"),
        "control": find(material, r"return surface\(context, radiusDp, dark \? 0xff([0-9a-f]+)"),
        "corner": int(find(surface, r"dock.setBackground\(AcrylicMaterial.control\(context,(\d+)")),
        "action": int(find(surface, r"composer.addView\(send,new LayoutParams\(dp\((\d+)")),
        "font": int(find(surface, r"input.setTextSize\((\d+)")),
        "dock_ms": int(find(surface, r"dock.animate\(\).*?setDuration\((\d+)")),
        "max_width": int(find(session, r"int width = Math.min\(dp\((\d+)")),
        "margins": [int(x) for x in re.findall(r"dp\((\d+)\)", between(session, "layout.setMargins(", ";"))],
        "mark_width": int(find(art, r"MAX_WIDTH_DP = (\d+)")),
        "mark_top": int(find(art, r"TOP_MARGIN_DP = (\d+)")),
    }
    result = {"program": "org.example.assistantproof", "format": 1, "sources": hashes,
              "layout": layout, "icons": icons, "gradients": gradients, "motion": motion(source)}
    raw = json.dumps(result, ensure_ascii=False, separators=(",", ":")).replace("],[", "],\n[") + "\n"
    return {MARK: mark, "program.json": raw.encode()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("android", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    files = program(args.android.resolve())
    if not args.check:
        DEST.mkdir(parents=True, exist_ok=True)
    for name, raw in files.items():
        path = DEST / name
        if args.check:
            if not path.is_file() or path.read_bytes() != raw:
                raise SystemExit("Diverged from Android program " + name)
        else:
            path.write_bytes(raw)
        print(name, len(raw), hashlib.sha256(raw).hexdigest())


if __name__ == "__main__":
    main()
