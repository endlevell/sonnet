import QtQuick
import QtQuick.Timeline
import "../../core"
import ".."

Item {
    id: root
    required property real sourceEdge
    required property real landingTop
    required property real diameter

    readonly property int duration: Motion.pickFallDuration + Motion.pickImpactDuration
    readonly property bool landed: timeline.currentFrame >= timeline.endFrame
    property real centerY: sourceEdge
    property real dropSize: Tokens.recorderDropSeed
    property point stretch: Qt.point(1, 1)

    signal settled(bool atLanding)

    function travel(towardLanding: bool): void {
        const end = towardLanding ? timeline.endFrame : timeline.startFrame;
        if (clock.running && clock.to === end)
            return;
        clock.stop();
        if (timeline.currentFrame === end) {
            Qt.callLater(settleIfIdle);
            return;
        }
        clock.from = timeline.currentFrame;
        clock.to = end;
        const rate = towardLanding ? Motion.recorderDropRate : Motion.recorderReturnRate;
        clock.duration = Math.max(1, Math.round(Math.abs(clock.to - clock.from) / (rate * Motion.timeScale)));
        clock.start();
    }

    function skipToLanding(): void {
        clock.stop();
        timeline.currentFrame = timeline.endFrame;
    }

    function settleIfIdle(): void {
        if (!clock.running && (landed || timeline.currentFrame <= timeline.startFrame))
            settled(landed);
    }

    visible: !landed && timeline.currentFrame > timeline.startFrame

    Timeline {
        id: timeline
        enabled: true
        startFrame: 0
        endFrame: root.duration
        KeyframeGroup {
            target: root
            property: "centerY"
            Keyframe { frame: 0; value: root.sourceEdge - Tokens.recorderDropSeed / 2 }
            Keyframe {
                frame: Motion.pickFallDuration
                value: root.landingTop + root.diameter / 2
                easing.type: Easing.InQuad
            }
        }
        KeyframeGroup {
            target: root
            property: "dropSize"
            Keyframe { frame: 0; value: Tokens.recorderDropSeed }
            Keyframe { frame: Motion.pickFallDuration; value: root.diameter; easing.type: Easing.OutQuad }
        }
        DropStretch {
            target: root
            fallAt: 0
            fallDuration: Motion.pickFallDuration
            impactDuration: Motion.pickImpactDuration
        }
    }

    NumberAnimation {
        id: clock
        target: timeline
        property: "currentFrame"
        onFinished: root.settleIfIdle()
    }

    IslandSurface {
        width: root.dropSize
        height: width
        x: -width / 2
        y: root.centerY - height / 2
        radius: width / 2
        antialiasing: true
        transform: Scale {
            origin.x: root.dropSize / 2
            origin.y: root.dropSize / 2
            xScale: root.stretch.x
            yScale: root.stretch.y
        }
    }
}
