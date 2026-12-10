import QtQuick
import QtQuick.Timeline
import "../core"

KeyframeGroup {
    id: root
    required property real fallAt
    required property real fallDuration
    required property real impactDuration
    property point originStretch: Qt.point(1, 1)
    readonly property real impactAt: fallAt + fallDuration

    property: "stretch"
    Keyframe { frame: 0; value: root.originStretch }
    Keyframe { frame: root.fallAt; value: root.originStretch }
    Keyframe {
        frame: root.fallAt + root.fallDuration * 0.83
        value: Qt.point(Motion.pickStretchX, Motion.pickStretchY)
        easing.type: Easing.InQuad
    }
    Keyframe {
        frame: root.impactAt
        value: Qt.point((1 + Motion.pickStretchX) / 2, (1 + Motion.pickStretchY) / 2)
        easing.type: Easing.InOutSine
    }
    Keyframe {
        frame: root.impactAt + root.impactDuration * 0.12
        value: Qt.point(Motion.pickSquashX, Motion.pickSquashY)
        easing.type: Easing.OutQuad
    }
    Keyframe {
        frame: root.impactAt + root.impactDuration * 0.35
        value: Qt.point(Motion.pickFirstWobbleX, Motion.pickFirstWobbleY)
        easing.type: Easing.InOutSine
    }
    Keyframe {
        frame: root.impactAt + root.impactDuration * 0.61
        value: Qt.point(Motion.pickSecondWobbleX, Motion.pickSecondWobbleY)
        easing.type: Easing.InOutSine
    }
    Keyframe {
        frame: root.impactAt + root.impactDuration
        value: Qt.point(1, 1)
        easing.type: Easing.OutSine
    }
}
