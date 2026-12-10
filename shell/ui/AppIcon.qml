import QtQuick
import Quickshell
import Quickshell.Widgets
import "../core"

Item {
    id: root
    property string icon: ""

    IconImage {
        id: nativeIcon
        anchors.fill: parent
        source: root.icon ? (root.icon.startsWith("/") ? "file://" + root.icon
            : Quickshell.iconPath(root.icon, true)) : ""
        visible: status === Image.Ready
    }
    AssetIcon {
        anchors.fill: parent
        visible: nativeIcon.status !== Image.Ready
        asset: "ui/application.svg"
        tint: Theme.fgDim
    }
}
