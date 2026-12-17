#!/usr/bin/env python3
"""Exercise the desktop adapters, IPC, and spring transition using private providers."""
import argparse
from contextlib import ExitStack
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

from acceptance import ROOT, measure, stop, wait_for


PROVIDER = r"""#!/usr/bin/env python3
import json, os, sys, time
from pathlib import Path

tool = Path(sys.argv[0]).name
args = sys.argv[1:]
state_path = Path(os.environ['SONNET_TEST_PROVIDERS'])
state = json.loads(state_path.read_text())
wifi_uuid = 'e0adf29e-f3e7-4997-82ea-415444046320'

if tool == 'nmcli':
    if args == ['radio', 'wifi']:
        print('enabled' if state['wifi'] else 'disabled')
    elif args[:2] == ['radio', 'wifi']:
        state['wifi'] = args[-1] == 'on'
    elif args[-2:] == ['device', 'status']:
        if state.get('wired'):
            print('en-test:ethernet:connected:Wired test')
        if state['wifi']:
            print('wl-test:wifi:connected:Studio 5G')
    elif 'NAME,UUID,TYPE,DEVICE' in args:
        if not state.get('saved_wifi_forgotten'):
            dev = 'wl-test' if state.get('saved_wifi_connected') else '--'
            print(r'Studio\:Saved:' + wifi_uuid + ':802-11-wireless:' + dev)
        print('Wired:165e008c-6f7c-49bb-a0c3-38bc90984d3f:802-3-ethernet:en-test')
    elif 'connection' in args:
        assert args[-2:] == ['uuid', wifi_uuid]
        if 'up' in args:
            assert '--ask' not in args
            state['saved_wifi_connected'] = True
        elif 'delete' in args:
            state['saved_wifi_forgotten'] = True
            state['saved_wifi_connected'] = False
        else:
            sys.exit(1)
    elif args[-3:] == ['device', 'disconnect', 'wl-test']:
        state['saved_wifi_connected'] = False
    elif 'IN-USE,SSID,BSSID,SIGNAL,SECURITY,DEVICE' in args:
        print(r'*:Studio 5G:00\:11\:22\:33\:44\:55:88:WPA2:wl-test')
        flag = '*' if state.get('test_wifi_connected') else ''
        print(flag + r':Guest\:5G:00\:11\:22\:33\:44\:56:76:WPA2:wl-test')
    elif 'connect' in args:
        if '--ask' not in args or sys.stdin.readline().strip() != 'fixture-passphrase':
            sys.exit(1)
        assert 'fixture-passphrase' not in args
        state['test_wifi_connected'] = True
    else:
        print('yes:Studio 5G')
elif tool == 'ip':
    if '-6' in args:
        print('[]')
    else:
        routes = []
        if state.get('wired'):
            routes.append({'dev': 'en-test', 'metric': 100})
        if state['wifi']:
            routes.append({'dev': 'wl-test', 'metric': 600})
        print(json.dumps(routes))
elif tool == 'bluetoothctl':
    if args == ['show']:
        print('Powered: yes' if state['bluetooth'] else 'Powered: no')
    elif args[:1] == ['devices']:
        if state.get('bluetooth_forgotten'):
            pass
        elif args[-1] == 'Paired' or (args[-1] == 'Connected' and state.get('test_bluetooth_connected')):
            print('Device 00:11:22:33:44:57 Fixture Headphones')
        elif args == ['devices']:
            print('Device 00:11:22:33:44:58 Nearby Speaker')
    elif 'remove' in args:
        assert args[-1] == '00:11:22:33:44:57'
        state['bluetooth_forgotten'] = True
        print('Device has been removed')
    elif args[:1] == ['info']:
        print('Connected: ' + ('yes' if state.get('test_bluetooth_connected') else 'no'))
    elif 'connect' in args:
        state['test_bluetooth_connected'] = True
        print('Connection successful')
    elif 'disconnect' in args:
        state['test_bluetooth_connected'] = False
        print('Disconnection successful')
    else:
        state['bluetooth'] = args[-1] == 'on'
        print('Changing power succeeded')
elif tool == 'wpctl':
    if args[0] == 'get-volume':
        if state.get('slow'): time.sleep(.35)
        print('Volume: %.2f%s' % (state['volume'] / 100, ' [MUTED]' if state['muted'] else ''))
    elif args[0] == 'set-volume':
        if args[-1] == '13%': sys.exit(1)
        state['volume'] = int(args[-1][:-1])
    else:
        state['muted'] = args[-1] == '1'
elif tool == 'powerprofilesctl':
    if args == ['list'] and not state.get('profiles_unavailable'):
        for profile in ('balanced', 'power-saver'):
            marker = '*' if profile == state.get('profile', 'balanced') else ' '
            print(f'{marker} {profile}:\n    Driver: fixture')
    elif args == ['set', 'power-saver'] and not state.get('refuse_profile'):
        state['profile'] = 'power-saver'
    else:
        sys.exit(1)
elif tool == 'pactl':
    if args == ['subscribe']:
        with state_path.with_suffix('.events').open() as events:
            for line in events:
                print(line.rstrip(), flush=True)
        sys.exit(0)
    if args == ['-f', 'json', 'list', 'sinks']:
        print(json.dumps([{
            'name': 'fixture', 'description': 'Built-in Audio',
            'active_port': state.get('port', 'speaker'),
            'ports': [{'name': port, 'description': label, 'availability': 'available'}
                      for port, label in [('speaker', 'Speakers'), ('headphone', 'Headphones')]]
        }]))
    elif args == ['-f', 'json', 'list', 'sink-inputs']:
        print(json.dumps([{
            'index': 42, 'mute': state.get('app_muted', False),
            'properties': {'application.name': 'Fixture Music'},
            'volume': {'mono': {'value': round(state.get('app_volume', 60) * 65536 / 100)}}
        }] if state.get('app_present', True) else []))
    elif args == ['get-default-sink']:
        print('fixture')
    elif args[:2] == ['set-sink-port', 'fixture']:
        state['port'] = args[-1]
    elif args == ['set-default-sink', 'fixture']:
        pass
    elif args[:2] == ['set-sink-input-volume', '42']:
        state['app_volume'] = int(args[-1][:-1])
    elif args[:2] == ['set-sink-input-mute', '42']:
        state['app_muted'] = args[-1] == '1'
    else:
        sys.exit(1)
elif tool == 'hyprctl':
    if args[1:] == ['identity', 'get']:
        print('false' if state['night'] else 'true')
    else:
        state['night'] = args[1] == 'temperature'
        print('ok')
elif tool == 'curl':
    sys.exit(1)

if json.loads(state_path.read_text()) != state:
    temp = state_path.with_suffix('.next')
    temp.write_text(json.dumps(state))
    temp.replace(state_path)
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--measure", action="store_true")
    parser.add_argument("--output", type=Path, default=Path("/tmp/sonnet-control-center.png"))
    args = parser.parse_args()
    capture = args.output.resolve()
    capture.unlink(missing_ok=True)
    busy_capture = Path(f"{capture}.busy.png")
    busy_capture.unlink(missing_ok=True)
    notification_capture = Path(f"{capture}.notification.png")
    notification_capture.unlink(missing_ok=True)
    binary = ROOT / "target/release/sonnet"

    with tempfile.TemporaryDirectory(prefix="sonnet-control-") as temporary, ExitStack() as fixtures:
        base = Path(temporary)
        bus = subprocess.Popen(["dbus-daemon", "--session", "--nofork", "--print-address=1"],
                               stdout=subprocess.PIPE, text=True)
        fixtures.callback(stop, bus)
        address = bus.stdout.readline().strip()
        assert address
        env = dict(os.environ, DBUS_SESSION_BUS_ADDRESS=address)
        for key in ["XDG_RUNTIME_DIR", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_STATE_HOME"]:
            directory = base / key.lower()
            directory.mkdir(mode=0o700)
            env[key] = str(directory)
        tools = base / "bin"
        tools.mkdir()
        shim = tools / "provider"
        shim.write_text(PROVIDER)
        shim.chmod(0o700)
        for name in ["nmcli", "ip", "bluetoothctl", "wpctl", "hyprctl", "curl", "pactl", "powerprofilesctl"]:
            (tools / name).symlink_to(shim)
        providers = base / "providers.json"
        mixer_events = providers.with_suffix(".events")
        os.mkfifo(mixer_events)
        providers.write_text(json.dumps({
            "wifi": True, "bluetooth": True, "night": False,
            "volume": 62, "muted": False,
        }))
        env.update(PATH=f"{tools}:{env['PATH']}", QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
                   SONNET_CAPTURE_FILE=str(capture), SONNET_TEST_PROVIDERS=str(providers))
        config = base / "shell"
        for folder in ["core", "ui"]:
            shutil.copytree(ROOT / "shell" / folder, config / folder)
        shutil.copytree(ROOT / "assets", base / "assets")
        (config / "shell.qml").write_text((ROOT / "tests/control_center.qml").read_text()
                                          .replace('"../shell/core"', '"core"').replace('"../shell/ui"', '"ui"'))

        def call(*parts, valid=True):
            result = subprocess.run([binary, "--json", *parts], env=env, text=True, capture_output=True, timeout=5)
            if not valid:
                assert result.returncode != 0, result.stdout
                return None
            assert not result.returncode, result.stderr
            return json.loads(result.stdout)

        def probe(method, *values):
            return subprocess.check_output(["qs", "ipc", "-p", config, "call", "probe", method, *map(str, values)],
                                           env=env, text=True, timeout=5)

        def notification_motion():
            state = json.loads(probe("notificationMotion"))
            return state["empty"], {card["id"]: card for card in state["cards"]}

        def notify(title, body, *flags):
            return int(subprocess.check_output(["notify-send", "--app-name=Calendar", "--print-id",
                                                *flags, title, body], env=env, text=True, timeout=5))

        def notification_service_ready():
            result = subprocess.run([
                "gdbus", "call", "--session", "--dest", "org.freedesktop.Notifications",
                "--object-path", "/org/freedesktop/Notifications",
                "--method", "org.freedesktop.Notifications.GetServerInformation"],
                env=env, capture_output=True, text=True, timeout=5)
            return result.returncode == 0 and "Sonnet" in result.stdout

        def update(fn, *values, **expected):
            call("ipc", "control", fn, *map(json.dumps, values))
            return wait_for(lambda: (snapshot if not (snapshot := call("ipc", "control", "get"))["busy"]
                                     and all(snapshot[key] == value for key, value in expected.items()) else None), fn)

        with (base / "daemon.log").open("w") as daemon_log, (base / "qs.log").open("w") as qs_log:
            daemon = subprocess.Popen([binary, "daemon"], env=env, stdout=daemon_log, stderr=daemon_log)
            qml = None
            try:
                wait_for(lambda: (Path(env["XDG_RUNTIME_DIR"]) / "sonnet.sock").exists(), "daemon socket")
                qml = subprocess.Popen(["qs", "-p", config, "--no-color"], env=env, stdout=qs_log, stderr=qs_log)
                wait_for(lambda: call("status")["qml_clients"] == 1, "QML connection")
                assert call("ipc", "island", "get") == "collapsed"
                wait_for(notification_service_ready, "Sonnet D-Bus name")
                expired_id = notify("Quick alert", "The banner expires", "--expire-time=150")
                wait_for(lambda: call("ipc", "notification", "get") is None
                         and [item["id"] for item in call("ipc", "control", "get")["notifications"]] == [expired_id],
                         "expired banner stays in Control Center")
                transient_id = notify("Progress", "Temporary", "--expire-time=150", "--hint=boolean:transient:true")
                assert transient_id > 0
                wait_for(lambda: call("ipc", "notification", "get") is None
                         and [item["id"] for item in call("ipc", "control", "get")["notifications"]] == [expired_id],
                         "transient notification stays out of history")
                notification_id = notify("Design review", "Starts in 10 minutes.", "--expire-time=0")
                assert notify("Design review", "Starts in 5 minutes.", "--expire-time=0",
                              f"--replace-id={notification_id}") == notification_id

                def banner_settled():
                    state = json.loads(probe("state"))
                    return state["mode"] == "notification" and state["notification"]["body"] == "Starts in 5 minutes." \
                        and not state["moving"] and state["width"] == 288 and state["height"] == 56

                wait_for(banner_settled, "notification banner fits the existing island")
                probe("captureNotification")
                wait_for(notification_capture.exists, "notification capture")
                call("ipc", "control", "set", "volume", "20", valid=False)
                call("ipc", "control", "toggle")
                wait_for(lambda: (state if (state := json.loads(probe("state")))["moving"]
                                  and 28 < state["height"] <= state["controlHeight"] + 12 else None), "spring expansion")
                wait_for(lambda: (state if (state := json.loads(probe("state")))["loaded"]
                                  and not state["moving"] and state["volume"] == 62 else None), "settled control center")
                control_layout = json.loads(probe("state"))
                assert control_layout["gap"] == 8 and control_layout["notificationHeight"] > 140, control_layout
                state = call("ipc", "control", "get")
                assert state["wifi"] and state["bluetooth"] and state["network"] == "Studio 5G", state
                assert state["network_transport"] == "wifi", state
                call("ipc", "motion", "set", json.dumps({"timeScale": 0.25}))
                assert state["power_profile"] == "balanced", state
                call("ipc", "control", "set", "power_profile", "performance", valid=False)
                probe("openBattery")
                def battery_entering():
                    pane = json.loads(probe("batteryPane"))
                    return pane["reading"] and 0 < pane["opacity"] < 1 and 0 < pane["base"] < 1

                wait_for(battery_entering, "battery pane crossfade")
                wait_for(lambda: json.loads(probe("batteryPane"))["opacity"] == 1, "battery pane settled")
                assert not json.loads(probe("batteryPane"))["performance"]
                wait_for(lambda: not json.loads(probe("state"))["moving"], "battery island settles")
                assert json.loads(probe("batteryPane"))["menuFits"]
                probe("captureBattery", "battery")
                if args.measure:
                    print("Battery & Power open:", json.dumps(measure({"daemon": daemon, "qs": qml})))
                providers.write_text(json.dumps(dict(json.loads(providers.read_text()), refuse_profile=True)))
                probe("selectPowerSaver")
                wait_for(lambda: call("ipc", "control", "get")["error"] == "Power profile could not be changed",
                         "power profile failure reported")
                assert call("ipc", "control", "get")["power_profile"] == "balanced"
                providers.write_text(json.dumps(dict(json.loads(providers.read_text()), refuse_profile=False)))
                probe("selectPowerSaver")
                wait_for(lambda: json.loads(probe("batteryPane"))["saver"], "confirmed power profile selection")
                providers.write_text(json.dumps(dict(json.loads(providers.read_text()), profiles_unavailable=True)))
                update("refresh", power_profiles=[], power_profile=None, error=None)
                assert not json.loads(probe("batteryPane"))["saver"]
                probe("captureBattery", "battery-unavailable")
                probe("closeBattery")
                wait_for(lambda: not json.loads(probe("batteryPane"))["loaded"], "battery pane released after exit")
                probe("openMixer")
                def mixer_in_motion():
                    motion = json.loads(probe("mixerMotion"))
                    return motion if 0 < motion["mixer"] < 1 and 0 < motion["base"] < 1 and motion["x"] > 0 else None

                wait_for(mixer_in_motion, "Control Center and mixer crossfade with a horizontal offset")
                wait_for(lambda: json.loads(probe("mixerState")) == [60, False, False], "mixer shows app and output")
                wait_for(lambda: 0 < (json.loads(probe("mixerMotion"))["stream"] or 0) < 1, "mixer row reveals")
                probe("setAppVolume", 25)
                wait_for(lambda: json.loads(probe("mixerState")) == [25, False, False], "mixer app volume")
                probe("muteApp")
                wait_for(lambda: json.loads(probe("mixerState")) == [25, True, False], "mixer app mute")
                probe("selectHeadphones")
                wait_for(lambda: json.loads(probe("mixerState")) == [25, True, True], "mixer switches ports")
                probe("captureMixer")
                fixture_state = json.loads(providers.read_text())
                fixture_state["app_present"] = False
                providers.write_text(json.dumps(fixture_state))
                with os.fdopen(os.open(mixer_events, os.O_WRONLY | os.O_NONBLOCK), "w") as events:
                    events.write("Event 'remove' on sink-input #42\n")
                    events.flush()
                    wait_for(lambda: json.loads(probe("mixerState")) == [None, None, True], "mixer follows stream removal")
                    probe("closeMixer")
                    wait_for(mixer_in_motion, "Back reverses the mixer transition")
                    wait_for(lambda: json.loads(probe("mixerState")) is None, "closed mixer unloads")
                call("ipc", "motion", "set", json.dumps({"timeScale": None}))
                assert [item["id"] for item in state["notifications"]] == [notification_id, expired_id]
                state = update("dismiss", expired_id)
                assert state["notifications"] == [{"id": notification_id, "app": "Calendar", "summary": "Design review",
                                                   "body": "Starts in 5 minutes."}], state
                notification_tile = json.loads(probe("tiles"))
                assert notification_tile["network_label"] == "Wi-Fi" and notification_tile["network_asset"] == "control/wifi.svg"
                assert notification_tile["gamemode_label"] == "GameMode" and notification_tile["gamemode_asset"] == "control/gamemode.svg"
                assert notification_tile["body"] == "Starts in 5 minutes." and notification_tile["battery"] == "battery/battery_6.svg"
                for level in range(7):
                    assert probe("batteryVariant", str(round(level * 100 / 7)), "true", "false", "false").strip() == f"battery/battery_{level}.svg"
                for percent, available, charging, plugged_in, suffix in (
                        (100, "true", "false", "false", ""), (50, "true", "true", "false", "_charging"),
                        (97, "true", "false", "true", "_charging"), (0, "false", "false", "true", "_alert")):
                    assert probe("batteryVariant", str(percent), available, charging, plugged_in).strip() == f"battery/battery{suffix}.svg"
                fixture_state = json.loads(providers.read_text())
                fixture_state["wired"] = True
                providers.write_text(json.dumps(fixture_state))
                update("refresh", wifi=True, network_transport="ethernet")
                wait_for(lambda: json.loads(probe("tiles"))["network_asset"] == "control/ethernet.svg", "Ethernet tile")
                probe("openRadio", "wifi")
                wait_for(lambda: not (radio := call("ipc", "control", "get"))["busy"]
                         and (radio["radio"] or {}).get("kind") == "wifi", "Wi-Fi details")
                saved_id = "e0adf29e-f3e7-4997-82ea-415444046320"
                def radio_items():
                    return call("ipc", "control", "get")["radio"]["items"]

                def radio_entry(identifier):
                    return next((row for row in radio_items() if row["id"] == identifier), None)

                assert radio_entry(saved_id)["name"] == "Studio:Saved"
                assert radio_entry(saved_id)["saved"]
                assert all(row["name"] != "Wired" for row in radio_items())
                wait_for(lambda: float(probe("radioOpacity")) == 1, "Wi-Fi panel fully visible")
                probe("captureRadio", "wifi")
                if args.measure:
                    print("Wi-Fi panel open:", json.dumps(measure({"daemon": daemon, "qs": qml})), flush=True)
                probe("radioConnect", saved_id)
                wait_for(lambda: radio_entry(saved_id)["connected"], "reconnect by saved UUID")
                assert not update("radio", "disconnect", saved_id)["radio"]["password_for"]
                update("set", "wifi", False, wifi=False)
                assert radio_entry(saved_id)["saved"]
                call("ipc", "control", "radio", "connect", saved_id, valid=False)
                update("set", "wifi", True, wifi=True)
                probe("radioForget", saved_id)
                wait_for(lambda: probe("radioForgetPrompt").strip() == "true", "forget confirmation")
                probe("radioBack")
                assert radio_entry(saved_id)["saved"]
                probe("radioForget", saved_id)
                probe("radioConfirmForget")
                wait_for(lambda: radio_entry(saved_id) is None, "forget saved network")
                wifi_id = "00:11:22:33:44:56"
                call("ipc", "control", "radio", "forget", wifi_id, valid=False)
                radio = update("radio", "connect", wifi_id)["radio"]
                assert radio["password_for"] == wifi_id
                wait_for(lambda: probe("passwordPrompt").strip() == "true", "Wi-Fi password prompt")
                radio = update("radio", "connect", wifi_id, "fixture-passphrase")["radio"]
                assert radio["password_for"] is None
                assert any(item["name"] == "Guest:5G" and item["connected"] for item in radio["items"])
                probe("closeRadio")
                wait_for(lambda: call("ipc", "control", "get")["radio"] is None, "close Wi-Fi details")

                probe("openRadio", "bluetooth")
                wait_for(lambda: not (radio := call("ipc", "control", "get"))["busy"]
                         and (radio["radio"] or {}).get("kind") == "bluetooth", "Bluetooth details")
                device_id = "00:11:22:33:44:57"
                assert radio_entry(device_id)["paired"]
                wait_for(lambda: float(probe("radioOpacity")) == 1, "Bluetooth panel fully visible")
                probe("captureRadio", "bluetooth")
                assert update("radio", "connect", device_id)["radio"]["items"][0]["connected"]
                assert not update("radio", "disconnect", device_id)["radio"]["items"][0]["connected"]
                probe("radioForget", device_id)
                probe("radioConfirmForget")
                wait_for(lambda: radio_entry(device_id) is None, "forget paired Bluetooth device")
                probe("closeRadio")
                wait_for(lambda: call("ipc", "control", "get")["radio"] is None, "close Bluetooth details")
                probe("capture")
                wait_for(capture.exists, "control center capture")
                fixture_state["wired"] = False
                providers.write_text(json.dumps(fixture_state))
                update("refresh", wifi=True, network_transport="wifi")
                probe("pressSound")
                probe("releaseSound", 37)
                wait_for(lambda: call("ipc", "control", "get")["volume"] == 37, "slider release commits")
                fixture_state = json.loads(providers.read_text())
                fixture_state["slow"] = True
                providers.write_text(json.dumps(fixture_state))
                probe("pressSound")
                assert call("ipc", "control", "refresh")["busy"]
                wait_for(lambda: json.loads(probe("state"))["busy"], "slider overlaps refresh")
                probe("captureBusy")
                wait_for(busy_capture.exists, "busy control center capture")
                wait_for(lambda: not json.loads(probe("state"))["busy"], "refresh settles during drag")
                probe("releaseSound", 80)
                assert int(probe("soundValue")) == call("ipc", "control", "get")["volume"] == 37
                assert call("ipc", "control", "refresh")["busy"]
                wait_for(lambda: json.loads(probe("state"))["busy"], "busy slider gesture")
                probe("pressSound")
                probe("releaseSound", 80)
                wait_for(lambda: not json.loads(probe("state"))["busy"], "refresh settles after release")
                assert int(probe("soundValue")) == call("ipc", "control", "get")["volume"] == 37
                fixture_state["slow"] = False
                providers.write_text(json.dumps(fixture_state))
                update("set", "focus", True, focus=True)
                call("ipc", "motion", "set", json.dumps({"timeScale": 0.25}))
                silent_id = notify("Muted by Focus", "Still in the list.", "--expire-time=0")
                assert call("ipc", "notification", "get") is None

                def arriving():
                    _, cards = notification_motion()
                    card = cards.get(silent_id)
                    return card and 0 < card["opacity"] < 1 and card["scale"] < 1 and cards[notification_id]["opacity"] == 1

                wait_for(arriving, "new notification fades and scales in while retained card stays opaque")
                wait_for(lambda: (state if (state := json.loads(probe("state")))["notificationRows"] == 2
                                  and state["notificationRowsFit"] and state["height"] == control_layout["height"]
                                  and not state["moving"] and all(card["opacity"] == 1
                                      for card in notification_motion()[1].values()) else None),
                         "both notification cards fit at the shared height")
                probe("dismissNotification", silent_id)

                def leaving():
                    _, cards = notification_motion()
                    card = cards.get(silent_id)
                    return (card and 0 < card["opacity"] < 1 and card["scale"] < 1
                            and card["summary"] == "Muted by Focus" and not card["enabled"]
                            and cards[notification_id]["y"] > 0 and cards[notification_id]["opacity"] == 1)

                wait_for(leaving, "dismissed card retains content during exit and the survivor slides")
                wait_for(lambda: set(notification_motion()[1]) == {notification_id}, "exiting card is destroyed")
                update("set", "night_light", True, night_light=True)
                update("set", "wifi", False, wifi=False, network=None)
                update("set", "bluetooth", False, bluetooth=False)
                update("set", "volume", 31, volume=31)
                probe("clickVolumeIcon")
                wait_for(lambda: (state if (state := call("ipc", "control", "get"))["muted"]
                                  and not state["busy"] and state["volume"] == 31 else None), "volume icon mutes")
                update("dismiss", notification_id, notifications=[])
                wait_for(lambda: 0 < notification_motion()[0] < 1, "empty state crossfades after final dismissal")
                wait_for(lambda: notification_motion() == (1, {}), "empty state settles with no cards")
                call("ipc", "motion", "set", json.dumps({"timeScale": None}))
                update("set", "volume", 13, volume=31, error="Sound could not be changed")
                call("ipc", "control", "set", "volume", "101", valid=False)
                call("ipc", "control", "set", "unknown", "true", valid=False)
                call("ipc", "control", "set", "gamemode", "1", valid=False)
                call("ipc", "control", "dismiss", str(notification_id), valid=False)
                update("refresh", error=None)

                history_capture = Path(f"{capture}.history.png")
                history_capture.unlink(missing_ok=True)
                calendar_id = notify("Team calendar", "Updated the meeting time", "--expire-time=150",
                                     "--hint=string:desktop-entry:fixture.calendar")
                update_id = notify("System updates", "Three packages are available", "--app-name=Software",
                                   "--expire-time=150")
                assert calendar_id != update_id
                wait_for(lambda: call("ipc", "notification", "get") is None, "history seed expiry")
                action_sender = subprocess.Popen([
                    "notify-send", "--app-name=Fixture Calendar", "--hint=string:desktop-entry:fixture.calendar",
                    "--action=default=Open event", "--action=snooze=Snooze", "Design review",
                    "Starts in 10 minutes.",
                ], env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
                fixtures.callback(stop, action_sender)

                def grouped_history():
                    groups = call("ipc", "notification", "history")
                    return groups if len(groups) == 2 and [group["app"] for group in groups] == [
                        "Fixture Calendar", "Software"] else None

                groups = wait_for(grouped_history, "desktop entry groups renamed apps")
                action_id = groups[0]["items"][0]["id"]
                assert [entry["id"] for entry in groups[0]["items"]] == [action_id, calendar_id]
                assert groups[1]["items"][0]["id"] == update_id
                assert groups[0]["items"][1]["actions"] == []
                assert not call("ipc", "notification", "invoke", str(action_id), "missing")
                assert not call("ipc", "notification", "invoke", str(calendar_id), "default")

                probe("openHistory")
                wait_for(lambda: int(probe("historyRows")) == 5
                         and float(probe("historyOpacity")) == 1
                         and probe("historyActionReady", action_id, "snooze").strip() == "true"
                         and probe("historyActionFits", action_id, "snooze").strip() == "true",
                         "history view renders grouped notifications and available actions")
                probe("captureRadio", "history")
                wait_for(history_capture.exists, "history capture")
                if args.measure:
                    print("Notification history open:", json.dumps(measure({"daemon": daemon, "qs": qml})))
                probe("invokeHistoryAction", action_id, "snooze")
                out, error = action_sender.communicate(timeout=5)
                assert action_sender.returncode == 0 and out.strip() == "snooze", (out, error)
                wait_for(lambda: probe("historyActionReady", action_id, "snooze").strip() == "false",
                         "closed action is removed from the retained notification")
                assert not call("ipc", "notification", "invoke", str(action_id), "snooze")
                probe("clearHistory")
                assert grouped_history()
                probe("confirmClearHistory")
                wait_for(lambda: call("ipc", "notification", "history") == []
                         and int(probe("historyRows")) == 0, "clear history removes all groups")
                probe("closeHistory")
                wait_for(lambda: int(probe("historyRows")) == -1, "history unloads on Back")

                call("ipc", "control", "toggle")
                wait_for(lambda: 28 < (state := json.loads(probe("state")))["height"] < state["controlHeight"]
                         and state["moving"], "spring retract")
                call("ipc", "control", "toggle")
                wait_for(lambda: (state := json.loads(probe("state")))["loaded"] and not state["moving"], "spring reversal")
                if args.measure:
                    print("Control open:", json.dumps(measure({"daemon": daemon, "qs": qml})))
                probe("reduce")
                call("ipc", "motion", "set", json.dumps({"timeScale": 0.25}))
                probe("openMixer")
                def reduced_mixer_fade():
                    motion = json.loads(probe("mixerMotion"))
                    return 0 < motion["mixer"] < 1 and motion["x"] == 0

                wait_for(reduced_mixer_fade, "reduced motion fades without sideways travel")
                probe("closeMixer")
                wait_for(lambda: not json.loads(probe("mixerMotion"))["active"], "reduced-motion mixer unloads")
                call("ipc", "motion", "set", json.dumps({"timeScale": None}))
                call("ipc", "control", "toggle")
                wait_for(lambda: (state := json.loads(probe("state")))["height"] == 28 and not state["loaded"], "immediate reduced-motion retract")
                if args.measure:
                    print("Collapsed:", json.dumps(measure({"daemon": daemon, "qs": qml})))

                logs = (base / "qs.log").read_text()
                assert not any(error in logs for error in ["TypeError", "ReferenceError", "Failed to load", "Cannot assign", "could not render", "could not read icon"]), logs
                print("Control center IPC, provider actions, grouped history and actions, dismissal, morph, reversal, and reduced motion passed.")
                print(f"Capture: {capture}")
            finally:
                if qml is not None:
                    stop(qml)
                stop(daemon)


if __name__ == "__main__":
    main()
