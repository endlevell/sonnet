import QtQuick
import Quickshell
import Quickshell.Widgets
import "../../core"
import ".."

Item {
    id: root
    required property var window
    property var frame: null
    property bool lifted: false
    property bool focused: window?.focused ?? false
    readonly property real corner: Math.min(Tokens.radiusSmall, width / 4, height / 4)

    Rectangle {
        visible: root.lifted
        anchors.fill: parent
        anchors.margins: -Tokens.grid / 2
        radius: root.corner + Tokens.grid / 2
        color: Theme.bg
        opacity: Tokens.pickerBadgeShadowOpacity
    }
    ClippingRectangle {
        anchors.fill: parent
        radius: root.corner
        color: Theme.surfaceHighest
        Image {
            anchors.fill: parent
            asynchronous: true
            cache: false
            fillMode: Image.Stretch
            source: root.frame?.url ?? (root.window?.cached ? "file://" + root.window.cache_path : "")
        }
        IconImage {
            anchors.centerIn: parent
            implicitSize: Math.min(Tokens.overviewIconMaximum, Math.min(root.width, root.height) * Tokens.overviewIconRatio)
            width: implicitSize
            height: implicitSize
            source: root.window?.icon ? (root.window.icon.startsWith("/") ? "file://" + root.window.icon
                : Quickshell.iconPath(root.window.icon, true)) : ""
            visible: status === Image.Ready
            id: appIcon
        }
        AssetIcon {
            visible: !appIcon.visible
            anchors.centerIn: parent
            width: appIcon.width
            height: appIcon.height
            asset: "ui/application.svg"
            tint: Theme.fg
        }
    }
    Rectangle {
        anchors.fill: parent
        radius: root.corner
        color: "transparent"
        border.width: Tokens.hairline
        border.color: root.focused || root.lifted ? Theme.fgDim : Theme.border
    }
}
