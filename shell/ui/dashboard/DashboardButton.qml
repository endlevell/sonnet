import QtQuick
import QtQuick.Templates as T
import "../../core"

T.Button {
    id: root
    required property bool reducedMotion
    property bool selected: false
    property bool primary: false
    property bool quiet: false
    readonly property bool emphasized: selected || primary

    hoverEnabled: true
    implicitWidth: Math.max(Tokens.dashboardButtonHeight, implicitContentWidth + Tokens.dashboardGap)
    implicitHeight: Tokens.dashboardButtonHeight
    Accessible.name: text
    scale: down && !reducedMotion ? Motion.dashboardPressScale : 1
    Behavior on scale {
        enabled: !root.reducedMotion
        NumberAnimation { duration: Motion.controlFeedbackDuration; easing.type: Motion.incomingEasing }
    }
    contentItem: Text {
        text: root.text
        color: !root.enabled ? Theme.fgFaint : root.emphasized ? Theme.bg : Theme.fg
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.fontCaption
        font.weight: root.emphasized ? Font.DemiBold : Font.Normal
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
    }
    background: Rectangle {
        radius: Tokens.radiusMedium
        color: root.emphasized && root.enabled ? Theme.accent
            : root.hovered || root.down ? Theme.surfaceHighest : root.quiet ? "transparent" : Theme.surfaceRaised
        border.width: root.visualFocus ? Tokens.hairline : 0
        border.color: root.emphasized ? Theme.fg : Theme.accent
        Behavior on color {
            enabled: !root.reducedMotion
            ColorAnimation { duration: Motion.controlFeedbackDuration }
        }
    }
}
