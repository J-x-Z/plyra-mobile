#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Local Linux adapter. Only the selected, unchanged desktop file reaches GIO.

The UI receives an opaque app_ref and a digest, never the file path or Exec
field. Scanning is always read-only. Opening requires a fresh local lookup in
the effective XDG roots, an exact digest, and the helper's own Wayland socket.
"""
import base64
import ctypes as c
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE if (HERE / 'linux_desktop_catalog.py').is_file() else HERE.parent))
from linux_desktop_catalog import scan_catalog, default_application_dirs  # noqa: E402


class DesktopInfo:
    """Use the desktop-spec launcher for quoting, arguments and field codes."""
    def __init__(self):
        gio = c.CDLL('libgio-2.0.so.0')
        ptr, string = c.c_void_p, c.c_char_p

        def fn(symbol, result, *args):
            method = getattr(gio, symbol)
            method.restype, method.argtypes = result, list(args)
            return method

        self.new_key = fn('g_key_file_new', ptr)
        self.key_load = fn('g_key_file_load_from_data', c.c_int, ptr, string, c.c_size_t, c.c_int, ptr)
        self.set_flag = fn('g_key_file_set_boolean', None, ptr, string, string, c.c_int)
        self.key_free = fn('g_key_file_free', None, ptr)
        self.new_app = fn('g_desktop_app_info_new_from_keyfile', ptr, ptr)
        self.executable = fn('g_app_info_get_executable', string, ptr)
        self.launch = fn('g_app_info_launch', c.c_int, ptr, ptr, ptr, ptr)
        self.release = fn('g_object_unref', None, ptr)

    def app(self, record):
        if (record['terminal'] or not record['exec_raw'].strip()
                or record['desktop_id'].casefold() in {'foot-server.desktop', 'footclient.desktop'}):
            return None
        # Pass the exact same bytes that were scanned to GLib. No second path
        # resolution or re-reading a mutable path at the actual launch point.
        path = record['resolved_source_path']
        fd = os.open(path, os.O_RDONLY | os.O_CLOEXEC | os.O_NOFOLLOW | os.O_NONBLOCK)
        with os.fdopen(fd, 'rb') as handle:
            meta = os.fstat(handle.fileno())
            if not stat.S_ISREG(meta.st_mode) or meta.st_size != record['source_bytes']:
                return None
            data = handle.read(meta.st_size + 1)
        if len(data) != meta.st_size or hashlib.sha256(data).hexdigest() != record['source_sha256']:
            return None
        key = self.new_key()
        try:
            if not self.key_load(key, data, len(data), 0, None):
                return None
            # D-Bus activation could target an already running desktop outside
            # the new socket. Only open the entry's regular GIO Exec fallback.
            for flag in (b'DBusActivatable', b'StartupNotify'):
                self.set_flag(key, b'Desktop Entry', flag, False)
            info = self.new_app(key)
        finally:
            self.key_free(key)
        if not info:
            return None
        binary = self.executable(info)
        # An X11-only application or a client that delegates creation to an
        # existing server cannot own a surface on this private display.
        if (not binary or Path(os.fsdecode(binary)).name.casefold() in
                {'xterm', 'uxterm', 'urxvt', 'rxvt', 'footclient', 'xeyes', 'xclock'}
                or not shutil.which(os.fsdecode(binary))):
            self.release(info)
            return None
        return info


# Give common Linux handheld apps a slot before alphabetical tools. This
# affects initial placement only. Identity and executable checks stay in GIO.
FEATURED = (
    ('firefox', 'org.mozilla.firefox', 'firefox-esr', 'org.gnome.epiphany',
     'chromium', 'chromium-browser', 'org.chromium.chromium', 'google-chrome'),
    ('org.gnome.nautilus', 'org.kde.dolphin', 'thunar', 'pcmanfm', 'pcmanfm-qt'),
    ('org.gnome.texteditor', 'org.gnome.gedit', 'org.kde.kate', 'mousepad'),
    ('org.gnome.loupe', 'org.kde.gwenview', 'org.gnome.eog'),
    ('org.gnome.calendar', 'org.kde.korganizer'),
    ('org.gnome.maps', 'org.kde.marble'),
    ('org.gnome.software', 'org.kde.discover'),
    ('org.telegram.desktop', 'telegramdesktop', 'org.gnome.fractal', 'org.kde.neochat'),
)
GROUP = {desktop + '.desktop': index for index, group in enumerate(FEATURED) for desktop in group}


def ranked(records, preferred):
    # A saved reference may outrank a default. It cannot synthesize a result.
    def order(row):
        group = GROUP.get(row['desktop_id'].casefold(), len(FEATURED))
        return row['app_ref'] not in preferred, group, row['registry_title'].casefold(), row['app_ref']
    return sorted(records, key=order)


def entries(preferred):
    languages = [os.getenv(k) for k in ('LC_ALL', 'LC_MESSAGES', 'LANG')]
    report = scan_catalog(default_application_dirs(), locale=next(filter(None, languages), ''),
                          current_desktops=tuple(filter(None, os.getenv('XDG_CURRENT_DESKTOP', '').split(':'))),
                          path_dirs=os.environ.get('PATH', os.defpath).split(os.pathsep))
    if not report['complete']:
        raise ValueError('incomplete XDG scan')
    return ranked(report['records'], preferred)


def icon_paths(raw):
    # Bound names and look only in the standard theme/icon roots. Never
    # interpret a launcher-supplied URI, arbitrary absolute file or SVG text.
    if not raw or len(raw) > 1024:
        return
    folders = [os.getenv('XDG_DATA_HOME') or str(Path.home() / '.local/share'),
               *(os.getenv('XDG_DATA_DIRS') or '/usr/local/share:/usr/share').split(':')]
    for name in folders[:16]:
        if not name or not os.path.isabs(name):
            continue
        base = Path(name)
        for root in (base / 'icons', base / 'pixmaps'):
            if os.path.isabs(raw):
                path = Path(raw)
                if path.suffix.lower() in ('.png', '.svg', '.xpm') and path.resolve().is_relative_to(root.resolve()):
                    yield path
                continue
            if not re.fullmatch(r'[a-zA-Z0-9_+.-]{1,160}', raw):
                continue
            stem = re.sub(r'\.(png|svg|xpm)$', '', raw, flags=re.I)
            if root.name == 'pixmaps':
                for ext in ('png', 'svg', 'xpm'):
                    yield root / (stem + '.' + ext)
            else:
                # Some XDG packages ship a PNG under "scalable". Pick a real
                # vector from the installed themes ahead of a tiny bitmap.
                yield root / 'hicolor/scalable/apps' / (stem + '.svg')
                for dim in ('192x192', '256x256', '128x128', '512x512', 'scalable', '96x96'):
                    yield root / 'hicolor' / dim / 'apps' / (stem + '.png')
                for theme in ('Adwaita/scalable/apps', 'breeze/apps/48', 'Papirus/64x64/apps',
                              'breeze/apps/32', 'Papirus/48x48/apps'):
                    yield root / theme / (stem + '.svg')
                for dim in ('64x64', '48x48', '32x32'):
                    yield root / 'hicolor' / dim / 'apps' / (stem + '.png')


class Icons:
    """The platform icon loader emits only bounded, decoded RGBA pixels."""
    def __init__(self):
        obj = c.CDLL('libgdk_pixbuf-2.0.so.0')
        ptr, num = c.c_void_p, c.c_int

        def fn(symbol, result, *args):
            method = getattr(obj, symbol)
            method.restype, method.argtypes = result, list(args)
            return method

        self.load = fn('gdk_pixbuf_new_from_file_at_scale', ptr, c.c_char_p, num, num, num, ptr)
        self.alpha = fn('gdk_pixbuf_add_alpha', ptr, ptr, num, num, num, num)
        self.w = fn('gdk_pixbuf_get_width', num, ptr)
        self.h = fn('gdk_pixbuf_get_height', num, ptr)
        self.stride = fn('gdk_pixbuf_get_rowstride', num, ptr)
        self.pixels = fn('gdk_pixbuf_get_pixels', ptr, ptr)
        self.free = fn('g_object_unref', None, ptr)

    def read(self, icon):
        for path in icon_paths(icon):
            try:
                st = path.stat()
            except OSError:
                continue
            if not stat.S_ISREG(st.st_mode) or not 0 < st.st_size <= 1048576:
                continue
            image = self.load(os.fsencode(path), 192, 192, 1, None)
            if not image:
                continue
            rgba = self.alpha(image, 0, 0, 0, 0)
            self.free(image)
            if not rgba:
                continue
            try:
                w, h = self.w(rgba), self.h(rgba)
                if not (1 <= w <= 192 and 1 <= h <= 192):
                    continue
                pixels, stride = self.pixels(rgba), self.stride(rgba)
                raw = b''.join(c.string_at(pixels + row * stride, w * 4) for row in range(h))
                return dict(width=w, height=h, rgba=base64.b64encode(raw).decode('ascii'))
            finally:
                self.free(rgba)
        return None


def main(argv):
    artwork = (argv[:1] == ['--catalogue'] and len(argv) <= 65
               and all(re.fullmatch(r'desktop\.[0-9a-f]{32}', ref) for ref in argv[1:]))
    listing = argv == ['--list'] or artwork
    if not listing and not (len(argv) == 3 and argv[0] == '--open'
                            and re.fullmatch(r'desktop\.[0-9a-f]{32}', argv[1])
                            and re.fullmatch('[0-9a-f]{64}', argv[2])):
        return 2
    if not listing:
        display = os.environ.get('WAYLAND_DISPLAY', '')
        if not os.path.isabs(display) or not stat.S_ISSOCK(os.stat(display).st_mode):
            return 3
    api = DesktopInfo()
    items, icons = [], []
    for record in entries(set(argv[1:]) if artwork else set()):
        if not listing and (record['app_ref'] != argv[1] or record['source_sha256'] != argv[2]):
            continue
        try:
            app = api.app(record)
        except OSError:
            continue
        if app is None:
            continue
        try:
            if not listing:
                return 0 if api.launch(app, None, None, None) else 5
            icons.append(record['icon'])
            items.append({'app_ref': record['app_ref'], 'title': record['registry_title'],
                          'sha256': record['source_sha256']})
        finally:
            api.release(app)
    if not listing:
        return 4
    print(json.dumps({'version': 1, 'items': items[:64], 'total': len(items)},
                     ensure_ascii=False, separators=(',', ':')), flush=True)
    if artwork:
        # The host keeps its 64-entry authority bound. Publish the rest in
        # separately validated batches so the touch library can search the
        # whole installed set and promote a chosen entry on demand.
        for start in range(64, len(items), 64):
            print(json.dumps({'event': 'index', 'offset': start, 'items': items[start:start + 64]},
                             ensure_ascii=False, separators=(',', ':')), flush=True)
        try:
            loader = Icons()
            for item, name in zip(items[:64], icons):
                try:
                    pixels = loader.read(name)
                except (OSError, RuntimeError, ValueError):
                    continue
                if pixels:
                    print(json.dumps(dict(event='icon', app_ref=item['app_ref'], **pixels),
                                     separators=(',', ':')), flush=True)
        except (OSError, AttributeError):
            pass  # Theme-less systems still get usable labelled launchers.
        print('{"event":"done"}', flush=True)
    return 0


if __name__ == '__main__':
    try:
        sys.exit(main(sys.argv[1:]))
    except (OSError, ValueError) as problem:
        print('Desktop lookup failed:', type(problem).__name__, file=sys.stderr)
        sys.exit(1)
