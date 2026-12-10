import sys
from common import DesktopError, Paths, choose, copy_clipboard, menu, need, run


def command(paths):
    paths.state.mkdir(parents=True, exist_ok=True, mode=0o700)
    return ['cliphist', '-config-path', '/dev/null', '-db-path', str(paths.state / 'clipboard.db')]


def main():
    if len(sys.argv) != 1:
        raise DesktopError('Usage: clipboard/menu (Alt+d deletes, Alt+x confirms clearing)')
    paths = Paths()
    need('cliphist', 'wl-copy')
    history = run([*command(paths), 'list'], stdout=-1, env=paths.env).stdout
    if not history.strip():
        result = menu(paths, None, '-e', 'Clipboard history is empty.')
        if result.returncode not in (0, 1):
            raise DesktopError(f'Rofi failed with status {result.returncode}.')
        return
    result = menu(paths, history, '-dmenu', '-p', 'clipboard', '-no-custom',
                  '-display-columns', '2', '-kb-custom-1', 'Alt+d', '-kb-custom-2', 'Alt+x')
    selected = result.stdout.rstrip(b'\n')
    if result.returncode == 1:
        return
    if result.returncode == 11:
        if choose(paths, b'Cancel\nClear history\n', 'Clear clipboard?') == 'Clear history':
            run([*command(paths), 'wipe'], env=paths.env)
            run(['wl-copy', '--clear'], env=paths.env)
        return
    if result.returncode not in (0, 10):
        raise DesktopError(f'Rofi failed with status {result.returncode}.')
    if not selected:
        return
    if selected not in history.splitlines():
        raise DesktopError('Clipboard selection is no longer in the displayed history.')
    if result.returncode == 10:
        run([*command(paths), 'delete'], input=selected + b'\n', env=paths.env)
        return
    # Never turn the clipboard into menu text. Decode bytes fully before changing it.
    content = run([*command(paths), 'decode'], input=selected + b'\n', stdout=-1, env=paths.env).stdout
    copy_clipboard(paths, data=content)
