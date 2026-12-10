#!/usr/bin/env python3
"""Exercise the native QML and power IPC with private, non-destructive command fixtures."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

from acceptance import ROOT, measure, stop, wait_for

DUMMY = """#!/usr/bin/env python3
import json, os, sys, time
from pathlib import Path
name = Path(sys.argv[0]).name
if name == 'curl':
    sys.exit(1)
args = sys.argv[1:]
log = Path(os.environ['SONNET_TEST_POWER_LOG'])
with log.open('a') as output:
    output.write(json.dumps([name, *args]) + '\\n')
if 'reboot' in args:
    time.sleep(.3)
if 'poweroff' in args:
    sys.exit(1)
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--measure", action="store_true")
    parser.add_argument("--output", type=Path, default=Path("/tmp/sonnet-power-preview"))
    args = parser.parse_args()
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    for name in ("menu", "confirm"):
        (output / f"{name}.png").unlink(missing_ok=True)

    with tempfile.TemporaryDirectory(prefix="sonnet-power-") as temp:
        base = Path(temp)
        env = os.environ.copy()
        for key in ("XDG_RUNTIME_DIR", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_STATE_HOME"):
            directory = base / key.lower()
            directory.mkdir(mode=0o700)
            env[key] = str(directory)
        fake_bin = base / "bin"
        fake_bin.mkdir()
        stub = fake_bin / "session-command"
        stub.write_text(DUMMY)
        stub.chmod(0o700)
        for name in ("hyprctl", "loginctl", "curl"):
            (fake_bin / name).symlink_to(stub)
        command_log = base / "commands.jsonl"
        command_log.touch()
        env.update(PATH=f"{fake_bin}:{env['PATH']}", QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
                   SONNET_CAPTURE_DIRECTORY=str(output), SONNET_TEST_POWER_LOG=str(command_log))
        env.pop("SONNET_REDUCED_MOTION", None)
        config = base / "shell"
        for folder in ("core", "ui"):
            shutil.copytree(ROOT / "shell" / folder, config / folder)
        shutil.copytree(ROOT / "assets", base / "assets")
        (config / "shell.qml").write_text((ROOT / "tests/power_menu.qml").read_text()
                                          .replace('"../shell/core"', '"core"').replace('"../shell/ui"', '"ui"'))

        binary = ROOT / "target/release/sonnet"

        def call(*parts, valid=True):
            result = subprocess.run([binary, "--json", *parts], env=env, text=True, capture_output=True, timeout=5)
            if not valid:
                assert result.returncode != 0, result.stdout
                return None
            assert result.returncode == 0, result.stderr
            return json.loads(result.stdout)

        def power(fn, *params, **options):
            return call("ipc", "power", fn, *params, **options)

        def probe(*parts):
            return subprocess.check_output(["qs", "ipc", "-p", config, "call", "probe", *parts], env=env, text=True, timeout=5)

        def state():
            return json.loads(probe("state"))

        def commands():
            return [json.loads(line) for line in command_log.read_text().splitlines()]

        def island():
            return call("ipc", "island", "get")

        with (base / "daemon.log").open("w") as daemon_log, (base / "qs.log").open("w") as qs_log:
            daemon = subprocess.Popen([binary, "daemon"], env=env, stdout=daemon_log, stderr=daemon_log)
            qml = None
            try:
                wait_for(lambda: (Path(env["XDG_RUNTIME_DIR"]) / "sonnet.sock").exists(), "daemon socket")
                power("toggle")
                power("select", "lock")
                power("confirm", "lock", valid=False)
                assert power("get")["prompt"] == "lock"
                power("toggle")
                qml = subprocess.Popen(["qs", "-p", config, "--no-color"], env=env, stdout=qs_log, stderr=qs_log)
                wait_for(lambda: call("status")["qml_clients"] == 1, "QML connection")

                power("select", "lock", valid=False)
                power("toggle")
                wait_for(lambda: 168 < state()["width"] < 320, "animated expansion")
                wait_for(lambda: (s if not (s := state())["moving"] and s["loaded"] and s["width"] == 320 and s["height"] == 104 else None), "settled menu")
                probe("capture", "menu")
                wait_for(lambda: (output / "menu.png").exists(), "menu capture")
                power("confirm", "reboot", valid=False)
                power("confirm", "lock", valid=False)
                probe("choose", "Lock")
                wait_for(lambda: state()["power"].get("prompt") == "lock", "lock asks for confirmation")
                assert commands() == []
                def prompt_in_motion():
                    s = state()
                    return 0 < s["buttonsOpacity"] < s["titleOpacity"] and not s["tilesEnabled"] and not s["confirmEnabled"]
                wait_for(prompt_in_motion, "prompt title and buttons animate while outgoing tiles are disabled")
                probe("choose", "Cancel")
                wait_for(lambda: state()["power"].get("prompt") is None, "cancel lock")
                wait_for(lambda: state()["tilesOpacity"] == 1 and state()["buttonsOpacity"] == 0, "tile transition settles after reversal")
                power("select", "suspend", valid=False)
                probe("choose", "Reboot")
                wait_for(lambda: (s if (s := state())["power"].get("prompt") == "reboot" and s["cancelFocused"] else None), "confirmation focuses Cancel")
                wait_for(lambda: state()["confirmEnabled"], "confirmation is enabled after entrance")
                probe("capture", "confirm")
                wait_for(lambda: (output / "confirm.png").exists(), "confirmation capture")
                power("confirm", "logout", valid=False)
                probe("choose", "Cancel")
                wait_for(lambda: state()["power"].get("prompt") is None, "cleared confirmation")
                assert commands() == []

                power("select", "reboot")
                call("island", "launcher")
                call("island", "power-menu")
                power("confirm", "reboot", valid=False)
                assert commands() == []
                for name, expected in (("reboot", ["loginctl", "--no-ask-password", "reboot"]),
                                       ("logout", ["hyprctl", "dispatch", "hl.dsp.exit()"])):
                    assert power("select", name)["prompt"] == name
                    assert power("confirm", name)["busy"]
                    wait_for(lambda: island() == "collapsed", f"successful {name} handoff")
                    assert commands()[-1] == expected
                    power("toggle")

                power("select", "shutdown")
                power("confirm", "shutdown")
                wait_for(lambda: power("get")["error"], "failed shutdown feedback")
                assert commands()[-1] == ["loginctl", "--no-ask-password", "poweroff"]
                assert island() == "power-menu"
                wait_for(lambda: state()["height"] == 128, "inline error height")

                power("select", "reboot")
                power("confirm", "reboot")
                call("island", "collapsed")
                power("toggle")
                wait_for(lambda: not power("get")["busy"], "old command completion")
                assert island() == "power-menu"
                assert commands()[-1] == ["loginctl", "--no-ask-password", "reboot"]
                before_lock = commands()
                assert state()["lockRequests"] == 0
                probe("choose", "Lock")
                wait_for(lambda: state()["confirmEnabled"], "lock confirmation is ready")
                probe("choose", "Lock")
                wait_for(lambda: state()["lockRequests"] == 1, "native lock request")
                assert commands() == before_lock
                wait_for(lambda: island() == "collapsed", "lock collapses current menu")
                wait_for(lambda: not state()["loaded"], "power pane unload")
                power("toggle")
                wait_for(lambda: state()["loaded"] and not state()["moving"], "settled reopened menu")
                if args.measure:
                    print("Power open:", json.dumps(measure({"daemon": daemon, "qs": qml})))
                probe("reduce")
                power("select", "lock")
                wait_for(lambda: (s := state())["power"].get("prompt") == "lock" and s["cancelFocused"], "reduced-motion prompt")
                s = state()
                assert s["tilesOpacity"] == 0 and s["titleOpacity"] == 1 and s["buttonsOpacity"] == 1 and s["confirmEnabled"], s
                power("cancel")
                wait_for(lambda: state()["tilesOpacity"] == 1 and state()["buttonsOpacity"] == 0, "reduced-motion back to tiles")
                power("cancel")
                wait_for(lambda: (s if (s := state())["height"] == 28 and not s["loaded"] else None), "immediate reduced motion")
                if args.measure:
                    print("Collapsed:", json.dumps(measure({"daemon": daemon, "qs": qml})))

                logs = (base / "qs.log").read_text()
                assert not any(error in logs for error in ("ReferenceError", "TypeError", "Failed to load", "Cannot assign", "could not read icon", "could not render icon")), logs
                print("Power menu rendering, confirmation, command mapping, failures, and reduced motion passed.")
                print(f"Captures: {output}")
            finally:
                if qml is not None:
                    stop(qml)
                stop(daemon)


if __name__ == "__main__":
    main()
