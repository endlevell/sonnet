#!/usr/bin/env python3
"""Render the real island, check reversible motion, and capture fixture screenshots."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
from acceptance import ROOT, measure, stop, wait_for


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--measure", action="store_true")
    parser.add_argument("--native", action="store_true", help="render the transition on the current Wayland display")
    parser.add_argument("--output", type=Path, default=Path("/tmp/sonnet-island-preview"))
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    captures = ["compact", "opening", "outgoing", "reversing", "expanded", "light-expanded", "narrow-unavailable", "charging", "battery-empty", "battery-full"]
    for name in captures:
        (args.output / f"{name}.png").unlink(missing_ok=True)
    with tempfile.TemporaryDirectory(prefix="sonnet-island-") as temporary:
        base = Path(temporary)
        shell = base / "shell"
        for folder in ["core", "ui"]:
            shutil.copytree(ROOT / "shell" / folder, shell / folder)
        shutil.copytree(ROOT / "assets", base / "assets")
        source = (ROOT / "tests/island.qml").read_text().replace('"../shell/core"', '"core"').replace('"../shell/ui"', '"ui"')
        (shell / "shell.qml").write_text(source)
        env = os.environ.copy()
        if args.native:
            display = env.get("WAYLAND_DISPLAY")
            if not display:
                parser.error("--native requires WAYLAND_DISPLAY")
            if not Path(display).is_absolute():
                display = str(Path(env["XDG_RUNTIME_DIR"]) / display)
        for key in ["XDG_RUNTIME_DIR", "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "XDG_STATE_HOME", "XDG_DATA_HOME"]:
            directory = base / key.lower()
            directory.mkdir(mode=0o700)
            env[key] = str(directory)
        env["SONNET_CAPTURE_DIR"] = str(args.output.resolve())
        if args.native:
            env.update(QT_QPA_PLATFORM="wayland", QT_QUICK_BACKEND="rhi", WAYLAND_DISPLAY=display)
        else:
            env.update(QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software")
        with (base / "qs.log").open("w") as log:
            process = subprocess.Popen(["qs", "-p", str(shell), "--no-color"], env=env, stdout=log, stderr=log)
            try:
                def ready():
                    logs = (base / "qs.log").read_text()
                    if any(error in logs for error in ["SONNET_ISLAND_FAIL", "ReferenceError", "TypeError", "Failed to load configuration", "Sonnet could not read icon", "Sonnet could not render icon"]):
                        raise AssertionError(logs)
                    if process.poll() is not None:
                        raise AssertionError(logs)
                    return "SONNET_ISLAND_PASS" in logs
                wait_for(ready, "island motion and rendering proof", timeout=8)
                for name in captures:
                    wait_for(lambda: (args.output / f"{name}.png").exists(), name)
                print("Island render, reversal, reduced motion, lazy unload, and narrow states: passed")
                if args.measure:
                    renderer = "native Wayland/RHI" if args.native else "offscreen software"
                    print(json.dumps({"scope": f"{renderer} island with fixture data", "idle": measure({"qs": process})}, indent=2))
                print((base / "qs.log").read_text())
            finally:
                stop(process)
    print(f"Screenshots: {args.output.resolve()}")


if __name__ == "__main__":
    main()
