#!/usr/bin/env python3
"""Run real socket acceptance and idle measurements on an unrestricted Linux host."""
import argparse
import json
import os
import select
from pathlib import Path
import socket
import stat
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]


def wait_for(check, description, timeout=5):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        value = check()
        if value:
            return value
        time.sleep(0.02)  # Test readiness only; production has no polling.
    raise AssertionError(f"timed out: {description}")


def snapshot(pid):
    status = dict(line.split(":", 1) for line in Path(f"/proc/{pid}/status").read_text().splitlines())
    fields = Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()
    switches = 0
    for task in Path(f"/proc/{pid}/task").iterdir():
        for line in (task / "status").read_text().splitlines():
            if line.startswith(("voluntary_ctxt_switches:", "nonvoluntary_ctxt_switches:")):
                switches += int(line.split(":", 1)[1])
    return {
        "ticks": int(fields[11]) + int(fields[12]),
        "rss_kib": int(status["VmRSS"].split()[0]),
        "threads": int(status["Threads"]),
        "switches": switches,
    }


def measure(processes, seconds=10):
    time.sleep(0.5)
    initial = {name: snapshot(p.pid) for name, p in processes.items()}
    start = time.monotonic()
    time.sleep(seconds)
    elapsed = time.monotonic() - start
    result = {}
    for name, p in processes.items():
        last = snapshot(p.pid)
        first = initial[name]
        result[name] = {
            "seconds": elapsed,
            "rss_kib": last["rss_kib"],
            "cpu_percent": (last["ticks"] - first["ticks"]) / os.sysconf("SC_CLK_TCK") / elapsed * 100,
            "context_switch_delta_all_threads": last["switches"] - first["switches"],
            "threads": last["threads"],
        }
    return result


def stop(process):
    if process.poll() is None:
        process.terminate()
        try:
            process.wait(timeout=3)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--qml", action="store_true", help="also require a working Wayland/Hyprland session")
    parser.add_argument("--wal-image", type=Path, help="verify pywal extraction with an existing image")
    parser.add_argument("--seconds", type=float, default=10)
    args = parser.parse_args()
    if args.seconds <= 0:
        parser.error("--seconds must be positive")
    binary = ROOT / "target/release/sonnet"
    if not binary.exists():
        parser.error("run cargo build --release --bins first")
    processes = {}
    with tempfile.TemporaryDirectory(prefix="sonnet-accept-") as temporary:
        base = Path(temporary)
        env = os.environ.copy()
        if args.qml:
            display = env.get("WAYLAND_DISPLAY")
            if not display:
                parser.error("--qml requires a running Wayland session and WAYLAND_DISPLAY")
            if not Path(display).is_absolute():
                desktop_runtime = env.get("XDG_RUNTIME_DIR")
                if not desktop_runtime:
                    parser.error("a relative WAYLAND_DISPLAY requires XDG_RUNTIME_DIR")
                # Wayland supports absolute display paths; keep the real compositor reachable
                # while Sonnet and QuickShell use a private runtime directory for their IPC.
                env["WAYLAND_DISPLAY"] = str(Path(desktop_runtime) / display)
        for key, name in [("XDG_RUNTIME_DIR", "runtime"), ("XDG_CONFIG_HOME", "config"),
                          ("XDG_CACHE_HOME", "cache"), ("XDG_STATE_HOME", "state"), ("XDG_DATA_HOME", "data")]:
            directory = base / name
            directory.mkdir(mode=0o700)
            env[key] = str(directory)
        env["PYWAL_CACHE_DIR"] = str(base / "cache/wal")
        env["SONNET_TRACE"] = "1"
        # The daemon is the library hosted by the sonnet executable.
        log = (base / "daemon.log").open("w+")
        qml_log = (base / "qml.log").open("w+")

        def cli(*arguments, okay=True):
            result = subprocess.run([str(binary), "--json", *arguments], env=env, cwd=ROOT,
                                    text=True, capture_output=True, timeout=8)
            if okay and result.returncode:
                raise AssertionError(result.stderr)
            return json.loads(result.stdout) if okay else result

        def spawn_daemon():
            p = subprocess.Popen([str(binary), "daemon"], env=env, cwd=ROOT, stdout=log, stderr=log)
            processes["sonnet_daemon"] = p
            def ready():
                if p.poll() is not None:
                    raise AssertionError((base / "daemon.log").read_text())
                return (base / "runtime/sonnet.sock").exists()
            wait_for(ready, "daemon socket")
            wait_for(lambda: cli("status"), "daemon status")
            return p

        try:
            daemon = spawn_daemon()
            assert stat.S_IMODE((base / "runtime/sonnet.sock").stat().st_mode) == 0o600
            duplicate = cli("daemon", okay=False)
            assert duplicate.returncode == 1 and "already running" in duplicate.stderr
            assert cli("island", "expanded") == "control-center"
            assert cli("ipc", "island", "get") == "control-center"
            bad_state = cli("island", "invalid-state", okay=False)
            assert bad_state.returncode == 2 and "unknown island state" in bad_state.stderr
            assert cli("run", "examples/ipc_register.lua")
            assert cli("ipc", "example", "add", "20", "22") == 42
            targets = cli("ipc", "list")
            assert {row["origin"] for row in targets} == {"builtin", "lua"}
            completed = subprocess.check_output([str(binary), "__complete", "--json", "ipc", "example", ""],
                                                env=env, text=True, timeout=3)
            assert {"add", "hello"} <= set(completed.splitlines())
            with subprocess.Popen([str(binary), "--json", "subscribe", "island.changed"],
                                  env=env, stdout=subprocess.PIPE) as stream:
                def next_stream_line():
                    assert select.select([stream.stdout], [], [], 3)[0], "timed out reading CLI subscription"
                    return json.loads(stream.stdout.readline())

                try:
                    assert next_stream_line()["snapshot"]["island"] == "control-center"
                    cli("island", "collapsed")
                    assert next_stream_line() == {"version": 1, "event": "island.changed", "data": "collapsed"}
                    cli("island", "expanded")
                finally:
                    stop(stream)

            # A real subscriber verifies snapshots and server-push events independently of QML.
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as subscriber:
                subscriber.settimeout(3)
                subscriber.connect(str(base / "runtime/sonnet.sock"))
                channel = subscriber.makefile("rb")
                subscriber.sendall(json.dumps({"version": 1, "id": 1, "target": "daemon", "fn": "subscribe",
                                              "args": [{"events": ["island.changed", "theme.changed"]}]}).encode() + b"\n")
                assert json.loads(channel.readline())["result"]["island"] == "control-center"
                cli("island", "collapsed")
                assert json.loads(channel.readline())["event"] == "island.changed"
                wal = base / "cache/wal"
                wal.mkdir(parents=True, exist_ok=True)
                (wal / "colors.json").write_text(json.dumps({"special": {"background": "#112233", "foreground": "#eeeeee"},
                                                           "colors": {"color4": "#88aaff"}}))
                assert json.loads(channel.readline())["event"] == "theme.changed"
                channel.close()
            if args.qml:
                qs = subprocess.Popen(["qs", "-p", str(ROOT / "shell"), "--no-color"], env=env,
                                      cwd=ROOT, stdout=qml_log, stderr=qml_log)
                processes["qs"] = qs
                wait_for(lambda: cli("status")["qml_clients"] == 1, "QML handshake")
                cli("island", "expanded")
                wait_for(lambda: 'sonnet event island.changed "control-center"' in (base / "qml.log").read_text(), "QML island event")
                # A light palette produces different semantic colors and proves live Theme bindings.
                if args.wal_image:
                    subprocess.run(["wal", "-n", "-s", "-t", "-e", "-l", "-i", str(args.wal_image.resolve())], env=env, check=True, timeout=60)
                else:
                    (base / "cache/wal/colors.json").write_text(json.dumps({"special": {"background": "#eeeeee", "foreground": "#111111"},
                                                                        "colors": {"color4": "#4466aa"}}))
                wait_for(lambda: "sonnet event theme.changed" in (base / "qml.log").read_text(), "QML live palette event")
                accent = cli("theme", "get")["accent"]
                wait_for(lambda: f"sonnet theme accent {accent}" in (base / "qml.log").read_text(), "Theme.qml accent binding")
                # Crash recovery covers stale socket cleanup and event-driven QML reconnect.
                daemon.kill()
                daemon.wait(timeout=3)
                spawn_daemon()
                wait_for(lambda: cli("status")["qml_clients"] == 1, "QML reconnect after daemon restart")
            elif args.wal_image:
                before = cli("theme", "get")
                subprocess.run(["wal", "-n", "-s", "-t", "-e", "-l", "-i", str(args.wal_image.resolve())], env=env, check=True, timeout=60)
                wait_for(lambda: cli("theme", "get") != before, "pywal palette change")
            cli("reload")
            assert {row["origin"] for row in cli("ipc", "list")} == {"builtin"}
            measurements = measure(processes, args.seconds)
            print(json.dumps({"acceptance": "passed", "qml": args.qml, "pywal_extraction": bool(args.wal_image), "idle": measurements}, indent=2))
        finally:
            for process in processes.values():
                stop(process)
            log.close()
            qml_log.close()


if __name__ == "__main__":
    main()
