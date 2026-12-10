import QtQml
import Quickshell.Hyprland
import Quickshell.Io
import "../core"

QtObject {
    id: root
    property bool enabled: false
    property int count: 0
    property int selectedIndex: -1
    property int previousIndex: -1
    readonly property bool active: expiry.running
    property string pendingWorkspace: ""
    property string queriedWorkspace: ""
    property string outputName: ""

    onEnabledChanged: if (!enabled) {
        pendingWorkspace = "";
        queriedWorkspace = "";
        expiry.stop();
    }

    function queryNext(): void {
        if (!enabled || query.running || !pendingWorkspace) return;
        queriedWorkspace = pendingWorkspace;
        pendingWorkspace = "";
        query.running = true;
    }

    function present(json: string): void {
        const workspace = queriedWorkspace;
        if (!enabled || !workspace || pendingWorkspace) return;
        try {
            const spaces = JSON.parse(json);
            const selected = spaces.find(space => String(space.id) === workspace || space.address === workspace);
            if (!selected || selected.id <= 0) return;
            const siblings = spaces.filter(space => space.id > 0 && space.monitor === selected.monitor)
                .sort((first, second) => first.id - second.id);
            const index = siblings.indexOf(selected);
            const start = Math.min(index - index % Tokens.workspacePageSize,
                Math.max(0, siblings.length - Tokens.workspacePageSize));
            previousIndex = outputName === selected.monitor ? selectedIndex : -1;
            outputName = selected.monitor;
            count = Math.min(Tokens.workspacePageSize, siblings.length);
            selectedIndex = index - start;
            expiry.restart();
        } catch (error) {
            console.warn("Sonnet workspace feedback could not read Hyprland workspaces:", error);
        }
    }

    property Connections events: Connections {
        target: Hyprland
        function onRawEvent(event): void {
            if (!root.enabled || event.name !== "workspacev2") return;
            // Names are reused across outputs. The event and query carry stable identities.
            root.pendingWorkspace = event.data.split(",")[0];
            root.queryNext();
        }
    }

    property Process query: Process {
        command: ["hyprctl", "-j", "workspaces"]
        stdout: StdioCollector {
            onStreamFinished: root.present(text)
        }
        onExited: Qt.callLater(root.queryNext)
    }

    property Timer expiry: Timer {
        interval: Motion.workspaceHold
    }
}
