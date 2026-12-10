import json
import os
from pathlib import Path
import signal
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from common import Paths
from session import notification_provider as provider


class NotificationProviderTest(unittest.TestCase):
    def test_bus_is_inherited_only_from_the_matching_compositor(self):
        paths = Paths({'HYPRLAND_INSTANCE_SIGNATURE': 'active', 'WAYLAND_DISPLAY': 'wayland-1',
                       'XDG_DATA_HOME': '/caller/data'})
        instances = [
            {'instance': 'active', 'wl_socket': 'wayland-2', 'pid': 1},
            {'instance': 'other', 'wl_socket': 'wayland-1', 'pid': 2},
            {'instance': 'active', 'wl_socket': 'wayland-1', 'pid': 3},
        ]
        with patch.object(provider.subprocess, 'check_output', return_value=json.dumps(instances)), \
             patch.object(provider, 'process_environment',
                          return_value={'DBUS_SESSION_BUS_ADDRESS': 'unix:path=/bus', 'XDG_SESSION_ID': 'c2',
                                        'XDG_DATA_HOME': '/compositor/data',
                                        'XDG_DATA_DIRS': '/flatpak/exports/share:/usr/share'}) as read:
            provider.inherit_compositor_session(paths)
            read.assert_called_once_with(3)
        self.assertEqual(paths.env['DBUS_SESSION_BUS_ADDRESS'], 'unix:path=/bus')
        self.assertEqual(paths.env['XDG_SESSION_ID'], 'c2')
        self.assertEqual(paths.env['XDG_DATA_DIRS'], '/flatpak/exports/share:/usr/share')
        self.assertEqual(paths.env['XDG_DATA_HOME'], '/caller/data')

    def test_handoff_requires_a_matching_mako_and_queued_sonnet(self):
        paths = Paths({'WAYLAND_DISPLAY': 'wayland-1', 'XDG_RUNTIME_DIR': '/runtime',
                       'DBUS_SESSION_BUS_ADDRESS': 'unix:path=/bus'})
        expected = paths.env
        for environment, queued, current_owner, should_signal in (
                (expected, True, 51, True),
                (dict(expected, XDG_RUNTIME_DIR='/other-session'), True, 51, False),
                (expected, False, 51, False),
                (expected, True, 53, False)):
            with self.subTest(environment=environment, queued=queued, current_owner=current_owner):
                def pid(_paths, name):
                    return 51 if name == provider.NAME else 52 if queued else 53

                with patch.object(provider, 'connection_pid', side_effect=pid) as lookup, \
                     patch.object(provider, 'dbus', return_value="([':1.2'],)"), \
                     patch.object(provider, 'process_environment', return_value=environment), \
                     patch.object(provider.Path, 'resolve', autospec=True,
                                  side_effect=lambda path, **_: Path('/usr/bin/mako')
                                  if path.name == 'exe' else path), \
                     patch.object(os, 'pidfd_open', return_value=99), \
                     patch.object(os, 'close') as close, \
                     patch.object(signal, 'pidfd_send_signal') as send_signal, \
                     patch.object(provider.time, 'sleep'):
                    if current_owner != 51:
                        lookup.side_effect = [51, 52, current_owner]
                    provider.handoff(paths, 52)
                    close.assert_called_once_with(99)
                    if should_signal:
                        send_signal.assert_called_once_with(99, signal.SIGTERM)
                    else:
                        send_signal.assert_not_called()
