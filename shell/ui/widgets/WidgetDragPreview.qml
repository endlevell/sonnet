import QtQuick
import Quickshell
import Quickshell.Wayland
import "../../core"
import ".."

PanelWindow {
    id: window
    required property WidgetDesktop editor

    anchors { top: true; right: true; bottom: true; left: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "sonnet-widgets"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region {}

    property real dropProgress: 0

    function beginSettle(): void {
        if (!editor.settling || editor.dragScreen !== screen) return;
        if (Motion.reducedMotion) {
            dropProgress = 1;
            finishSettle();
        } else {
            drop.start();
        }
    }

    function finishSettle(): void {
        if (editor.dragScreen !== screen || !editor.settling || editor.editRequest || dropProgress < 1) return;
        const saved = editor.layout.find(entry => entry.key === editor.carried?.key);
        const target = editor.targetBox;
        if (saved?.output === screen.name && saved.x === target.x && saved.y === target.y
                && saved.w === target.width && saved.h === target.height) editor.cancel();
    }

    Component.onCompleted: beginSettle()
    Connections {
        target: window.editor
        function onSettlingChanged(): void { window.beginSettle(); }
        function onEditRequestChanged(): void { Qt.callLater(window.finishSettle); }
        function onLayoutChanged(): void { Qt.callLater(window.finishSettle); }
    }
    NumberAnimation {
        id: drop
        target: window
        property: "dropProgress"
        from: 0
        to: 1
        duration: Math.round(Motion.widgetSettleDuration / Motion.timeScale)
        easing.type: Easing.OutCubic
        onFinished: window.finishSettle()
    }

    WidgetCard {
        readonly property rect origin: window.editor.floatingBox
        readonly property rect destination: window.editor.targetBox
        x: origin.x + (destination.x - origin.x) * window.dropProgress
        y: origin.y + (destination.y - origin.y) * window.dropProgress
        width: origin.width + (destination.width - origin.width) * window.dropProgress
        height: origin.height + (destination.height - origin.height) * window.dropProgress
        enabled: false
        scale: window.editor.resizing || Motion.reducedMotion ? 1
            : 1 + (Motion.widgetDragScale - 1) * (1 - window.dropProgress)
        kind: window.editor.carried?.kind ?? ""
        player: window.editor.player
        statistics: window.editor.statistics
        spectrum: window.editor.spectrum
        lyricsSource: window.editor.lyricsSource
        lyricsPosition: window.editor.lyricsPosition
    }
}
