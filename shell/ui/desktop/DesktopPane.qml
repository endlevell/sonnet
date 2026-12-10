import QtQuick
import QtQuick.Controls as C
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import Quickshell.Services.SystemTray
import Quickshell.Widgets
import "../../core"

ColumnLayout {
    id: root
    property string outputName: ""
    readonly property MprisPlayer player: Mpris.players.values.find(entry => entry.isPlaying)
        ?? Mpris.players.values[0] ?? null
    readonly property var workspaces: Hyprland.workspaces.values.filter(space =>
        space.id > 0 && (!outputName || space.monitor?.name === outputName))
        .sort((first, second) => first.id - second.id)

    spacing: Tokens.spacing

    component Label: Text {
        color: Theme.fg
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.fontBody
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        textFormat: Text.PlainText
    }

    component Tile: C.Button {
        property bool marked: false
        implicitHeight: Tokens.desktopTile
        implicitWidth: Math.max(Tokens.desktopTile, implicitContentWidth + Tokens.spacing * 2)
        padding: Tokens.spacing
        background: Rectangle {
            radius: Tokens.radiusMedium
            color: parent.down || parent.hovered || parent.activeFocus ? Theme.surfaceRaised
                : parent.marked ? Theme.surfaceHighest : Theme.surface
        }
        contentItem: Label {
            text: parent.text
            color: !parent.enabled ? Theme.fgFaint : parent.marked ? Theme.accent : Theme.fg
            horizontalAlignment: Text.AlignHCenter
        }
    }

    Label { text: "Workspaces" }

    Flickable {
        Layout.fillWidth: true
        Layout.preferredHeight: Tokens.desktopTile
        contentWidth: workspaceRow.width
        contentHeight: height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Label {
            text: "No workspaces on this display"
            color: Theme.fgDim
            visible: root.workspaces.length === 0
            height: parent.height
        }
        Row {
            id: workspaceRow
            spacing: Tokens.spacing
            Repeater {
                model: root.workspaces
                delegate: Tile {
                    required property HyprlandWorkspace modelData
                    marked: modelData.active
                    text: modelData.name
                    Accessible.name: "Workspace " + modelData.name
                    onClicked: modelData.activate()
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: Tokens.desktopMedia
        spacing: Tokens.spacing
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing / 2
            Label {
                Layout.fillWidth: true
                text: root.player?.trackTitle || "No media playing"
            }
            Label {
                Layout.fillWidth: true
                visible: !!root.player
                text: root.player?.trackArtist || root.player?.identity || ""
                color: Theme.fgDim
            }
        }
        Tile {
            text: "Previous"
            visible: !!root.player
            enabled: root.player?.canGoPrevious ?? false
            onClicked: root.player?.previous()
        }
        Tile {
            text: root.player?.isPlaying ? "Pause" : "Play"
            visible: !!root.player
            enabled: root.player?.canTogglePlaying ?? false
            onClicked: root.player?.togglePlaying()
        }
        Tile {
            text: "Next"
            visible: !!root.player
            enabled: root.player?.canGoNext ?? false
            onClicked: root.player?.next()
        }
    }

    Label { text: "Tray" }

    Flickable {
        Layout.fillWidth: true
        Layout.preferredHeight: Tokens.desktopTile
        contentWidth: trayRow.width
        contentHeight: height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Label {
            text: "No tray items"
            color: Theme.fgDim
            visible: SystemTray.items.values.length === 0
            height: parent.height
        }

        Row {
            id: trayRow
            spacing: Tokens.spacing
            Repeater {
                model: SystemTray.items
                delegate: Tile {
                    id: trayButton
                    required property SystemTrayItem modelData
                    implicitWidth: Tokens.desktopTile
                    Accessible.name: modelData.title || modelData.id || "Tray item"
                    contentItem: IconImage {
                        source: trayButton.modelData.icon
                        implicitSize: Tokens.iconSize
                    }
                    function openMenu(): void {
                        const point = mapToItem(null, 0, height);
                        modelData.display(root.QsWindow.window, Math.round(point.x), Math.round(point.y));
                    }
                    onClicked: {
                        if (modelData.onlyMenu && modelData.hasMenu) openMenu();
                        else modelData.activate();
                    }
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        enabled: trayButton.modelData.hasMenu
                        onTapped: trayButton.openMenu()
                    }
                    TapHandler {
                        acceptedButtons: Qt.MiddleButton
                        onTapped: trayButton.modelData.secondaryActivate()
                    }
                }
            }
        }
    }
}
