"""Small shared boundaries for Hyprland-owned desktop actions."""
from contextlib import contextmanager
import fcntl
import hashlib
import json
import os
from pathlib import Path
import select
import shutil
import signal
import subprocess
import sys
import tempfile
import time


class DesktopError(RuntimeError):
    pass


class Paths:
    def __init__(self, env=None):
        self.env = dict(os.environ if env is None else env)
        home = Path(self.env.get('HOME', str(Path.home())))
        self.root = Path(self.env.get('HYPR_CONFIG_ROOT') or
                         str(Path(self.env.get('XDG_CONFIG_HOME') or home / '.config') / 'hypr')).resolve()
        self.state = Path(self.env.get('XDG_STATE_HOME') or home / '.local/state') / 'hypr'
        self.cache = Path(self.env.get('XDG_CACHE_HOME') or home / '.cache') / 'hypr'
        self.signature = self.env.get('HYPRLAND_INSTANCE_SIGNATURE', '')
        self.display = self.env.get('WAYLAND_DISPLAY', '')
        self.env['HYPR_CONFIG_ROOT'] = str(self.root)
        self.session_key = hashlib.sha256((self.signature + '\0' + self.display).encode()).hexdigest()[:24]

    def require_session(self):
        if not self.signature or not self.display:
            raise DesktopError('HYPRLAND_INSTANCE_SIGNATURE and WAYLAND_DISPLAY must select one compositor.')


def need(*commands):
    missing = [command for command in commands if not shutil.which(command)]
    if missing:
        raise DesktopError('Missing dependency: ' + ', '.join(missing))


def run(args, **kwargs):
    return subprocess.run([str(arg) for arg in args], check=True, **kwargs)


def copy_clipboard(paths, *, data=None, source=None, mime=None):
    need('wl-copy')
    args = ['wl-copy', *(['--type', mime] if mime else [])]
    # wl-copy's daemon must not retain a caller's output pipes. Keep startup
    # diagnostics in a regular file so failures remain visible without a pipe leak.
    with tempfile.TemporaryFile() as errors:
        result = subprocess.run(args, input=data, stdin=source, env=paths.env,
                                stdout=subprocess.DEVNULL, stderr=errors)
        if result.returncode:
            errors.seek(0)
            detail = errors.read().decode(errors='replace').strip()
            raise DesktopError(f'wl-copy failed ({result.returncode}): {detail}')


def atomic_write(path, content):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    fd, temporary = tempfile.mkstemp(prefix='.' + path.name + '-', dir=path.parent)
    try:
        with os.fdopen(fd, 'wb') as stream:
            stream.write(content)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, path)
    finally:
        Path(temporary).unlink(missing_ok=True)


@contextmanager
def locked(path):
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    with path.open('a') as stream:
        fcntl.flock(stream, fcntl.LOCK_EX)
        yield


def menu(paths, rows, *args):
    need('rofi')
    from theme import ensure_theme
    theme = ensure_theme(paths)
    cache = paths.cache / 'rofi'
    cache.mkdir(parents=True, exist_ok=True, mode=0o700)
    return subprocess.run(['rofi', '-no-config', '-theme', str(theme / 'rofi.rasi'),
                           '-cache-dir', str(cache), '-i', *args],
                          input=rows, stdout=subprocess.PIPE, env=paths.env)


def choose(paths, rows, prompt):
    result = menu(paths, rows, '-dmenu', '-p', prompt, '-no-custom')
    if result.returncode == 1:
        return None
    if result.returncode:
        raise DesktopError(f'Rofi failed with status {result.returncode}.')
    return result.stdout.decode().rstrip('\n')


def notify(paths, title, body):
    if shutil.which('notify-send'):
        result = subprocess.run(['notify-send', '--app-name=hypr-desktop', title, body], env=paths.env)
        if result.returncode:
            print('hypr: Notification delivery failed.', file=sys.stderr)


def process_snapshot(pid):
    """Read identity after the last ')' (Linux comm may itself contain spaces)."""
    proc = Path('/proc') / str(pid)
    if pid <= 1 or proc.stat().st_uid != os.getuid():
        raise ProcessLookupError(pid)
    fields = (proc / 'stat').read_text().rsplit(')', 1)[1].split()
    if fields[0] == 'Z':
        raise ProcessLookupError(pid)
    command = (proc / 'cmdline').read_bytes()
    environment = (proc / 'environ').read_bytes().split(b'\0')
    return {
        'pid': pid,
        'start_ticks': int(fields[19]),
        'command_sha256': hashlib.sha256(command).hexdigest(),
        'executable': str((proc / 'exe').resolve(strict=True)),
        'signature': next((x.split(b'=', 1)[1].decode() for x in environment
                           if x.startswith(b'HYPRLAND_INSTANCE_SIGNATURE=')), ''),
        'display': next((x.split(b'=', 1)[1].decode() for x in environment
                         if x.startswith(b'WAYLAND_DISPLAY=')), ''),
    }


class OwnedProcesses:
    """Only processes launched here, in this compositor, can be signalled."""
    def __init__(self, paths):
        paths.require_session()
        self.paths = paths
        self.directory = paths.state / 'sessions' / paths.session_key

    def record(self, name):
        path = self.directory / (name + '.json')
        try:
            record = json.loads(path.read_text())
            if record['signature'] != self.paths.signature or record['display'] != self.paths.display:
                return None
            if process_snapshot(record['pid']) == record:
                return record
        except (OSError, ValueError, KeyError, TypeError, ProcessLookupError):
            return None
        return None

    def start(self, name, args):
        if self.record(name):
            raise DesktopError(f'{name} is already running in this compositor.')
        self.directory.mkdir(parents=True, exist_ok=True, mode=0o700)
        with (self.directory / (name + '.log')).open('ab') as log:
            process = subprocess.Popen([str(x) for x in args], stdin=subprocess.DEVNULL,
                                       stdout=log, stderr=log, env=self.paths.env,
                                       start_new_session=True, close_fds=True)
        time.sleep(0.2)
        if process.poll() is not None:
            raise DesktopError(f'{name} exited ({process.returncode}); see {self.directory / (name + ".log")}')
        try:
            record = process_snapshot(process.pid)
            atomic_write(self.directory / (name + '.json'), json.dumps(record).encode())
        except OSError:
            process.terminate()
            process.wait()
            raise
        return process

    def stop(self, name):
        record = self.record(name)
        if not record:
            return False
        if not hasattr(os, 'pidfd_open') or not hasattr(signal, 'pidfd_send_signal'):
            raise DesktopError('Safe process replacement requires Linux pidfd support in Python.')
        try:
            fd = os.pidfd_open(record['pid'])
        except ProcessLookupError:
            return False
        try:
            # Re-check after opening a stable kernel handle: no PID-reuse race.
            if self.record(name) != record:
                return False
            signal.pidfd_send_signal(fd, signal.SIGTERM)
            poller = select.poll()
            poller.register(fd, select.POLLIN)
            if not poller.poll(2000):
                signal.pidfd_send_signal(fd, signal.SIGKILL)
                if not poller.poll(2000):
                    raise DesktopError(f'{name} did not exit after SIGKILL.')
            (self.directory / (name + '.json')).unlink(missing_ok=True)
            return True
        except ProcessLookupError:
            return False
        finally:
            os.close(fd)


def user_commands():
    """Actual argv, not comm: pipewire-pulse can have comm='pipewire'."""
    commands = []
    for proc in Path('/proc').iterdir():
        if not proc.name.isdecimal():
            continue
        try:
            if proc.stat().st_uid == os.getuid():
                argv = (proc / 'cmdline').read_bytes().split(b'\0')
                if argv[0]:
                    commands.append([os.fsdecode(arg) for arg in argv if arg])
        except (OSError, ProcessLookupError):
            continue
    return commands


def signal_session_programs(paths, names, sig):
    paths.require_session()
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
            fd = os.pidfd_open(pid)
            try:
                if process_snapshot(pid) == record:
                    signal.pidfd_send_signal(fd, sig)
            finally:
                os.close(fd)
        except (OSError, ValueError):
            continue


def guarded(function):
    try:
        function()
    except (DesktopError, OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f'hypr: {error}', file=sys.stderr)
        sys.exit(1)
