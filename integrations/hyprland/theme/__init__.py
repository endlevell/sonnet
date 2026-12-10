"""Palette extraction is sandboxed from the user's pywal home and templates."""
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import tempfile

from common import DesktopError, atomic_write, locked, need, run

KEYS = ('background', 'foreground', 'accent', 'inactive', 'urgent')


def validate(palette):
    if set(palette) != set(KEYS) or any(not isinstance(palette[key], str) or
                                       not re.fullmatch(r'#[0-9a-fA-F]{6}', palette[key]) for key in KEYS):
        raise DesktopError('Palette must contain exactly five #rrggbb colors: ' + ', '.join(KEYS))
    return {key: palette[key].lower() for key in KEYS}


def seed_palette(paths):
    need('lua')
    source = b'''local theme = dofile(arg[1])
for _, key in ipairs({'background', 'foreground', 'accent', 'inactive', 'urgent'}) do
  assert(type(theme.palette[key]) == 'string', 'Missing palette color: ' .. key)
  io.write(key, '\\t', theme.palette[key], '\\n')
end
'''
    result = run(['lua', '-', paths.root / 'config/theme.lua'], input=source,
                 stdout=-1, env=paths.env)
    return validate(dict(line.split('\t', 1) for line in result.stdout.decode().splitlines()))


def extract_palette(paths, image):
    need('wal')
    directory = paths.cache / 'pywal'
    home = directory / 'home'
    colors = directory / 'colors'
    home.mkdir(parents=True, exist_ok=True, mode=0o700)
    colors.mkdir(parents=True, exist_ok=True, mode=0o700)
    # pywal 3.3.0 uses HOME/.config, ignoring XDG_CONFIG_HOME. Isolate BOTH.
    environment = dict(paths.env, HOME=str(home), XDG_CONFIG_HOME=str(home / '.config'),
                       XDG_CACHE_HOME=str(directory), PYWAL_CACHE_DIR=str(colors))
    # No -o: never execute global postrun. Disable wallpaper/TTY/terminal/GTK/Xresources changes.
    run(['wal', '-n', '-s', '-t', '-e', '-i', Path(image).resolve()], env=environment)
    raw = json.loads((colors / 'colors.json').read_text())
    if not isinstance(raw, dict) or not isinstance(raw.get('wallpaper'), str):
        raise DesktopError('pywal returned a palette without a wallpaper path.')
    if Path(raw['wallpaper']).resolve() != Path(image).resolve():
        raise DesktopError('pywal returned colors for a different wallpaper.')
    for group, keys in (('special', ('background', 'foreground', 'cursor')),
                        ('colors', (f'color{i}' for i in range(16)))):
        values = raw.get(group)
        if not isinstance(values, dict):
            raise DesktopError(f'pywal palette has no {group} colors.')
        for key in keys:
            value = values.get(key)
            if not isinstance(value, str) or not re.fullmatch(r'#[0-9a-fA-F]{6}', value):
                raise DesktopError(f'pywal returned an invalid {key} color.')
    return raw


def desktop_palette(raw):
    return validate({'background': raw['special']['background'],
                     'foreground': raw['special']['foreground'],
                     'accent': raw['colors']['color4'],
                     'inactive': raw['colors']['color8'],
                     'urgent': raw['colors']['color1']})


def generate_palette(paths, image):
    return desktop_palette(extract_palette(paths, image))

def replace_link(path, target):
    fd, temporary = tempfile.mkstemp(prefix='.link-', dir=path.parent)
    os.close(fd)
    os.unlink(temporary)
    try:
        os.symlink(target, temporary)
        os.replace(temporary, path)
    finally:
        Path(temporary).unlink(missing_ok=True)


def render_theme(paths, palette=None):
    theme = paths.state / 'theme'
    with locked(theme / '.lock'):
        if palette is None:
            current = theme / 'current/palette.json'
            palette = json.loads(current.read_text()) if current.is_file() else seed_palette(paths)
        palette = validate(palette)
        outputs = {'palette.json': json.dumps(palette, indent=2) + '\n',
                   'colors.lua': 'return {\n' + ''.join(f"  {key} = '{palette[key]}',\n" for key in KEYS) + '}\n'}
        for output, source in [('rofi.rasi', 'rofi/theme.rasi'),
                               ('waybar.css', 'waybar/style.css'),
                               ('mako.conf', 'mako/config'),
                               ('swaylock.conf', 'swaylock/config'),
                               ('wlogout.css', 'wlogout/style.css')]:
            text = (paths.root / 'integrations' / source).read_text()
            for key, value in palette.items():
                text = text.replace('@' + key.upper() + '@', value)
                text = text.replace('@' + key.upper() + '_HEX@', value[1:])
            outputs[output] = text
        actions = [('lock', 'Lock', 'l'), ('logout', 'Log out', 'e'),
                   ('suspend', 'Suspend', 's'), ('reboot', 'Reboot', 'r'),
                   ('shutdown', 'Power off', 'p')]
        outputs['wlogout.layout'] = '\n'.join(json.dumps({
            'label': action, 'text': label, 'keybind': key,
            'action': shlex.join(['bash', str(paths.root / 'scripts/session/power-menu'), action])
        }) for action, label, key in actions) + '\n'
        digest = hashlib.sha256(json.dumps(outputs, sort_keys=True).encode()).hexdigest()[:24]
        generation = theme / ('generation-' + digest)
        if not generation.exists():
            temporary = Path(tempfile.mkdtemp(prefix='.generation-', dir=theme))
            try:
                for name, text in outputs.items():
                    atomic_write(temporary / name, text.encode())
                temporary.rename(generation)
            finally:
                if temporary.exists():
                    for child in temporary.iterdir():
                        child.unlink()
                    temporary.rmdir()
        replace_link(theme / 'current', generation.name)
        replace_link(theme / 'colors.lua', 'current/colors.lua')
        return generation


def ensure_theme(paths):
    return render_theme(paths)
