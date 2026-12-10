import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "core"
import "ui"
import "ui/widgets"

ShellRoot {
    WidgetDesktop {
        id: desktopWidgets
        libraryOutput: panel.screen?.name ?? ""
        available: Daemon.connected
        editing: Daemon.islandState === "widgets"
    }
    PanelWindow {
        id: panel
        screen: Quickshell.screens[0]
        anchors.top: true
        implicitWidth: Tokens.islandMaxWidth + Motion.horizontalHeadroom * 2
        implicitHeight: Tokens.islandMaxHeight + Motion.verticalHeadroom
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: desktopWidgets.editing ? WlrLayer.Overlay : WlrLayer.Top
        WlrLayershell.keyboardFocus: desktopWidgets.editing ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand
        mask: Region { item: island }
        DynamicIsland {
            id: island
            anchors.horizontalCenter: parent.horizontalCenter
            widgets: desktopWidgets.editing
            widgetSession: desktopWidgets
            widgetOrigin: Qt.point(panel.screen.x + Math.round((panel.screen.width - panel.width) / 2),
                panel.screen.y + panel.margins.top)
            outputName: panel.screen.name
            widthLimit: Tokens.islandMaxWidth
            onCollapseRequested: Daemon.call("island", "set", ["collapsed"])
        }
    }
    IpcHandler {
        target: "widgetProbe"
        function inspect(): string {
            return JSON.stringify({
                mode: island.mode, width: island.width, height: island.height,
                moving: island.transitioning, dragging: desktopWidgets.dragging, settling: desktopWidgets.settling,
                dropProgress: desktopWidgets.dropProgress,
                closingOutputs: desktopWidgets.closingOutputs,
                target: desktopWidgets.targetBox, screens: Quickshell.screens.map(screen =>
                    ({name:screen.name, x:screen.x, y:screen.y, width:screen.width, height:screen.height})),
                layout: desktopWidgets.layout, editRequest: desktopWidgets.editRequest, error: desktopWidgets.error,
                statistics: desktopWidgets.statistics
            });
        }
        function add(kind: string): void { desktopWidgets.add(kind, panel.screen.name); }
        function drag(kind: string): void {
            desktopWidgets.beginLibrary(kind, Qt.point(panel.screen.x + 150, panel.screen.y + 90));
        }
        function drop(x: int, y: int): void { desktopWidgets.release(Qt.point(x, y)); }
        function movePointer(x: int, y: int): void { desktopWidgets.move(Qt.point(x, y)); }
        function cancelDrag(): void { desktopWidgets.cancel(); }
        function resize(extra: int): void {
            const entry = desktopWidgets.layout[0];
            const screen = Quickshell.screens.find(output => output.name === entry.output);
            const x = screen.x + entry.x + entry.w - 2;
            const y = screen.y + entry.y + entry.h - 2;
            desktopWidgets.beginPlaced(entry, screen, Qt.point(x, y), true);
            desktopWidgets.release(Qt.point(x + extra, y + extra));
        }
        function undo(): void { desktopWidgets.undo(); }
        function remove(): void { desktopWidgets.remove(desktopWidgets.layout[0].key); }
        function capture(path: string): void { island.grabToImage(result => result.saveToFile(path)); }
    }
}
