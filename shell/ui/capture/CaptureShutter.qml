import QtQuick
import "../../core"

Item {
    id: root
    required property real progress
    readonly property real closeAt: Math.max(0.05, Math.min(0.95, Motion.captureShutterClose))
    readonly property real openAt: closeAt + (1 - closeAt) * Motion.captureShutterHold
    readonly property real closing: Math.min(1, progress / closeAt)
    readonly property real opening: Math.min(1, Math.max(0, (progress - openAt) / (1 - openAt)))
    readonly property real fold: closing * closing * (3 - 2 * closing)
        * (1 - opening * opening * (3 - 2 * opening))
    readonly property real pulse: Math.sin(Math.PI * progress)

    component Blade: Rectangle {
        id: blade
        property bool lowerBlade: false
        width: root.width
        height: root.height / 2
        opacity: Motion.captureBladeOpacity
        visible: !Motion.reducedMotion
        gradient: Gradient {
            GradientStop { position: 0; color: blade.lowerBlade ? Theme.surfaceRaised : Theme.bg }
            GradientStop { position: 1; color: blade.lowerBlade ? Theme.bg : Theme.surfaceRaised }
        }
        transform: Scale { origin.y: blade.lowerBlade ? blade.height : 0; yScale: root.fold }
    }
    Blade {}
    Blade { y: root.height / 2; lowerBlade: true }

    Rectangle {
        anchors.centerIn: parent
        width: parent.width
        height: Tokens.hairline
        visible: !Motion.reducedMotion
        opacity: root.fold * root.fold * root.pulse * Motion.captureShutterSeamOpacity
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 0.5; color: Theme.accent }
            GradientStop { position: 1; color: "transparent" }
        }
    }
    Rectangle {
        anchors.fill: parent
        color: "transparent"
        border.width: Tokens.captureWindowStroke
        border.color: Theme.accent
        opacity: root.pulse * Motion.captureShutterOutlineOpacity
    }
}
