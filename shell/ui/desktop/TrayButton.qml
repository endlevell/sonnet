import QtQuick
import QtQuick.Templates as T
import "../../core"

T.AbstractButton {
    id: button
    property bool highlighted: false
    property bool reducedMotion: Motion.reducedMotion
    readonly property int feedback: Math.round(Motion.controlFeedbackDuration / Motion.timeScale)

    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    implicitWidth: implicitContentWidth + Tokens.controlGap * 2
    implicitHeight: Tokens.trayAction
    leftPadding: Tokens.controlGap
    rightPadding: Tokens.controlGap
    opacity: enabled ? 1 : 0.5
    scale: down && !reducedMotion ? Motion.controlPressScale : 1

    Behavior on scale {
        enabled: !button.reducedMotion
        NumberAnimation { duration: button.feedback; easing.type: Motion.incomingEasing }
    }
    background: Rectangle {
        radius: Tokens.radiusMedium
        color: button.down || button.visualFocus || button.highlighted ? Theme.surfaceHighest
            : button.hovered ? Theme.surfaceRaised : Theme.surface
        border.width: button.visualFocus ? Tokens.hairline : 0
        border.color: Theme.accent
        Behavior on color { ColorAnimation { duration: button.feedback } }
    }
    contentItem: Text {
        text: button.text
        textFormat: Text.PlainText
        color: Theme.fg
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.controlLabelFont
        font.weight: Font.DemiBold
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
}
