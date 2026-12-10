import os
from pathlib import Path
import random
import subprocess
import sys

from common import (DesktopError, OwnedProcesses, Paths, atomic_write,
                    locked, menu, need, run)
from theme import desktop_palette, extract_palette, render_theme


TRANSITIONS = ('wipe', 'center', 'left', 'top', 'right', 'bottom', 'grow', 'outer')


def saved_image(paths):
    saved = paths.state / 'wallpaper'
    if saved.is_file():
        image = Path(os.fsdecode(saved.read_bytes()).removesuffix('\n'))
        if image.is_file():
            return image.resolve()
        print(f'hypr: Saved wallpaper is missing ({image}); restoring the owned default.', file=sys.stderr)
    image = paths.root / 'assets/wallpapers/default.png'
    if not image.is_file():
        if paths.env.get('SONNET_DESKTOP_ROOT'):
            return None
        raise DesktopError(f'Default wallpaper missing: {image}')
    return image


def transition_args(animate):
    if not animate:
        return ['--transition-type', 'none']
    kind = random.choice(TRANSITIONS)
    args = ['--transition-type', kind, '--transition-fps', '60', '--transition-duration', '1.6']
    if kind == 'wipe':
        args += ['--transition-angle', str(random.randrange(360))]
    elif kind in ('grow', 'outer'):
        x, y = random.uniform(0.1, 0.9), random.uniform(0.1, 0.9)
        args += ['--transition-pos', f'{x:.3f},{y:.3f}']
    return args


def background(paths, owned, image, *, animate=False):
    need('awww', 'awww-daemon')
    if image is not None and not image.is_file():
        raise DesktopError(f'Wallpaper missing: {image}')
    started = False
    try:
        query = subprocess.run(['awww', 'query'], env=paths.env, capture_output=True, timeout=4)
        if query.returncode and not owned.record('awww-daemon'):
            owned.start('awww-daemon', ['awww-daemon'])
            started = True
        if image is None:
            run(['awww', 'clear'], env=paths.env, timeout=20)
        else:
            args = transition_args(animate and paths.env.get('SONNET_REDUCED_MOTION') != '1')
            run(['awww', 'img', image, '--resize', 'crop', *args], env=paths.env, timeout=20)
    except (OSError, subprocess.SubprocessError) as error:
        if started:
            owned.stop('awww-daemon')
        raise DesktopError(f'Could not set the awww wallpaper: {error}') from error
    # Retire the legacy surface only after awww accepts the image.
    owned.stop('wallpaper')


def restore_background(paths, owned):
    # Startup restores only the owned background; it never invokes pywal or reloads Hyprland.
    background(paths, owned, saved_image(paths))


def apply(paths, image):
    paths.require_session()
    image = image.expanduser().resolve(strict=True)
    if not image.is_file():
        raise DesktopError(f'Not a wallpaper file: {image}')
    need('awww', 'awww-daemon', 'hyprctl', 'wal')
    with locked(paths.state / 'wallpaper.lock'):
        palette = extract_palette(paths, image)
        managed = paths.env.get('SONNET_DESKTOP_ROOT')
        if not managed:
            render_theme(paths, desktop_palette(palette))
        owned = OwnedProcesses(paths)
        with locked(owned.directory / '.lock'):
            background(paths, owned, image, animate=True)
        atomic_write(paths.state / 'wallpaper', os.fsencode(str(image) + '\n'))
        # Let the shell pick up the applied colors while desktop integrations refresh.
        wal = Path(paths.env.get('PYWAL_CACHE_DIR') or Path(paths.env.get('HOME') or Path.home()) / '.cache/wal')
        published = wal / 'colors.json'
        payload = (paths.cache / 'pywal/colors/colors.json').read_bytes()
        if not published.is_file() or published.read_bytes() != payload:
            atomic_write(published, payload)

        if not managed:
            from session import refresh
            refresh(paths, config_only=True)
        from theme.applications import AppTheme
        AppTheme(paths, palette, managed=bool(managed)).apply()


def select(paths, directory):
    if not directory.is_dir():
        raise DesktopError(f'Wallpaper directory does not exist: {directory}')
    directory = directory.resolve()
    images = sorted((image for image in directory.rglob('*') if image.is_file()
                     and image.suffix.lower() in ('.png', '.jpg', '.jpeg', '.webp')), key=str)
    if not images:
        raise DesktopError(f'No PNG, JPEG, or WebP wallpapers in {directory}')
    rows = bytearray()
    for image in images:
        label = str(image.relative_to(directory)).replace('\n', ' ').replace('\r', ' ').replace('\x1f', ' ')
        # Selection uses the integer row, so labels never become shell commands or paths.
        if any(char in str(image) for char in ('\n', '\r', '\x1f')):
            rows.extend(label.encode(errors='replace') + b'\n')
        else:
            rows.extend(label.encode(errors='replace') + b'\0icon\x1f' + os.fsencode(image) + b'\n')
    result = menu(paths, bytes(rows), '-dmenu', '-p', 'wallpaper', '-show-icons', '-no-custom', '-format', 'i')
    if result.returncode == 1:
        return
    if result.returncode:
        raise DesktopError(f'Rofi failed with status {result.returncode}.')
    selection = result.stdout.strip()
    if not selection:
        return
    if not selection.isdigit() or int(selection) >= len(images):
        raise DesktopError('Invalid wallpaper menu index.')
    apply(paths, images[int(selection)])


def main():
    paths = Paths()
    if len(sys.argv) not in (2, 3):
        raise DesktopError('Usage: wallpaper/menu [directory] | wallpaper/restore [image]')
    action = sys.argv[1]
    if action == 'menu':
        directory = Path(sys.argv[2] if len(sys.argv) == 3 else
                         paths.env.get('HYPR_WALLPAPER_DIR', str(paths.root / 'assets/wallpapers'))).expanduser()
        select(paths, directory)
    elif action == 'restore':
        if len(sys.argv) == 3:
            apply(paths, Path(sys.argv[2]))
        else:
            owned = OwnedProcesses(paths)
            with locked(owned.directory / '.lock'):
                # Explicit restore also repairs a changed/deleted saved path in an already running session.
                restore_background(paths, owned)
    else:
        raise DesktopError('Usage: wallpaper/menu [directory] | wallpaper/restore [image]')
