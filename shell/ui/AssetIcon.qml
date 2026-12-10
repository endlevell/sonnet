import QtQuick
import Quickshell
import Quickshell.Io
import "../core"

Item {
    id: root
    required property string asset
    property color tint: Theme.fgDim
    implicitWidth: Tokens.iconSize
    implicitHeight: Tokens.iconSize
    Accessible.ignored: true

    Image {
        anchors.fill: parent
        fillMode: Image.PreserveAspectFit
        sourceSize: Qt.size(width, height)
        source: svg.text() ? "data:image/svg+xml," + encodeURIComponent(
            svg.text().replace("<svg ", '<svg style="fill:' + root.tint + ';color:' + root.tint + '" ')) : ""
        onStatusChanged: {
            if (status === Image.Error) console.error("Sonnet could not render icon:", root.asset);
        }
    }
    FileView {
        id: svg
        path: Quickshell.shellPath("../assets/" + root.asset)
        onLoadFailed: console.error("Sonnet could not read icon:", root.asset)
    }
}
