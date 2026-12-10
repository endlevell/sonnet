import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import "../../core"

Scope {
    id: root
    required property bool open
    required property bool blocked
    required property bool islandMapped

    property bool direct: false

    readonly property bool selecting: mode !== ""
    readonly property bool compactFrame: !direct && open && (pending !== 0 || shutter.running)
    property int framesBeforeCapture: 0
    readonly property bool awaitingFrame: framesBeforeCapture > 0
    signal compactFrameRequested()
    property string mode: ""
    property string error: ""
    property string originOutput: ""
    property var windows: []
    property bool pickingWindows: false
    property int nextRequest: 0
    property int windowRequest: 0
    property int pending: 0
    property var pendingSource: null
    property int awaitingLayers: 0
    property int ipcRequest: 0
    property bool dragging: false
    property point anchor
    property point pointer
    property string pointerScreen: ""
    property int windowIndex: -1
    readonly property var windowTarget: windows[windowIndex] ?? null
    readonly property var coveringWindows: windowIndex > 0 ? windows.slice(0, windowIndex) : []
    property rect captureBox
    property real shutterProgress: 0
    readonly property rect box: mode === "area" && dragging
        ? Qt.rect(Math.min(anchor.x, pointer.x), Math.min(anchor.y, pointer.y),
            Math.abs(pointer.x - anchor.x), Math.abs(pointer.y - anchor.y))
        : windowTarget ? Qt.rect(windowTarget.at[0], windowTarget.at[1],
            windowTarget.size[0], windowTarget.size[1]) : Qt.rect(0, 0, 0, 0)

    function toggle(): void {
        if (blocked || pending) return;
        shutter.stop();
        if (!open) originOutput = Hyprland.focusedMonitor?.name ?? "";
        if (selecting) stopSelection();
        direct = false;
        Daemon.call("capture", "toggle", []);
    }

    function beginArea(): void {
        if (blocked || pending || !Daemon.connected) return;
        shutter.stop();
        if (selecting) stopSelection();
        direct = !open;
        choose("area");
    }

    function cancelSelection(): void {
        stopSelection();
        direct = false;
    }

    function choose(choice: string): void {
        if ((!open && !direct) || blocked || pending) return;
        error = "";
        if (!Quickshell.screens.length) {
            fail("No display available");
            return;
        }
        if (choice === "screen") {
            const name = originOutput || Hyprland.focusedMonitor?.name;
            const screen = Quickshell.screens.find(output => output.name === name) ?? Quickshell.screens[0];
            commit({mode: "screen", output: screen.name}, Qt.rect(screen.x, screen.y, screen.width, screen.height));
            return;
        }
        mode = choice;
        if (choice === "window") {
            pickingWindows = true;
            windowRequest = ++nextRequest;
            ipcRequest = Daemon.call("capture", "windows", [windowRequest]);
            if (!ipcRequest) fail("Sonnet is disconnected");
        }
    }

    function move(x: real, y: real, output: string): void {
        pointer = Qt.point(x, y);
        pointerScreen = Quickshell.screens.find(screen => x >= screen.x && y >= screen.y
            && x < screen.x + screen.width && y < screen.y + screen.height)?.name ?? output;
        if (mode === "window") {
            windowIndex = windows.findIndex(item => x >= item.at[0] && y >= item.at[1]
                && x < item.at[0] + item.size[0] && y < item.at[1] + item.size[1]);
        }
    }

    function press(x: real, y: real, output: string): void {
        if (!selecting) return;
        move(x, y, output);
        if (mode === "area") {
            anchor = pointer;
            dragging = true;
        }
    }

    function release(x: real, y: real, output: string): void {
        if (!selecting) return;
        move(x, y, output);
        if (mode === "area") {
            const region = box;
            if (region.width < Tokens.captureMinimum || region.height < Tokens.captureMinimum) {
                dragging = false;
                return;
            }
            const left = Math.floor(region.x);
            const top = Math.floor(region.y);
            const width = Math.ceil(region.x + region.width) - left;
            const height = Math.ceil(region.y + region.height) - top;
            commit({mode: "area", x: left, y: top, width: width, height: height},
                Qt.rect(left, top, width, height));
        } else if (windowTarget) {
            commit({mode: "window", id: windowTarget.stableId}, box);
        }
    }

    function stopSelection(): void {
        mode = "";
        dragging = false;
        windowIndex = -1;
        windows = [];
        windowRequest = 0;
        pickingWindows = false;
        pointerScreen = "";
    }

    function commit(source: var, rect: rect): void {
        if (blocked || (!open && !direct) || pending) return;
        shutter.stop();
        awaitingLayers = selectionOverlays.instances.filter(panel => panel.backingWindowVisible).length;
        // A frame move and a screencopy request travel over different Wayland
        // connections. Let the compositor process the first compact buffer.
        framesBeforeCapture = !direct && islandMapped ? 2 : 0;
        pendingSource = source;
        pending = ++nextRequest;
        captureBox = rect;
        stopSelection();
        if (awaitingLayers || awaitingFrame) captureDeadline.restart();
        if (awaitingFrame) compactFrameRequested();
        submit();
    }

    function framePresented(): void {
        if (!awaitingFrame) return;
        framesBeforeCapture--;
        if (awaitingFrame) compactFrameRequested();
        else submit();
    }

    function submit(): void {
        if (!pendingSource || blocked || awaitingFrame || awaitingLayers > 0) return;
        captureDeadline.stop();
        const source = pendingSource;
        pendingSource = null;
        ipcRequest = Daemon.call("capture", direct ? "save-area" : "save", [source, pending]);
        if (!ipcRequest) fail("Sonnet is disconnected");
    }

    function fail(message: string): void {
        const notify = direct && message.length > 0;
        pending = 0;
        pendingSource = null;
        captureDeadline.stop();
        framesBeforeCapture = 0;
        awaitingLayers = 0;
        stopSelection();
        direct = false;
        error = message;
        if (notify) Quickshell.execDetached(["notify-send", "--app-name=Sonnet", "Screenshot failed", message]);
    }

    onOpenChanged: {
        if (!open) {
            stopSelection();
            originOutput = "";
            direct = false;
        } else {
            error = "";
            if (!originOutput) originOutput = Hyprland.focusedMonitor?.name ?? "";
        }
    }
    onBlockedChanged: {
        if (blocked) {
            fail("");
            shutter.stop();
            if (open) Daemon.call("island", "set", ["collapsed"]);
        }
    }

    Connections {
        target: Hyprland
        enabled: root.pendingSource !== null
        function onRawEvent(event: HyprlandEvent): void {
            if (event.name === "closelayer" && event.data === "sonnet-capture-selection" && root.awaitingLayers > 0) {
                root.awaitingLayers--;
                root.submit();
            }
        }
    }

    Timer {
        id: captureDeadline
        interval: Motion.captureFrameTimeout + (root.awaitingFrame && !Motion.reducedMotion
            ? Math.round(Motion.captureRetractBudget / Math.min(1, Motion.timeScale)) : 0)
        onTriggered: {
            if (root.awaitingFrame) {
                root.fail("The island frame was unavailable. Try again.");
            } else {
                // The daemon verifies overlay visibility if a close event was missed.
                root.awaitingLayers = 0;
                root.submit();
            }
        }
    }

    Connections {
        target: Daemon
        function onConnectedChanged(): void {
            if (!Daemon.connected) root.fail("");
        }
        function onResponseReceived(id: int, _result: var, responseError: var): void {
            if (id === root.ipcRequest && responseError && (root.pickingWindows || root.pending))
                root.fail(responseError.message);
        }
        function onEventReceived(name: string, data: var): void {
            if (name === "capture.windows" && root.mode === "window" && data.request === root.windowRequest) {
                if (data.error) {
                    root.fail(data.error);
                } else {
                    root.windows = data.windows;
                    root.pickingWindows = false;
                    root.move(root.pointer.x, root.pointer.y, root.pointerScreen);
                }
            } else if (name === "capture.finished" && data.request === root.pending) {
                if (data.error) {
                    root.fail(data.error);
                } else {
                    if ((root.open || root.direct) && !root.blocked) shutter.restart();
                    root.pending = 0;
                    root.direct = false;
                }
            }
        }
    }

    NumberAnimation {
        id: shutter
        target: root
        property: "shutterProgress"
        from: 0
        to: 1
        duration: Math.round((Motion.reducedMotion ? Motion.captureReducedShutter : Motion.captureShutter) / Motion.timeScale)
    }

    Variants {
        id: selectionOverlays
        model: root.selecting ? Quickshell.screens : []
        delegate: PanelWindow {
            required property ShellScreen modelData
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "sonnet-capture-selection"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            CaptureSelection {
                anchors.fill: parent
                output: modelData
                mode: root.mode
                desktopBox: root.box
                coveringWindows: root.coveringWindows
                pointer: root.pointer
                pointerHere: root.pointerScreen === output.name
                busy: root.pickingWindows
                hasWindows: root.windows.length > 0
                onMoved: (x, y) => root.move(x, y, output.name)
                onPressed: (x, y) => root.press(x, y, output.name)
                onReleased: (x, y) => root.release(x, y, output.name)
                onCancelled: root.cancelSelection()
                onPointerLeft: {
                    if (root.pointerScreen === output.name) root.pointerScreen = "";
                }
            }
        }
    }

    Variants {
        model: shutter.running ? Quickshell.screens.filter(screen =>
            root.captureBox.x < screen.x + screen.width && root.captureBox.y < screen.y + screen.height
            && root.captureBox.x + root.captureBox.width > screen.x
            && root.captureBox.y + root.captureBox.height > screen.y) : []
        delegate: PanelWindow {
            required property ShellScreen modelData
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            mask: Region {}
            WlrLayershell.namespace: "sonnet-capture-shutter"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            CaptureShutter {
                x: root.captureBox.x - modelData.x
                y: root.captureBox.y - modelData.y
                width: root.captureBox.width
                height: root.captureBox.height
                progress: root.shutterProgress
            }
        }
    }
}
