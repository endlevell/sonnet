"""Install Sonnet into the current user's normal Hyprland configuration."""
from base64 import b64decode, b64encode
import hashlib
import json
import os
import re
import shlex
import stat
import subprocess
import sys
import tempfile
from pathlib import Path

from common import DesktopError, Paths, atomic_write, locked, need, run
from theme.applications import config_home, detected_apps, install_app_themes, managed_preferences

from . import cursor

CHECKOUT = Path(__file__).resolve().parents[3]
INTEGRATION = CHECKOUT / 'integrations/hyprland'
BINARY = CHECKOUT / 'target/release/sonnet'
GENERATED = 'config/sonnet-generated.lua'
FILES = ('hyprland.lua', 'xdph.conf', GENERATED)
HEADER = '-- Installed by Sonnet desktop setup.\n'
POLKIT_AGENTS = (
    '/usr/libexec/polkit-gnome-authentication-agent-1',
    '/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1',
)


def lua(value):
    # Lua and JSON share these escapes once control characters are rejected.
    if any(ord(char) < 32 for char in value):
        raise DesktopError('Installation paths must not contain control characters.')
    return json.dumps(value, ensure_ascii=False)


def profile(paths):
    desktop = INTEGRATION / 'desktop'
    config = config_home(paths)
    qt_platform = next((f'hl.env("QT_QPA_PLATFORMTHEME", "qt{version}ct")' for version in (6, 5)
                        if (config / f'qt{version}ct').is_dir()), '')
    tools = CHECKOUT / '.sonnet-tools/bin'
    tools_path = (f'hl.env("PATH", {lua(str(tools) + ":")} .. (os.getenv("PATH") or "/usr/bin"))'
                  if tools.is_dir() else '')
    polkit_agent = next((path for path in POLKIT_AGENTS if Path(path).is_file()), '')
    source = HEADER + '\n'.join((
        f'local root = {lua(str(paths.root))}',
        'package.path = root .. "/?.lua;" .. package.path',
        'hl.env("HYPR_CONFIG_ROOT", root)',
        f'hl.env("SONNET_DESKTOP_ROOT", {lua(str(CHECKOUT))})',
        'hl.env("TERMINAL", "kitty")',
        qt_platform,
        tools_path,
        f'hl.env("XCURSOR_THEME", {lua(cursor.THEME)})',
        f'hl.env("XCURSOR_SIZE", {lua(str(cursor.SIZE))})',
        f'local sonnet_desktop = {lua(shlex.quote(str(desktop)))}',
        f'sonnet_cli = {lua(shlex.quote(str(BINARY)))}',
        (INTEGRATION / 'setup/profile.lua').read_text().replace(
            '    hl.exec_cmd("/usr/libexec/polkit-gnome-authentication-agent-1")\n',
            f'    hl.exec_cmd({lua(polkit_agent)})\n' if polkit_agent else '',
        ),
        'require("config.sonnet-generated")\n',
    ))
    picker = str(INTEGRATION / 'sonnet-xdph-picker')
    if any(char in picker for char in '#{}\r\n'):
        raise DesktopError('Move the checkout to a path compatible with xdph.conf.')
    portal = paths.root / 'xdph.conf'
    previous = portal.read_text() if portal.exists() else ''
    previous = re.sub(r'^[ \t]*(?:screencopy:)?custom_picker_binary[ \t]*=[^\n]*\n?', '', previous, flags=re.M)
    bindings = (CHECKOUT / 'crates/sonnetd/src/config/settings/shortcut.lua').read_text()
    return {
        'hyprland.lua': source,
        'xdph.conf': previous.rstrip() + f'\n\n# Installed by Sonnet desktop setup.\nscreencopy {{\n    custom_picker_binary = {picker}\n}}\n',
        GENERATED: '-- Managed by Sonnet Settings.\n-- settings: {}\n' + bindings,
    }


def preview(paths, files):
    print('Sonnet takes over at the next login. Existing autostart and shortcuts are replaced.')
    for name in FILES:
        path = paths.root / name
        print(('Back up and replace' if path.exists() or path.is_symlink() else 'Create'), path)
    link = cli_path(paths)
    print(('Keep existing' if link.exists() or link.is_symlink() else 'Link'), link)
    theme = cursor.location(paths)
    print(('Reuse' if cursor.ready(theme) else 'Install'), f'{cursor.THEME} cursor ({cursor.SIZE} px) at', theme)
    print('Wallpaper palette integrations:', ', '.join(detected_apps(paths)))
    for path in managed_preferences(paths):
        print('May update app preferences:', path)
    if paths.signature:
        from session.health import probe
        result = probe(paths, 'hyprctl', '-j', 'binds')
        if result and not result.returncode:
            keys = set(re.findall(r'"(SUPER \+ (?:SHIFT \+ )?[\w]+)"', files['hyprland.lua'] + files[GENERATED]))
            try:
                existing = {
                    ('SUPER + SHIFT + ' if bind.get('modmask') == 65 else 'SUPER + ') + bind.get('key', '').upper()
                    for bind in json.loads(result.stdout) if bind.get('modmask') in (64, 65)
                }
            except (ValueError, TypeError, AttributeError):
                existing = set()
            replaced = sorted({key.upper() for key in keys} & existing)
            if replaced:
                print('Existing bindings reassigned to Sonnet:', ', '.join(replaced))
    print('Sonnet will own the launcher, dock, lock, notifications, wallpaper and screen-share picker.\n'
          'The previous compositor configuration remains in the setup backup. Monitor layout defaults to auto.')


def snapshot(path):
    if path.is_symlink():
        return {'link': str(path.readlink())}
    try:
        mode = path.stat().st_mode
    except FileNotFoundError:
        return None
    if not stat.S_ISREG(mode):
        raise DesktopError(f'Expected a regular file or symlink at {path}.')
    return {'bytes': b64encode(path.read_bytes()).decode('ascii'), 'mode': stat.S_IMODE(mode)}


def cli_path(paths):
    return Path(paths.env.get('HOME', str(Path.home()))) / '.local/bin/sonnet'


def restore(path, saved):
    if saved is None:
        path.unlink(missing_ok=True)
    elif 'link' in saved:
        with tempfile.TemporaryDirectory(dir=path.parent) as temporary:
            link = Path(temporary) / 'restore'
            link.symlink_to(saved['link'])
            link.replace(path)
    else:
        atomic_write(path, b64decode(saved['bytes']))
        path.chmod(saved['mode'])


def verify(paths, files):
    with tempfile.TemporaryDirectory(prefix='sonnet-verify-') as temporary:
        base = Path(temporary)
        # Resolve the staged generated module in the compositor's Lua verifier.
        source = files['hyprland.lua'].replace(f'local root = {lua(str(paths.root))}', f'local root = {lua(str(base))}', 1)
        atomic_write(base / 'hyprland.lua', source.encode())
        atomic_write(base / GENERATED, files[GENERATED].encode())
        env = paths.env.copy()
        if not env.get('XDG_RUNTIME_DIR'):
            runtime = base / 'runtime'
            runtime.mkdir(mode=0o700)
            env['XDG_RUNTIME_DIR'] = str(runtime)
        try:
            result = subprocess.run(['Hyprland', '--verify-config', '-c', str(base / 'hyprland.lua')],
                                    env=env, capture_output=True, text=True, timeout=15)
        except subprocess.TimeoutExpired as error:
            raise DesktopError('Hyprland config verification timed out.') from error
        if result.returncode:
            raise DesktopError('Hyprland rejected the staged config.\n' + result.stdout.strip() + '\n' + result.stderr.strip())


def activate_live(paths):
    """Reload and start the new profile when setup runs inside Hyprland."""
    if not (paths.signature and paths.display):
        return
    environment = paths.env.copy()
    environment['HYPR_CONFIG_ROOT'] = str(paths.root)
    environment['SONNET_DESKTOP_ROOT'] = str(CHECKOUT)
    try:
        run(['hyprctl', 'reload', 'config-only'], env=environment)
        run([str(INTEGRATION / 'desktop'), 'session', 'start'], env=environment)
    except (OSError, subprocess.CalledProcessError) as error:
        raise DesktopError(f'Could not activate Sonnet in the current Hyprland session: {error}') from error


def install(paths, journal):
    if journal.exists():
        raise DesktopError('Sonnet is already installed or setup was interrupted. Run setup undo before reinstalling.')
    need('Hyprland', 'hyprctl', 'qs', 'gio', 'gdbus', 'awww', 'awww-daemon', 'wal',
         'wl-paste', 'wl-copy', 'cliphist', 'grim', 'slurp', 'kitty')
    if not BINARY.is_file() or not os.access(BINARY, os.X_OK):
        raise DesktopError('Build Sonnet with cargo build --release --bins first.')
    files = profile(paths)
    verify(paths, files)
    previous = {name: snapshot(paths.root / name) for name in FILES}
    cursor.install(paths)
    deployed = {name: {'bytes': b64encode(value.encode()).decode('ascii'), 'mode': 0o600}
                for name, value in files.items()}
    link = cli_path(paths)
    manifest = {'previous': previous, 'deployed': deployed, 'app_previous': {
        str(path): snapshot(path) for path in managed_preferences(paths)
    }}
    if not link.exists() and not link.is_symlink():
        manifest['cli_link'] = str(BINARY)
    atomic_write(journal, json.dumps(manifest).encode())
    try:
        for name in (GENERATED, 'xdph.conf', 'hyprland.lua'):
            restore(paths.root / name, deployed[name])
        if 'cli_link' in manifest:
            link.parent.mkdir(parents=True, exist_ok=True)
            link.symlink_to(BINARY)
        failures = install_app_themes(paths)
        manifest['app_deployed'] = {
            name: snapshot(Path(name)) for name in manifest['app_previous']
        }
        atomic_write(journal, json.dumps(manifest).encode())
        activate_live(paths)
    except (OSError, DesktopError, ImportError, ValueError, KeyError) as error:
        try:
            undo(paths, journal, reload_live=False)
            if paths.signature and paths.display:
                run(['hyprctl', 'reload', 'config-only'], env=paths.env)
        except (OSError, subprocess.CalledProcessError, DesktopError) as rollback_error:
            raise DesktopError(f'Setup failed and rollback could not be reloaded: {rollback_error}') from error
        raise
    if 'cli_link' in manifest:
        print('Linked the Sonnet CLI at', link)
        if str(link.parent) not in paths.env.get('PATH', '').split(os.pathsep):
            print('Add ~/.local/bin to PATH to run sonnet by name.')
    else:
        print('Kept the existing CLI entry at', link)
    if failures:
        print('Some app palettes could not be installed:', ', '.join(failures), file=sys.stderr)
    print(('Sonnet is active in the current Hyprland session. Restarting Hyprland is not required.'
           if paths.signature and paths.display else
           'Sonnet is configured for the next Hyprland login.') + f' Backup: {journal}')


def undo(paths, journal, *, reload_live=True):
    if not journal.is_file():
        raise DesktopError('No Sonnet install to undo for this Hyprland configuration.')
    manifest = json.loads(journal.read_bytes())
    edits = {}
    for name in FILES:
        current = snapshot(paths.root / name)
        if current not in (manifest['previous'][name], manifest['deployed'][name]):
            edits[name] = current
    app_previous = manifest.get('app_previous', {})
    app_deployed = manifest.get('app_deployed', {})
    for name, previous in app_previous.items():
        current = snapshot(Path(name))
        if current != previous and (name not in app_deployed or current != app_deployed[name]):
            edits[name] = current
    if edits:
        with tempfile.NamedTemporaryFile(prefix='uninstall-edits-', suffix='.json', dir=journal.parent, delete=False) as saved:
            saved.write(json.dumps(edits).encode())
        print('Saved post-install edits:', saved.name)
    for name in FILES:
        restore(paths.root / name, manifest['previous'][name])
    for name, previous in app_previous.items():
        if snapshot(Path(name)) != previous:
            restore(Path(name), previous)
    link = cli_path(paths)
    if link.is_symlink() and str(link.readlink()) == manifest.get('cli_link'):
        link.unlink()
    journal.unlink()
    if reload_live and paths.signature and paths.display:
        run(['hyprctl', 'reload', 'config-only'], env=paths.env)
        print('Restored the previous Hyprland configuration in the current session.')
    else:
        print('Restored the previous Hyprland configuration for the next login.')


def main():
    paths = Paths()
    home = Path(paths.env.get('HOME', str(Path.home())))
    xdg_root = (Path(paths.env.get('XDG_CONFIG_HOME') or home / '.config') / 'hypr').resolve()
    if paths.root != xdg_root:
        raise DesktopError('XDPH only reads xdph.conf in the XDG Hyprland directory. Set XDG_CONFIG_HOME to select the desktop config.')
    command = sys.argv[1:]
    if command == ['preview']:
        preview(paths, profile(paths))
        return
    if command not in (['install'], ['undo']):
        raise DesktopError('Usage: desktop setup preview|install|undo')
    if not (paths.root / GENERATED).parent.resolve().is_relative_to(paths.root):
        raise DesktopError('The config directory resolves outside the selected Hyprland configuration.')
    # The backup belongs to this config root even when more than one root is used.
    key = hashlib.sha256(str(paths.root).encode()).hexdigest()[:24]
    journal = paths.state / 'sonnet-setup' / key / 'backup.json'
    with locked(journal.with_name('.lock')):
        (install if command == ['install'] else undo)(paths, journal)
