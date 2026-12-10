from datetime import datetime
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
from common import DesktopError, Paths, choose, copy_clipboard, need, notify, run
from theme import ensure_theme
import json


def main():
    paths = Paths()
    need('grim', 'wl-copy')
    if len(sys.argv) > 2:
        raise DesktopError('Usage: capture/screenshot [region|full|delay]')
    mode = sys.argv[1] if len(sys.argv) == 2 else choose(
        paths, b'Region\nAll screens\nAll screens (5 seconds)\n', 'screenshot')
    if mode is None:
        return
    args = []
    if mode in ('region', 'Region'):
        need('slurp')
        palette = json.loads((ensure_theme(paths) / 'palette.json').read_text())
        selection = subprocess.run(['slurp', '-b', palette['background'][1:] + 'aa',
                                    '-c', palette['accent'][1:], '-s', palette['accent'][1:] + '33'],
                                   stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, env=paths.env)
        if selection.returncode == 1:
            return
        if selection.returncode:
            raise DesktopError(f'Slurp failed with status {selection.returncode}.')
        geometry = selection.stdout.decode().strip()
        if not geometry:
            return
        args = ['-g', geometry]
    elif mode in ('full', 'All screens'):
        time.sleep(0.2)
    elif mode in ('delay', 'All screens (5 seconds)'):
        time.sleep(5)
    else:
        raise DesktopError('Usage: capture/screenshot [region|full|delay]')
    if paths.env.get('HYPR_SCREENSHOT_DIR'):
        directory = Path(paths.env['HYPR_SCREENSHOT_DIR'])
    elif shutil.which('xdg-user-dir'):
        pictures = run(['xdg-user-dir', 'PICTURES'], stdout=-1, env=paths.env).stdout.decode().strip()
        directory = Path(pictures) / 'Screenshots'
    else:
        directory = Path(paths.env['HOME']) / 'Pictures/Screenshots'
    directory.mkdir(parents=True, exist_ok=True)
    fd, temporary = tempfile.mkstemp(prefix='.capture-', suffix='.png', dir=directory)
    os.close(fd)
    try:
        run(['grim', *args, '-t', 'png', temporary], env=paths.env)
        destination = directory / (datetime.now().strftime('%Y-%m-%d_%H-%M-%S-') + Path(temporary).stem[9:] + '.png')
        os.replace(temporary, destination)
        with destination.open('rb') as image:
            copy_clipboard(paths, source=image, mime='image/png')
        print(destination)
        notify(paths, 'Screenshot saved and copied', str(destination))
    finally:
        Path(temporary).unlink(missing_ok=True)
