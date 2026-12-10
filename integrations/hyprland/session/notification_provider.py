"""Inherit the compositor session and hand off a matching Mako owner."""
import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import time


NAME = 'org.freedesktop.Notifications'


def process_environment(pid):
    proc = Path('/proc') / str(pid)
    if proc.stat().st_uid != os.getuid():
        return {}
    return dict(os.fsdecode(item).split('=', 1) for item in (proc / 'environ').read_bytes().split(b'\0')
                if b'=' in item)


def inherit_compositor_session(paths):
    keys = ('DBUS_SESSION_BUS_ADDRESS', 'XDG_SESSION_ID', 'XDG_DATA_HOME', 'XDG_DATA_DIRS')
    missing = [key for key in keys if not paths.env.get(key)]
    if not missing:
        return
    try:
        result = subprocess.check_output(['hyprctl', '-j', 'instances'], env=paths.env, timeout=2)
        for instance in json.loads(result):
            if instance['instance'] == paths.signature and instance['wl_socket'] == paths.display:
                session = process_environment(instance['pid'])
                for key in missing:
                    if session.get(key):
                        paths.env[key] = session[key]
                return
    except (OSError, ValueError, TypeError, KeyError, subprocess.SubprocessError):
        return


def dbus(paths, method, name):
    return subprocess.check_output([
        'gdbus', 'call', '--session', '--dest', 'org.freedesktop.DBus',
        '--object-path', '/org/freedesktop/DBus', '--method', 'org.freedesktop.DBus.' + method, name,
    ], env=paths.env, stderr=subprocess.DEVNULL, timeout=1, text=True)


def connection_pid(paths, name):
    match = re.search(r'uint32 (\d+)', dbus(paths, 'GetConnectionUnixProcessID', name))
    return int(match[1]) if match else None


def display_socket(env):
    display = env.get('WAYLAND_DISPLAY')
    if not display:
        return None
    socket = Path(display)
    runtime = env.get('XDG_RUNTIME_DIR')
    if not socket.is_absolute() and not runtime:
        return None
    return (socket if socket.is_absolute() else Path(runtime) / socket).resolve()


def handoff(paths, sonnet_pid):
    if not paths.env.get('DBUS_SESSION_BUS_ADDRESS'):
        return
    try:
        owner = connection_pid(paths, NAME)
        if owner == sonnet_pid or owner is None:
            return
        # A service in another desktop session or a different notification provider is left alone.
        fd = os.pidfd_open(owner)
        try:
            providers = {Path('/usr/bin/mako').resolve()}
            if paths.env.get('SONNET_DESKTOP_ROOT'):
                providers.update(Path(program).resolve() for name in ('mako', 'dunst', 'swaync')
                                 if (program := shutil.which(name)))
            if Path(f'/proc/{owner}/exe').resolve(strict=True) not in providers:
                return
            session_socket = display_socket(paths.env)
            if session_socket is None or display_socket(process_environment(owner)) != session_socket:
                return
            # Sonnet must already be queued before the current owner exits.
            for _ in range(8):
                names = re.findall(r"'(:[^']+)'", dbus(paths, 'ListQueuedOwners', NAME))
                if any(connection_pid(paths, name) == sonnet_pid for name in names):
                    if connection_pid(paths, NAME) == owner:
                        signal.pidfd_send_signal(fd, signal.SIGTERM)
                    return
                time.sleep(0.05)
        finally:
            os.close(fd)
    except (OSError, ValueError, subprocess.SubprocessError):
        return
