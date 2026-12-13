"""On-demand desktop checks with an allowlisted, shareable report."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess

from .notification_provider import NAME, connection_pid, dbus


def probe(paths, *args, timeout=3):
    try:
        return subprocess.run([str(arg) for arg in args], env=paths.env, timeout=timeout,
                              capture_output=True, text=True, errors='replace')
    except (OSError, subprocess.SubprocessError):
        return None


def checks(paths, checkout):
    rows = []

    def add(title, healthy, fix, *, optional=False):
        rows.append({'title': title, 'status': 'Ready' if healthy else 'Unavailable' if optional else 'Needs attention',
                     'detail': '' if healthy else fix})

    binary = checkout / 'target/release/sonnet'
    core = ('Hyprland', 'hyprctl', 'qs', 'gdbus', 'gio')
    desktop = ('awww', 'awww-daemon', 'wal', 'wl-paste', 'wl-copy', 'cliphist', 'grim', 'slurp')
    for title, commands in [('Core dependencies', core), ('Desktop dependencies', desktop)]:
        missing = [command for command in commands if not shutil.which(command, path=paths.env.get('PATH'))]
        add(title, not missing, 'Install the missing tools: ' + ', '.join(missing))
    add('Sonnet CLI', os.access(binary, os.X_OK), 'Build from the Sonnet checkout with cargo build --release --bins.')
    version = probe(paths, binary, '--version')
    if version and version.returncode == 0:
        installed = version.stdout.strip()
        if re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+(?:[-+][a-zA-Z0-9.+-]+)?', installed):
            rows[-1]['detail'] = f'Installed version {installed}'
    add('Lock screen configuration', (checkout / 'shell/pam/sonnet-lock').is_file(),
        'Restore the Sonnet checkout’s PAM profile and test with sonnet ipc lock-preview.')
    portal_config = paths.root / 'xdph.conf'
    try:
        picker = re.search(r'^\s*custom_picker_binary\s*=\s*([^\n#]+)', portal_config.read_text(), re.M)
    except (OSError, ValueError):
        picker = None
    add('Screen-share picker', picker and picker[1].strip() == str(checkout / 'integrations/hyprland/sonnet-xdph-picker'),
        'Run Sonnet setup install to configure the Hyprland portal picker.')
    live = bool(paths.signature and paths.display)
    add('Hyprland session', live, 'Run inside Hyprland for live provider checks.')
    recorder = shutil.which('gpu-screen-recorder', path=paths.env.get('PATH'))
    if not live:
        add('Screen recording', recorder, 'Install gpu-screen-recorder for recording.', optional=True)
        return rows

    result = probe(paths, 'hyprctl', 'configerrors')
    add('Hyprland configuration', result and not result.returncode and not result.stdout.strip(),
        'Run hyprctl configerrors for the compositor’s full message.')
    result = probe(paths, binary, '--json', 'status')
    status = {}
    if result and not result.returncode:
        try:
            status = json.loads(result.stdout)
        except ValueError:
            pass
    add('Sonnet daemon', bool(status), 'Log in with the installed config or start Sonnet with its session helper.')
    add('QuickShell renderer', status.get('qml_clients', 0) > 0,
        'Run qs list to check whether the Sonnet shell started. Check its QuickShell log for startup errors.')

    audio = probe(paths, 'wpctl', 'get-volume', '@DEFAULT_AUDIO_SINK@')
    add('PipeWire audio', audio and not audio.returncode,
        'Start PipeWire and WirePlumber, then set a default output.')
    wallpaper = probe(paths, 'awww', 'query')
    add('Wallpaper service', wallpaper and not wallpaper.returncode,
        'Start awww-daemon and restore the wallpaper with desktop wallpaper restore.')

    try:
        pid = int((Path(paths.env['XDG_RUNTIME_DIR']) / 'sonnet.lock').read_text())
        owns_notifications = bool(status) and connection_pid(paths, NAME) == pid
    except (OSError, ValueError, KeyError, subprocess.SubprocessError):
        owns_notifications = False
    add('Notification provider', owns_notifications,
        'Sonnet must own the session notification service. Check for a competing notification daemon and log in again.')
    try:
        portal_active = dbus(paths, 'NameHasOwner', 'org.freedesktop.impl.portal.desktop.hyprland').strip() == '(true,)'
    except (OSError, subprocess.SubprocessError):
        portal_active = False
    add('Hyprland portal', portal_active,
        'Open an app’s screen-share dialog to start the portal. If it stays unavailable, check XDPH in this session.', optional=True)

    capability = probe(paths, binary, '--json', 'ipc', 'recorder', 'capabilities', timeout=5) if recorder and status else None
    add('Screen recording', capability and not capability.returncode,
        'Run gpu-screen-recorder --info in this session to check GPU support and capture permissions.' if recorder
        else 'Install gpu-screen-recorder for recording.', optional=True)
    return rows


def show(paths, checkout, json_output):
    rows = checks(paths, checkout)
    if json_output:
        print(json.dumps(rows, ensure_ascii=False))
    else:
        for row in rows:
            print(f"{row['title']}: {row['status']}" + (f" — {row['detail']}" if row['detail'] else ''))
