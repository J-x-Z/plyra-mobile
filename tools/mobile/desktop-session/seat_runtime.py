# SPDX-License-Identifier: GPL-3.0-only
"""Unprivileged actions for a managed Niri session. The preview does not install this adapter."""
import os
import subprocess
import sys

NIRI = ['/usr/bin/niri', 'msg', 'action']


def invoke(argv):
    try:
        return subprocess.run(argv, timeout=9, stdin=subprocess.DEVNULL, check=False).returncode
    except (OSError, subprocess.TimeoutExpired) as err:
        print("Plyra session action failed", argv[0], type(err).__name__, file=sys.stderr)
        return 1


def action(key, grace):
    if key == 'poweroff':
        # Normal logind authorization and inhibitors apply. Never force a shutdown.
        return invoke(['/usr/bin/systemctl', '--no-block', 'poweroff'])
    if key in ('blank', 'wake'):
        return invoke(NIRI + ['power-off-monitors' if key == 'blank' else 'power-on-monitors'])
    if key == 'lock' or (key in ('before-sleep', 'suspend') and not grace):
        # PAM authentication stays entirely inside the distribution's locker.
        rc = invoke(['/usr/bin/swaylock', '-C', '/dev/null', '-f', '-c', '0d151c',
                     '--indicator-idle-visible', '--indicator-radius', '78',
                     '--indicator-thickness', '5', '--indicator-caps-lock',
                     '--show-keyboard-layout', '--show-failed-attempts',
                     '--ring-color', '83b7b6', '--inside-color', '15242b',
                     '--line-uses-inside', '--separator-color', '0d151c',
                     '--text-color', 'e4efef', '--key-hl-color', 'b1ecdb',
                     '--ring-ver-color', 'b1ecdb', '--ring-wrong-color', 'e9a792',
                     '--inside-wrong-color', '38272b', '--text-wrong-color', 'ffede5'])
        if rc:
            return rc
    # The idle timer can fire with a lock already held. Its before-sleep
    # hook runs under swayidle -w. Do not veto suspend by requiring a second
    # lock grab. Interactive suspend additionally locks before the request.
    if key in ('suspend', 'idle-suspend'):
        return invoke(['/usr/bin/systemctl', '--no-block', 'suspend'])
    return 0 if key in ('lock', 'before-sleep') else 2


if __name__ == '__main__':
    if os.getuid() == 0 or len(sys.argv) != 2 or not os.environ.get('NIRI_SOCKET'):
        sys.exit(2)
    sys.exit(action(sys.argv[1], False))
