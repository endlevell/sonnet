import QtQuick
import "../../core"

Item {
    id: root
    required property int count
    required property int selectedIndex
    required property int previousIndex
    required property bool reducedMotion
    readonly property int shownIndex: reveal.running && !reducedMotion ? previousIndex : selectedIndex

    Timer {
        id: reveal
        interval: Motion.incomingDelay
    }
    Component.onCompleted: if (!reducedMotion) reveal.start()

    Row {
        anchors.centerIn: parent
        spacing: Tokens.workspaceDot

        Repeater {
            model: root.count
            Rectangle {
                id: marker
                required property int index
                readonly property bool current: index === root.shownIndex
                property real span: current ? Tokens.workspacePill : Tokens.workspaceDot
                width: Math.max(height, span)
                height: Tokens.workspaceDot
                radius: height / 2
                color: current ? Theme.accent : Theme.fgDim

                Behavior on span {
                    enabled: !root.reducedMotion
                    SpringAnimation {
                        spring: Motion.launcherHighlightSpring
                        damping: Motion.launcherHighlightDamping
                        mass: Motion.mass
                        epsilon: Motion.epsilon
                    }
                }
                Behavior on color {
                    enabled: !root.reducedMotion
                    ColorAnimation { duration: Motion.incomingDuration }
                }
            }
        }
    }
}
