import QtQuick
import "../../core"
import ".."

Item {
    id: root
    property var app: null
    property var frozen: null
    property var proposed: null
    property bool proxySettled: false
    property bool fromDock: false
    property bool held: false
    property bool settling: false
    property bool poof: false
    property int gap: -1
    property point grabOffset
    property point origin
    property point center
    property real previousX: 0
    property double previousTime: 0
    property real swing: 0
    property real jiggle: 0
    property real jiggleWeight: held ? 1 : 0
    IslandBehavior on jiggleWeight {
        id: jiggleSettle
        enabled: !Motion.reducedMotion
        onMovingChanged: if (!moving) Qt.callLater(root.checkSettled)
    }
    signal settled()

    visible: app !== null
    width: Tokens.dockIconSize
    height: width
    x: center.x - width / 2
    y: center.y - height / 2
    scale: held ? Motion.dock.lift : poof ? Motion.dock.poofScale : 1
    opacity: poof ? 0 : 1
    transform: Rotation {
        origin.x: root.width / 2 - root.grabOffset.x
        origin.y: root.height / 2 - root.grabOffset.y
        angle: Motion.reducedMotion ? 0 : root.swing + root.jiggle * root.jiggleWeight
    }

    function move(pointer): void {
        const now = Date.now();
        if (!Motion.reducedMotion && previousTime > 0) {
            const dx = pointer.x - previousX;
            const speed = dx / Math.max(1, now - previousTime);
            const cap = Motion.dock.swingMaxAngle;
            swing = Math.max(-cap, Math.min(cap, -speed * Motion.dock.velocityGain));
            swingRest.restart();
        }
        previousX = pointer.x;
        previousTime = now;
        center = Qt.point(pointer.x + grabOffset.x, pointer.y + grabOffset.y);
    }

    function release(destination, removed): void {
        settling = true;
        held = false;
        previousTime = 0;
        swing = 0;
        poof = removed;
        if (!removed) center = destination;
        Qt.callLater(checkSettled);
    }

    function checkSettled(): void {
        if (settling && !moveX.moving && !moveY.moving && !fade.running && !scaleSettle.moving && !swingAnimation.running && !jiggleSettle.moving)
            settled();
    }

    function clear(): void {
        settling = false;
        held = false;
        proxySettled = false;
        proposed = null;
        app = null;
        frozen = null;
        gap = -1;
        previousTime = 0;
        swing = 0;
        poof = false;
    }

    IslandBehavior on x {
        id: moveX
        enabled: root.settling && !Motion.reducedMotion
        onMovingChanged: if (!moving) Qt.callLater(root.checkSettled)
    }
    IslandBehavior on y {
        id: moveY
        vertical: true
        enabled: root.settling && !Motion.reducedMotion
        onMovingChanged: if (!moving) Qt.callLater(root.checkSettled)
    }
    IslandBehavior on scale {
        id: scaleSettle
        enabled: !Motion.reducedMotion && root.app !== null
        epsilon: Motion.launcherIconEpsilon
        onMovingChanged: if (!moving) Qt.callLater(root.checkSettled)
    }
    Behavior on opacity {
        enabled: !Motion.reducedMotion && root.settling
        NumberAnimation {
            id: fade
            duration: Motion.outgoingDuration
            easing.type: Motion.outgoingEasing
            onRunningChanged: if (!running) Qt.callLater(root.checkSettled)
        }
    }
    Behavior on swing {
        enabled: !Motion.reducedMotion && root.app !== null
        SpringAnimation {
            id: swingAnimation
            spring: Motion.dock.swingStiffness
            damping: Motion.dock.swingDamping
            mass: Motion.mass
            epsilon: Motion.epsilon
            onRunningChanged: if (!running) Qt.callLater(root.checkSettled)
        }
    }
    Timer {
        id: swingRest
        interval: Motion.dock.swingRestDelay
        onTriggered: root.swing = 0
    }
    SequentialAnimation {
        running: root.held && !Motion.reducedMotion && Motion.dock.idleJiggle > 0
        loops: Animation.Infinite
        NumberAnimation { target: root; property: "jiggle"; to: Motion.dock.idleJiggle; duration: Motion.dock.jiggleHalfPeriod; easing.type: Easing.InOutSine }
        NumberAnimation { target: root; property: "jiggle"; to: -Motion.dock.idleJiggle; duration: Motion.dock.jiggleHalfPeriod; easing.type: Easing.InOutSine }
    }
    Rectangle {
        anchors.centerIn: parent
        width: parent.width + Tokens.grid * 2
        height: width
        radius: Tokens.radiusMedium
        opacity: Tokens.pickerBadgeShadowOpacity
        gradient: Gradient {
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 0.68; color: Theme.bg }
            GradientStop { position: 1; color: "transparent" }
        }
    }
    AppIcon { anchors.fill: parent; icon: root.app?.icon ?? "" }
}
