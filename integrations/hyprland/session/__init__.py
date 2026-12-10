"""Explicit desktop components, not a general-purpose service supervisor."""
from contextlib import contextmanager
import json
import os
from pathlib import Path
import shutil
import select
import signal
import subprocess
import sys

from common import (DesktopError, OwnedProcesses, Paths, atomic_write,
                    locked, need, process_snapshot, run, user_commands)
from theme import ensure_theme
from .notification_provider import handoff, inherit_compositor_session

COMPONENTS = ('environment', 'audio', 'effects', 'notifications', 'bar', 'sonnet', 'clipboard', 'wallpaper')
USAGE = 'Usage: session.py start [components...] | stop-sonnet | restart-shell PID | reload | doctor | health [--json]'


def autostart_settings(paths):
    if root := paths.env.get('SONNET_DESKTOP_ROOT'):
        return root, ['environment', 'audio', 'sonnet', 'clipboard', 'wallpaper']
    need('lua')
    source = b'''local config = dofile(arg[1])
local sonnet_root = config.sonnet_root or ''
assert(type(sonnet_root) == 'string' and not sonnet_root:find(string.char(0), 1, true),
       'autostart.sonnet_root must be a path string')
io.write(sonnet_root, string.char(0))
assert(type(config.services) == 'table', 'autostart.services must be a list')
for _, component in ipairs(config.services) do
  assert(type(component) == 'string', 'autostart.services entries must be strings')
  io.write(component, '\\n')
end
'''
    result = run(['lua', '-', paths.root / 'config/autostart.lua'], input=source,
                 stdout=subprocess.PIPE, env=paths.env)
    sonnet_root, components = os.fsdecode(result.stdout).split('\0', 1)
    components = components.splitlines()
    unknown = set(components) - set(COMPONENTS)
    if unknown:
        raise DesktopError('Unknown configured startup component: ' + ', '.join(sorted(unknown)))
    return sonnet_root, components


def warn(message):
    print('hypr: ' + message, file=sys.stderr)


def environment(paths):
    if shutil.which('dbus-update-activation-environment'):
        names = ('WAYLAND_DISPLAY', 'HYPRLAND_INSTANCE_SIGNATURE', 'DISPLAY',
                 'XDG_RUNTIME_DIR', 'XDG_CURRENT_DESKTOP', 'XDG_SESSION_DESKTOP',
                 'XDG_SESSION_TYPE', 'GDK_BACKEND', 'QT_QPA_PLATFORM',
                 'QT_WAYLAND_DISABLE_WINDOWDECORATION', 'MOZ_ENABLE_WAYLAND',
                 'ELECTRON_OZONE_PLATFORM_HINT', 'XCURSOR_SIZE', 'HYPRCURSOR_SIZE')
        run(['dbus-update-activation-environment',
             *[key + '=' + paths.env[key] for key in names if key in paths.env]], env=paths.env)
    else:
        warn('Optional dbus-update-activation-environment missing; activation environment not imported.')


def pipewire_ready(paths):
    return subprocess.run(['pw-cli', 'info', '0'], env=paths.env,
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                          timeout=3).returncode == 0


def audio(paths, owned):
    if not shutil.which('pipewire'):
        warn('Optional pipewire missing; audio component skipped.')
        return
    need('pw-cli')
    with locked(paths.state / 'audio.lock'):
        # A previous login can leave a live process with an unlinked runtime socket.
        if pipewire_ready(paths):
            print('hypr: Reusing the reachable PipeWire server.')
            return
        if owned.record('pipewire'):
            owned.stop('pipewire')
        # Void's PipeWire drop-ins start WirePlumber and PulseAudio support.
        owned.start('pipewire', ['pipewire'])
        if not pipewire_ready(paths):
            raise DesktopError(f'PipeWire did not accept a connection. See {owned.directory / "pipewire.log"}.')


def effects(paths, owned):
    if any(Path(argv[0]).name == 'easyeffects' for argv in user_commands()):
        print('hypr: EasyEffects already running; leaving it unchanged.')
    elif not shutil.which('easyeffects'):
        warn('Optional easyeffects missing; effects skipped.')
    elif not owned.record('effects'):
        owned.start('effects', ['easyeffects', '--gapplication-service'])


def notifications(paths, owned, refresh=False):
    if owned.record('notifications'):
        if not refresh:
            return
        owned.stop('notifications')
    # Mako owns a per-user bus name, not a per-output one. Never replace an external daemon.
    if any(Path(argv[0]).name in ('mako', 'dunst', 'swaync') for argv in user_commands()):
        warn('Existing unowned notification daemon left unchanged; Hyprland notification styling is not applied.')
        return
    need('mako')
    theme = ensure_theme(paths)
    owned.start('notifications', ['mako', '--config', theme / 'mako.conf'])


def bar(paths, owned, refresh=False):
    if owned.record('bar'):
        if not refresh:
            return
        owned.stop('bar')
    need('waybar')
    theme = ensure_theme(paths)
    owned.start('bar', ['waybar', '--config', paths.root / 'integrations/waybar/config.jsonc',
                        '--style', theme / 'waybar.css'])


def sonnet_paths(root):
    checkout = Path(root)
    if not checkout.is_absolute():
        raise DesktopError('Set sonnet_root to the absolute Sonnet checkout path in config/autostart.lua.')
    binary, shell = checkout / 'target/release/sonnet', checkout / 'shell'
    if not binary.is_file() or not os.access(binary, os.X_OK):
        raise DesktopError(f'Build Sonnet with cargo build --release --bins in {checkout}.')
    if not (shell / 'shell.qml').is_file():
        raise DesktopError(f'Sonnet shell.qml is missing at {shell}.')
    return binary, shell


def sonnet(paths, owned, root):
    binary, shell = sonnet_paths(root)
    need('qs')
    daemon_started = False
    if not owned.record('sonnet-daemon'):
        status = subprocess.run([str(binary), 'status'], env=paths.env,
                                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if status.returncode == 0:
            # A manual instance can be reused only in the compositor it was started for.
            try:
                lock = Path(paths.env['XDG_RUNTIME_DIR']) / 'sonnet.lock'
                daemon = process_snapshot(int(lock.read_text()))
            except (OSError, ValueError, KeyError) as error:
                raise DesktopError('Could not verify the running Sonnet daemon’s session.') from error
            if (daemon['signature'], daemon['display']) != (paths.signature, paths.display):
                raise DesktopError('Sonnet daemon already belongs to another desktop session.')
        else:
            owned.start('sonnet-daemon', [binary, 'daemon'])
            daemon_started = True
    try:
        # Mako may have been D-Bus activated while Sonnet was starting.
        if paths.env.get('DBUS_SESSION_BUS_ADDRESS'):
            try:
                daemon_pid = int((Path(paths.env['XDG_RUNTIME_DIR']) / 'sonnet.lock').read_text())
            except (OSError, ValueError):
                pass
            else:
                handoff(paths, daemon_pid)
        if not owned.record('sonnet-shell'):
            instances = run(['qs', 'list', '--path', shell, '--json'],
                            stdout=subprocess.PIPE, env=paths.env).stdout
            # Quickshell prints an informational message even in JSON mode for an empty list.
            if instances.startswith(b'No running instances') or not json.loads(instances):
                owned.start('sonnet-shell', ['qs', '--no-duplicate', '--path', shell])
    except (DesktopError, OSError, ValueError, subprocess.CalledProcessError):
        if daemon_started:
            owned.stop('sonnet-daemon')
        raise


@contextmanager
def pid_handle(pid):
    fd = os.pidfd_open(pid)
    try:
        yield fd
    finally:
        os.close(fd)


def restart_shell(paths, pid):
    owned = OwnedProcesses(paths)
    inherit_compositor_session(paths)
    shell = Path(__file__).resolve().parents[3] / 'shell'
    need('qs')
    with locked(owned.directory / '.lock'):
        # Wait for the old instance to release its socket before starting the new one.
        with pid_handle(pid) as fd:
            instance = process_snapshot(pid)
            if (instance['signature'], instance['display']) != (paths.signature, paths.display):
                raise DesktopError('The requested QuickShell instance belongs to another compositor.')
            listing = run(['qs', 'list', '--path', shell, '--json'], capture_output=True, env=paths.env)
            if not listing.stdout.lstrip().startswith(b'[') or not any(
                    item['pid'] == pid for item in json.loads(listing.stdout)):
                raise DesktopError('The requested process is not the Sonnet shell.')
            run(['qs', 'kill', '--pid', pid], env=paths.env)
            poller = select.poll()
            poller.register(fd, select.POLLIN)
            if not poller.poll(5000):
                raise DesktopError('QuickShell did not exit after its restart request.')
        owned.start('sonnet-shell', ['qs', '--no-duplicate', '--path', shell])


def stop_sonnet(owned):
    owned.stop('sonnet-shell')
    owned.stop('sonnet-daemon')


def clipboard(paths, owned):
    need('wl-paste', 'cliphist')
    from clipboard import command
    store = [*command(paths), 'store']
    # wl-paste otherwise infers a type from its output log and can miss images.
    for kind in ('text', 'image'):
        name = f'clipboard-{kind}'
        if not owned.record(name):
            owned.start(name, ['wl-paste', '--type', kind, '--watch', *store])
    owned.stop('clipboard')


def refresh(paths, compositor=True, *, config_only=False):
    paths.require_session()
    _, enabled = autostart_settings(paths)
    if compositor:
        need('hyprctl')
        args = ['hyprctl', 'reload']
        if config_only:
            args.append('config-only')
        run(args, env=paths.env)
    owned = OwnedProcesses(paths)
    with locked(owned.directory / '.lock'):
        if owned.record('bar'):
            if 'bar' in enabled:
                bar(paths, owned, refresh=True)
            else:
                owned.stop('bar')
        if owned.record('notifications'):
            if 'notifications' in enabled:
                notifications(paths, owned, refresh=True)
            else:
                owned.stop('notifications')


def retire_conflicts(paths, names):
    """Retire known replaced providers only within the compositor that launched Sonnet."""
    executables = {str(Path(program).resolve()) for name in names if (program := shutil.which(name))}
    if not executables:
        return
    for entry in Path('/proc').iterdir():
        if not entry.name.isdecimal():
            continue
        try:
            if str((entry / 'exe').resolve(strict=True)) not in executables:
                continue
            pid = int(entry.name)
            record = process_snapshot(pid)
            if (record['signature'], record['display']) != (paths.signature, paths.display):
                continue
            with pid_handle(pid) as fd:
                if process_snapshot(pid) == record:
                    signal.pidfd_send_signal(fd, signal.SIGTERM)
        except (OSError, ValueError, ProcessLookupError):
            continue


def start(paths, components):
    paths.require_session()
    sonnet_root, configured = autostart_settings(paths) if not components or 'sonnet' in components else ('', [])
    components = components or configured
    unknown = set(components) - set(COMPONENTS)
    if unknown:
        raise DesktopError('Unknown startup component: ' + ', '.join(sorted(unknown)))
    # Sonnet needs the compositor's session even when started from another shell.
    if 'sonnet' in components:
        inherit_compositor_session(paths)
    paths.env.setdefault('XDG_CURRENT_DESKTOP', 'Hyprland')
    paths.env.setdefault('XDG_SESSION_TYPE', 'wayland')
    owned = OwnedProcesses(paths)
    completed = []
    failures = []
    with locked(owned.directory / '.lock'):
        for name in dict.fromkeys(components):
            try:
                if name == 'environment':
                    environment(paths)
                elif name == 'audio':
                    audio(paths, owned)
                elif name == 'effects':
                    effects(paths, owned)
                elif name == 'notifications':
                    notifications(paths, owned)
                elif name == 'bar':
                    bar(paths, owned)
                elif name == 'sonnet':
                    sonnet(paths, owned, sonnet_root)
                    for legacy in ('bar', 'notifications'):
                        if legacy not in configured and legacy not in components:
                            owned.stop(legacy)
                elif name == 'clipboard':
                    clipboard(paths, owned)
                elif name == 'wallpaper':
                    from wallpaper import restore_background
                    restore_background(paths, owned)
            except (DesktopError, OSError, ValueError, subprocess.SubprocessError) as error:
                failures.append(f'{name} could not start ({error})')
            else:
                completed.append(name)
        atomic_write(owned.directory / 'components.json', json.dumps(completed).encode())
        if paths.env.get('SONNET_DESKTOP_ROOT'):
            if 'wallpaper' in completed:
                retire_conflicts(paths, ('swaybg', 'hyprpaper'))
            if 'sonnet' in completed:
                binary, _ = sonnet_paths(sonnet_root)
                try:
                    status = run([binary, '--json', 'status'], env=paths.env, capture_output=True, timeout=2)
                    if json.loads(status.stdout).get('qml_clients', 0) > 0:
                        retire_conflicts(paths, ('waybar',))
                except (OSError, ValueError, subprocess.SubprocessError):
                    pass
    if failures:
        raise DesktopError('Some desktop components failed to start.\n' + '\n'.join(failures))


def doctor(paths):
    sonnet_root, enabled = autostart_settings(paths)
    required = ('python3', 'lua', 'Hyprland', 'hyprctl', 'rofi',
                'swaylock', 'grim', 'slurp', 'wl-copy', 'wl-paste', 'cliphist')
    if 'wallpaper' in enabled or 'sonnet' in enabled:
        required += ('awww', 'awww-daemon')
    for component, command in (('bar', 'waybar'), ('notifications', 'mako'), ('sonnet', 'qs')):
        if component in enabled:
            required += (command,)
    optional = {
        'wal': 'wallpaper-derived palettes (saved/default wallpaper still restores)',
        'wlogout': 'graphical power grid (Rofi power menu remains available)',
        'pipewire': 'audio daemon', 'pipewire-pulse': 'PulseAudio compatibility',
        'wireplumber': 'audio session policy', 'wpctl': 'volume keys and Sonnet sound controls',
        'playerctl': 'media keys', 'easyeffects': 'audio effects',
        'dbus-update-activation-environment': 'D-Bus activation environment',
        'notify-send': 'action notifications', 'xdg-user-dir': 'Pictures directory lookup',
        'loginctl': 'Void/elogind reboot and poweroff', 'zzz': 'Void suspend backend',
        'swayidle': 'idle policy is NOT configured', 'hypridle': 'idle policy is NOT configured',
        'hyprlock': 'not used; Swaylock supplies manual locking',
        'wl-clip-persist': 'not used; cliphist history is provided instead',
    }
    bad = False
    for command in required:
        found = shutil.which(command)
        print(f'REQUIRED {command}: {found or "MISSING"}')
        bad |= not bool(found)
    for command, feature in optional.items():
        print(f'OPTIONAL {command}: {shutil.which(command) or "MISSING"} — {feature}')
    if 'sonnet' in enabled:
        try:
            binary, shell = sonnet_paths(sonnet_root)
            print(f'SONNET {binary} / {shell}')
        except DesktopError as error:
            warn(str(error))
            bad = True
    print('OPTIONAL ImageMagick palette backend: ' +
          (shutil.which('magick') or shutil.which('convert') or 'MISSING — wal extraction needs a backend'))
    print(f'ROOT {paths.root}\nSTATE {paths.state}\nCACHE {paths.cache}')
    print('IDLE Unattended locking/suspend is not enabled by this configuration.')
    print('POWER loginctl uses the available session backend; no systemctl assumptions or package installs.')
    print('SAFETY Process replacement uses pidfd plus UID/starttime/command/executable/compositor identity.')
    if not hasattr(os, 'pidfd_open') or not hasattr(signal, 'pidfd_send_signal'):
        print('REQUIRED Linux/Python pidfd: MISSING')
        bad = True
    if shutil.which('Hyprland'):
        result = subprocess.run(['Hyprland', '--verify-config', '-c', str(paths.root / 'hyprland.lua')],
                                env=paths.env, capture_output=True, text=True)
        print(f'CONFIG exit={result.returncode}\n{result.stdout}{result.stderr}'.rstrip())
        bad |= result.returncode != 0
    if paths.signature and paths.display and shutil.which('hyprctl'):
        result = subprocess.run(['hyprctl', 'configerrors'], env=paths.env, capture_output=True, text=True)
        print(f'COMPOSITOR {paths.signature} / {paths.display}: exit={result.returncode}')
        if result.stdout.strip():
            print(result.stdout.strip())
            bad = True
        if result.stderr.strip():
            print(result.stderr.strip(), file=sys.stderr)
        bad |= result.returncode != 0
        owned = OwnedProcesses(paths)
        for name in ('sonnet-daemon', 'sonnet-shell', 'bar', 'notifications', 'clipboard-text', 'clipboard-image',
                     'awww-daemon', 'wallpaper', 'effects',
                     'pipewire', 'pipewire-pulse', 'wireplumber'):
            record = owned.record(name)
            print(f'OWNED {name}: {record["pid"] if record else "not owned/running"}')
    else:
        print('COMPOSITOR not selected; export its HYPRLAND_INSTANCE_SIGNATURE and WAYLAND_DISPLAY for live status.')
    if bad:
        raise DesktopError('Doctor found missing required tools, invalid configuration, or compositor errors.')


def main():
    paths = Paths()
    if len(sys.argv) < 2:
        raise DesktopError(USAGE)
    action = sys.argv[1]
    if action == 'start':
        start(paths, sys.argv[2:])
    elif action == 'stop-sonnet' and len(sys.argv) == 2:
        owned = OwnedProcesses(paths)
        with locked(owned.directory / '.lock'):
            stop_sonnet(owned)
    elif action == 'restart-shell' and len(sys.argv) == 3:
        restart_shell(paths, int(sys.argv[2]))
    elif action == 'reload' and len(sys.argv) == 2:
        refresh(paths)
    elif action == 'doctor' and len(sys.argv) == 2:
        doctor(paths)
    elif action == 'health' and sys.argv[2:] in ([], ['--json']):
        from .health import show
        show(paths, Path(__file__).resolve().parents[3], sys.argv[2:] == ['--json'])
    else:
        raise DesktopError(USAGE)
