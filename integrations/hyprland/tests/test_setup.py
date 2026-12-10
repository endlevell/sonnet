import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from common import DesktopError, Paths
from setup import GENERATED, install, snapshot, undo


class TakeoverTest(unittest.TestCase):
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
            main = paths.root / 'hyprland.lua'
            main.symlink_to(original)
            portal = paths.root / 'xdph.conf'
            prior = 'screencopy {\n    force_shm = 1\n    custom_picker_binary = old-picker\n}\n'
            portal.write_text(prior)
            portal.chmod(0o640)
            journal = base / 'state/backup.json'

            with patch('setup.need'), patch('setup.verify'), patch('setup.BINARY', original):
                install(paths, journal)
                with self.assertRaises(DesktopError):
                    install(paths, journal)
            self.assertFalse(main.is_symlink())
            self.assertIn('hl.env("XCURSOR_THEME", "macOS")', main.read_text())
            self.assertIn('hl.env("XCURSOR_SIZE", "24")', main.read_text())
            self.assertEqual((theme / 'cursors/left_ptr').read_bytes(), b'existing pointer')
            self.assertIn('force_shm = 1', portal.read_text())
            self.assertTrue((paths.root / GENERATED).is_file())
            self.assertEqual(original.read_text(), '-- original\n')
            main.write_text('-- changed after install\n')
            edited = snapshot(main)

            undo(paths, journal)
            self.assertEqual(main.readlink(), original)
            self.assertEqual(portal.read_text(), prior)
            self.assertEqual(portal.stat().st_mode & 0o777, 0o640)
            self.assertFalse((paths.root / GENERATED).exists())
            saved, = journal.parent.glob('uninstall-edits-*.json')
            self.assertEqual(json.loads(saved.read_bytes())['hyprland.lua'], edited)

    def test_preflight_failure_leaves_existing_configuration_intact(self):
        with tempfile.TemporaryDirectory() as temporary:
            base = Path(temporary)
            paths = Paths({'HYPR_CONFIG_ROOT': str(base)})
            main = base / 'hyprland.lua'
            main.write_text('-- original\n')
            journal = base / 'backup.json'
            with patch('setup.need'), patch('setup.BINARY', main), patch(
                    'setup.verify', side_effect=DesktopError('invalid configuration')):
                with self.assertRaises(DesktopError):
                    install(paths, journal)
            self.assertEqual(main.read_text(), '-- original\n')
            self.assertFalse(journal.exists())
