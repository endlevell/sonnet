import QtQuick
import "../core"

Item {
    id: root
    required property string previewSource
    required property size decodeSize
    property bool canReveal: true
    property bool reducedMotion: Motion.reducedMotion
    readonly property bool active: front !== null
    property Image front: null
    property Image incoming: null
    property real blend: 0

    visible: active
    opacity: 0

    function reveal(show: bool): void {
        const target = show ? 1 : 0;
        if (fade.running && fade.to === target && !reducedMotion) return;
        fade.stop();
        if (reducedMotion || opacity === target) {
            opacity = target;
            if (!show) releaseImages();
            return;
        }
        fade.to = target;
        fade.duration = show ? Motion.wallpaperRevealDuration : Motion.wallpaperDismissDuration;
        fade.start();
    }

    function requestImage(): void {
        // Retarget the idle buffer once the current blend has finished.
        if (!first || !second || crossfade.running) return;
        const next = front === first ? second : first;
        next.request = front?.request === previewSource ? "" : previewSource;
    }

    function imageReady(frame: Image): void {
        if (!previewSource || frame.request !== previewSource || frame === front) return;
        if (!front) {
            front = frame;
            if (canReveal) reveal(true);
        } else {
            blend = 0;
            incoming = frame;
            if (reducedMotion) finishBlend();
            else crossfade.start();
        }
    }

    function finishBlend(): void {
        const previous = front;
        front = incoming;
        incoming = null;
        previous.request = "";
        requestImage();
    }

    function releaseImages(): void {
        if (!first || !second) return;
        crossfade.stop();
        incoming = null;
        front = null;
        first.request = "";
        second.request = "";
    }

    onPreviewSourceChanged: {
        if (previewSource) {
            if (active && canReveal) reveal(true);
            requestImage();
        } else {
            reveal(false);
        }
    }
    onCanRevealChanged: { if (canReveal && active && previewSource) reveal(true); }
    onReducedMotionChanged: {
        if (!reducedMotion || !active) return;
        if (crossfade.running) {
            crossfade.stop();
            finishBlend();
        }
        if (!previewSource || canReveal) reveal(!!previewSource);
    }
    Component.onCompleted: requestImage()

    NumberAnimation {
        id: fade
        target: root
        property: "opacity"
        easing.type: Motion.incomingEasing
        onFinished: { if (!root.previewSource) root.releaseImages(); }
    }
    NumberAnimation {
        id: crossfade
        target: root
        property: "blend"
        to: 1
        duration: Motion.wallpaperCrossfadeDuration
        easing.type: Motion.incomingEasing
        onFinished: root.finishBlend()
    }

    Frame { id: first }
    Frame { id: second }

    component Frame: Image {
        id: frame
        property string request: ""
        anchors.fill: parent
        visible: root.front === frame || root.incoming === frame
        z: root.incoming === frame ? 1 : 0
        opacity: root.incoming === frame ? root.blend : 1
        source: request
        asynchronous: true
        cache: false
        sourceSize: root.decodeSize
        fillMode: Image.PreserveAspectCrop
        onStatusChanged: { if (status === Image.Ready) root.imageReady(frame); }
    }
}
