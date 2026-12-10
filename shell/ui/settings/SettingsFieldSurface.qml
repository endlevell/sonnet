import QtQuick
import "../../core"

Rectangle {
    id: root
    property bool focused: false
    property bool hovered: false
    property bool pressed: false
    radius: Tokens.radiusMedium
    color: pressed || focused ? Theme.surfaceHighest
        : hovered ? Qt.tint(Theme.surfaceRaised, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.07))
        : Theme.surfaceRaised
    Behavior on color {
        ColorAnimation { duration: Motion.settingsFeedback }
    }
    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: "transparent"
        border.width: Tokens.hairline
        border.color: Theme.accent
        opacity: root.focused ? 1 : 0
        Behavior on opacity {
            NumberAnimation { duration: Motion.settingsFeedback; easing.type: Motion.settingsEaseOut }
        }
    }
}
