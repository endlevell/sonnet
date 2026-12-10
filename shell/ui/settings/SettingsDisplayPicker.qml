import QtQuick
import QtQuick.Controls.Basic as Controls
import Quickshell
import "../../core"

Item {
    id: root
    required property string currentOutput
    required property string preferredOutput
    signal selected(string output)

    implicitHeight: content.implicitHeight
    readonly property list<ShellScreen> outputs: Quickshell.screens
    readonly property ShellScreen currentScreen: outputs.find(screen => screen.name === currentOutput) ?? null
    readonly property rect bounds: {
        if (!outputs.length) return Qt.rect(0, 0, 0, 0);
        let left = outputs[0].x;
        let top = outputs[0].y;
        let right = left + outputs[0].width;
        let bottom = top + outputs[0].height;
        for (const screen of outputs) {
            left = Math.min(left, screen.x);
            top = Math.min(top, screen.y);
            right = Math.max(right, screen.x + screen.width);
            bottom = Math.max(bottom, screen.y + screen.height);
        }
        return Qt.rect(left, top, right - left, bottom - top);
    }

    Column {
        id: content
        width: parent.width
        spacing: Tokens.grid * 2

        Item {
            id: map
            width: parent.width
            height: Tokens.settingsDisplayHeight
            visible: root.outputs.length > 0
            clip: true
            readonly property real ratio: Math.min(width / Math.max(1, root.bounds.width),
                height / Math.max(1, root.bounds.height))
            readonly property real originX: (width - root.bounds.width * ratio) / 2
            readonly property real originY: (height - root.bounds.height * ratio) / 2

            function frame(screen: ShellScreen): rect {
                const gap = Tokens.settingsDisplayGap;
                return Qt.rect(originX + (screen.x - root.bounds.x) * ratio + gap / 2,
                    originY + (screen.y - root.bounds.y) * ratio + gap / 2,
                    Math.max(0, screen.width * ratio - gap), Math.max(0, screen.height * ratio - gap));
            }

            Repeater {
                model: root.outputs

                Controls.Button {
                    id: tile
                    required property ShellScreen modelData
                    readonly property rect frame: map.frame(modelData)
                    readonly property bool chosen: root.currentOutput === modelData.name
                    readonly property string displayName: /^(eDP|LVDS|DSI)-/.test(modelData.name)
                        ? "Laptop display" : modelData.model || "Display"
                    x: frame.x
                    y: frame.y
                    width: frame.width
                    height: frame.height
                    hoverEnabled: true
                    focusPolicy: Qt.StrongFocus
                    Accessible.name: displayName + ", " + modelData.name
                    Accessible.description: chosen ? "Island is on this display" : "Move the island to this display"
                    onClicked: root.selected(modelData.name)
                    Keys.onReturnPressed: root.selected(modelData.name)

                    background: Rectangle {
                        radius: Tokens.radiusMedium
                        color: target.containsDrag || tile.visualFocus ? Theme.surfaceHighest
                            : tile.chosen ? Qt.tint(Theme.surfaceRaised, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.18))
                            : tile.hovered ? Theme.surfaceHighest : Theme.surfaceRaised
                        Behavior on color { ColorAnimation { duration: Motion.settingsFeedback } }
                    }

                    contentItem: Item {
                        Column {
                            anchors.centerIn: parent
                            width: parent.width
                            spacing: Tokens.grid
                            Text {
                                visible: tile.height >= Tokens.settingsDisplayPillHeight * 3
                                width: parent.width
                                text: tile.displayName
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                horizontalAlignment: Text.AlignHCenter
                                font.family: Tokens.fontFamily
                                font.pixelSize: Tokens.settingsLabelFont
                                font.weight: Font.DemiBold
                                color: Theme.fg
                            }
                            Text {
                                width: parent.width
                                text: tile.modelData.name
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                horizontalAlignment: Text.AlignHCenter
                                font.family: Tokens.fontFamily
                                font.pixelSize: Tokens.settingsCaptionFont
                                color: Theme.fgDim
                            }
                        }
                    }

                    DropArea {
                        id: target
                        anchors.fill: parent
                        keys: ["sonnet-island-output"]
                        onDropped: drop => {
                            drop.acceptProposedAction();
                            root.selected(tile.modelData.name);
                        }
                    }
                }
            }

            Item {
                readonly property rect frame: root.currentScreen ? map.frame(root.currentScreen) : Qt.rect(0, 0, 0, 0)
                x: frame.x + frame.width / 2 - pill.width / 2
                y: frame.y + Tokens.settingsDisplayGap
                visible: root.currentScreen !== null
                z: 1

                Rectangle {
                    id: pill
                    width: Math.max(0, Math.min(parent.frame.width - Tokens.settingsDisplayGap * 2,
                        Tokens.settingsDisplayPillWidth))
                    height: Tokens.settingsDisplayPillHeight
                    radius: height / 2
                    color: Theme.accent
                    Drag.keys: ["sonnet-island-output"]
                    Drag.supportedActions: Qt.MoveAction
                    Drag.proposedAction: Qt.MoveAction

                    MouseArea {
                        id: grip
                        anchors.fill: parent
                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                        preventStealing: true
                        drag.target: pill
                        onPressed: mouse => {
                            pill.Drag.hotSpot.x = mouse.x;
                            pill.Drag.hotSpot.y = mouse.y;
                        }
                        onReleased: {
                            if (pill.Drag.active) pill.Drag.drop();
                            pill.x = 0;
                            pill.y = 0;
                        }
                        onCanceled: {
                            pill.Drag.cancel();
                            pill.x = 0;
                            pill.y = 0;
                        }
                    }
                    Connections {
                        target: grip.drag
                        function onActiveChanged(): void {
                            if (grip.drag.active) pill.Drag.start(Qt.MoveAction);
                        }
                    }
                }
            }
        }

        Text {
            readonly property bool disconnected: root.preferredOutput.length > 0
                && !root.outputs.some(screen => screen.name === root.preferredOutput)
            width: parent.width
            visible: !root.outputs.length || disconnected
            text: !root.outputs.length ? "No displays detected."
                : "Waiting for " + root.preferredOutput + " to reconnect."
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            font.family: Tokens.fontFamily
            font.pixelSize: Tokens.settingsCaptionFont
            color: Theme.fgDim
        }
    }
}
