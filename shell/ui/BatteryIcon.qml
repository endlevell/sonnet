import QtQuick
import "../core"

Item {
    id: root
    property int percent: 0
    property bool available: false
    property bool charging: false
    property bool pluggedIn: false
    readonly property bool powered: charging || pluggedIn
    readonly property int level: Math.round(Math.max(0, Math.min(100, percent)) * 7 / 100)
    readonly property string asset: !available ? "battery/battery_alert.svg"
        : powered ? "battery/battery_charging.svg"
        : level === 7 ? "battery/battery.svg" : "battery/battery_" + level + ".svg"
    objectName: "batteryIcon"
    implicitWidth: Tokens.batteryWidth
    implicitHeight: Tokens.batteryHeight
    Accessible.ignored: true
    AssetIcon {
        anchors.centerIn: parent
        width: root.width
        height: width
        asset: root.asset
        tint: !root.available ? Theme.fgDim : root.powered ? Theme.accent : Theme.fg
    }
}
