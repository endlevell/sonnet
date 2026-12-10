#!/usr/bin/env python3
"""Exercise widget placement with the real daemon and QuickShell Wayland renderer."""
import json
import os
from pathlib import Path
import subprocess
import tempfile

from acceptance import ROOT, measure, stop, wait_for


def main():
    live = Path(os.environ["XDG_RUNTIME_DIR"])
    display = str(live / os.environ["WAYLAND_DISPLAY"])
    binary = ROOT / "target/release/sonnet"
    with tempfile.TemporaryDirectory(prefix="sonnet-widgets-") as temporary:
        base = Path(temporary)
        env = dict(os.environ, WAYLAND_DISPLAY=display,
                   QT_QPA_PLATFORM="wayland", QSG_USE_SIMPLE_ANIMATION_DRIVER="1")
        for key in ["XDG_RUNTIME_DIR", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_STATE_HOME"]:
            directory = base / key.lower()
            directory.mkdir(mode=0o700)
            env[key] = str(directory)
        config = base / "shell"
        config.mkdir()
        for folder in ["core", "ui"]:
            (config / folder).symlink_to(ROOT / "shell" / folder)
        (base / "assets").symlink_to(ROOT / "assets")
        (config / "shell.qml").write_text((ROOT / "tests/widget_editor.qml").read_text())
        processes = []
        with (base / "fixture.log").open("w") as log:
            def run(*args):
                return subprocess.check_output(args, env=env, text=True, timeout=5)

            def ipc(*args):
                return json.loads(run(binary, "--json", "ipc", *args))

            def probe(name, *args):
                return run("qs", "ipc", "-p", config, "call", "widgetProbe", name, *map(str, args))

            def view():
                return json.loads(probe("inspect"))

            try:
                daemon = subprocess.Popen([binary, "daemon"], env=env, stdout=log, stderr=log)
                processes.append(daemon)
                wait_for(lambda: (Path(env["XDG_RUNTIME_DIR"]) / "sonnet.sock").exists(), "daemon socket")
                qml = subprocess.Popen(["qs", "--no-color", "-p", config], env=env, stdout=log, stderr=log)
                processes.append(qml)
                wait_for(lambda: json.loads(run(binary, "--json", "status"))["qml_clients"] == 1, "renderer connection")

                assert ipc("island", "widgets") == "widgets"
                initial = wait_for(lambda: (state if (state := view())["mode"] == "widgets"
                                            and not state["moving"] and state["statistics"].get("memory") else None),
                                   "expanded widget shelf and system statistics")
                screen = initial["screens"][-1]
                probe("capture", "/tmp/sonnet-widget-library.png")
                probe("drag", "clock")
                assert view()["dragging"]
                probe("drop", screen["x"] + 393, screen["y"] + 520)
                wait_for(lambda: 0 < view()["dropProgress"] < 1, "intermediate widget drop frame")
                placed = wait_for(lambda: (state if len((state := view())["layout"]) == 1
                                           and not state["editRequest"] else None), "snapped placement")
                clock, = placed["layout"]
                assert clock["output"] == screen["name"] and clock["x"] % 24 == clock["y"] % 24 == 0, clock
                wait_for(lambda: not view()["settling"], "drop spring hands off to the saved widget")

                assert ipc("island", "widgets") == "collapsed"
                wait_for(lambda: not view()["closingOutputs"], "editor releases before reopening")
                assert ipc("island", "widgets") == "widgets"
                wait_for(lambda: (state := view())["mode"] == "widgets" and not state["moving"],
                         "reopened widget shelf")
                assert view()["layout"] == [clock]
                probe("resize", 56)
                resized = wait_for(lambda: (state if (state := view())["layout"][0]["w"] > clock["w"]
                                            and not state["editRequest"] else None), "resize")
                assert resized["layout"][0]["h"] > clock["h"]
                wait_for(lambda: not view()["settling"], "resize settles before undo")
                probe("undo")
                wait_for(lambda: view()["layout"] == [clock], "undo resize")
                probe("add", "music")
                wait_for(lambda: len(view()["layout"]) == 2, "add from the shelf")
                probe("remove")
                wait_for(lambda: len(view()["layout"]) == 1, "remove widget")
                probe("undo")
                wait_for(lambda: len(view()["layout"]) == 2, "undo remove")
                probe("add", "lyrics")
                wait_for(lambda: any(entry["kind"] == "lyrics" for entry in view()["layout"]), "add lyrics from the shelf")
                assert ipc("island", "widgets") == "collapsed"
                assert view()["closingOutputs"], "the desktop surface must survive the toolbar's retract"
                wait_for(lambda: (state := view())["mode"] == "compact" and not state["moving"], "normal desktop")
                wait_for(lambda: not view()["closingOutputs"], "toolbar retract releases its edit layers")
                saved = Path(env["XDG_CONFIG_HOME"]) / "sonnet" / "settings.json"
                wait_for(lambda: saved.exists() and len(json.loads(saved.read_text())["widgets.layout"]) == 3,
                         "persist placements")
                if os.environ.get("SONNET_WIDGET_MEASURE") == "1":
                    print(json.dumps(measure({"daemon": daemon, "qs": qml}, 8)))
                logs = (base / "fixture.log").read_text()
                assert not any(error in logs for error in ("TypeError", "ReferenceError", "Cannot assign",
                                                           "Binding loop", "Failed to load configuration")), logs
                print("Widget library, placement, resize, undo, removal and persistence passed.")
            except Exception:
                print((base / "fixture.log").read_text())
                raise
            finally:
                for process in reversed(processes):
                    stop(process)


if __name__ == "__main__":
    main()
