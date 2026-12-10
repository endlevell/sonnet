import QtQuick
import QtQuick.Timeline
import "../../core"
import ".."

Item {
    id: root
    required property int count
    required property bool checking
    required property bool failed
    required property bool returning
    required property bool capsLock
    required property color ink
    property real shake: 0
    property real flash: 0
    property real pulse: 1
    readonly property real dotStep: Motion.lockDotSize + Motion.lockDotGap
    readonly property int slots: Math.min(Tokens.lockMaximumDots,
        Math.max(1, Math.floor((width - Tokens.islandInset * 2 + Motion.lockDotGap) / dotStep)))
    readonly property int displayCount: Math.min(count, slots)
    readonly property real rowSpan: displayCount > 0 ? displayCount * dotStep - Motion.lockDotGap : 0
    readonly property bool showHint: !displayCount && !returning
    readonly property int enterTime: Math.round(Motion.lockDotIn / Motion.timeScale)
    readonly property int exitTime: Math.round(Motion.lockDotOut / Motion.timeScale)
    readonly property int confirmTime: Math.round(Motion.lockConfirmTime / Motion.timeScale)
    readonly property int rate: Math.round(Motion.lockCheckingPulse / Motion.timeScale)
    width: Motion.lockPillWidth
    height: Motion.lockPillHeight

    onFailedChanged: { if (failed) rejection.restart(); }

    Row {
        anchors.centerIn: parent
        spacing: Tokens.iconGap * 2
        opacity: root.showHint ? 1 : 0
        visible: opacity > 0
        Behavior on opacity {
            NumberAnimation {
                duration: root.showHint ? root.enterTime : root.exitTime
                easing.type: Easing.OutCubic
            }
        }
        transform: Translate {
            y: root.showHint || Motion.reducedMotion ? 0 : -Motion.lockDotSize / 2
            Behavior on y {
                enabled: !Motion.reducedMotion
                NumberAnimation {
                    duration: root.showHint ? root.enterTime : root.exitTime
                    easing.type: Easing.OutCubic
                }
            }
        }
        AssetIcon {
            anchors.verticalCenter: parent.verticalCenter
            asset: "powermenu/lock.svg"
            tint: root.ink
            width: Tokens.iconSize
            height: Tokens.iconSize
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "Enter password"
            color: root.ink
            font.family: Tokens.fontFamily
            font.pixelSize: Tokens.fontBody
            font.weight: Font.Medium
        }
    }

    Item {
        anchors.fill: parent
        opacity: root.returning ? 0 : 1
        scale: root.returning && !Motion.reducedMotion ? 0 : 1
        Behavior on opacity {
            NumberAnimation { duration: root.confirmTime; easing.type: Easing.OutCubic }
        }
        Behavior on scale {
            enabled: !Motion.reducedMotion
            NumberAnimation { duration: root.confirmTime; easing.type: Easing.InOutSine }
        }

        Item {
            anchors.centerIn: parent
            height: Motion.lockDotSize
            opacity: root.pulse
            transform: Translate {
                x: -root.rowSpan / 2
                Behavior on x {
                    enabled: !Motion.reducedMotion
                    SmoothedAnimation { duration: root.enterTime; velocity: -1 }
                }
            }

            Repeater {
                model: root.slots
                Rectangle {
                    id: dot
                    required property int index
                    readonly property bool shown: index < root.displayCount
                    readonly property int duration: shown ? root.enterTime : root.exitTime
                    x: index * root.dotStep
                    width: Motion.lockDotSize
                    height: width
                    radius: width / 2
                    color: root.ink
                    opacity: shown ? 1 : 0
                    visible: opacity > 0
                    scale: shown || Motion.reducedMotion ? 1 : 0

                    Behavior on opacity {
                        NumberAnimation { duration: dot.duration; easing.type: Easing.OutCubic }
                    }
                    Behavior on scale {
                        enabled: !Motion.reducedMotion
                        NumberAnimation {
                            duration: dot.duration
                            easing.type: dot.shown ? Easing.OutBack : Easing.InCubic
                            easing.overshoot: (Motion.lockDotPop - 1) * 11
                        }
                    }
                    transform: Translate {
                        y: dot.shown || Motion.reducedMotion ? 0 : Motion.lockDotSize / 2
                        Behavior on y {
                            enabled: !Motion.reducedMotion
                            NumberAnimation { duration: dot.duration; easing.type: Easing.OutCubic }
                        }
                    }
                }
            }
        }
    }

    Text {
        anchors.right: parent.right
        anchors.rightMargin: Tokens.islandInset
        anchors.verticalCenter: parent.verticalCenter
        visible: root.capsLock
        text: "⇪"
        color: root.ink
        font.pixelSize: Tokens.iconSize
        Accessible.name: "Caps Lock on"
    }

    SequentialAnimation {
        running: root.visible && root.checking && !Motion.reducedMotion
        loops: Animation.Infinite
        onStopped: root.pulse = 1
        NumberAnimation { target: root; property: "pulse"; from: 1; to: Motion.lockPulseOpacity; duration: root.rate; easing.type: Easing.InOutSine }
        NumberAnimation { target: root; property: "pulse"; to: 1; duration: root.rate; easing.type: Easing.InOutSine }
    }

    Timeline {
        enabled: true
        startFrame: 0
        endFrame: 100
        animations: TimelineAnimation {
            id: rejection
            from: 0
            to: 100
            duration: Math.round(Motion.lockFailureTime / Motion.timeScale)
        }
        KeyframeGroup {
            target: root
            property: "shake"
            Keyframe { frame: 0; value: 0 }
            Keyframe { frame: 14; value: -1; easing.type: Easing.OutSine }
            Keyframe { frame: 32; value: 0.71; easing.type: Easing.InOutSine }
            Keyframe { frame: 51; value: -0.42; easing.type: Easing.InOutSine }
            Keyframe { frame: 68; value: 0.18; easing.type: Easing.InOutSine }
            Keyframe { frame: 85; value: -0.06; easing.type: Easing.InOutSine }
            Keyframe { frame: 100; value: 0; easing.type: Easing.OutSine }
        }
        KeyframeGroup {
            target: root
            property: "flash"
            Keyframe { frame: 0; value: 0 }
            Keyframe { frame: 16; value: 1; easing.type: Easing.OutQuad }
            Keyframe { frame: 100; value: 0; easing.type: Easing.OutCubic }
        }
    }
}
