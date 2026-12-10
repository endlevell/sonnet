#!/usr/bin/env python3
"""Check QML singleton bindings offscreen, with optional partial idle measurement."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
from acceptance import ROOT, measure, stop, wait_for


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--measure", action="store_true")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="sonnet-qml-") as temporary:
        base = Path(temporary)
        shutil.copytree(ROOT / "shell/core", base / "core")
        (base / "shell.qml").write_text((ROOT / "tests/qml_foundation.qml").read_text().replace('"../shell/core"', '"core"'))
        env = os.environ.copy()
        for key in ["XDG_RUNTIME_DIR", "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "XDG_STATE_HOME", "XDG_DATA_HOME"]:
            path = base / key.lower()
            path.mkdir(mode=0o700)
            env[key] = str(path)
        env["QT_QPA_PLATFORM"] = "offscreen"
        with (base / "qs.log").open("w") as log:
            qs = subprocess.Popen(["qs", "-p", str(base), "--no-color"], env=env, stdout=log, stderr=log)
            try:
                wait_for(lambda: "SONNET_QML_FOUNDATION_PASS" in (base / "qs.log").read_text(), "QML singleton proof")
                print("QML singleton bindings and event dispatch: passed")
                if args.measure:
                    import json
                    print(json.dumps({"scope": "disconnected offscreen singletons only; no PanelWindow", "idle": measure({"qs": qs})}, indent=2))
                logs = (base / "qs.log").read_text()
                if any(text in logs for text in ["ReferenceError", "TypeError", "Failed to load configuration"]):
                    raise AssertionError(logs)
                print(logs)
            finally:
                stop(qs)


if __name__ == "__main__":
    main()
