import QtQuick
import "../../core"
import ".."
import "../settings"

Item {
    id: root
    required property bool opened
    required property bool snap
    required property bool canUndo
    required property bool canClear
    required property string error
    signal undo()
    signal toggleSnap()
    signal clear()
    signal closed()

    property bool expanded: false
    property bool ready: false
    readonly property bool moving: widthMotion.moving || heightMotion.moving || radiusMotion.moving
    readonly property bool retained: opened || expanded || moving || retract.running || buttons.transitioning

    width: expanded ? Tokens.widgetWidth + Tokens.controlInset * 4 : Tokens.islandCompactWidth
    height: expanded ? Tokens.widgetToolbarHeight : Tokens.islandCompactHeight
    visible: retained
    opacity: expanded ? 1 : Math.max(0, Math.min(1, (height - Tokens.islandCompactHeight)
        / Math.max(1, Tokens.widgetToolbarHeight - Tokens.islandCompactHeight)))

    onRetainedChanged: if (ready && !retained) closed()
    onOpenedChanged: if (ready && !retract.defer(!opened, moving, Motion.reducedMotion)) expanded = opened
    Component.onCompleted: {
        ready = true;
        if (opened) Qt.callLater(() => { root.expanded = root.opened; });
    }

    IslandRetraction {
        id: retract
        onTriggered: root.expanded = root.opened
    }
    IslandBehavior on width { id: widthMotion; enabled: root.ready && !Motion.reducedMotion }
    IslandBehavior on height { id: heightMotion; vertical: true; enabled: root.ready && !Motion.reducedMotion }

    IslandSurface {
        anchors.fill: parent
        color: Theme.bg
        radius: root.expanded ? Tokens.radiusLarge : Tokens.islandCompactHeight / 2
        IslandBehavior on radius { id: radiusMotion; vertical: true; enabled: root.ready && !Motion.reducedMotion }
    }

    Item {
        anchors.fill: parent
        clip: true
        IslandPane {
            id: buttons
            anchors.fill: parent
            selected: root.ready && root.opened
            reducedMotion: Motion.reducedMotion
            sourceComponent: Item {
                Row {
                    anchors.centerIn: parent
                    spacing: Tokens.grid
                    SettingsButton {
                        text: "Undo"
                        enabled: root.canUndo
                        onClicked: root.undo()
                    }
                    SettingsButton {
                        text: root.snap ? "Snap on" : "Snap off"
                        selected: root.snap
                        Accessible.checkable: true
                        Accessible.checked: selected
                        onClicked: root.toggleSnap()
                    }
                    SettingsButton {
                        text: "Clear"
                        enabled: root.canClear
                        onClicked: root.clear()
                    }
                }
            }
        }
    }

    Text {
        anchors.bottom: parent.top
        anchors.bottomMargin: Tokens.controlGap
        anchors.horizontalCenter: parent.horizontalCenter
        text: root.error
        textFormat: Text.PlainText
        visible: text.length > 0
        color: Theme.fg
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.fontBody
        style: Text.Outline
        styleColor: Theme.bg
    }
}
