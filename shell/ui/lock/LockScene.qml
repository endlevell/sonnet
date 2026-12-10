import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import "../../core"
import ".."

FocusScope {
    id: root
    required property ShellScreen output
    required property var session
    required property LockTimeline track
    signal snapshotReady()

    focus: true
    clip: true
    readonly property bool activeScene: session.started
    readonly property bool isPrimary: output && output === session.focusScreen
    readonly property bool effects: !Motion.reducedMotion
        && GraphicsInfo.api !== GraphicsInfo.Software && GraphicsInfo.api !== GraphicsInfo.Unknown
    readonly property real mix: session.entered && !track.running && !session.returning ? 1 : track.shapeMix
    readonly property real dim: session.entered && !track.running && !session.returning ? 1 : track.backdrop
    readonly property real clockAlpha: session.entered && !track.running && !session.returning ? 1 : track.clockOpacity
    readonly property var origin: session.origin
    readonly property real originWidth: origin.width ?? Tokens.islandCompactWidth
    readonly property real originHeight: origin.height ?? Tokens.islandCompactHeight
    readonly property real originRadius: origin.radius ?? Tokens.islandCompactHeight / 2
    readonly property real targetX: (session.focusScreen?.x ?? 0) + (session.focusScreen?.width ?? width) / 2
    readonly property real targetY: (session.focusScreen?.y ?? 0) + (session.focusScreen?.height ?? height)
        - Motion.lockPillBottom - Motion.lockPillHeight / 2
    readonly property real originX: origin.x ?? targetX
    readonly property real originY: origin.y ?? ((session.focusScreen?.y ?? 0) + Tokens.islandTopGap + originHeight / 2)
    readonly property real motionMix: Motion.reducedMotion ? 1 : mix
    readonly property real sceneOpacity: !session.preview || activeScene ? 1 : 0
    readonly property color baseColor: Theme.ready ? Theme.bg : Tokens.lockBaseColor
    readonly property color inkColor: Theme.ready ? Theme.fg : Tokens.lockDefaultInk

    Component.onCompleted: forceActiveFocus()
    Keys.onPressed: event => session.keyPressed(event)
    Keys.onReleased: event => {
        event.accepted = true;
        if (event.key === Qt.Key_CapsLock && !event.isAutoRepeat) session.updateCapsLock();
    }
    Connections {
        target: root.session
        function onReleaseFrameChanged(): void {
            if (root.session.releaseFrame && root.isPrimary) root.Window.window?.update();
        }
    }
    Connections {
        target: root.session.releaseFrame && root.isPrimary ? root.Window.window : null
        function onFrameSwapped(): void { root.session.finishAuthorizedUnlock(); }
    }

    Item {
        anchors.fill: parent
        opacity: root.sceneOpacity
        visible: opacity > 0

        Item {
            id: backdrop
            anchors.fill: parent
            opacity: root.session.preview && root.session.returning ? root.dim : 1

            Item {
                id: wallpaper
                anchors.fill: parent
                Rectangle { anchors.fill: parent; color: root.baseColor }
                Image {
                    anchors.fill: parent
                    source: root.session.testBackdropIndex >= 0 ? root.session.testBackdrop
                        : root.session.wallpaper.startsWith("/")
                        ? "file://" + encodeURI(root.session.wallpaper).replace(/#/g, "%23").replace(/\?/g, "%3F") : ""
                    asynchronous: true
                    retainWhileLoading: true
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: Qt.size(width, height)
                    layer.enabled: root.effects && root.activeScene
                    layer.textureSize: Qt.size(Math.max(1, Math.round(width / 2)), Math.max(1, Math.round(height / 2)))
                    layer.effect: MultiEffect {
                        autoPaddingEnabled: false
                        blurEnabled: true
                        blurMax: Tokens.lockBackdropBlurMax
                        blur: Motion.lockRefractionSourceBlur
                    }
                }
            }

            ShaderEffectSource {
                id: glassBackdrop
                sourceItem: root.effects && root.activeScene ? wallpaper : null
                hideSource: true
                visible: false
                textureSize: Qt.size(Math.max(1, Math.round(width / 2)), Math.max(1, Math.round(height / 2)))
                anchors.fill: parent
            }

            Loader {
                anchors.fill: parent
                active: root.effects && root.activeScene
                sourceComponent: MultiEffect {
                    source: glassBackdrop
                    autoPaddingEnabled: false
                    blurEnabled: true
                    blurMax: Tokens.lockBackdropBlurMax
                    blur: Motion.backdropBlur * root.dim
                }
            }

            Rectangle {
                anchors.fill: parent
                color: "black"
                opacity: root.dim * Motion.backdropDim
            }
        }

        Loader {
            anchors.fill: parent
            active: root.session.preview
            opacity: root.session.returning ? 0 : root.track.originContent
            sourceComponent: ScreencopyView {
                captureSource: root.output
                paintCursor: false
                live: false
                onHasContentChanged: { if (hasContent) root.snapshotReady(); }
            }
        }

        LockClock {
            anchors.centerIn: parent
            value: root.session.clockText
            ink: root.inkColor
            accent: Theme.ready ? Theme.accent : root.inkColor
            backdrop: glassBackdrop
            sceneSize: Qt.size(root.width, root.height)
            sceneOrigin: Qt.point(x, y)
            useGlass: root.effects
            visible: opacity > 0
            opacity: root.clockAlpha
            scale: root.effects && root.track.running ? root.track.clockScale : 1
            layer.enabled: root.effects && opacity > 0 && root.track.running && root.track.clockBlur > 0
            layer.effect: MultiEffect {
                blurEnabled: true
                blurMax: Tokens.lockClockBlurMax
                blur: Motion.lockClockBlur * root.track.clockBlur
            }
        }

        IslandSurface {
            id: pill
            readonly property real centerX: root.originX + (root.targetX - root.originX) * root.motionMix
            readonly property real centerY: root.originY + (root.targetY - root.originY) * root.motionMix
            x: centerX - (root.output?.x ?? 0) - width / 2
            y: centerY - (root.output?.y ?? 0) - height / 2
            width: Math.max(1, root.originWidth + (Motion.lockPillWidth - root.originWidth) * root.motionMix)
            height: Math.max(1, root.originHeight + (Motion.lockPillHeight - root.originHeight) * root.motionMix)
            radius: Math.max(0, root.originRadius + (Motion.lockPillHeight / 2 - root.originRadius) * root.motionMix)
            color: root.session.failed
                ? Qt.tint(root.baseColor, Qt.alpha(Tokens.lockFailureColor, feedback.flash * Motion.lockFailureTint))
                : Qt.tint(root.baseColor, Qt.alpha(root.origin.color ?? root.baseColor,
                    Math.max(0, Math.min(1, 1 - root.mix))))
            scale: Motion.reducedMotion ? 1 : 1 + (Motion.lockConfirmScale - 1) * root.track.successPulse
            opacity: root.activeScene ? (Motion.reducedMotion
                ? Math.max(root.clockAlpha, root.track.pillOpacity)
                : root.session.preview && !root.session.returning ? 1 - root.track.originContent : 1) : 0
            visible: opacity > 0 && (root.isPrimary || x + width > 0 && x < root.width && y + height > 0 && y < root.height)
            transform: Translate { x: Motion.reducedMotion ? 0 : feedback.shake * Motion.lockShakeDistance }

            PasswordFeedback {
                id: feedback
                anchors.centerIn: parent
                visible: root.isPrimary && opacity > 0
                opacity: root.session.entered && !root.track.running && !root.session.returning ? 1 : root.track.pillOpacity
                count: root.session.dotCount
                checking: root.session.checking
                failed: root.session.failed
                returning: root.session.returning
                capsLock: root.session.capsLock && !root.session.preview
                ink: root.inkColor
            }

            Loader {
                width: pill.width
                active: root.origin.compact === true && root.track.originContent > 0 && !Motion.reducedMotion
                    && (!root.session.preview || root.session.returning)
                opacity: root.track.originContent
                sourceComponent: IslandStatusHeader {
                    timeText: Daemon.clockTime
                    temperatureText: Daemon.temperature
                    batteryPercent: Daemon.batteryPercent
                    batteryAvailable: Daemon.batteryAvailable
                    charging: Daemon.batteryCharging
                    batteryPluggedIn: Daemon.batteryPluggedIn
                }
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            y: pill.y + pill.height + Tokens.grid * 3
            visible: root.isPrimary && root.session.entered && !root.session.returning && text.length > 0
            text: root.session.preview ? "Preview · Enter or Esc to return" : root.session.errorText
            color: root.inkColor
            font.family: Tokens.fontFamily
            font.pixelSize: Tokens.fontBody
        }
    }
}
