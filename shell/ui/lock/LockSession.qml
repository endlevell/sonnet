import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Pam
import Quickshell.Wayland
import "../../core"

Scope {
    id: root
    enum Phase { Unlocked, Locking, Locked, Checking, Failed, Unlocking }
    required property var islandGeometry

    property int phase: LockSession.Unlocked
    property bool preview: false
    property int testBackdropIndex: -1
    readonly property list<url> testBackdrops: [
        Qt.resolvedUrl("preview/dark.jpg"),
        Qt.resolvedUrl("preview/bright.jpg"),
        Qt.resolvedUrl("preview/color.jpg")
    ]
    readonly property url testBackdrop: testBackdropIndex >= 0 ? testBackdrops[testBackdropIndex] : ""

    property bool started: false
    property bool entered: false
    property bool capsLock: false
    property bool queuedSubmit: false
    property var origin: ({})
    property var typed: []
    property int dotCount: 0
    property bool replied: false
    property bool pamGranted: false
    property bool releaseFrame: false
    property string errorText: ""
    property string focusedName: ""
    readonly property bool active: phase !== LockSession.Unlocked
    readonly property bool hideIsland: started && active
    readonly property var focusScreen: Quickshell.screens.find(screen => screen.name === focusedName)
        ?? Quickshell.screens[0] ?? null
    readonly property string clockText: Qt.formatDateTime(clock.date, "hh:mm")
    readonly property string wallpaper: wallpaperPath.loaded ? wallpaperPath.text().replace(/\r?\n$/, "") : ""
    readonly property bool checking: phase === LockSession.Checking
    readonly property bool failed: phase === LockSession.Failed
    readonly property bool returning: phase === LockSession.Unlocking

    function start(previewOnly: bool, cycleBackdrops: bool): void {
        if (active && !preview) {
            if (!previewOnly && returning) {
                releaseFrame = false;
                pamGranted = false;
                clearInput();
                motion.cancel();
                phase = LockSession.Locked;
            }
            return;
        }
        if (preview && previewOnly) return;
        if (preview) reset();
        origin = islandGeometry;
        focusedName = Hyprland.focusedMonitor?.name ?? origin.screen ?? "";
        preview = previewOnly;
        testBackdropIndex = cycleBackdrops ? 0 : -1;
        entered = false;
        started = false;
        phase = LockSession.Locking;
        if (previewOnly) {
            previewDeadline.start();
        } else {
            hold.watchBeforeLock = Quickshell.watchFiles;
            Quickshell.watchFiles = false;
            hold.engaged = true;
            Qt.callLater(checkAcquired);
        }
    }

    function checkAcquired(): void {
        if (hold.engaged && !secureLock.locked) {
            // The compositor declined the request. No session lock is ours here.
            hold.engaged = false;
            Quickshell.watchFiles = hold.watchBeforeLock;
            reset();
            console.warn("Sonnet could not acquire the compositor session lock");
        }
    }

    function begin(): void {
        if (phase !== LockSession.Locking || started) return;
        previewDeadline.stop();
        motion.play(false);
        started = true;
        if (!preview) keyState.running = true;
    }

    function clearInput(): void {
        typed.fill("");
        typed.length = 0;
        dotCount = 0;
        queuedSubmit = false;
    }

    function reset(): void {
        clearInput();
        started = false;
        entered = false;
        replied = false;
        pamGranted = false;
        releaseFrame = false;
        errorText = "";
        phase = LockSession.Unlocked;
        preview = false;
        testBackdropIndex = -1;
    }

    function keyPressed(event: var): void {
        event.accepted = true;
        const enter = event.key === Qt.Key_Return || event.key === Qt.Key_Enter;
        if (preview) {
            if ((enter || event.key === Qt.Key_Escape) && !event.isAutoRepeat) {
                if (phase === LockSession.Locking) queuedSubmit = true;
                else if (phase === LockSession.Locked) beginReturn();
            }
            return;
        }
        if (phase !== LockSession.Locking && phase !== LockSession.Locked) return;
        if (enter) {
            if (!event.isAutoRepeat && typed.length) {
                if (phase === LockSession.Locking) queuedSubmit = true;
                else authenticate();
            }
        } else if (event.key === Qt.Key_Backspace) {
            if (typed.length) {
                typed[typed.length - 1] = "";
                typed.pop();
                dotCount = typed.length;
            }
            queuedSubmit = false;
        } else if (event.key === Qt.Key_Escape) {
            clearInput();
        } else if (event.text && !/[\u0000-\u001f\u007f]/.test(event.text)) {
            for (const character of event.text) {
                if (typed.length === 256) break;
                typed.push(character);
            }
            dotCount = typed.length;
            errorText = "";
        }
    }

    function authenticate(): void {
        if (preview || !secureLock.secure || phase !== LockSession.Locked || !typed.length) return;
        phase = LockSession.Checking;
        replied = false;
        if (!pam.start()) fail("Authentication unavailable");
    }

    function fail(message: string): void {
        clearInput();
        errorText = message;
        phase = LockSession.Failed;
        failure.restart();
    }

    function beginReturn(): void {
        if (!preview && !pamGranted) return;
        origin = islandGeometry;
        motion.play(true);
        phase = LockSession.Unlocking;
    }

    function finishMotion(): void {
        if (phase === LockSession.Locking) {
            entered = true;
            phase = LockSession.Locked;
            if (queuedSubmit) {
                queuedSubmit = false;
                if (preview) beginReturn();
                else authenticate();
            }
        } else if (phase === LockSession.Unlocking) {
            if (preview) {
                reset();
            } else if (pamGranted && secureLock.secure) {
                releaseFrame = true;
            }
        }
    }

    function finishAuthorizedUnlock(): void {
        // Only the PAM grant authorizes release. Present the last lock frame before consuming it.
        if (!releaseFrame || !pamGranted || preview || !secureLock.secure
            || phase !== LockSession.Unlocking) return;
        reset();
        hold.engaged = false;
        Quickshell.watchFiles = hold.watchBeforeLock;
    }

    PersistentProperties {
        id: hold
        reloadableId: "sonnet-lock-hold"
        property bool engaged: false
        property bool watchBeforeLock: true
        onReloaded: {
            if (engaged) {
                root.origin = root.islandGeometry;
                root.focusedName = Hyprland.focusedMonitor?.name ?? "";
                root.phase = LockSession.Locked;
                root.started = true;
                root.entered = true;
                Quickshell.watchFiles = false;
                keyState.running = true;
            }
        }
    }

    WlSessionLock {
        id: secureLock
        reloadableId: "sonnet-session-lock"
        locked: hold.engaged
        onSecureChanged: { if (secure) root.begin(); }
        onLockedChanged: { if (!locked) Qt.callLater(root.checkAcquired); }
        surface: WlSessionLockSurface {
            id: lockWindow
            color: Tokens.lockBaseColor
            LockScene {
                anchors.fill: parent
                output: lockWindow.screen
                session: root
                track: motion
            }
        }
    }

    Variants {
        model: root.preview ? Quickshell.screens : []
        delegate: PanelWindow {
            id: testWindow
            required property ShellScreen modelData
            screen: modelData
            anchors { top: true; left: true; right: true; bottom: true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "sonnet-lock-preview"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            LockScene {
                anchors.fill: parent
                output: testWindow.modelData
                session: root
                track: motion
                onSnapshotReady: { if (output === root.focusScreen) root.begin(); }
            }
        }
    }

    PamContext {
        id: pam
        configDirectory: Quickshell.shellPath("pam")
        config: "sonnet-lock"
        onPamMessage: {
            if (!responseRequired) return;
            if (root.preview || root.phase !== LockSession.Checking || !secureLock.secure
                || root.replied || responseVisible) {
                abort();
                root.fail("Authentication unavailable");
                return;
            }
            root.replied = true;
            try {
                respond(root.typed.join(""));
            } finally {
                root.typed.fill("");
                root.typed.length = 0;
            }
        }
        onCompleted: result => {
            if (root.preview || root.phase !== LockSession.Checking) return;
            if (result === PamResult.Success && root.replied && secureLock.secure) {
                root.pamGranted = true;
                root.beginReturn();
            } else {
                root.fail(result === PamResult.Failed || result === PamResult.MaxTries
                    ? "Incorrect password" : "Authentication unavailable");
            }
        }
    }

    LockTimeline { id: motion; onFinished: root.finishMotion() }
    SystemClock { id: clock; enabled: root.active; precision: SystemClock.Minutes }
    Timer {
        interval: Motion.lockPreviewBackdropTime
        repeat: true
        running: root.preview && root.testBackdropIndex >= 0 && root.phase === LockSession.Locked
        onTriggered: root.testBackdropIndex = (root.testBackdropIndex + 1) % root.testBackdrops.length
    }
    Timer { id: previewDeadline; interval: Motion.lockBackdropTime; onTriggered: root.begin() }
    Timer {
        id: failure
        interval: Math.round(Motion.lockFailureTime / Motion.timeScale)
        onTriggered: { if (root.phase === LockSession.Failed) root.phase = LockSession.Locked; }
    }

    FileView {
        id: wallpaperPath
        path: root.active
            ? (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/hypr/wallpaper"
            : ""
        printErrors: false
        preload: true
    }

    Process {
        id: keyState
        command: ["hyprctl", "-j", "devices"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.capsLock = JSON.parse(text).keyboards.some(keyboard => keyboard.main && keyboard.capsLock);
                } catch (_) {}
            }
        }
    }

    function updateCapsLock(): void {
        if (active && !preview) keyState.running = true;
    }

    Connections {
        target: Daemon
        function onEventReceived(name: string, _data: var): void {
            if (name === "lock.requested") root.start(false, false);
            else if (name === "lock.preview-requested") root.start(true, false);
            else if (name === "lock.preview-test-requested") root.start(true, true);
        }
    }
}
