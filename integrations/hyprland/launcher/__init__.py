import sys
from common import DesktopError, Paths, menu


def main():
    if len(sys.argv) != 1:
        raise DesktopError('Usage: launcher/menu')
    result = menu(Paths(), None, '-show', 'drun', '-modi', 'drun,run')
    if result.returncode not in (0, 1):
        raise DesktopError(f'Rofi failed with status {result.returncode}.')
