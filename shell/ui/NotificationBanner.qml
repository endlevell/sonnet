import QtQuick
import "../core"

Item {
    id: root
    objectName: "notificationBanner"
    required property string title
    required property string message

    Rectangle {
        id: bell
        x: Tokens.islandInset
        anchors.verticalCenter: parent.verticalCenter
        width: Tokens.notificationBadge
        height: width
        radius: width / 2
        color: Theme.surfaceRaised

        AssetIcon {
            anchors.centerIn: parent
            asset: "control/bell.svg"
            tint: Theme.fg
        }
    }

    Column {
        x: bell.x + bell.width + Tokens.notificationGap
        width: Math.max(0, root.width - x - Tokens.islandInset)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Tokens.notificationLineGap

        Text {
            width: parent.width
            text: root.title
            textFormat: Text.PlainText
            maximumLineCount: 1
            elide: Text.ElideRight
            color: Theme.fg
            font.family: Tokens.fontFamily
            font.pixelSize: Tokens.fontClock
            font.weight: Font.DemiBold
        }
        Text {
            width: parent.width
            visible: text.length > 0
            text: root.message
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: Tokens.notificationBodyLines
            elide: Text.ElideRight
            color: Theme.fgDim
            font.family: Tokens.fontFamily
            font.pixelSize: Tokens.fontBody
        }
    }
}
