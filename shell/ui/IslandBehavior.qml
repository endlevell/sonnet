import QtQuick
import "../core"

Behavior {
    id: root
    property bool vertical: false
    property real epsilon: Motion.epsilon
    readonly property bool moving: springMotion.running
    SpringAnimation {
        id: springMotion
        spring: root.vertical ? Motion.heightSpring : Motion.widthSpring
        damping: root.vertical ? Motion.heightDamping : Motion.widthDamping
        mass: Motion.mass
        epsilon: root.epsilon
    }
}
