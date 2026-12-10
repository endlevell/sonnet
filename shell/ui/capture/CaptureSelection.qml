import QtQuick
import Quickshell
import "../../core"
import ".."

FocusScope {
    id: root
    required property ShellScreen output
    required property string mode
    required property rect desktopBox
    required property var coveringWindows
    required property point pointer
    required property bool pointerHere
    required property bool busy
    required property bool hasWindows
    signal moved(real x, real y)
    signal pressed(real x, real y)
    signal released(real x, real y)
    signal pointerLeft()
    signal cancelled()

    focus: true
    clip: true
    readonly property real localLeft: desktopBox.x - output.x
    readonly property real localTop: desktopBox.y - output.y
    readonly property real leftEdge: Math.max(0, Math.min(width, localLeft))
    readonly property real topEdge: Math.max(0, Math.min(height, localTop))
    readonly property real rightEdge: Math.max(leftEdge, Math.min(width, localLeft + desktopBox.width))
    readonly property real bottomEdge: Math.max(topEdge, Math.min(height, localTop + desktopBox.height))
    readonly property bool hasBox: rightEdge > leftEdge && bottomEdge > topEdge
    readonly property real cursorX: pointer.x - output.x
    readonly property real cursorY: pointer.y - output.y

    Keys.onEscapePressed: event => { event.accepted = true; root.cancelled(); }
    Component.onCompleted: forceActiveFocus()

    component Scrim: Rectangle { color: Qt.alpha(Theme.bg, Tokens.captureDim) }
    Scrim { width: parent.width; height: root.hasBox ? root.topEdge : parent.height }
    Scrim { visible: root.hasBox; y: root.bottomEdge; width: parent.width; height: parent.height - y }
    Scrim { visible: root.hasBox; y: root.topEdge; width: root.leftEdge; height: root.bottomEdge - y }
    Scrim { visible: root.hasBox; x: root.rightEdge; y: root.topEdge; width: parent.width - x; height: root.bottomEdge - y }

    Item {
        id: frame
        x: root.localLeft
        y: root.localTop
        width: root.desktopBox.width
        height: root.desktopBox.height
        visible: root.hasBox

        Repeater {
            model: root.coveringWindows
            Scrim {
                required property var modelData
                readonly property real layerX: modelData.at[0] - root.desktopBox.x
                readonly property real layerY: modelData.at[1] - root.desktopBox.y
                x: Math.max(0, layerX)
                y: Math.max(0, layerY)
                width: Math.max(0, Math.min(frame.width, layerX + modelData.size[0]) - x)
                height: Math.max(0, Math.min(frame.height, layerY + modelData.size[1]) - y)
            }
        }
        Rectangle {
            anchors.fill: parent
            color: "transparent"
            radius: root.mode === "window" ? Tokens.captureWindowRadius : 0
            border.color: Theme.accent
            border.width: root.mode === "window" ? Tokens.captureWindowStroke : Tokens.hairline
        }
        Repeater {
            model: root.mode === "area" && frame.width > Tokens.captureGridMinimum
                && frame.height > Tokens.captureGridMinimum ? 2 : 0
            Item {
                required property int index
                anchors.fill: parent
                Rectangle {
                    x: frame.width * (parent.index + 1) / 3
                    width: Tokens.hairline
                    height: parent.height
                    color: Qt.alpha(Theme.fg, Tokens.captureGridOpacity)
                }
                Rectangle {
                    y: frame.height * (parent.index + 1) / 3
                    width: parent.width
                    height: Tokens.hairline
                    color: Qt.alpha(Theme.fg, Tokens.captureGridOpacity)
                }
            }
        }
        Repeater {
            model: root.mode === "area" ? 4 : 0
            Item {
                required property int index
                readonly property bool cornerRight: index % 2 !== 0
                readonly property bool cornerBottom: index >= 2
                x: cornerRight ? frame.width - width : 0
                y: cornerBottom ? frame.height - height : 0
                width: Math.min(Tokens.captureCorner, frame.width / 3)
                height: Math.min(Tokens.captureCorner, frame.height / 3)
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: parent.cornerBottom ? parent.height - height : 0
                    width: parent.width
                    height: Tokens.captureWindowStroke
                    color: Theme.accent
                }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    x: parent.cornerRight ? parent.width - width : 0
                    width: Tokens.captureWindowStroke
                    height: parent.height
                    color: Theme.accent
                }
            }
        }
    }

    Rectangle {
        visible: root.pointerHere
        x: root.cursorX - width / 2
        y: root.cursorY - height / 2
        width: Tokens.captureCursorSize
        height: width
        radius: width / 2
        color: Theme.bg
        antialiasing: true

        Rectangle {
            anchors.fill: parent
            anchors.margins: Tokens.captureCursorStroke
            radius: width / 2
            color: "transparent"
            antialiasing: true
            border.color: Theme.fg
            border.width: Tokens.captureCursorStroke
        }
    }

    IslandSurface {
        visible: root.pointerHere
        x: Math.max(Tokens.grid, Math.min(root.width - width - Tokens.grid, root.cursorX + Tokens.captureCursorSize))
        y: root.cursorY + Tokens.captureCursorSize + height < root.height
            ? root.cursorY + Tokens.captureCursorSize : Math.max(Tokens.grid, root.cursorY - height - Tokens.captureCursorSize)
        width: caption.implicitWidth + Tokens.islandInset * 2
        height: Tokens.islandCompactHeight
        radius: height / 2

        Text {
            id: caption
            anchors.centerIn: parent
            text: root.hasBox ? Math.round(root.desktopBox.width) + " × " + Math.round(root.desktopBox.height)
                : root.mode === "area" ? "Drag to select"
                : root.busy ? "Finding windows…"
                : root.hasWindows ? "Click a window" : "No visible windows"
            color: Theme.fg
            font.family: Tokens.fontFamily
            font.pixelSize: Tokens.fontBody
            font.weight: Font.Medium
            font.features: {"tnum": 1}
        }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.BlankCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onEntered: root.moved(root.output.x + mouseX, root.output.y + mouseY)
        onExited: root.pointerLeft()
        onPositionChanged: mouse => root.moved(root.output.x + mouse.x, root.output.y + mouse.y)
        onPressed: mouse => {
            if (mouse.button === Qt.RightButton) root.cancelled();
            else root.pressed(root.output.x + mouse.x, root.output.y + mouse.y);
        }
        onReleased: mouse => {
            if (mouse.button === Qt.LeftButton)
                root.released(root.output.x + mouse.x, root.output.y + mouse.y);
        }
        onCanceled: root.cancelled()
    }
}
