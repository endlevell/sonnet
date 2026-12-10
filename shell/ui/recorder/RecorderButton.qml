import QtQuick
import QtQuick.Shapes
import "../../core"
import ".."

Item {
    id: root
    required property string glyph
    required property string label
    property color ink: Theme.fg
    property bool selected: false
    signal clicked()

    width: Tokens.recorderButton
    height: width
    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.onPressAction: if (enabled) clicked()

    Rectangle {
        anchors.fill: parent
        color: hit.containsMouse ? Theme.surfaceRaised : root.selected ? Theme.surface : "transparent"
        radius: height / 2
    }
    readonly property string asset: {
        switch (glyph) {
        case "settings": return "settings/system.svg";
        case "mic": return "recorder/mic.svg";
        case "mic-off": return "recorder/mic_off.svg";
        case "hide": return "recorder/visibility_off.svg";
        case "pause": return "recorder/pause.svg";
        case "stop": return "recorder/stop.svg";
        default: return "";
        }
    }

    Loader {
        anchors.centerIn: parent
        width: Tokens.recorderIconSize
        height: width
        active: root.asset !== ""
        sourceComponent: AssetIcon { asset: root.asset; tint: root.ink }
    }
    Shape {
        anchors.centerIn: parent
        width: Tokens.recorderIconSize
        height: width
        scale: width / 16
        visible: root.asset === ""
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: root.ink
            fillColor: "transparent"
            strokeWidth: 1.4
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg {
                path: {
                    switch (root.glyph) {
                    case "play": return "M6 3.5l6 4.5-6 4.5z";
                    case "back": return "M10 4L6 8l4 4";
                    case "forward": return "M6 4l4 4-4 4";
                    default: return "";
                    }
                }
            }
        }
    }
    MouseArea {
        id: hit
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
