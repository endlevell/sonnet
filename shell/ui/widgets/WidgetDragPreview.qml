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

    function finishSettle(): void {
        if (editor.dragScreen === screen && editor.settling && !editor.editRequest
                && !settleX.moving && !settleY.moving && !settleScale.running) editor.cancel();
    }

    Connections {
        target: window.editor
        function onSettlingChanged(): void { Qt.callLater(window.finishSettle); }
        function onEditRequestChanged(): void { Qt.callLater(window.finishSettle); }
    }

    WidgetCard {
        readonly property rect box: window.editor.settling ? window.editor.targetBox : window.editor.floatingBox
        x: box.x
        y: box.y
        width: box.width
        height: box.height
        enabled: false
        scale: window.editor.dragging && !window.editor.resizing && !Motion.reducedMotion
            ? Motion.launcherSelectedScale : 1
        kind: window.editor.carried?.kind ?? ""
        player: window.editor.player
        statistics: window.editor.statistics
        spectrum: window.editor.spectrum
        lyricsSource: window.editor.lyricsSource
        lyricsPosition: window.editor.lyricsPosition

        IslandBehavior on x {
            id: settleX
            enabled: window.editor.settling && !Motion.reducedMotion
            onMovingChanged: if (!moving) Qt.callLater(window.finishSettle)
        }
        IslandBehavior on y {
            id: settleY
            vertical: true
            enabled: window.editor.settling && !Motion.reducedMotion
            onMovingChanged: if (!moving) Qt.callLater(window.finishSettle)
        }
        Behavior on scale {
            enabled: !Motion.reducedMotion
            NumberAnimation {
                id: settleScale
                duration: Motion.controlFeedbackDuration
                easing.type: Motion.incomingEasing
                onRunningChanged: if (!running) Qt.callLater(window.finishSettle)
            }
        }
    }
}
