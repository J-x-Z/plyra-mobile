# SPDX-License-Identifier: GPL-3.0-only
"""User-session supervisor. No authentication or system configuration writes."""
import os
from pathlib import Path
import shlex
import socket
import stat
import signal
import subprocess
import sys
import time

HERE = Path(__file__).resolve().parent
CONTROL = [str(HERE/'plyra-display'), '--ctl']
IDLE = str(HERE/'swayidle') if os.access(HERE/'swayidle', os.X_OK) else '/usr/bin/swayidle'
OPTIONS = ((0, 5, 10, 15, 30, 60), (0, 15, 30, 60, 120), (5, 10, 15, 30, 60))


def settings(path):
    try:
        if path.is_file() and not path.is_symlink() and path.stat().st_size <= 48:
            choices = tuple(map(int, path.read_text().split()))
            if len(choices) == 3 and all(x in y for x, y in zip(choices, OPTIONS)):
                return choices
    except (OSError, ValueError):
        pass
    return (10, 0, 15)


def invoke(argv, env=None):
    try:
        return subprocess.run(argv, env=env, timeout=9, stdin=subprocess.DEVNULL, check=False).returncode
    except (OSError, subprocess.TimeoutExpired) as err:
        print("Plyra session action failed", argv[0], type(err).__name__, file=sys.stderr)
        return 1


def in_session():
    try:
        base = Path(os.environ['PLYRA_STATE_DIR'])
        control = Path(os.environ['PLYRA_CONTROL'])
        st = base.lstat()
        return (base.is_absolute() and base.parent == Path(os.environ['XDG_RUNTIME_DIR'])
                and stat.S_ISDIR(st.st_mode) and st.st_uid == os.getuid() and not st.st_mode & 0o077
                and control == base/'control' and control.is_socket())
    except (KeyError, OSError):
        return False


def action(key):
    if key == 'poweroff':
        # Normal logind authorization and inhibitors apply. Never force a shutdown.
        return invoke(['/usr/bin/systemctl', '--no-block', 'poweroff'])
    if key in ('blank', 'wake'):
        return invoke(CONTROL + [key])
    if key in ('lock', 'before-sleep', 'suspend'):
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


def idle_args(choices):
    off, suspend, lock = choices
    # All commands are constant strings. No executable comes from a settings file.
    command = shlex.quote(str(HERE/'action')) + ' '
    args = [IDLE, '-w', '-C', '/dev/null', 'lock', command+'lock',
            'before-sleep', command+'before-sleep']
    args.extend(['timeout', str(lock*60), command+'lock'])
    if off:
        args.extend(['timeout', str(off*60), command+'blank', 'resume', command+'wake'])
    if suspend:
        args.extend(['timeout', str(suspend*60), command+'idle-suspend'])
    return args


def stop(child):
    if child is not None and child.poll() is None:
        child.terminate()
        try:
            child.wait(timeout=3)
        except subprocess.TimeoutExpired:
            child.kill()
            child.wait()


def x11_available():
    return (os.environ.get('PLYRA_X11', '1') == '1'
            and os.access('/usr/bin/xwayland-satellite', os.X_OK)
            and os.access('/usr/bin/Xwayland', os.X_OK))


def legacy_display(workers, env):
    """An optional rootless X server, itself a client of the native display."""
    if not x11_available():
        return
    private = Path(env['PLYRA_STATE_DIR'])
    address = private/'x-ready'
    child = None
    try:
        number = next(i for i in range(64)
                      if not os.path.lexists(f'/tmp/.X{i}-lock')
                      and not os.path.lexists(f'/tmp/.X11-unix/X{i}'))
        name = f':{number}'
        with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as ready:
            ready.bind(str(address))
            ready.settimeout(2)
            child = subprocess.Popen(['/usr/bin/xwayland-satellite', name],
                                     env=dict(env, NOTIFY_SOCKET=str(address)))
            if b'READY=1' not in ready.recv(512).splitlines() or child.poll() is not None:
                return
            endpoint = Path(f'/tmp/.X11-unix/X{number}')
            if not endpoint.is_socket() or endpoint.lstat().st_uid != os.getuid():
                return
            (private/'x-display').write_text(name)
            env['DISPLAY'] = name
            workers.append(child)
            child = None
    except (OSError, StopIteration) as exc:
        print('Optional Xwayland client unavailable:', type(exc).__name__, file=sys.stderr)
    finally:
        address.unlink(missing_ok=True)
        stop(child)


def desktop():
    if os.environ.get('PLYRA_MOBILE_LOGIN') != str(os.getpid()):
        return 2
    if x11_available() and not os.environ.get('PLYRA_TEST_DISPLAY'):
        # Wayland startup remains bounded even if the compatibility server fails.
        marker = Path(os.environ['PLYRA_STATE_DIR'])/'x-display'
        for _ in range(45):
            if marker.exists():
                name = marker.read_text()
                if name.startswith(':') and name[1:].isdecimal():
                    os.environ['DISPLAY'] = name
                break
            time.sleep(0.01)
    argv = [str(HERE.parent/'start-desktop')]
    if os.environ.get('PLYRA_TEST_DISPLAY') or os.environ.get('PLYRA_LOCAL_SCANOUT'):
        os.environ['LIBGL_ALWAYS_SOFTWARE'] = '1'
        argv.extend(['--display-driver', 'wayland', '--fullscreen',
                     '--rendering-method', 'gl_compatibility', '--rendering-driver', 'opengl3'])
        if os.environ.get('PLYRA_TEST_DISPLAY'):
            argv.extend(['--audio-driver', 'Dummy'])
    os.execv(argv[0], argv)


def supervise():
    if os.environ.get('XDG_SESSION_DESKTOP') != 'plyra-mobile' or os.environ.get('PLYRA_TEST_DISPLAY'):
        return 2
    data = Path(os.environ.get('XDG_DATA_HOME') or Path.home()/'.local/share')
    pref = data/'PlyraMobileDesktopPreview'/'desktop-standby-v1.txt'
    env = os.environ.copy()
    workers = []
    worker = None
    last = None
    stopped = False
    def retire(*_):
        nonlocal stopped
        stopped = True
    for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(sig, retire)
    try:
        legacy_display(workers, env)
        names = ('WAYLAND_DISPLAY', 'DISPLAY', 'XDG_SESSION_TYPE', 'XDG_CURRENT_DESKTOP', 'XDG_SESSION_DESKTOP',
                 'DESKTOP_SESSION', 'XDG_SEAT', 'XDG_VTNR', 'XDG_SESSION_ID', 'GTK_IM_MODULE',
                 'QT_IM_MODULE', 'XMODIFIERS', 'LANG', 'LANGUAGE', 'LC_ALL', 'LC_CTYPE', 'PATH')
        invoke(['/usr/bin/dbus-update-activation-environment', '--systemd',
                *[name for name in names if name in env]], env=env)
        # Only auxiliaries for this login. Starting every global XDG autostart
        # entry here can start a second desktop or an unrelated panel.
        for argv in (['/usr/bin/python3', '-IB', str(HERE/'tray.py')],
                     ['/usr/lib/hyprpolkitagent/hyprpolkitagent'],
                     ['/usr/bin/fcitx5'], ['/usr/bin/nm-applet', '--indicator']):
            if os.access(argv[0], os.X_OK):
                workers.append(subprocess.Popen(argv, env=env))
        errors = 0
        while not stopped:
            workers = [child for child in workers if child.poll() is None]
            params = settings(pref)
            if last != params or worker is None or worker.poll() is not None:
                if last == params:
                    errors += 1
                    if errors > 2:
                        print('Plyra idle monitor unavailable. Returning to greeter.', file=sys.stderr)
                        return 3
                else:
                    errors = 0
                stop(worker)
                worker = subprocess.Popen(idle_args(params), env=env)
                last = params
                print('Plyra session policy', params, flush=True)
            time.sleep(0.5)
        return 0
    finally:
        stop(worker)
        (Path(env['PLYRA_STATE_DIR'])/'x-display').unlink(missing_ok=True)
        for child in workers:
            if child.poll() is None:
                child.terminate()
        for child in reversed(workers):
            stop(child)
        # Do not erase a newer login's activation environment.
        try:
            current = subprocess.check_output(['/usr/bin/systemctl', '--user', 'show-environment'],
                                              timeout=2, text=True).splitlines()
            if 'WAYLAND_DISPLAY='+env['WAYLAND_DISPLAY'] in current and 'XDG_CURRENT_DESKTOP=PlyraMobile' in current:
                invoke(['/usr/bin/systemctl', '--user', 'unset-environment', 'WAYLAND_DISPLAY', 'DISPLAY',
                        'XDG_SESSION_DESKTOP', 'XDG_CURRENT_DESKTOP', 'DESKTOP_SESSION'])
        except (OSError, subprocess.SubprocessError):
            pass


if __name__ == '__main__':
    if os.getuid() == 0 or len(sys.argv) != 2 or not in_session():
        sys.exit(2)
    key = sys.argv[1]
    if key == 'shell':
        sys.exit(desktop())
    if key == 'monitor':
        sys.exit(supervise())
    sys.exit(action(key))

# FVPROV1 10136 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJkZTMxM2I0NmQ2MDU4N2Y2MDZhYjY5YTMwYTdiMzU4YTAwN2JiNjJmNTQ4M2VhZTNmMjVjMDc2ZmQ2ZmJlNjQ3IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Rvb2xzL21vYmlsZS9kZXNrdG9wLXNlc3Npb24vc2VhdF9ydW50aW1lLnB5In0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiMzk0ZTk1OTU4ZGFiYjIzYWZjNDNhZTBlMGExOTg3NDZiODFiMWNmZjg1OTJmZjdmMjRkYmY0NTc5ZWM3YjNiOTg2ZDkzODUwNDViNmFhNDQ4ZjM1MWQ1ZjUxNDVlNmQ5MjYxYjRkOGFhODZjMTA5MDYxNzk1OTFlNmJmMzA5MDUifV19XQ== FVPROV1-END
