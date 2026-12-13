"""Publish pywal colors through the desktop's existing app theme interfaces."""

import json
import os
from pathlib import Path
import re
import shutil
import signal
import stat
import subprocess
import sys

from common import DesktopError, OwnedProcesses, atomic_write, locked, signal_session_programs

THEME_NAMES = ('SonnetWal-A', 'SonnetWal-B')
GTK4_BASE = '@import url("resource:///org/gtk/libgtk/theme/Default/Default-dark.css");\n'
TEMPLATES = Path(__file__).with_name('templates')


def config_home(paths):
    home = Path(paths.env.get('HOME') or Path.home())
    return Path(paths.env.get('XDG_CONFIG_HOME') or home / '.config')


def detected_apps(paths):
    config = config_home(paths)
    vesktop = vesktop_config(paths)
    return ['Kitty', *(label for label, folders in (
        ('GTK', (config / 'gtk-3.0', config / 'gtk-4.0')),
        ('Qt', (config / 'qt5ct', config / 'qt6ct')),
        ('Helium via GTK', (config / 'net.imput.helium', config / 'helium')),
        ('Vesktop', (vesktop,)), ('Foot', (config / 'foot',)), ('tmux', (config / 'tmux',)),
    ) if any(folder.is_dir() for folder in folders))]


def vesktop_config(paths):
    location = paths.env.get('VENCORD_USER_DATA_DIR')
    return Path(location) if location else config_home(paths) / 'vesktop'


def managed_preferences(paths):
    config = config_home(paths)
    apps = detected_apps(paths)
    files = [(config / 'kitty/kitty.conf').resolve()]
    if 'GTK' in apps or 'Helium via GTK' in apps:
        for version in (3, 4):
            folder = config / f'gtk-{version}.0'
            if folder.is_dir() or 'Helium via GTK' in apps:
                files.append((folder / 'settings.ini').resolve())
        files.append((config / 'gtk-4.0').resolve() / 'gtk.css')
    for version in (5, 6):
        folder = config / f'qt{version}ct'
        if folder.is_dir():
            files.append((folder / f'qt{version}ct.conf').resolve())
    if 'Vesktop' in apps:
        files.append((vesktop_config(paths) / 'settings/settings.json').resolve())
    for app, filename in (('Foot', 'foot/foot.ini'), ('tmux', 'tmux/tmux.conf')):
        if app in apps:
            files.append((config / filename).resolve())
    return list(dict.fromkeys(files))


def backup(path):
    if path.is_file():
        original = path.with_name(path.name + '.before-sonnet')
        if not os.path.lexists(original):
            shutil.copy2(path, original)


def include(path, line, *, first=False, equivalent=None):
    path = path.resolve()
    text = path.read_text() if path.is_file() else ''
    if any(entry.strip() == line or (equivalent and equivalent(entry.strip())) for entry in text.splitlines()):
        return
    backup(path)
    save(path, line + '\n' + text if first else (text.rstrip() + '\n' if text.strip() else '') + line + '\n')


def install_app_themes(paths, *, kitty_only=False):
    import pywal

    home = Path(paths.env.get('HOME') or Path.home())
    source = Path(paths.env.get('PYWAL_CACHE_DIR') or home / '.cache/wal') / 'colors.json'
    try:
        palette = json.loads(source.read_text())
        colors = [palette['special'][key] for key in ('background', 'foreground', 'cursor')]
        colors += [palette['colors'][f'color{i}'] for i in range(16)]
        if not all(re.fullmatch(r'#[a-fA-F0-9]{6}', color) for color in colors):
            raise ValueError('invalid pywal color')
    except (OSError, ValueError, KeyError, TypeError):
        palette = json.loads((Path(pywal.__file__).parent / 'colorschemes/dark/3024.json').read_text())
    palette.setdefault('wallpaper', '')
    palette.setdefault('alpha', '100')
    theme = AppTheme(paths, palette, managed=True, configure=True)
    if kitty_only:
        theme.kitty()
    else:
        return theme.apply()


def save(path, text):
    if path.is_file() and path.read_text() == text:
        return False
    atomic_write(path, text.encode())
    return True


def settings(path, section, values):
    """Change only the managed keys and keep the user's other settings intact."""
    lines = path.read_text().splitlines() if path.is_file() else []
    start = next((i for i, line in enumerate(lines) if line.strip() == f'[{section}]'), None)
    if start is None:
        if lines:
            lines.append('')
        lines.append(f'[{section}]')
        start = len(lines) - 1
    end = next((i for i in range(start + 1, len(lines)) if lines[i].lstrip().startswith('[')),
               len(lines))
    remaining = dict(values)
    for i in range(start + 1, end):
        key, sep, _ = lines[i].partition('=')
        key = key.strip()
        if sep and key in values:
            lines[i] = f'{key}={values[key]}'
            remaining.pop(key, None)
    lines[end:end] = [f'{key}={value}' for key, value in remaining.items()]
    return save(path, '\n'.join(lines) + '\n')


def current_setting(path, key):
    if path.is_file():
        for line in path.read_text().splitlines():
            name, sep, value = line.partition('=')
            if sep and name.strip() == key:
                return value.strip().strip('"')
    return ''


def blend(first, second, fraction):
    return '#' + ''.join(
        f'{round(int(first[i:i + 2], 16) * (1 - fraction) + int(second[i:i + 2], 16) * fraction):02x}'
        for i in (1, 3, 5)
    )


def luminance(color):
    channels = [int(color[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    linear = [value / 12.92 if value <= .04045 else ((value + .055) / 1.055) ** 2.4
              for value in channels]
    return sum(value * weight for value, weight in zip(linear, (.2126, .7152, .0722)))


def contrast(first, second):
    high, low = sorted((luminance(first), luminance(second)), reverse=True)
    return (high + .05) / (low + .05)


def readable(color, bg, fg):
    destination = max((fg, '#ffffff', '#000000'), key=lambda value: contrast(value, bg))
    for step in range(21):
        candidate = blend(color, destination, step / 20)
        if contrast(candidate, bg) >= 4.5:
            return candidate
    return destination


class AppTheme:
    def __init__(self, paths, palette, *, managed=False, configure=False):
        from pywal.export import flatten_colors

        self.paths = paths
        self.palette = palette
        home = Path(paths.env.get('HOME') or Path.home())
        self.config = config_home(paths)
        self.data = Path(paths.env.get('XDG_DATA_HOME') or home / '.local/share')
        self.templates = home / '.config/wal/templates'
        # GTK templates and Foot use pywal's real format syntax, including {color.strip}.
        self.format_colors = flatten_colors(palette)
        self.colors = {**palette['special'], **palette['colors']}
        self.managed = managed
        self.configure = configure
        self.apps = detected_apps(paths) if managed else None

    def template(self, name, fallback=None):
        local = self.templates / name
        source = local if local.is_file() or not self.managed else TEMPLATES / (fallback or name)
        return source.read_text().format_map(self.format_colors)

    def apply(self):
        failures = []
        for name, update in (('GTK', self.gtk), ('Qt', self.qt), ('Vesktop', self.vesktop),
                             ('Foot', self.foot), ('tmux', self.tmux), ('Kitty', self.kitty)):
            if self.managed and name not in self.apps and (name != 'GTK' or 'Helium via GTK' not in self.apps):
                continue
            if not self.managed and name == 'Kitty' and not (self.config / 'kitty/sonnet-colors.conf').is_file():
                continue
            try:
                update()
            except (DesktopError, OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
                message = f'{name}: {error}'
                print(f'hypr: Could not refresh {message}', file=sys.stderr)
                failures.append(name)
        return failures

    def gtk(self):
        gtk3, gtk4 = (self.config / f'gtk-{version}.0/settings.ini' for version in (3, 4))
        current = current_setting(gtk3, 'gtk-theme-name')
        styles = {
            version: self.template(f'colors-gtk{version}.css')
            for version in (3, 4)
        }
        styles[4] = GTK4_BASE + styles[4]
        active = current if current in THEME_NAMES else THEME_NAMES[-1]
        theme = self.data / 'themes' / active
        if any(not (target := theme / f'gtk-{version}.0/gtk.css').is_file()
               or target.read_text() != style for version, style in styles.items()):
            active = THEME_NAMES[1] if active == THEME_NAMES[0] else THEME_NAMES[0]
            theme = self.data / 'themes' / active
        for version, style in styles.items():
            for filename in ('gtk.css', 'gtk-dark.css'):
                save(theme / f'gtk-{version}.0' / filename, style)

        # A generated Mono symlink in GTK4's user-CSS slot masks live named themes.
        # Save that exact legacy link for rollback and preserve ordinary user CSS.
        override = gtk4.with_name('gtk.css')
        override_backup = gtk4.with_name('gtk.css.before-sonnet')
        legacy = {self.data / 'themes' / f'MonoWal-{letter}/gtk-4.0/gtk.css' for letter in ('A', 'B')}
        if override.is_symlink() and override.resolve() in legacy and not os.path.lexists(override_backup):
            override.rename(override_backup)

        for path in (gtk3, gtk4):
            if self.managed:
                if not path.parent.is_dir() and 'Helium via GTK' not in self.apps:
                    continue
                path = path.resolve()
                if self.configure:
                    backup(path)
            settings(path, 'Settings', {'gtk-theme-name': active})
        if self.configure:
            return
        if shutil.which('gsettings') and self.paths.env.get('DBUS_SESSION_BUS_ADDRESS'):
            self.command('gsettings', 'set', 'org.gnome.desktop.interface', 'gtk-theme', active)
        if shutil.which('xsettingsd') and self.paths.env.get('DISPLAY'):
            self.xsettings(active)

    def xsettings(self, theme):
        config = self.config / 'xsettingsd/xsettingsd.conf'
        text = config.read_text() if config.is_file() else ''
        entry = f'Net/ThemeName "{theme}"'
        text, count = re.subn(r'^Net/ThemeName\s+[^\n]*', entry, text, flags=re.MULTILINE)
        if not count:
            text = text.rstrip('\n') + '\n' + entry + '\n' if text else entry + '\n'
        changed = save(config, text)
        owned = OwnedProcesses(self.paths)
        with locked(owned.directory / '.lock'):
            record = owned.record('xsettingsd')
            if record is None:
                owned.start('xsettingsd', ['xsettingsd', '--config', config])
            elif changed:
                try:
                    fd = os.pidfd_open(record['pid'])
                    try:
                        if owned.record('xsettingsd') == record:
                            signal.pidfd_send_signal(fd, signal.SIGHUP)
                    finally:
                        os.close(fd)
                except ProcessLookupError:
                    pass

    def qt(self):
        c = self.colors
        bg, fg = c['background'], c['foreground']
        surface, edge, dim = blend(bg, fg, .06), blend(bg, fg, .2), blend(bg, fg, .5)
        # QPalette roles 0–20 are shared. Qt 6 appends Accent.
        active = [fg, surface, blend(bg, fg, .3), edge, bg, edge, fg, fg, fg, bg, bg, bg,
                  c['color4'], bg, c['color6'], c['color5'], surface, bg, bg, fg, dim]
        disabled = active.copy()
        for index in (0, 6, 7, 8, 19, 20):
            disabled[index] = dim
        for version in (5, 6):
            folder = self.config / f'qt{version}ct'
            if self.managed and not folder.is_dir():
                continue
            config = (folder / f'qt{version}ct.conf').resolve()
            if self.configure:
                backup(config)
            def row(group, colors):
                return f'{group}_colors=' + ', '.join(colors + ([c['color4']] if version == 6 else [])) + '\n'
            palette = ('[ColorScheme]\n' + row('active', active) + row('inactive', active)
                       + row('disabled', disabled))
            schemes = tuple(folder / 'colors' / f'{name}.conf' for name in THEME_NAMES)
            current = Path(current_setting(config, 'color_scheme_path'))
            scheme = current if current in schemes else schemes[0]
            # Select a different file when the palette changes so an open Qt app
            # sees both a config change and a different scheme path.
            if scheme == current and (not scheme.is_file() or scheme.read_text() != palette):
                scheme = schemes[1] if scheme == schemes[0] else schemes[0]
            save(scheme, palette)
            settings(config, 'Appearance', {'color_scheme_path': str(scheme), 'custom_palette': 'true'})

    def vesktop(self):
        folder = vesktop_config(self.paths)
        base = folder / 'system24.base.css'
        if not base.is_file() and not self.managed:
            return
        c = self.colors
        bg, fg = c['background'], c['foreground']
        def visible(color):
            return readable(color, bg, fg)
        variables = {
            'colors': 'on', 'text-0': bg, 'text-1': visible(fg),
            'text-2': visible(blend(bg, fg, .94)), 'text-3': visible(blend(bg, fg, .86)),
            'text-4': visible(blend(bg, fg, .72)), 'text-5': visible(blend(bg, fg, .62)),
            'bg-1': blend(bg, fg, .12), 'bg-2': blend(bg, fg, .075),
            'bg-3': blend(bg, fg, .04), 'bg-4': bg, 'bg-floating': blend(bg, fg, .075),
            'hover': f'color-mix(in srgb, {fg} 7%, transparent)',
            'active': f'color-mix(in srgb, {c["color4"]} 16%, transparent)',
            'active-2': f'color-mix(in srgb, {c["color4"]} 24%, transparent)',
            'message-hover': 'var(--hover)', 'border-light': blend(bg, fg, .12),
            'border': blend(bg, c['color4'], .38), 'border-hover': visible(c['color4']),
            'button-border': blend(bg, fg, .20),
        }
        for family, index in (('red', 1), ('green', 2), ('yellow', 3), ('blue', 4), ('purple', 5)):
            color = c[f'color{index}']
            tones = [blend(color, fg, .22), blend(color, fg, .10), color,
                     blend(color, bg, .10), blend(color, bg, .20)]
            variables.update({f'{family}-{i}': visible(tone) for i, tone in enumerate(tones, 1)})
        variables.update({f'accent-{i}': f'var(--blue-{i})' for i in range(1, 6)})
        variables.update({
            'accent-new': 'var(--red-2)', 'online': 'var(--green-2)', 'dnd': 'var(--red-2)',
            'idle': 'var(--yellow-2)', 'streaming': 'var(--purple-2)', 'offline': 'var(--text-4)',
            'mention': 'linear-gradient(to right, color-mix(in srgb, var(--accent-2) 12%, transparent) 40%, transparent)',
            'mention-hover': 'linear-gradient(to right, color-mix(in srgb, var(--accent-2) 18%, transparent) 40%, transparent)',
            'reply': 'linear-gradient(to right, color-mix(in srgb, var(--text-3) 8%, transparent) 40%, transparent)',
            'reply-hover': 'linear-gradient(to right, color-mix(in srgb, var(--text-3) 12%, transparent) 40%, transparent)',
        })
        name = 'system24.theme.css' if base.is_file() else 'sonnet.theme.css'
        css = base.read_text() if base.is_file() else '/** @name Sonnet */\n'
        if not base.is_file():
            variables = {
                'background-primary': bg, 'background-secondary': blend(bg, fg, .05),
                'background-tertiary': blend(bg, fg, .09), 'background-floating': blend(bg, fg, .12),
                'background-base-lowest': bg, 'background-base-lower': blend(bg, fg, .05),
                'background-base-low': blend(bg, fg, .09), 'text-normal': visible(fg),
                'text-muted': visible(blend(bg, fg, .62)), 'brand-500': visible(c['color4']),
            }
        css += '\n:root, .theme-dark, .theme-light {\n'
        css += ''.join(f'    --{key}: {value};\n' for key, value in variables.items()) + '}\n'
        target = folder / 'themes' / name
        if self.configure:
            backup(target)
        save(target, css)
        if self.configure:
            config = (folder / 'settings/settings.json').resolve()
            data = json.loads(config.read_text()) if config.is_file() else {}
            if not isinstance(data, dict):
                raise ValueError('Vesktop settings must be a JSON object.')
            themes = data.setdefault('enabledThemes', [])
            if not isinstance(themes, list):
                raise ValueError('Vesktop enabledThemes must be a list.')
            if name not in themes:
                themes.append(name)
                backup(config)
                save(config, json.dumps(data, indent=2) + '\n')

    def foot(self):
        from pywal.sequences import create_sequences

        folder = self.config / 'foot'
        target = folder / 'colors.ini'
        if self.configure:
            backup(target)
        save(target, self.template('colors-foot.ini'))
        if self.configure:
            include(folder / 'foot.ini', f'include={target}', first=True,
                    equivalent=lambda entry: entry.partition('=')[0].strip() == 'include'
                    and entry.partition('=')[2].strip().endswith('/foot/colors.ini'))
            return
        # Send OSC output to the slave sides of this session's real Foot PTYs.
        signature = f'HYPRLAND_INSTANCE_SIGNATURE={self.paths.signature}'.encode()
        sequences = create_sequences(self.palette).encode()
        for proc in Path('/proc').iterdir():
            if not proc.name.isdecimal():
                continue
            try:
                if proc.stat().st_uid != os.getuid() or Path(os.readlink(proc / 'exe')).name != 'foot':
                    continue
                if signature not in (proc / 'environ').read_bytes().split(b'\0'):
                    continue
                for info in (proc / 'fdinfo').iterdir():
                    try:
                        text = info.read_text()
                        match = re.search(r'^tty-index:\s+(\d+)$', text, re.MULTILINE)
                        if match:
                            self.write_terminal(Path('/dev/pts') / match[1], sequences)
                    except OSError:
                        # A pane can close while its FD is being inspected.
                        continue
            except OSError:
                continue

    @staticmethod
    def write_terminal(tty, data):
        fd = os.open(tty, os.O_WRONLY | os.O_NONBLOCK | os.O_NOCTTY | os.O_NOFOLLOW)
        try:
            info = os.fstat(fd)
            if info.st_uid == os.getuid() and stat.S_ISCHR(info.st_mode):
                os.write(fd, data)
        finally:
            os.close(fd)

    def tmux(self):
        template = self.config / 'tmux/theme.template.conf'
        if not template.is_file() and not self.managed:
            return
        palette = dict(self.colors)
        bg, fg = palette['background'], palette['foreground']
        candidates = (bg, fg, '#000000', '#ffffff')
        for index in range(1, 7):
            color = palette[f'color{index}']
            palette[f'on{index}'] = max(candidates, key=lambda text: contrast(text, color))
        palette.update(surface=blend(bg, fg, .09), muted=blend(bg, fg, .65),
                       line=blend(bg, fg, .22), selection=blend(bg, palette['color4'], .25))
        config = self.config / 'tmux/theme.conf'
        source = template if template.is_file() else TEMPLATES / 'tmux.conf'
        if self.configure:
            backup(config)
        save(config, source.read_text().format_map(palette))
        if self.configure:
            escaped = str(config).replace('\\', '\\\\').replace('"', '\\"').replace('$', '\\$')
            include(config.with_name('tmux.conf'), f'source-file "{escaped}"',
                    equivalent=lambda entry: entry.startswith('source-file ') and entry.rstrip('"').endswith('/tmux/theme.conf'))
            return
        if not shutil.which('tmux'):
            return
        sockets = set()
        for root in {Path('/tmp'), Path(self.paths.env.get('TMUX_TMPDIR', '/tmp'))}:
            directory = root / f'tmux-{os.getuid()}'
            if directory.is_dir():
                sockets.update(directory.iterdir())
        for socket in sockets:
            try:
                info = socket.lstat()
                if info.st_uid == os.getuid() and stat.S_ISSOCK(info.st_mode):
                    self.command('tmux', '-N', '-S', socket, 'source-file', config)
            except (FileNotFoundError, subprocess.CalledProcessError):
                # The server may have stopped after enumeration.
                continue

    def kitty(self):
        folder = self.config / 'kitty'
        colors = self.colors
        background, foreground = colors['background'], colors['foreground']
        accent = readable(colors['color4'], background, foreground)
        palette = {
            'background': background, 'foreground': foreground, 'cursor': colors['cursor'],
            'cursor_text_color': background, 'cursor_trail_color': accent,
            'selection_background': foreground, 'selection_foreground': background,
            'active_tab_background': accent,
            'active_tab_foreground': readable(background, accent, foreground),
            'inactive_tab_background': blend(background, foreground, .08),
            'inactive_tab_foreground': foreground, 'tab_bar_background': background,
            'active_border_color': accent, 'inactive_border_color': blend(background, foreground, .18),
            'visual_bell_color': blend(background, accent, .25), 'url_color': colors['color6'],
        }
        palette.update((f'color{i}', colors[f'color{i}']) for i in range(16))
        target = folder / 'sonnet-colors.conf'
        if self.configure:
            backup(target)
            backup(folder / 'sonnet.conf')
        changed = save(target, ''.join(f'{key} {value}\n' for key, value in palette.items()))
        if self.configure:
            style = (TEMPLATES / 'kitty.conf').read_text()
            save(folder / 'sonnet.conf', style + '\ninclude sonnet-colors.conf\n')
            include(folder / 'kitty.conf', 'include sonnet.conf')
        elif changed and self.paths.signature and self.paths.display:
            signal_session_programs(self.paths, ('kitty',), signal.SIGUSR1)

    def command(self, *argv):
        subprocess.run(argv, env=self.paths.env, check=True, timeout=4,
                       stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL)
