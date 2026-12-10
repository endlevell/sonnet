import shutil
import subprocess
import sys
from common import DesktopError, Paths, choose, need, run
from theme import ensure_theme

ACTIONS = {'lock': 'Lock', 'logout': 'Log out', 'suspend': 'Suspend',
           'reboot': 'Reboot', 'shutdown': 'Power off'}


def lock(paths, daemonize=False):
    paths.require_session()
    need('swaylock')
    theme = ensure_theme(paths)
    # --daemonize returns only after the lock is acquired (needed before suspend).
    run(['swaylock', '--config', theme / 'swaylock.conf', *(['--daemonize'] if daemonize else [])], env=paths.env)


def act(paths, action):
    paths.require_session()
    if action not in ACTIONS:
        raise DesktopError('Unknown power action: ' + action)
    if action == 'lock':
        lock(paths)
        return
    label = 'Confirm ' + ACTIONS[action].lower()
    if choose(paths, ('Cancel\n' + label + '\n').encode(), ACTIONS[action] + '?') != label:
        return
    if action == 'logout':
        need('hyprctl')
        run(['hyprctl', 'dispatch', 'hl.dsp.exit()'], env=paths.env)
    elif action == 'suspend':
        if shutil.which('loginctl'):
            command = ['loginctl', 'suspend']
        elif shutil.which('zzz'):
            command = ['zzz']
        else:
            raise DesktopError('Suspend needs loginctl (elogind) or a permitted Void zzz backend.')
        lock(paths, daemonize=True)
        run(command, env=paths.env)
    else:
        need('loginctl')
        run(['loginctl', 'reboot' if action == 'reboot' else 'poweroff'], env=paths.env)


def main():
    paths = Paths()
    if len(sys.argv) == 2 and sys.argv[1] == 'lock':
        lock(paths)
        return
    if len(sys.argv) not in (2, 3) or sys.argv[1] != 'menu':
        raise DesktopError('Usage: session/lock | session/power-menu [lock|logout|suspend|reboot|shutdown]')
    if len(sys.argv) == 3:
        act(paths, sys.argv[2])
        return
    paths.require_session()
    theme = ensure_theme(paths)
    if shutil.which('wlogout'):
        result = subprocess.run(['wlogout', '--layout', str(theme / 'wlogout.layout'),
                                 '--css', str(theme / 'wlogout.css'), '--protocol', 'layer-shell',
                                 '--no-span', '--buttons-per-row', '3', '--margin', '80'], env=paths.env)
        if result.returncode:
            raise DesktopError(f'Wlogout failed with status {result.returncode}.')
    else:
        selection = choose(paths, ('\n'.join(ACTIONS.values()) + '\n').encode(), 'session')
        if selection is not None:
            action = next((key for key, value in ACTIONS.items() if value == selection), None)
            if action:
                act(paths, action)
