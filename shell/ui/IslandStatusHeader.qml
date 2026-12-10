import QtQuick
import "../core"

Item {
    id: root
    required property string temperatureText
    required property string timeText
    required property int batteryPercent
    required property bool batteryAvailable
    required property bool charging
    required property bool batteryPluggedIn
    height: Tokens.islandCompactHeight
    CloudIcon {
        id: cloud
        x: Tokens.islandInset
        anchors.verticalCenter: parent.verticalCenter
        width: Tokens.iconSize
        height: Tokens.iconSize
    }
    Text {
        x: cloud.x + cloud.width + Tokens.iconGap
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, clock.x - Tokens.iconGap - x)
        text: root.temperatureText
        elide: Text.ElideRight
        color: Theme.fgDim
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.fontBody
        font.weight: Font.Medium
        font.features: { "tnum": 1 }
    }
    Text {
        id: clock
        anchors.centerIn: parent
        text: root.timeText
        color: Theme.fg
        font.family: Tokens.fontDisplay
        font.pixelSize: Tokens.fontClock
        font.weight: Font.DemiBold
        font.features: { "tnum": 1 }
    }
    BatteryIcon {
        anchors.right: parent.right
        anchors.rightMargin: Tokens.islandInset
        anchors.verticalCenter: parent.verticalCenter
        width: Tokens.batteryWidth
        height: Tokens.batteryHeight
        percent: root.batteryPercent
        available: root.batteryAvailable
        charging: root.charging
        pluggedIn: root.batteryPluggedIn
    }
}
