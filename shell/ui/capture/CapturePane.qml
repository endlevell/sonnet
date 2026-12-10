import QtQuick
import QtQuick.Shapes
import QtQuick.Templates as T
import "../../core"

FocusScope {
    id: root
    property string error: ""
    property int selected: 0
    signal chosen(string mode)
    signal dismissed()
    focus: true

    readonly property var modes: [
        { id: "area", label: "Area", icon: "M3 8 V3 H8 M12 3 H17 V8 M17 12 V17 H12 M8 17 H3 V12 M10 7 V13 M7 10 H13" },
        { id: "window", label: "Window", icon: "M4 4 H16 Q18 4 18 6 V14 Q18 16 16 16 H4 Q2 16 2 14 V6 Q2 4 4 4 M2 8 H18 M5 6 H6" },
        { id: "screen", label: "Fullscreen", icon: "M4 3 H16 Q18 3 18 5 V12 Q18 14 16 14 H4 Q2 14 2 12 V5 Q2 3 4 3 M10 14 V17 M7 17 H13" }
    ]

    Keys.onLeftPressed: event => {
        selected = (selected + modes.length - 1) % modes.length;
        event.accepted = true;
    }
    Keys.onRightPressed: event => {
        selected = (selected + 1) % modes.length;
        event.accepted = true;
    }
    Keys.onReturnPressed: event => {
        if (!event.isAutoRepeat) chosen(modes[selected].id);
        event.accepted = true;
    }
    Keys.onEnterPressed: event => {
        if (!event.isAutoRepeat) chosen(modes[selected].id);
        event.accepted = true;
    }
    Keys.onEscapePressed: event => { dismissed(); event.accepted = true; }
    Component.onCompleted: forceActiveFocus()

    Row {
        id: tiles
        anchors.top: parent.top
        anchors.topMargin: Tokens.captureInset
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Tokens.captureGap

        Repeater {
            model: root.modes
            T.Button {
                id: tile
                required property int index
                required property var modelData
                width: (root.width - Tokens.captureInset * 2 - Tokens.captureGap * 2) / 3
                height: Tokens.captureTileHeight
                text: modelData.label
                focusPolicy: Qt.NoFocus
                hoverEnabled: true
                readonly property bool selected: root.selected === index
                onHoveredChanged: if (hovered) root.selected = index
                onClicked: root.chosen(modelData.id)
                scale: down && !Motion.reducedMotion ? Motion.captureTilePressScale : 1
                Behavior on scale { NumberAnimation { duration: Motion.captureTileTransition; easing.type: Easing.OutCubic } }

                background: Rectangle {
                    radius: Tokens.radiusMedium
                    color: tile.down ? Theme.surfaceHighest : tile.selected ? Theme.surfaceRaised : Theme.surface
                    Behavior on color { ColorAnimation { duration: Motion.captureTileTransition } }
                    Rectangle {
                        anchors.top: parent.top
                        anchors.topMargin: Tokens.grid
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Tokens.captureMark
                        height: Tokens.hairline
                        radius: height / 2
                        color: Theme.accent
                        opacity: tile.selected ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Motion.captureTileTransition } }
                    }
                }
                contentItem: Item {
                    Column {
                        anchors.centerIn: parent
                        spacing: Tokens.iconGap
                        Item {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: Tokens.captureGlyphSize
                            height: width
                            Shape {
                                anchors.fill: parent
                                preferredRendererType: Shape.CurveRenderer
                                ShapePath {
                                    strokeColor: tile.selected ? Theme.accent : Theme.fg
                                    strokeWidth: Tokens.captureGlyphStroke
                                    fillColor: "transparent"
                                    capStyle: ShapePath.RoundCap
                                    joinStyle: ShapePath.RoundJoin
                                    PathSvg { path: tile.modelData.icon }
                                }
                            }
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: Math.min(implicitWidth, tile.width - Tokens.grid * 2)
                            horizontalAlignment: Text.AlignHCenter
                            text: tile.text
                            elide: Text.ElideRight
                            color: Theme.fg
                            font.family: Tokens.fontFamily
                            font.pixelSize: Tokens.fontBody
                            font.weight: Font.DemiBold
                        }
                    }
                }
            }
        }
    }

    Text {
        anchors.top: tiles.bottom
        anchors.topMargin: Tokens.grid
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Tokens.captureInset
        anchors.rightMargin: Tokens.captureInset
        visible: root.error !== ""
        text: root.error
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.fontCaption
        color: Theme.fg
    }
}
