import QtQuick
import QtQuick.Timeline
import "../../core"

Item {
    id: root
    property bool exiting: false
    property real shapeMix: 0
    property real clockOpacity: 0
    property real clockScale: 1
    property real clockBlur: 0
    property real backdrop: 0
    property real pillOpacity: 0
    property real originContent: 1
    property real successPulse: 0
    readonly property bool running: playback.running
    readonly property real moveStart: exiting ? Motion.lockConfirmTime : Motion.lockContentOut
    readonly property real moveEnd: moveStart + Motion.lockTravel
    readonly property real clockStart: exiting ? Motion.lockConfirmTime / 2 : moveStart + Motion.lockClockDelay
    readonly property real clockEnd: clockStart + (exiting ? Motion.lockClockOut : Motion.lockClockIn)
    readonly property real backdropStart: exiting ? moveStart : 0
    readonly property real contentStart: exiting ? moveEnd : moveEnd - Motion.lockContentOut / 4
    readonly property real duration: Motion.reducedMotion ? Motion.lockReducedTime
        : Math.max(moveEnd, clockEnd, backdropStart + Motion.lockBackdropTime,
            contentStart + (exiting ? Motion.lockReturnFade : Motion.lockArrivalFade))

    signal finished()

    function cancel(): void { playback.stop(); }

    function play(reverse: bool): void {
        playback.stop();
        exiting = reverse;
        timeline.currentFrame = 0;
        playback.start();
    }

    Timeline {
        id: timeline
        startFrame: 0
        endFrame: root.duration
        enabled: true
        animations: TimelineAnimation {
            id: playback
            from: 0
            to: root.duration
            duration: Math.round(root.duration / Motion.timeScale)
            onFinished: root.finished()
        }

        KeyframeGroup {
            target: root
            property: "shapeMix"
            Keyframe { frame: 0; value: root.exiting ? 1 : 0 }
            Keyframe { frame: Motion.reducedMotion ? 1 : root.moveStart; value: root.exiting ? 1 : 0 }
            Keyframe {
                frame: Motion.reducedMotion ? root.duration : root.moveEnd
                value: root.exiting ? 0 : 1
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [Motion.lockTravelEasing, 1 + Motion.lockOvershoot * 3,
                    0.68, 1 + Motion.lockOvershoot, 1, 1]
            }
        }
        KeyframeGroup {
            target: root
            property: "clockOpacity"
            Keyframe { frame: 0; value: root.exiting ? 1 : 0 }
            Keyframe { frame: Motion.reducedMotion ? 1 : root.clockStart; value: root.exiting ? 1 : 0 }
            Keyframe { frame: Motion.reducedMotion ? root.duration : root.clockEnd; value: root.exiting ? 0 : 1; easing.type: Easing.InOutQuad }
        }
        KeyframeGroup {
            target: root
            property: "clockScale"
            Keyframe { frame: 0; value: root.exiting ? 1 : Motion.lockClockInScale }
            Keyframe { frame: root.clockStart; value: root.exiting ? 1 : Motion.lockClockInScale }
            Keyframe { frame: root.clockEnd; value: root.exiting ? Motion.lockClockOutScale : 1; easing.type: Easing.OutCubic }
        }
        KeyframeGroup {
            target: root
            property: "clockBlur"
            Keyframe { frame: 0; value: root.exiting ? 0 : 1 }
            Keyframe { frame: root.clockStart; value: root.exiting ? 0 : 1 }
            Keyframe { frame: root.clockEnd; value: root.exiting ? 1 : 0; easing.type: Easing.OutCubic }
        }
        KeyframeGroup {
            target: root
            property: "backdrop"
            Keyframe { frame: 0; value: root.exiting ? 1 : 0 }
            Keyframe { frame: Motion.reducedMotion ? 1 : root.backdropStart + 1; value: root.exiting ? 1 : 0 }
            Keyframe { frame: Motion.reducedMotion ? root.duration : root.backdropStart + Motion.lockBackdropTime; value: root.exiting ? 0 : 1; easing.type: Easing.InOutQuad }
        }
        KeyframeGroup {
            target: root
            property: "pillOpacity"
            Keyframe { frame: 0; value: root.exiting ? 1 : 0 }
            Keyframe {
                frame: Motion.reducedMotion ? 1 : root.exiting ? Motion.lockConfirmTime / 2 : root.contentStart
                value: root.exiting ? 1 : 0
            }
            Keyframe {
                frame: Motion.reducedMotion ? root.duration : root.exiting ? Motion.lockConfirmTime : root.contentStart + Motion.lockArrivalFade
                value: root.exiting ? 0 : 1
                easing.type: Easing.InOutQuad
            }
        }
        KeyframeGroup {
            target: root
            property: "originContent"
            Keyframe { frame: 0; value: root.exiting ? 0 : 1 }
            Keyframe { frame: Motion.reducedMotion ? 1 : root.exiting ? root.contentStart : 1; value: root.exiting ? 0 : 1 }
            Keyframe {
                frame: Motion.reducedMotion ? root.duration : root.exiting ? root.contentStart + Motion.lockReturnFade : Motion.lockContentOut
                value: root.exiting ? 1 : 0
                easing.type: Easing.InOutQuad
            }
        }
        KeyframeGroup {
            target: root
            property: "successPulse"
            Keyframe { frame: 0; value: 0 }
            Keyframe { frame: Motion.lockConfirmTime / 2; value: root.exiting ? 1 : 0; easing.type: Easing.OutQuad }
            Keyframe { frame: Motion.lockConfirmTime; value: 0; easing.type: Easing.InOutQuad }
        }
    }
}
