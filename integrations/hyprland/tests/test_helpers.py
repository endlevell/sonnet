"""Behavior regressions; no compositor, locker, or power action is started."""
import json
import os
from pathlib import Path
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

DESKTOP = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(DESKTOP))
from common import DesktopError, Paths, OwnedProcesses, atomic_write
from theme import ensure_theme, generate_palette, render_theme
from session import audio, pipewire_ready, refresh, start

ROOT = Paths().root


class HelpersTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="hypr helpers ' ")
        self.addCleanup(self.temporary.cleanup)
        self.home = Path(self.temporary.name)
        self.env = dict(os.environ, HOME=str(self.home), HYPR_CONFIG_ROOT=str(ROOT),
                        XDG_STATE_HOME=str(self.home / 'state'),
                        XDG_CACHE_HOME=str(self.home / 'cache'),
                        XDG_CONFIG_HOME=str(self.home / 'config'),
                        HYPRLAND_INSTANCE_SIGNATURE='helper-test', WAYLAND_DISPLAY='test-wayland')
        self.paths = Paths(self.env)
        self.bin = self.home / 'bin'
        self.bin.mkdir()
        self.env['PATH'] = str(self.bin) + os.pathsep + os.environ['PATH']

    def executable(self, name, text):
        file = self.bin / name
        file.write_text('#!/usr/bin/env python3\n' + text)
        file.chmod(0o755)

    def invoke(self, script, *args):
        return subprocess.run([str(DESKTOP / 'desktop'), script, *map(str, args)],
                              env=self.env, capture_output=True)

    def test_wallpaper_bridge_uses_the_configured_checkout(self):
        config = self.home / 'configuration'
        checkout = self.home / 'checkout with spaces'
        executable = checkout / 'integrations/hyprland/desktop'
        executable.parent.mkdir(parents=True)
        executable.write_text('#!/bin/sh\nprintf "%s\\n" "$@"\n')
        executable.chmod(0o700)
        (config / 'config').mkdir(parents=True)
        (config / 'config/autostart.lua').write_text(f'return {{ sonnet_root = [=[{checkout}]=] }}\n')
        image = self.home / 'wallpaper with spaces.png'
        result = subprocess.run(['bash', str(ROOT / 'scripts/wallpaper/restore'), str(image)],
                                env=dict(self.env, HYPR_CONFIG_ROOT=str(config)),
                                text=True, capture_output=True, check=True)
        self.assertEqual(result.stdout.splitlines(), ['wallpaper', 'restore', str(image)])

    def cliphist(self, action, payload=None):
        self.paths.state.mkdir(parents=True, exist_ok=True)
        return subprocess.run(['cliphist', '-config-path', '/dev/null', '-db-path',
                               str(self.paths.state / 'clipboard.db'), action],
                              input=payload, capture_output=True, check=True).stdout

    @unittest.skipUnless(shutil.which('cliphist'), 'cliphist unavailable')
    def test_clipboard_capture_filters_before_store_and_limits_history(self):
        def store(data, state='data', pattern=''):
            subprocess.run([str(DESKTOP / 'desktop'), 'clipboard', 'store',
                            'text', '1', '16', pattern],
                           env=dict(self.env, CLIPBOARD_STATE=state),
                           input=data, capture_output=True, check=True)

        store(b'old entry')
        store(b'latest entry')
        store(b'sensitive', state='sensitive')
        store(b'a' * 17)
        store(b'TOKEN=example', pattern=r'(?i)^token=')
        store(b'invalid pattern', pattern='[')
        history = self.cliphist('list')
        self.assertEqual([line.split(b'\t', 1)[1] for line in history.splitlines()],
                         [b'latest entry'])

    @unittest.skipUnless(shutil.which('cliphist'), 'cliphist unavailable')
    def test_clipboard_cancel_preserves_history_and_clipboard(self):
        self.cliphist('store', b'previous selection')
        before = self.cliphist('list')
        self.executable('rofi', 'import sys\nsys.exit(1)\n')
        sink = self.home / 'clipboard'
        sink.write_bytes(b'unchanged\x00\xff')
        self.env['TEST_SINK'] = str(sink)
        self.executable('wl-copy', "import os, pathlib, sys\npathlib.Path(os.environ['TEST_SINK']).write_bytes(sys.stdin.buffer.read())\n")
        result = self.invoke('clipboard')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.cliphist('list'), before)
        self.assertEqual(sink.read_bytes(), b'unchanged\x00\xff')

    @unittest.skipUnless(shutil.which('cliphist'), 'cliphist unavailable')
    def test_clipboard_decode_preserves_binary_and_quoted_text(self):
        payload = b'quoted "$(touch BAD)" \' text\x00\xff\n'
        self.cliphist('store', payload)
        self.executable('rofi', 'import sys\nsys.stdout.buffer.write(sys.stdin.buffer.readline())\n')
        sink = self.home / 'clipboard'
        self.env['TEST_SINK'] = str(sink)
        self.executable('wl-copy', "import os, pathlib, sys\npathlib.Path(os.environ['TEST_SINK']).write_bytes(sys.stdin.buffer.read())\n")
        result = self.invoke('clipboard')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(sink.read_bytes(), payload)
        self.assertFalse((self.home / 'BAD').exists())

    @unittest.skipUnless(shutil.which('cliphist'), 'cliphist unavailable')
    def test_clipboard_clear_requires_second_confirmation(self):
        self.cliphist('store', b'keep this')
        before = self.cliphist('list')
        self.executable('rofi', "import sys\nif '-kb-custom-2' in sys.argv: sys.exit(11)\nsys.exit(1)\n")
        result = self.invoke('clipboard')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.cliphist('list'), before)

    def test_wallpaper_cancel_preserves_saved_path_with_quotes(self):
        directory = self.home / "wallpapers ' $(touch BAD)"
        directory.mkdir()
        (directory / 'one.png').write_bytes(b'not opened on cancel')
        atomic_write(self.paths.state / 'wallpaper', b"previous ' image.png\n")
        self.executable('rofi', 'import sys\nsys.exit(1)\n')
        result = self.invoke('wallpaper', 'menu', directory)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.paths.state / 'wallpaper').read_bytes(), b"previous ' image.png\n")
        self.assertFalse((self.home / 'BAD').exists())

    def test_region_cancel_does_not_save_or_replace_clipboard(self):
        self.executable('grim', 'raise SystemExit("capture must not run on cancel")\n')
        self.executable('slurp', 'import sys\nsys.exit(1)\n')
        self.executable('wl-copy', 'raise SystemExit("clipboard must not change on cancel")\n')
        directory = self.home / 'captures'
        self.env['HYPR_SCREENSHOT_DIR'] = str(directory)
        result = self.invoke('capture', 'region')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(directory.exists())

    def test_capture_saves_and_copies_png_in_quoted_directory(self):
        import base64
        png = base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aQ1sAAAAASUVORK5CYII=')
        fixture = self.home / 'fixture.png'
        fixture.write_bytes(png)
        sink = self.home / 'clipboard'
        self.env.update(TEST_FIXTURE=str(fixture), TEST_SINK=str(sink),
                        HYPR_SCREENSHOT_DIR=str(self.home / "captures ' $(touch BAD)"))
        self.executable('grim', "import os, pathlib, sys\nassert sys.argv[1:3] == ['-t', 'png']\npathlib.Path(sys.argv[3]).write_bytes(pathlib.Path(os.environ['TEST_FIXTURE']).read_bytes())\n")
        self.executable('wl-copy', "import os, pathlib, sys\nassert sys.argv[1:] == ['--type', 'image/png']\npathlib.Path(os.environ['TEST_SINK']).write_bytes(sys.stdin.buffer.read())\n")
        self.executable('notify-send', 'pass\n')
        result = self.invoke('capture', 'full')
        self.assertEqual(result.returncode, 0, result.stderr)
        destination = Path(result.stdout.decode().strip())
        self.assertEqual(destination.parent, Path(self.env['HYPR_SCREENSHOT_DIR']))
        self.assertEqual(destination.read_bytes(), png)
        self.assertEqual(sink.read_bytes(), png)
        self.assertFalse((self.home / 'BAD').exists())

    @unittest.skipUnless(shutil.which('cliphist'), 'cliphist unavailable')
    def test_clipboard_owner_does_not_hold_caller_output_pipes(self):
        self.cliphist('store', b'copied without a hanging caller')
        self.executable('rofi', 'import sys\nsys.stdout.buffer.write(sys.stdin.buffer.readline())\n')
        sink = self.home / 'clipboard'
        self.env['TEST_SINK'] = str(sink)
        self.executable('wl-copy', "import os, pathlib, subprocess, sys\npathlib.Path(os.environ['TEST_SINK']).write_bytes(sys.stdin.buffer.read())\nsubprocess.Popen([sys.executable, '-c', 'import time; time.sleep(30)'])\n")
        process = subprocess.Popen([str(DESKTOP / 'desktop'), 'clipboard'],
                                   env=self.env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                   start_new_session=True)
        try:
            try:
                _, errors = process.communicate(timeout=3)
            except subprocess.TimeoutExpired:
                self.fail('daemonized clipboard owner retained the caller output pipes')
            self.assertEqual(process.returncode, 0, errors)
            self.assertEqual(sink.read_bytes(), b'copied without a hanging caller')
        finally:
            try:
                os.killpg(process.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            process.communicate(timeout=3)

    def test_theme_refresh_cannot_republish_a_palette_read_before_a_new_wallpaper(self):
        import fcntl
        import threading
        from contextlib import contextmanager
        from unittest.mock import patch
        import theme
        initial = dict(background='#161214', foreground='#e1dfcf', accent='#8f8b74',
                       inactive='#9d9c90', urgent='#676b64')
        latest = dict(initial, accent='#123456')
        render_theme(self.paths, initial)
        palette_path = self.paths.state / 'theme/current/palette.json'
        read, release, attempted, published = [threading.Event() for _ in range(4)]
        state, errors = {}, []
        actual_read, actual_lock = Path.read_text, theme.locked

        def paused_read(path, *args, **kwargs):
            content = actual_read(path, *args, **kwargs)
            if threading.current_thread().name == 'theme-reader' and path == palette_path:
                read.set()
                if not release.wait(5):
                    raise RuntimeError('palette reader was not released')
            return content

        @contextmanager
        def controlled_lock(path):
            if threading.current_thread().name != 'palette-writer':
                with actual_lock(path):
                    yield
                return
            with path.open('a') as stream:
                try:
                    fcntl.flock(stream, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    state['blocked'] = False
                except BlockingIOError:
                    state['blocked'] = True
                    attempted.set()
                    fcntl.flock(stream, fcntl.LOCK_EX)
                attempted.set()
                yield

        def consume():
            try:
                theme.ensure_theme(self.paths)
            except Exception as error:
                errors.append(error)

        def publish():
            try:
                theme.render_theme(self.paths, latest)
            except Exception as error:
                errors.append(error)
            finally:
                published.set()

        reader = threading.Thread(target=consume, name='theme-reader', daemon=True)
        writer = threading.Thread(target=publish, name='palette-writer', daemon=True)
        with patch.object(Path, 'read_text', paused_read), patch.object(theme, 'locked', controlled_lock):
            try:
                reader.start()
                self.assertTrue(read.wait(5), 'reader must reach the persisted palette')
                writer.start()
                self.assertTrue(attempted.wait(5), 'writer must attempt publication')
                if not state['blocked']:
                    self.assertTrue(published.wait(5), 'unlocked writer must publish first')
                release.set()
            finally:
                release.set()
                reader.join(5)
                if writer.ident is not None:
                    writer.join(5)
        self.assertEqual(errors, [])
        self.assertEqual(json.loads(palette_path.read_text()), latest)

    def test_theme_render_is_isolated_and_publishes_complete_palette(self):
        palette = dict(background='#161214', foreground='#e1dfcf', accent='#8f8b74',
                       inactive='#9d9c90', urgent='#676b64')
        render_theme(self.paths, palette)
        consumer = subprocess.run(['lua', '-', str(self.paths.state / 'theme/colors.lua')],
                                  input=b"local p = dofile(arg[1]); io.write(p.background, '\\n', p.foreground, '\\n', p.accent, '\\n', p.inactive, '\\n', p.urgent)",
                                  capture_output=True, check=True)
        self.assertEqual(consumer.stdout, b'#161214\n#e1dfcf\n#8f8b74\n#9d9c90\n#676b64')
        current = self.paths.state / 'theme/current'
        self.assertTrue(current.is_dir())
        self.assertEqual(json.loads((current / 'palette.json').read_text()), palette)
        self.assertIn('#8f8b74', (current / 'rofi.rasi').read_text())
        self.assertFalse((self.home / 'config').exists())

    @unittest.skipUnless(shutil.which('wal'), 'wal unavailable')
    def test_real_pywal_cannot_load_global_templates_or_postrun(self):
        wal_config = self.home / '.config/wal'
        (wal_config / 'templates').mkdir(parents=True)
        marker = self.home / 'HOOK_RAN'
        hook = wal_config / 'postrun'
        hook.write_text('#!/bin/sh\ntouch ' + shlex.quote(str(marker)) + '\n')
        hook.chmod(0o755)
        (wal_config / 'templates/SHARED_TEMPLATE').write_text('shared')
        palette = generate_palette(self.paths, ROOT / 'assets/wallpapers/default.png')
        self.assertRegex(palette['accent'], r'^#[0-9a-f]{6}$')
        self.assertFalse(marker.exists())
        self.assertFalse((self.paths.cache / 'pywal/colors/SHARED_TEMPLATE').exists())
        self.assertFalse((self.home / '.cache/wal').exists())

    def test_wallpaper_apply_refreshes_shared_app_palettes(self):
        import pywal
        from theme.applications import current_setting

        settings_root = Path(self.env['XDG_CONFIG_HOME'])
        data = self.home / 'data'
        templates = self.home / '.config/wal/templates'
        templates.mkdir(parents=True)
        self.env.update(XDG_DATA_HOME=str(data), PYWAL_CACHE_DIR=str(self.home / 'sonnet wal'),
                        DBUS_SESSION_BUS_ADDRESS='', DISPLAY='')
        for name in ('colors-gtk3.css', 'colors-gtk4.css', 'colors-foot.ini'):
            (templates / name).write_text('color={background}\n')
        theme_source = settings_root / 'vesktop/system24.base.css'
        theme_source.parent.mkdir(parents=True)
        theme_source.write_text('body { margin: 0; }\n')
        gtk = settings_root / 'gtk-3.0/settings.ini'
        gtk.parent.mkdir()
        gtk.write_text('[Settings]\ngtk-icon-theme-name=Custom\ngtk-theme-name=Previous\n')
        qt = settings_root / 'qt6ct/qt6ct.conf'
        qt.parent.mkdir()
        qt.write_text('[Appearance]\nstyle=Fusion\n[Fonts]\ngeneral=Custom\n')
        gtk4_override = settings_root / 'gtk-4.0/gtk.css'
        gtk4_override.parent.mkdir()
        old_stylesheet = data / 'themes/MonoWal-B/gtk-4.0/gtk.css'
        old_stylesheet.parent.mkdir(parents=True)
        old_stylesheet.touch()
        gtk4_override.symlink_to(old_stylesheet)
        palette = json.loads((Path(pywal.__file__).parent/'colorschemes/dark/3024.json').read_text())
        source = self.home / 'fixture.json'
        self.env['TEST_APP_PALETTE'] = str(source)
        self.executable('wal', """
import json, os, sys
from pathlib import Path
palette = json.loads(Path(os.environ['TEST_APP_PALETTE']).read_text())
palette.update(wallpaper=sys.argv[-1], alpha='100')
(Path(os.environ['PYWAL_CACHE_DIR']) / 'colors.json').write_text(json.dumps(palette))
""")
        ready = self.home / 'awww ready'
        calls = self.home / 'awww calls'
        self.env.update(TEST_AWWW_READY=str(ready), TEST_AWWW_CALLS=str(calls))
        self.executable('awww-daemon', """
import os, time
from pathlib import Path
Path(os.environ['TEST_AWWW_READY']).touch()
time.sleep(60)
""")
        self.executable('awww', """
import json, os, sys
from pathlib import Path
args = sys.argv[1:]
if args == ['query']:
    sys.exit(not Path(os.environ['TEST_AWWW_READY']).is_file())
with Path(os.environ['TEST_AWWW_CALLS']).open('a') as log:
    print(json.dumps(args), file=log)
""")
        self.executable('hyprctl', """
import json, os, sys
from pathlib import Path
if sys.argv[1:2] == ['reload']:
    assert sys.argv[1:] == ['reload', 'config-only']
    expected = json.loads(Path(os.environ['TEST_APP_PALETTE']).read_text())
    published = json.loads((Path(os.environ['PYWAL_CACHE_DIR']) / 'colors.json').read_text())
    assert published['special']['background'] == expected['special']['background']
""")
        self.executable('notify-send', 'pass\n')
        owned = OwnedProcesses(Paths(self.env))
        self.addCleanup(owned.stop, 'awww-daemon')
        image = self.home/'wallpaper.png'
        image.touch()
        selected = []
        daemon_pid = None
        for color in ('#102030', '#304050', '#304050'):
            palette['special']['background'] = color
            source.write_text(json.dumps(palette))
            result = self.invoke('wallpaper', 'restore', image)
            self.assertEqual(result.returncode, 0, result.stderr)
            current_pid = owned.record('awww-daemon')['pid']
            if daemon_pid is None:
                daemon_pid = current_pid
            self.assertEqual(current_pid, daemon_pid)
            theme = current_setting(gtk, 'gtk-theme-name')
            scheme = Path(current_setting(qt, 'color_scheme_path'))
            selected.append((theme, scheme))
            for target in (data / f'themes/{theme}/gtk-3.0/gtk.css', scheme,
                           settings_root/'vesktop/themes/system24.theme.css',
                           settings_root/'foot/colors.ini'):
                self.assertIn(color, target.read_text())
            published = Path(self.env['PYWAL_CACHE_DIR'])/'colors.json'
            self.assertEqual(json.loads(published.read_text())['special']['background'], color)
        self.assertNotEqual(selected[0][0], selected[1][0])
        self.assertNotEqual(selected[0][1], selected[1][1])
        self.assertEqual(selected[1], selected[2])
        self.assertIn('gtk-icon-theme-name=Custom', gtk.read_text())
        self.assertIn('style=Fusion\n', qt.read_text())
        self.assertIn('general=Custom\n', qt.read_text())
        self.assertFalse(gtk4_override.is_symlink())
        self.assertEqual(gtk4_override.with_name('gtk.css.before-sonnet').resolve(), old_stylesheet)
        commands = [json.loads(line) for line in calls.read_text().splitlines()]
        self.assertEqual(len(commands), 3)
        for command in commands:
            self.assertEqual(command, ['img', str(image), '--resize', 'crop',
                                       '--transition-type', 'center', '--transition-fps', '60',
                                       '--transition-duration', '1.6'])
        result = self.invoke('wallpaper', 'restore')
        self.assertEqual(result.returncode, 0, result.stderr)
        restored = json.loads(calls.read_text().splitlines()[-1])
        self.assertEqual(restored[-2:], ['--transition-type', 'none'])
        self.assertEqual(owned.record('awww-daemon')['pid'], daemon_pid)

    def test_stale_starttime_record_cannot_stop_live_process(self):
        owned = OwnedProcesses(self.paths)
        process = owned.start('probe', ['/usr/bin/sleep', '60'])
        self.addCleanup(process.wait)
        self.addCleanup(process.terminate)
        record_path = owned.directory / 'probe.json'
        record = json.loads(record_path.read_text())
        record['start_ticks'] += 1
        atomic_write(record_path, json.dumps(record).encode())
        self.assertFalse(owned.stop('probe'))
        self.assertIsNone(process.poll())

    def test_changed_command_and_other_session_are_not_owned(self):
        owned = OwnedProcesses(self.paths)
        process = owned.start('probe', ['/usr/bin/sleep', '60'])
        self.addCleanup(process.wait)
        self.addCleanup(process.terminate)
        record_path = owned.directory / 'probe.json'
        record = json.loads(record_path.read_text())
        record['command_sha256'] = 'not-the-command'
        atomic_write(record_path, json.dumps(record).encode())
        self.assertFalse(owned.stop('probe'))
        self.assertIsNone(process.poll())
        other = Paths(dict(self.env, HYPRLAND_INSTANCE_SIGNATURE='another-compositor'))
        other_owned = OwnedProcesses(other)
        # Copy an otherwise genuine live record into another compositor's state.
        from common import process_snapshot
        atomic_write(other_owned.directory / 'probe.json', json.dumps(process_snapshot(process.pid)).encode())
        self.assertFalse(other_owned.stop('probe'))
        self.assertIsNone(process.poll())

    def test_valid_record_stops_only_recorded_process(self):
        owned = OwnedProcesses(self.paths)
        process = owned.start('probe', ['/usr/bin/sleep', '60'])
        self.addCleanup(process.wait)
        self.addCleanup(process.terminate)
        self.assertTrue(owned.stop('probe'))
        process.wait(timeout=3)
        self.assertNotEqual(process.returncode, 0)

    def test_pipewire_probe_connects_using_the_session_environment(self):
        self.executable('pw-cli', "import sys\nassert sys.argv[1:] == ['info', '0']\nsys.exit(1)\n")
        self.assertFalse(pipewire_ready(Paths(self.env)))
        self.executable('pw-cli', "import os\nassert os.environ['WAYLAND_DISPLAY'] == 'test-wayland'\n")
        self.assertTrue(pipewire_ready(Paths(self.env)))

    def test_audio_replaces_a_stale_managed_core_and_reuses_a_reachable_one(self):
        owned = Mock()
        owned.record.return_value = {'pid': 42}
        with (patch('session.shutil.which', return_value='/usr/bin/pipewire'),
              patch('session.pipewire_ready', side_effect=[False, True])):
            audio(self.paths, owned)
        owned.stop.assert_called_once_with('pipewire')
        owned.start.assert_called_once_with('pipewire', ['pipewire'])
        owned.reset_mock()
        with (patch('session.shutil.which', return_value='/usr/bin/pipewire'),
              patch('session.pipewire_ready', return_value=True)):
            audio(self.paths, owned)
        owned.stop.assert_not_called()
        owned.start.assert_not_called()

    def test_audio_starts_the_core_when_a_previous_login_is_unreachable(self):
        owned = Mock()
        owned.record.return_value = None
        with (patch('session.shutil.which', return_value='/usr/bin/pipewire'),
              patch('session.pipewire_ready', side_effect=[False, True])):
            audio(self.paths, owned)
        owned.stop.assert_not_called()
        owned.start.assert_called_once_with('pipewire', ['pipewire'])

    def test_empty_configured_startup_does_not_launch_defaults(self):
        root = self.home / 'empty desktop'
        (root / 'config').mkdir(parents=True)
        (root / 'config/autostart.lua').write_text('return { services = {}, apps = {} }\n')
        self.env['HYPR_CONFIG_ROOT'] = str(root)
        self.executable('dbus-update-activation-environment', 'raise SystemExit("disabled startup must not import an environment")\n')
        result = self.invoke('session', 'start')
        self.assertEqual(result.returncode, 0, result.stderr)
        paths = Paths(self.env)
        configured = json.loads((OwnedProcesses(paths).directory / 'components.json').read_text())
        self.assertEqual(configured, [])

    def test_failed_effects_start_does_not_skip_saved_wallpaper(self):
        root = self.home / 'desktop'
        (root / 'config').mkdir(parents=True)
        (root / 'config/autostart.lua').write_text('return { services = {"effects", "wallpaper"} }\n')
        env = dict(self.env, HYPR_CONFIG_ROOT=str(root))
        paths = Paths(env)
        image = self.home / 'saved wallpaper.png'
        image.touch()
        atomic_write(paths.state / 'wallpaper', os.fsencode(str(image) + '\n'))
        applied = self.home / 'applied.json'
        self.executable('easyeffects', 'raise SystemExit(1)\n')
        self.executable('awww-daemon', 'raise SystemExit("the test reuses its existing renderer")\n')
        self.executable('awww', f"""
import json, sys
from pathlib import Path
if sys.argv[1] == 'img':
    Path({str(applied)!r}).write_text(json.dumps(sys.argv[1:]))
""")
        with patch('session.user_commands', return_value=[]):
            with self.assertRaisesRegex(DesktopError, 'effects'):
                start(paths, [])
        self.assertEqual(json.loads(applied.read_text()),
                         ['img', str(image), '--resize', 'crop', '--transition-type', 'none'])
        completed = OwnedProcesses(paths).directory / 'components.json'
        self.assertEqual(json.loads(completed.read_text()), ['wallpaper'])

    def test_sonnet_login_replaces_owned_bar_and_logout_releases_owned_pair(self):
        desktop = self.home / 'desktop'
        checkout = self.home / 'sonnet checkout'
        (desktop / 'config').mkdir(parents=True)
        (checkout / 'shell').mkdir(parents=True)
        (checkout / 'shell/shell.qml').touch()
        binary = checkout / 'target/release/sonnet'
        binary.parent.mkdir(parents=True)
        (desktop / 'config/autostart.lua').write_text(
            f'return {{ sonnet_root = [=[{checkout}]=], services = {{ "sonnet" }}, apps = {{}} }}\n')
        self.env['HYPR_CONFIG_ROOT'] = str(desktop)
        self.executable('sonnet', "import sys, time\nif sys.argv[1] == 'status': sys.exit(1)\n"
                        "assert sys.argv[1:] == ['daemon']\ntime.sleep(60)\n")
        binary.symlink_to(self.bin / 'sonnet')
        self.executable('qs', "import sys, time\nif sys.argv[1] == 'list':\n print('[]')\n sys.exit(0)\n"
                        f"assert sys.argv[1:] == ['--no-duplicate', '--path', {str(checkout / 'shell')!r}]\n"
                        "time.sleep(60)\n")
        owned = OwnedProcesses(Paths(self.env))
        for name in ('sonnet-daemon', 'sonnet-shell', 'bar'):
            self.addCleanup(owned.stop, name)
        bar = owned.start('bar', ['/usr/bin/sleep', '60'])
        self.addCleanup(bar.wait, 3)
        self.addCleanup(bar.terminate)
        result = self.invoke('session', 'start')
        self.assertEqual(result.returncode, 0, result.stderr)
        first = tuple(owned.record(name) for name in ('sonnet-daemon', 'sonnet-shell'))
        self.assertTrue(all(first))
        bar.wait(timeout=3)
        self.assertIsNone(owned.record('bar'))
        result = self.invoke('session', 'start', 'sonnet')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(first, tuple(owned.record(name) for name in ('sonnet-daemon', 'sonnet-shell')))
        result = self.invoke('session', 'stop-sonnet')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIsNone(owned.record('sonnet-daemon'))
        self.assertIsNone(owned.record('sonnet-shell'))

    def test_reload_stops_owned_bar_removed_from_enabled_components(self):
        root = self.home / 'disabled bar'
        (root / 'config').mkdir(parents=True)
        (root / 'config/autostart.lua').write_text('return { services = { "clipboard" }, apps = {} }\n')
        shutil.copy(ROOT / 'config/theme.lua', root / 'config/theme.lua')
        shutil.copytree(ROOT / 'integrations', root / 'integrations')
        self.executable('waybar', 'raise SystemExit("disabled bar must not restart")\n')
        paths = Paths(dict(self.env, HYPR_CONFIG_ROOT=str(root)))
        owned = OwnedProcesses(paths)
        process = owned.start('bar', ['/usr/bin/sleep', '60'])
        self.addCleanup(process.wait)
        self.addCleanup(process.terminate)
        refresh(paths, compositor=False)
        process.wait(timeout=3)
        self.assertIsNone(owned.record('bar'))

    def test_template_changes_and_root_moves_refresh_theme_generations(self):
        root = self.home / 'first desktop'
        shutil.copytree(ROOT / 'integrations', root / 'integrations')
        paths = Paths(dict(self.env, HYPR_CONFIG_ROOT=str(root)))
        palette = dict(background='#161214', foreground='#e1dfcf', accent='#8f8b74',
                       inactive='#9d9c90', urgent='#676b64')
        old = render_theme(paths, palette)
        style = root / 'integrations/waybar/style.css'
        style.write_text(style.read_text() + '\n#clock { font-weight: bold; }\n')
        refreshed = ensure_theme(paths)
        self.assertNotEqual(old, refreshed)
        self.assertIn('#clock { font-weight: bold; }', (refreshed / 'waybar.css').read_text())
        self.assertTrue(old.is_dir(), 'active consumers retain their immutable generation')
        moved = self.home / 'moved desktop'
        root.rename(moved)
        moved_paths = Paths(dict(self.env, HYPR_CONFIG_ROOT=str(moved)))
        moved_theme = ensure_theme(moved_paths)
        commands = [json.loads(line)['action'] for line in (moved_theme / 'wlogout.layout').read_text().splitlines()]
        self.assertTrue(all(shlex.split(command)[1] == str(moved / 'scripts/session/power-menu') for command in commands))
        self.assertEqual(json.loads((moved_theme / 'palette.json').read_text()), palette)

    def test_non_utf8_wallpaper_name_does_not_break_menu_cancellation(self):
        directory = self.home / 'wallpapers'
        directory.mkdir()
        image = Path(os.fsdecode(os.fsencode(directory) + b'/odd-\xff.png'))
        image.write_bytes(b'not decoded on cancel')
        self.executable('rofi', 'import sys\nsys.exit(1)\n')
        result = self.invoke('wallpaper', 'menu', directory)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_saved_non_utf8_wallpaper_path_round_trips(self):
        from wallpaper import saved_image
        image = Path(os.fsdecode(os.fsencode(self.home) + b'/wall-\xff.png'))
        image.write_bytes(b'image')
        atomic_write(self.paths.state / 'wallpaper', os.fsencode(str(image) + '\n'))
        self.assertEqual(saved_image(self.paths), image)

    def test_empty_xdg_paths_use_home_fallbacks_in_lua(self):
        runtime = self.home / 'runtime'
        runtime.mkdir(mode=0o700)
        environment = dict(self.env, HYPR_CONFIG_ROOT='', XDG_CONFIG_HOME='',
                           XDG_STATE_HOME='', XDG_CACHE_HOME='', XDG_RUNTIME_DIR=str(runtime))
        config = self.home / '.config'
        config.mkdir()
        (config / 'hypr').symlink_to(ROOT, target_is_directory=True)
        wrapper = self.home / 'verify-root.lua'
        wrapper.write_text('package.path=' + json.dumps(str(ROOT / '?.lua') + ';' + str(ROOT / '?/init.lua') + ';') + '..package.path\n'
                           + 'dofile(' + json.dumps(str(ROOT / 'hyprland.lua')) + ')\n'
                           + 'assert(desktop.commands.root==' + json.dumps(str(config / 'hypr')) + ',"empty root variables must use HOME")\n')
        result = subprocess.run(['Hyprland', '--verify-config', '-c', str(wrapper)],
                                env=environment, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        source = b'local c=require("core.commands").new("root"); io.write(c.state,"\\n",c.cache)'
        paths = subprocess.run(['lua', '-'], input=source, cwd=ROOT,
                               env=environment, capture_output=True, check=True)
        self.assertEqual(paths.stdout.decode(), str(self.home / '.local/state/hypr') + '\n' + str(self.home / '.cache/hypr'))


if __name__ == '__main__':
    unittest.main()
