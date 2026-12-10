import QtQuick
import QtQuick.Effects
import "../core"

Item {
    id: root
    property bool selected: false
    property bool reducedMotion: false
    property bool effects: false
    property bool fadeOnly: false
    property int enterDelay: Motion.incomingDelay
    property int enterDuration: Motion.incomingDuration
    property int exitDuration: Motion.outgoingDuration
    property real exitScale: Motion.outgoingScale
    property real exitBlur: Motion.outgoingBlur
    property int textureWidth: 0
    property alias sourceComponent: content.sourceComponent
    readonly property Item loadedItem: content.item
    readonly property bool loaded: content.active
    readonly property bool transitioning: incoming.running || outgoing.running
    property bool ready: false
    property bool retained: false
    property real blur: 0

    opacity: 0
    visible: retained
    enabled: selected
    transformOrigin: Item.Top

    function settle(): void {
        incoming.stop();
        outgoing.stop();
        opacity = selected ? 1 : 0;
        scale = 1;
        blur = 0;
        retained = selected;
    }

    onSelectedChanged: {
        if (!ready) return;
        if (reducedMotion) {
            settle();
        } else if (selected) {
            outgoing.stop();
            retained = true;
            if (opacity === 0) {
                scale = fadeOnly ? 1 : Motion.incomingScale;
                blur = fadeOnly ? 0 : Motion.incomingBlur / Math.max(1, Motion.blurMax);
            }
            incoming.start();
        } else {
            incoming.stop();
            if (opacity > 0)
                outgoing.start();
            else
                retained = false;
        }
    }
    onReducedMotionChanged: { if (ready && reducedMotion) settle(); }
    Component.onCompleted: { settle(); ready = true; }

    Loader {
        id: content
        anchors.fill: parent
        active: root.retained
        layer.enabled: root.effects && !root.fadeOnly && (incomingFade.running || outgoing.running)
        layer.textureSize: Qt.size(root.textureWidth, root.height)
        layer.effect: MultiEffect {
            autoPaddingEnabled: false
            blurEnabled: true
            blurMax: Motion.blurMax
            blur: root.blur
        }
    }
    SequentialAnimation {
        id: incoming
        PauseAnimation { duration: root.enterDelay }
        ParallelAnimation {
            id: incomingFade
            NumberAnimation { target: root; property: "opacity"; to: 1; duration: root.enterDuration; easing.type: Motion.incomingEasing }
            NumberAnimation { target: root; property: "scale"; to: 1; duration: root.enterDuration; easing.type: Motion.incomingEasing }
            NumberAnimation { target: root; property: "blur"; to: 0; duration: root.enterDuration; easing.type: Motion.incomingEasing }
        }
    }
    ParallelAnimation {
        id: outgoing
        onFinished: { if (!root.selected) root.retained = false; }
        NumberAnimation { target: root; property: "opacity"; to: 0; duration: root.exitDuration; easing.type: Motion.outgoingEasing }
        NumberAnimation { target: root; property: "scale"; to: root.fadeOnly ? 1 : root.exitScale; duration: root.exitDuration; easing.type: Motion.outgoingEasing }
        NumberAnimation { target: root; property: "blur"; to: root.fadeOnly ? 0 : root.exitBlur / Math.max(1, Motion.blurMax); duration: root.exitDuration; easing.type: Motion.outgoingEasing }
    }
}
