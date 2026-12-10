import QtQuick
import "../core"

Item {
    id: root
    required property bool running
    required property bool reducedMotion
    property real phase: 0
    objectName: "launcherProgress"
    Accessible.role: Accessible.ProgressBar
    Accessible.name: "Opening app"

    Rectangle {
        id: track
        anchors.centerIn: parent
        width: Math.max(0, parent.width - Tokens.launcherInset * 2)
        height: Tokens.launcherProgressTrack
        radius: Math.min(width, height) / 2
        color: Theme.surfaceHighest
        Rectangle {
            objectName: "launcherProgressSegment"
            x: (track.width - width) * (root.reducedMotion ? 0.5 : root.phase)
            width: track.width * Tokens.launcherProgressSegment
            height: track.height
            radius: Math.min(width, height) / 2
            color: Theme.accent
            opacity: root.reducedMotion ? 1 : Math.sin(Math.PI * root.phase)
        }
    }

    NumberAnimation on phase {
        running: root.running && !root.reducedMotion
        from: 0
        to: 1
        loops: Animation.Infinite
        duration: Motion.launcherProgressSweep
        easing.type: Easing.InOutSine
    }
}
