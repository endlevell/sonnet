import QtQuick
import QtQuick.Templates as T
import "../core"

T.AbstractButton {
    id: root
    required property string label
    required property string detail
    required property string asset
    property bool active: false
    property bool interactive: true
    property bool advanced: false
    property bool reducedMotion: Motion.reducedMotion
    signal advancedRequested()
    text: label
    hoverEnabled: interactive || advanced
    focusPolicy: interactive || advanced ? Qt.StrongFocus : Qt.NoFocus
    Accessible.role: interactive || advanced ? Accessible.Button : Accessible.StaticText
    Accessible.name: label
    Accessible.description: detail
    Accessible.checkable: interactive
    Accessible.checked: interactive && active
    Keys.onPressed: event => {
        if (advanced && (event.key === Qt.Key_Menu
                || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier)))) {
            advancedRequested();
            event.accepted = true;
        }
    }
    TapHandler {
        enabled: root.advanced
        acceptedButtons: Qt.RightButton
        onTapped: root.advancedRequested()
    }

    background: Rectangle {
        radius: Tokens.radiusMedium
        color: root.visualFocus ? Theme.surfaceHighest : root.hovered ? Theme.surfaceRaised : Theme.surface
        Behavior on color {
            enabled: !root.reducedMotion
            ColorAnimation { duration: Motion.controlFeedbackDuration }
        }
    }
    contentItem: Item {
        scale: root.pressed && !root.reducedMotion ? Motion.controlPressScale : 1
        Behavior on scale {
            enabled: !root.reducedMotion
            NumberAnimation { duration: Motion.controlFeedbackDuration; easing.type: Motion.incomingEasing }
        }
        Rectangle {
            id: badge
            x: Tokens.controlGap
            anchors.verticalCenter: parent.verticalCenter
            width: Tokens.controlBadge
            height: width
            radius: width / 2
            color: root.active ? Theme.accent : Theme.surfaceHighest
            Behavior on color {
                enabled: !root.reducedMotion
                ColorAnimation { duration: Motion.controlFeedbackDuration }
            }
            AssetIcon {
                anchors.centerIn: parent
                asset: root.asset
                tint: root.active ? Theme.bg : Theme.fgDim
            }
        }
        Column {
            anchors.left: badge.right
            anchors.leftMargin: Tokens.controlGap
            anchors.right: parent.right
            anchors.rightMargin: Tokens.controlGap
            anchors.verticalCenter: parent.verticalCenter
            Text {
                width: parent.width
                text: root.label
                textFormat: Text.PlainText
                color: root.enabled || !root.interactive ? Theme.fg : Theme.fgDim
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.controlLabelFont
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                text: root.detail
                textFormat: Text.PlainText
                color: Theme.fgDim
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.fontCaption
                elide: Text.ElideRight
            }
        }
    }
}
