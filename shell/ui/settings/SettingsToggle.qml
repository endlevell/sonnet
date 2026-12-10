import QtQuick
import QtQuick.Controls.Basic as Controls
import "../../core"

Controls.Switch {
    id: root
    required property string label
    Accessible.name: label
    hoverEnabled: true
    implicitWidth: Tokens.settingsToggleWidth
    implicitHeight: Tokens.settingsControlHeight
    padding: 0
    indicator: Rectangle {
        x: (root.width - width) / 2
        y: (root.height - height) / 2
        width: Tokens.settingsToggleWidth
        height: Tokens.settingsToggleHeight
        radius: height / 2
        color: root.checked ? Theme.accent : Theme.surfaceHighest
        border.width: root.activeFocus ? Tokens.hairline : 0
        border.color: root.checked ? Theme.fg : Theme.accent
        scale: !Motion.reducedMotion && root.down ? Motion.settingsPressScale : 1
        Behavior on scale {
            enabled: !Motion.reducedMotion
            SpringAnimation {
                spring: Motion.launcherIconSpring
                damping: Motion.launcherIconDamping
                epsilon: Motion.launcherIconEpsilon
            }
        }
        Behavior on color {
            ColorAnimation { duration: Motion.settingsFeedback }
        }
        Rectangle {
            x: root.checked ? parent.width - width - Tokens.grid / 2 : Tokens.grid / 2
            anchors.verticalCenter: parent.verticalCenter
            width: parent.height - Tokens.grid
            height: width
            radius: width / 2
            color: root.checked ? Theme.bg : Theme.fgDim
            Behavior on color { ColorAnimation { duration: Motion.settingsFeedback } }
            Behavior on x {
                enabled: !Motion.reducedMotion
                SpringAnimation {
                    spring: Motion.launcherHighlightSpring
                    damping: Motion.launcherHighlightDamping
                    epsilon: Motion.epsilon
                }
            }
        }
    }
}
