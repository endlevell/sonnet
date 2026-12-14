import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from common import DesktopError, Paths
from setup import GENERATED, install, snapshot, undo
from theme.applications import AppTheme, blend, detected_apps, install_app_themes


class TakeoverTest(unittest.TestCase):
    def test_undo_restores_app_preferences_and_keeps_later_edits(self):
        with tempfile.TemporaryDirectory() as temporary:
            base = Path(temporary)
            config = base / 'config'
            paths = Paths({'HOME': str(base), 'XDG_CONFIG_HOME': str(config)})
            cursor = base / '.icons/macOS'
            (cursor / 'cursors').mkdir(parents=True)
            (cursor / 'cursors/left_ptr').touch()
            (cursor / 'index.theme').touch()
            kitty = config / 'kitty/kitty.conf'
            dotfile = base / 'kitty-original.conf'
            dotfile.write_bytes(b'font_size 12\n')
            dotfile.chmod(0o640)
            kitty.parent.mkdir(parents=True)
            kitty.symlink_to(dotfile)
            (config / 'net.imput.helium').mkdir()
            gtk = config / 'gtk-3.0/settings.ini'
            journal = base / 'state/backup.json'
            with patch('setup.need'), patch('setup.verify'), patch('setup.BINARY', Path('/bin/true')):
                install(paths, journal)
            self.assertIn('include sonnet.conf', dotfile.read_text())
            self.assertTrue(gtk.is_file())
            dotfile.write_text('font_size 15\n')
            edited = snapshot(dotfile)
            undo(paths, journal)
            self.assertEqual(kitty.readlink(), dotfile)
            self.assertEqual(dotfile.read_bytes(), b'font_size 12\n')
            self.assertEqual(dotfile.stat().st_mode & 0o777, 0o640)
            self.assertFalse(gtk.exists())
            saved, = journal.parent.glob('uninstall-edits-*.json')
            self.assertEqual(json.loads(saved.read_bytes())[str(dotfile)], edited)

    def test_app_themes_follow_wallpaper_without_creating_unused_app_configs(self):
        with tempfile.TemporaryDirectory() as temporary:
            home = Path(temporary)
            config = home / '.config'
            paths = Paths({'HOME': str(home), 'XDG_CONFIG_HOME': str(config)})
            originals = {
                'kitty/kitty.conf': 'map ctrl+shift+t new_tab\n',
                'foot/foot.ini': 'font=monospace:size=10\n[cursor]\nstyle=beam\n',
                'tmux/tmux.conf': 'set -g mouse on\n',
                'gtk-3.0/settings.ini': '[Settings]\ngtk-icon-theme-name=Custom\n',
                'qt6ct/qt6ct.conf': '[Appearance]\nstyle=Fusion\n',
                'vesktop/settings/settings.json': '{"enabledThemes":["existing.css"],"customCss":true}\n',
            }
            for name, contents in originals.items():
                path = config / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(contents)
            (config / 'net.imput.helium').mkdir()

            palette = {
                'special': {'background': '#102030', 'foreground': '#ffeecc', 'cursor': '#eeddcc'},
                'colors': {f'color{i}': f'#{i:02x}7788' for i in range(16)},
                'wallpaper': '', 'alpha': '100',
            }
            wal = home / '.cache/wal'
            wal.mkdir(parents=True)
            (wal / 'colors.json').write_text(json.dumps(palette))
            self.assertIn('Helium via GTK', detected_apps(paths))
            self.assertEqual(install_app_themes(paths), [])
            for name, contents in originals.items():
                path = config / name
                self.assertEqual(path.with_name(path.name + '.before-sonnet').read_text(), contents)
            self.assertIn('map ctrl+shift+t new_tab', (config / 'kitty/kitty.conf').read_text())
            self.assertIn('cursor_trail 30', (config / 'kitty/sonnet.conf').read_text())
            self.assertFalse((config / 'qt5ct').exists())
            self.assertFalse((config / 'net.imput.helium/Preferences').exists())
            vesktop = json.loads((config / 'vesktop/settings/settings.json').read_text())
            self.assertEqual(vesktop['enabledThemes'], ['existing.css', 'sonnet.theme.css'])
            self.assertTrue(vesktop['customCss'])

            palette['special']['background'] = '#405060'
            # Refresh the generated files without launching settings daemons or touching live terminals.
            with patch('theme.applications.shutil.which', return_value=None):
                self.assertEqual(AppTheme(paths, palette, managed=True).apply(), [])
            for name in ('kitty/sonnet-colors.conf', 'foot/colors.ini', 'vesktop/themes/sonnet.theme.css'):
                self.assertIn('405060', (config / name).read_text())
            self.assertIn(blend('#405060', '#ffeecc', .09), (config / 'tmux/theme.conf').read_text())

    def test_takeover_restores_symlink_and_saves_later_edits(self):
        with tempfile.TemporaryDirectory() as temporary:
            base = Path(temporary)
            paths = Paths({'HOME': str(base), 'HYPR_CONFIG_ROOT': str(base / 'hypr')})
            paths.root.mkdir()
            theme = base / '.icons/macOS'
            (theme / 'cursors').mkdir(parents=True)
            (theme / 'index.theme').write_text('[Icon Theme]\nName=macOS\n')
            (theme / 'cursors/left_ptr').write_bytes(b'existing pointer')
            original = base / 'old.lua'
            original.write_text('-- original\n')
            original.chmod(0o700)
            main = paths.root / 'hyprland.lua'
            main.symlink_to(original)
            portal = paths.root / 'xdph.conf'
            prior = 'screencopy {\n    force_shm = 1\n    custom_picker_binary = old-picker\n}\n'
            portal.write_text(prior)
            portal.chmod(0o640)
            journal = base / 'state/backup.json'
            cli = base / '.local/bin/sonnet'
            cli.parent.mkdir(parents=True)

            with patch('setup.need'), patch('setup.verify'), patch('setup.BINARY', original):
                install(paths, journal)
                self.assertEqual(cli.readlink(), original)
                with self.assertRaises(DesktopError):
                    install(paths, journal)
            self.assertFalse(main.is_symlink())
            self.assertIn('hl.env("XCURSOR_THEME", "macOS")', main.read_text())
            self.assertIn('hl.env("XCURSOR_SIZE", "24")', main.read_text())
            self.assertIn('hl.exec_cmd("/usr/libexec/polkit-gnome-authentication-agent-1")', main.read_text())
            self.assertEqual((theme / 'cursors/left_ptr').read_bytes(), b'existing pointer')
            self.assertIn('force_shm = 1', portal.read_text())
            self.assertTrue((paths.root / GENERATED).is_file())
            self.assertEqual(original.read_text(), '-- original\n')
            main.write_text('-- changed after install\n')
            edited = snapshot(main)

            undo(paths, journal)
            self.assertFalse(cli.is_symlink())
            self.assertEqual(main.readlink(), original)
            self.assertEqual(portal.read_text(), prior)
            self.assertEqual(portal.stat().st_mode & 0o777, 0o640)
            self.assertFalse((paths.root / GENERATED).exists())
            saved, = journal.parent.glob('uninstall-edits-*.json')
            self.assertEqual(json.loads(saved.read_bytes())['hyprland.lua'], edited)

            cli.symlink_to(base / 'existing-sonnet')
            with patch('setup.need'), patch('setup.verify'), patch('setup.BINARY', original):
                install(paths, journal)
            self.assertEqual(cli.readlink(), base / 'existing-sonnet')
            undo(paths, journal)
            self.assertEqual(cli.readlink(), base / 'existing-sonnet')

    def test_preflight_failure_leaves_existing_configuration_intact(self):
        with tempfile.TemporaryDirectory() as temporary:
            base = Path(temporary)
            paths = Paths({'HYPR_CONFIG_ROOT': str(base)})
            main = base / 'hyprland.lua'
            main.write_text('-- original\n')
            main.chmod(0o700)
            journal = base / 'backup.json'
            with patch('setup.need'), patch('setup.BINARY', main), patch(
                    'setup.verify', side_effect=DesktopError('invalid configuration')):
                with self.assertRaises(DesktopError):
                    install(paths, journal)
            self.assertEqual(main.read_text(), '-- original\n')
            self.assertFalse(journal.exists())
