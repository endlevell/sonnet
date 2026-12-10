import QtQuick
import Quickshell
import Quickshell.Io
import "../../core"

Scope {
    id: root
    required property string screenName
    required property bool blocked
    property bool shown: false
    property bool surfaceMounted: false
    property bool previewOnArrival: false
    property bool choosingSettings: false
    property string state: "hidden"
    readonly property bool recording: state === "recording" || state === "stopping"
    readonly property bool busy: pending || recording
    property bool paused: false
    property bool fake: false
    property bool pending: false
    property bool cancelPending: false
    property bool selecting: false
    property bool started: false
    property bool stopSent: false
    property bool timedOut: false
    property bool recoveryReady: false
    property bool restoreFileWatching: false
    property var afterStop: null
    property string errorText: ""
    property string settingsError: ""
    property string regionText: ""
    property string outputPath: ""
    property var capabilities: null
    property int capabilitiesId: 0
    property int prepareId: 0
    property int recoveryId: 0
    property int clockId: 0
    property real startedAt: -1
    property real pauseAt: -1
    property real pausedFor: 0
    property real sampledAt: 0
    property real elapsed: 0

    function setShown(value: bool): void {
        if (blocked && value)
            return;
        if (shown === value)
            return;
        shown = value;
        if (value)
            surfaceMounted = true;
        else
            previewOnArrival = false;
        if (!value) {
            choosingSettings = false;
            tick.stop();
        }
        if (!busy)
            state = value ? "spawning" : "despawning";
        if (value && recording)
            sample();
    }

    function settled(visible: bool): void {
        if (!visible)
            surfaceMounted = false;
        if (visible && previewOnArrival) {
            previewOnArrival = false;
            begin(true);
        }
        if (!busy)
            state = visible ? (choosingSettings ? "settings" : "idle") : "hidden";
    }

    function settings(open: bool): void {
        if (busy || blocked)
            return;
        setShown(true);
        choosingSettings = open;
        if (state !== "spawning")
            state = open ? "settings" : "idle";
        if (open) {
            settingsError = "";
            capabilitiesId = Daemon.call("recorder", "capabilities", []);
        }
    }

    function setPreference(key: string, value: var): void {
        Settings.setValue("recorder." + key, value);
    }

    function request(action: string): void {
        switch (action) {
        case "toggle": setShown(!shown); break;
        case "show": setShown(true); break;
        case "hide": setShown(false); break;
        case "settings": settings(true); break;
        case "start": begin(false); break;
        case "preview":
            if (!busy && !blocked && (!shown || state === "spawning")) {
                setShown(true);
                previewOnArrival = true;
            } else {
                begin(true);
            }
            break;
        case "stop": stop(); break;
        case "pause": setPaused(true); break;
        case "resume": setPaused(false); break;
        }
    }

    function begin(preview: bool): void {
        if (busy || blocked)
            return;
        if (!preview && !recoveryReady) {
            fail("Recorder recovery is unavailable. Reconnect Sonnet and try again.");
            return;
        }
        setShown(true);
        choosingSettings = false;
        elapsed = 0;
        paused = false;
        startedAt = -1;
        pauseAt = -1;
        pausedFor = 0;
        sampledAt = 0;
        errorText = "";
        outputPath = "";
        started = false;
        stopSent = false;
        timedOut = false;
        pending = true;
        cancelPending = false;
        fake = preview;
        if (preview) {
            captureStarted();
            return;
        }
        if (Settings.value("recorder.source", "") === "region") {
            regionText = "";
            selecting = true;
            selector.running = true;
        } else {
            prepare(null);
        }
    }

    function prepare(region: var): void {
        prepareId = Daemon.call("recorder", "prepare", [Quickshell.processId, screenName, region]);
        if (!prepareId)
            fail("Sonnet disconnected before the recording could start.");
    }

    function sample(): void {
        if (!clockId && started && state === "recording")
            clockId = Daemon.call("recorder", "clock", []);
    }

    function updateClock(now: real): void {
        if (!started || !recording)
            return;
        if (startedAt < 0)
            startedAt = now;
        sampledAt = now;
        elapsed = Math.max(0, (pauseAt < 0 ? now : pauseAt) - startedAt - pausedFor);
        if (shown && !blocked && !paused && state === "recording") {
            // Re-align after showing or resuming instead of carrying a second counter.
            tick.interval = Math.ceil(1000 - elapsed % 1000) + 10;
            tick.restart();
        }
    }

    function captureStarted(): void {
        if (!fake && Quickshell.watchFiles) {
            restoreFileWatching = true;
            Quickshell.watchFiles = false;
        }
        pending = false;
        started = true;
        state = "recording";
        sample();
    }

    function setPaused(value: bool): void {
        if (state !== "recording" || !started || paused === value || !Daemon.connected)
            return;
        if (!fake) {
            if (!capture.processId)
                return;
            capture.signal(12); // SIGUSR2 on Linux x86-64.
        }
        paused = value;
        if (paused)
            tick.stop();
        // IPC samples are taken at the pause/resume boundary, including when hidden.
        const id = Daemon.call("recorder", "clock", []);
        if (id)
            clockChanges[id] = value;
        else
            applyPause(value, sampledAt);
    }

    property var clockChanges: ({})
    function applyPause(value: bool, now: real): void {
        if (state !== "recording")
            return;
        if (value) {
            pauseAt = now;
        } else if (pauseAt >= 0) {
            pausedFor += Math.max(0, now - pauseAt);
            pauseAt = -1;
        }
        updateClock(now);
    }

    function stop(): void {
        if (selecting) {
            selector.running = false;
            return;
        }
        if (pending) {
            cancelPending = true;
            return;
        }
        if (!started || state === "stopping")
            return;
        if (fake) {
            reset();
            return;
        }
        if (capture.processId) {
            sample();
            tick.stop();
            state = "stopping";
            stopSent = true;
            capture.signal(2); // SIGINT finalizes the output before exit.
            forceStop.start();
        }
    }

    function beforeShellReload(action: var): void {
        if (busy) {
            afterStop = action;
            stop();
        } else {
            action();
        }
    }

    function report(title: string, detail: string): void {
        Quickshell.execDetached(["notify-send", title, detail]);
    }

    function fail(detail: string): void {
        if (!Daemon.call("recorder", "finish", [Quickshell.processId, false, detail]))
            report("Recording failed", detail);
        reset();
        shakeRequested();
    }

    function reset(): void {
        pending = false;
        selecting = false;
        started = false;
        paused = false;
        fake = false;
        clockId = 0;
        tick.stop();
        clockChanges = ({});
        state = shown ? "idle" : "hidden";
        if (blocked && shown) {
            setShown(false);
            settled(false);
        }
        if (restoreFileWatching) {
            restoreFileWatching = false;
            Quickshell.watchFiles = true;
        }
        if (afterStop) {
            const action = afterStop;
            afterStop = null;
            Qt.callLater(action);
        }
    }

    signal shakeRequested()

    function recover(): void {
        if (!recoveryReady && !recoveryId)
            recoveryId = Daemon.call("recorder", "recover", [Quickshell.processId]);
    }

    onBlockedChanged: {
        if (blocked) {
            tick.stop();
            // The loader hides the surface while locked. Keep its visibility intent
            // only for a running capture that was visible when the lock began.
            if (!recording || !shown) {
                setShown(false);
                settled(false);
            }
            if (selecting)
                selector.running = false;
        } else if (shown && recording) {
            sample();
        }
    }
    Component.onCompleted: if (Daemon.connected) recover()
    Component.onDestruction: if (capture.processId) capture.signal(2)

    Connections {
        target: Daemon
        function onConnectedChanged(): void {
            if (Daemon.connected) {
                if (!root.busy)
                    root.recover();
                else
                    root.sample();
            } else {
                root.recoveryId = 0;
                root.clockId = 0;
                tick.stop();
                root.clockChanges = ({});
                root.capabilitiesId = 0;
                root.recoveryReady = false;
                if (root.prepareId) {
                    root.prepareId = 0;
                    root.fail("Sonnet disconnected while preparing the recording.");
                }
            }
        }
        function onEventReceived(name: string, data: var): void {
            if (name === "recorder.requested")
                root.request(data);
        }
        function onResponseReceived(requestId: int, result: var, error: var): void {
            if (requestId === root.recoveryId) {
                root.recoveryId = 0;
                root.recoveryReady = !error;
                if (error)
                    root.report("Recorder recovery failed", error.message);
            } else if (requestId === root.capabilitiesId) {
                root.capabilitiesId = 0;
                root.capabilities = result ?? null;
                root.settingsError = error?.message ?? "";
            } else if (requestId === root.prepareId) {
                root.prepareId = 0;
                if (error || root.blocked) {
                    root.fail(error?.message ?? "The screen locked before capture started.");
                    return;
                }
                if (root.cancelPending) {
                    Daemon.call("recorder", "finish", [Quickshell.processId, false, ""]);
                    root.reset();
                    return;
                }
                root.outputPath = result.path;
                capture.command = result.command;
                capture.running = true;
            } else if (requestId in root.clockChanges) {
                const pause = root.clockChanges[requestId];
                delete root.clockChanges[requestId];
                if (!error)
                    root.applyPause(pause, result);
            } else if (requestId === root.clockId) {
                root.clockId = 0;
                if (!error)
                    root.updateClock(result);
            }
        }
    }

    Timer {
        id: tick
        onTriggered: root.sample()
    }

    Timer {
        id: forceStop
        interval: 5000
        onTriggered: if (capture.processId) {
            root.timedOut = true;
            capture.signal(9);
        }
    }

    Process {
        id: selector
        command: ["slurp", "-f", "%wx%h+%x+%y"]
        stdout: SplitParser { onRead: line => root.regionText = line.trim() }
        onExited: (code, status) => {
            root.selecting = false;
            if (code === 0 && root.regionText && !root.blocked)
                root.prepare(root.regionText);
            else
                root.reset();
        }
        onRunningChanged: if (!running && root.selecting) {
            root.selecting = false;
            root.fail("Could not launch slurp for region capture.");
        }
    }

    Process {
        id: capture
        environment: ({
            SONNET_RECORDER_RUNTIME: Daemon.runtimeDir,
            SONNET_RECORDER_OWNER: String(Quickshell.processId)
        })
        stderr: SplitParser {
            onRead: line => {
                if (line.includes("gsr_kms_client_init: server connected") && capture.processId)
                    Daemon.call("recorder", "track-kms", [Quickshell.processId, capture.processId]);
                if (line.trim())
                    root.errorText = (root.errorText + "\n" + line.trim()).slice(-1600);
            }
        }
        onStarted: root.captureStarted()
        onRunningChanged: if (!running && root.pending && root.outputPath)
            root.fail("Could not launch gpu-screen-recorder. Check that it is installed and executable.")
        onExited: (code, status) => {
            forceStop.stop();
            const success = root.stopSent && code === 0 && status === 0 && !root.timedOut;
            if (!success) {
                root.fail(root.timedOut ? "GPU Screen Recorder did not stop within five seconds and was force-stopped."
                    : root.errorText.trim().slice(-450) || "GPU Screen Recorder exited early (" + code + ").");
            } else {
                if (!Daemon.call("recorder", "finish", [Quickshell.processId, true, ""]))
                    root.report("Recording saved", root.outputPath);
                root.reset();
            }
            if (!root.recoveryReady)
                root.recover();
        }
    }
}
