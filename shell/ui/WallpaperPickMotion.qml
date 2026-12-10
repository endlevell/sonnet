import QtQuick
import QtQuick.Shapes
import QtQuick.Timeline
import "../core"

Item {
    id: root
    objectName: "wallpaperPickMotion"
    property bool reducedMotion: Motion.reducedMotion
    property bool active: false
    property real rate: 1
    property real startAt: 0
    property vector3d origin: idlePose
    property point originStretch: Qt.point(1, 1)
    property real originCoverage: 0
    property real originCheckAlpha: 0
    property real originProgress: 0
    property size extent: Qt.size(idlePose.x, idlePose.y)
    property real travelY: idlePose.z
    property point stretch: Qt.point(1, 1)
    property point settle: Qt.point(1, 1)
    property real coverage: 0
    property real checkAlpha: 0
    property real progress: 0
    property real firstRipple: 0
    property real secondRipple: 0
    property bool checkCuePending: false

    readonly property real topGap: Tokens.islandTopGap
    readonly property vector3d idlePose: Qt.vector3d(Tokens.islandCompactWidth,
        Tokens.islandCompactHeight, topGap + Tokens.islandCompactHeight / 2)
    readonly property vector3d dropPose: Qt.vector3d(Motion.pickDiameter, Motion.pickDiameter,
        reducedMotion ? topGap + Motion.pickDiameter / 2 : height / 2)
    readonly property real fallAt: Motion.pickContentOut
    readonly property real impactAt: fallAt + Motion.pickFallDuration
    readonly property real checkAt: impactAt + Motion.pickImpactDuration - Motion.pickOverlap
    readonly property real checkEnd: checkAt + Motion.pickCheckDraw
    readonly property real riseAt: checkEnd + Motion.pickBreath
    readonly property real riseEnd: riseAt + Motion.pickRiseDuration
    readonly property real settleAt: riseEnd - Motion.pickOverlap
    readonly property real duration: settleAt + Motion.pickSettleDuration
    readonly property real handoff: Math.min(Motion.pickTransfer, duration - riseEnd)
    readonly property real handoffAt: duration - handoff
    readonly property real elapsed: timeline.currentFrame
    readonly property bool rising: active && elapsed >= riseAt
    readonly property bool sourceContentHidden: active && !reducedMotion && elapsed < handoffAt
    readonly property real sourceOpacity: !active ? 1 : reducedMotion ? 1 - coverage
        : elapsed < fallAt || elapsed >= handoffAt ? 1 : 0
    readonly property real centerY: reducedMotion ? dropPose.z : travelY
    readonly property real scaleX: reducedMotion ? 1 : stretch.x * settle.x
    readonly property real scaleY: reducedMotion ? 1 : stretch.y * settle.y
    readonly property real hitWidth: blob.width * scaleX
    readonly property real hitHeight: blob.height * scaleY
    readonly property alias silhouette: blob
    readonly property bool drawingCheck: active && elapsed > checkAt && elapsed < riseAt
    signal finished()
    signal checkAppeared()

    onDrawingCheckChanged: {
        if (drawingCheck && checkCuePending) {
            checkCuePending = false;
            checkAppeared();
        }
    }

    state: !active ? "idle" : rising ? "returning"
        : elapsed < impactAt ? "dropping" : elapsed < checkAt ? "impact"
        : elapsed < checkEnd ? "success" : "breathing"

    function play(width: real, height: real, cue: bool): void {
        // A second pick during the fall keeps the same travel and velocity.
        if (active && elapsed < impactAt) {
            checkCuePending = checkCuePending || cue;
            return;
        }
        const interrupted = active && !reducedMotion;
        const currentPose = Qt.vector3d(extent.width, extent.height, travelY);
        const currentStretch = Qt.point(scaleX, scaleY);
        const currentCoverage = coverage;
        const currentAlpha = checkAlpha;
        const currentProgress = progress;
        if (!active) {
            rate = Motion.timeScale;
        }

        clock.stop();
        origin = interrupted ? currentPose : Qt.vector3d(width, height, topGap + height / 2);
        originStretch = interrupted ? currentStretch : Qt.point(1, 1);
        originCoverage = interrupted ? currentCoverage : 0;
        originCheckAlpha = interrupted ? currentAlpha : 0;
        originProgress = interrupted ? currentProgress : 0;
        startAt = interrupted ? fallAt : 0;
        timeline.currentFrame = startAt;
        checkCuePending = cue;
        active = true;
        clock.start();
    }

    // Stopping the playhead to redirect must leave the overlay mapped.
    NumberAnimation {
        id: clock
        target: timeline
        property: "currentFrame"
        from: root.startAt
        to: root.duration
        duration: Math.round((root.duration - root.startAt) / root.rate)
        onFinished: {
            root.active = false;
            root.finished();
        }
    }

    // The outline tucks in before gravity reaches full speed. Both tracks
    // sample the same native playhead, with no independent animation jobs.
    Timeline {
        id: timeline
        enabled: root.active
        startFrame: 0
        endFrame: root.duration
        KeyframeGroup {
            target: root
            property: "extent"
            Keyframe { frame: 0; value: Qt.size(root.origin.x, root.origin.y) }
            Keyframe { frame: root.fallAt; value: Qt.size(root.origin.x, root.origin.y) }
            Keyframe {
                frame: root.impactAt
                value: Qt.size(root.dropPose.x, root.dropPose.y)
                easing.type: Easing.OutQuint
            }
            Keyframe {
                frame: root.riseAt + Motion.pickRiseDuration * 0.4
                value: Qt.size(root.dropPose.x, root.dropPose.y)
            }
            Keyframe {
                frame: root.riseEnd
                value: Qt.size(root.idlePose.x, root.idlePose.y)
                easing.type: Easing.InOutCubic
            }
        }
        KeyframeGroup {
            target: root
            property: "travelY"
            Keyframe { frame: 0; value: root.origin.z }
            Keyframe { frame: root.fallAt; value: root.origin.z }
            Keyframe { frame: root.impactAt; value: root.dropPose.z; easing.type: Easing.InQuad }
            Keyframe { frame: root.riseAt; value: root.dropPose.z }
            Keyframe { frame: root.riseEnd; value: root.idlePose.z; easing.type: Easing.InOutCubic }
        }
        DropStretch {
            target: root
            fallAt: root.fallAt
            fallDuration: Motion.pickFallDuration
            impactDuration: Motion.pickImpactDuration
            originStretch: root.originStretch
        }
        KeyframeGroup {
            target: root
            property: "settle"
            Keyframe { frame: 0; value: Qt.point(1, 1) }
            Keyframe { frame: root.settleAt; value: Qt.point(1, 1) }
            Keyframe {
                frame: (root.settleAt + root.handoffAt) / 2
                value: Qt.point(1 + Motion.pickSettleSquash, 1 - Motion.pickSettleSquash)
                easing.type: Easing.OutSine
            }
            Keyframe {
                frame: root.handoffAt
                value: Qt.point(1, 1)
                // A damped elastic response stays on the same scaled clock.
                easing.type: Easing.OutElastic
                easing.period: 0.46
            }
        }
        KeyframeGroup {
            target: root
            property: "coverage"
            Keyframe { frame: 0; value: root.originCoverage }
            Keyframe {
                frame: root.reducedMotion ? 0 : root.fallAt - Motion.pickTransfer
                value: root.originCoverage
            }
            Keyframe { frame: root.fallAt; value: 1; easing.type: Easing.InOutSine }
            Keyframe { frame: root.handoffAt; value: 1 }
            Keyframe { frame: root.duration; value: 0; easing.type: Easing.OutCubic }
        }
        KeyframeGroup {
            target: root
            property: "progress"
            Keyframe { frame: 0; value: root.originProgress }
            Keyframe { frame: root.fallAt; value: root.originProgress }
            Keyframe { frame: root.fallAt + Motion.pickCheckFade; value: 0 }
            Keyframe { frame: root.checkAt; value: 0 }
            Keyframe { frame: root.checkEnd; value: 1; easing.type: Easing.OutQuad }
        }
        KeyframeGroup {
            target: root
            property: "checkAlpha"
            Keyframe { frame: 0; value: root.originCheckAlpha }
            Keyframe { frame: root.fallAt; value: root.originCheckAlpha }
            Keyframe { frame: root.fallAt + Motion.pickCheckFade; value: 0 }
            Keyframe { frame: root.checkAt; value: 0 }
            Keyframe { frame: root.checkAt + Motion.pickCheckFade; value: 1 }
            Keyframe { frame: root.riseAt; value: 1 }
            Keyframe { frame: root.riseAt + Motion.pickCheckFade; value: 0; easing.type: Easing.OutQuad }
        }
        KeyframeGroup {
            target: root
            property: "firstRipple"
            Keyframe { frame: 0; value: 0 }
            Keyframe { frame: root.impactAt; value: 0 }
            Keyframe {
                frame: root.impactAt + Math.min(Motion.pickRippleDuration, Motion.pickImpactDuration)
                value: 1
                easing.type: Easing.OutCubic
            }
        }
        KeyframeGroup {
            target: root
            property: "secondRipple"
            Keyframe { frame: 0; value: 0 }
            Keyframe { frame: root.impactAt + Motion.pickRippleDelay; value: 0 }
            Keyframe {
                frame: root.impactAt + Math.min(Motion.pickRippleDelay + Motion.pickRippleDuration,
                    Motion.pickImpactDuration)
                value: 1
                easing.type: Easing.OutCubic
            }
        }
    }

    opacity: coverage

    Ripple { progress: root.firstRipple }
    Ripple { progress: root.secondRipple }
    component Ripple: Rectangle {
        required property real progress
        anchors.centerIn: root
        visible: !root.reducedMotion && progress > 0 && progress < 1
        width: Motion.pickDiameter
        height: width
        scale: 1 + (Motion.pickRippleScale - 1) * progress
        radius: width / 2
        opacity: (1 - progress) * Motion.pickRippleOpacity
        color: "transparent"
        border.width: Motion.pickRippleStroke
        border.color: Theme.fg
    }

    Item {
        anchors.centerIn: parent
        transform: Translate { y: root.centerY - root.height / 2 }

        Rectangle {
            id: blob
            anchors.centerIn: parent
            width: root.reducedMotion ? Motion.pickDiameter : root.extent.width
            height: root.reducedMotion ? Motion.pickDiameter : root.extent.height
            radius: Math.min(width, height) / 2
            color: Theme.bg
            transform: Scale {
                origin.x: blob.width / 2
                origin.y: blob.height / 2
                xScale: root.scaleX
                yScale: root.scaleY
            }

            Shape {
                id: check
                preferredRendererType: Shape.CurveRenderer
                anchors.centerIn: parent
                width: Motion.pickDiameter
                height: width
                visible: root.progress > 0 && opacity > 0
                opacity: root.checkAlpha
                ShapePath {
                    fillColor: "transparent"
                    strokeColor: Theme.fg
                    strokeWidth: Motion.pickCheckStroke
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    trim.end: root.progress
                    startX: check.width * .27
                    startY: check.height * .52
                    PathLine { x: check.width * .44; y: check.height * .68 }
                    PathLine { x: check.width * .73; y: check.height * .37 }
                }
            }
        }
    }
}
