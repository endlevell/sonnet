import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import "../../core"
import ".."

PanelWindow {
    id: root
    required property RecorderController controller
    readonly property var sourceFrame: IslandGeometry.frame
    readonly property real originX: screen ? (sourceFrame.x ?? (screen.x + screen.width / 2))
        - screen.x - (screen.width - width) / 2 : width / 2
    readonly property real sourceBottom: screen ? (sourceFrame.y ?? (screen.y + Tokens.islandTopGap))
        - screen.y + (sourceFrame.height ?? Tokens.islandCompactHeight) / 2 : Tokens.islandCompactHeight
    readonly property real pillHeight: Tokens.recorderPillHeight
    readonly property real landingY: Math.min(height - pillHeight, Math.max(0, sourceBottom + Motion.recorderGap))
    readonly property real settingsWidth: Math.min(width - Tokens.recorderInset * 2, Tokens.recorderSettingsWidth)
    readonly property real settingsHeight: Math.max(pillHeight, Math.min(height - landingY - Tokens.recorderInset,
        settingsExtent))
    readonly property real planeWidth: Math.min(width, settingsWidth + Motion.horizontalHeadroom * 2)
    readonly property real planeHeight: Math.max(pillHeight, height - landingY)
    readonly property real clockExtra: Math.max(0, (clockPane.loadedItem?.implicitWidth ?? 0) - Tokens.fontClock * 3.3)
    readonly property real clockWidth: Tokens.recorderClockWidth + clockExtra
    readonly property real toolsWidth: Tokens.recorderHoverWidth + clockExtra
    readonly property bool reduced: Motion.reducedMotion
    readonly property bool effectsSupported: contents.GraphicsInfo.api !== GraphicsInfo.Software
        && contents.GraphicsInfo.api !== GraphicsInfo.Unknown
    readonly property bool interactive: controller.shown && !controller.selecting && body.visible && body.opacity > 0
        && body.width > 0 && body.height > 0
    readonly property bool recordingOn: controller.recording
    readonly property bool toolsOpen: controller.shown && recordingOn && !controller.stopSent
        && (hover.hovered || hoverGrace.running)
    readonly property string mode: !controller.shown ? "hidden" : controller.choosingSettings ? "settings"
        : toolsOpen ? "tools" : recordingOn ? "recording" : "idle"
    readonly property bool shapeMoving: widthSpring.running || heightSpring.running || radiusSpring.running
    readonly property int fadeTime: Math.round(Motion.recorderFade / Motion.timeScale)
    readonly property int exitTime: Math.round(Motion.outgoingDuration / Motion.timeScale)

    property string shapeMode: reduced ? "hidden" : "drop"
    property string presentMode: ""
    property bool ready: false
    property real settingsExtent: pillHeight

    function targetShape(): string {
        return !reduced && mode === "hidden" ? "drop" : mode;
    }

    function retarget(): void {
        retract.stop();
        if (!reduced && !drop.landed) {
            shapeMode = "drop";
            drop.travel(mode !== "hidden");
            return;
        }

        // Closing overlaps the pane fade with the shrink. Reduced motion and
        // retraction within the open recorder still let their content leave first.
        const target = targetShape();
        const retractingPane = (shapeMode === "settings" && mode === "idle")
            || (shapeMode === "tools" && mode === "recording");
        if (target !== shapeMode && (reduced ? mode === "hidden" : !shapeMoving && retractingPane)) {
            retract.restart();
        } else {
            shapeMode = target;
        }
        Qt.callLater(settle);
    }

    function settle(): void {
        if (!ready || shapeMoving || retract.running || shapeMode !== targetShape() || presentMode === mode)
            return;
        if (!reduced && mode === "hidden") {
            drop.travel(false);
        } else {
            presentMode = mode;
            controller.settled(mode !== "hidden");
        }
    }

    onModeChanged: if (ready) retarget()
    onReducedChanged: if (ready) {
        if (reduced)
            drop.skipToLanding();
        retarget();
    }
    onShapeMovingChanged: if (!shapeMoving) Qt.callLater(settle)
    Component.onCompleted: {
        if (reduced)
            drop.skipToLanding();
        ready = true;
        Qt.callLater(retarget);
    }

    anchors.top: true
    implicitWidth: Math.min(screen?.width ?? Tokens.recorderSurface, Tokens.recorderSurface)
    implicitHeight: Math.min(screen?.height ?? Tokens.recorderSurface, Tokens.recorderSurface)
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "sonnet-recorder"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    objectName: "sonnet-recorder"
    mask: Region {
        x: Math.round(body.x)
        y: Math.round(body.y)
        width: root.interactive ? Math.round(body.width) : 0
        height: root.interactive ? Math.round(body.height) : 0
        radius: Math.round(body.radius)
    }

    component RecorderSpring: SpringAnimation {
        property bool horizontal: false
        // Scaling stiffness and damping keeps the default at the main island's rate.
        spring: (horizontal ? Motion.widthSpring : Motion.heightSpring) * Motion.timeScale * Motion.timeScale
        damping: (horizontal ? Motion.widthDamping : Motion.heightDamping) * Motion.timeScale
        mass: Motion.mass
        epsilon: Motion.epsilon
    }

    component RecorderPane: IslandPane {
        fadeOnly: root.reduced
        effects: root.effectsSupported && !root.reduced
        enterDelay: root.reduced ? 0 : Math.round(Motion.incomingDelay / Motion.timeScale)
        enterDuration: root.reduced ? root.fadeTime : Math.round(Motion.incomingDuration / Motion.timeScale)
        exitDuration: root.reduced ? root.fadeTime : root.exitTime
        textureWidth: Math.ceil(width)
    }

    Timer {
        id: retract
        interval: root.reduced ? root.fadeTime : root.exitTime
        onTriggered: {
            root.shapeMode = root.targetShape();
            Qt.callLater(root.settle);
        }
    }

    Timer { id: hoverGrace; interval: Math.round(Motion.recorderHoverGrace / Motion.timeScale) }

    QtObject {
        id: shape
        property real width: Math.min(root.width, root.shapeMode === "settings" ? root.settingsWidth
            : root.shapeMode === "tools" ? root.toolsWidth : root.shapeMode === "recording" ? root.clockWidth
            : root.shapeMode === "idle" ? Tokens.recorderIdleWidth : root.shapeMode === "drop" ? root.pillHeight : 0)
        property real height: root.shapeMode === "hidden" ? 0
            : root.shapeMode === "settings" ? root.settingsHeight : root.pillHeight
        property real radius: root.shapeMode === "settings" ? Tokens.radiusLarge : root.pillHeight / 2

        Behavior on width {
            enabled: root.ready && !root.reduced
            RecorderSpring { id: widthSpring; horizontal: true }
        }
        Behavior on height {
            enabled: root.ready && !root.reduced
            RecorderSpring { id: heightSpring }
        }
        Behavior on radius {
            enabled: root.ready && !root.reduced
            RecorderSpring { id: radiusSpring }
        }
    }

    QtObject {
        id: shake
        property real progress: 1
        readonly property real offset: Math.sin(progress * Math.PI * 8) * (1 - progress) * Motion.recorderShakeDistance
    }
    NumberAnimation {
        id: shakeAnimation
        target: shake
        property: "progress"
        from: 0
        to: 1
        duration: Math.round(Motion.recorderShake / Motion.timeScale)
    }
    Connections {
        target: root.controller
        function onShownChanged(): void { root.presentMode = ""; }
        function onShakeRequested(): void {
            if (!root.reduced)
                shakeAnimation.restart();
        }
    }

    RecorderDrop {
        id: drop
        x: root.originX
        sourceEdge: root.sourceBottom
        landingTop: root.landingY
        diameter: root.pillHeight
        onSettled: atLanding => {
            if (!atLanding && root.mode === "hidden")
                root.controller.settled(false);
            else
                root.retarget();
        }
    }

    IslandSurface {
        id: body
        visible: root.reduced || drop.landed
        x: root.originX + shake.offset - width / 2
        y: root.landingY
        width: Math.max(0, shape.width)
        height: Math.max(0, shape.height)
        radius: Math.max(0, Math.min(shape.radius, width / 2, height / 2))
        opacity: root.controller.selecting || (root.reduced && (!root.controller.shown || !root.ready)) ? 0 : 1
        antialiasing: true
        Behavior on opacity {
            enabled: root.reduced && !root.controller.selecting
            NumberAnimation { duration: root.fadeTime; easing.type: Motion.incomingEasing }
        }
    }

    Item {
        id: contents
        x: body.x
        y: body.y
        width: body.width
        height: body.height
        clip: true
        visible: body.visible
        opacity: body.opacity
        HoverHandler {
            id: hover
            enabled: root.interactive && root.recordingOn
            onHoveredChanged: {
                if (hovered || !root.controller.shown)
                    hoverGrace.stop();
                else if (root.recordingOn)
                    hoverGrace.restart();
            }
        }

        Item {
            id: maskPlane
            anchors.horizontalCenter: parent.horizontalCenter
            width: root.planeWidth
            height: root.planeHeight
            visible: false
            layer.enabled: contentPlane.layer.enabled
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: body.width
                height: body.height
                radius: body.radius
                color: Theme.fg
            }
        }

        Item {
            id: contentPlane
            anchors.horizontalCenter: parent.horizontalCenter
            width: root.planeWidth
            height: root.planeHeight
            layer.enabled: root.effectsSupported && !root.reduced && (root.shapeMoving
                || idle.transitioning || clockPane.transitioning || settingsPane.transitioning || tools.transitioning)
            layer.effect: MultiEffect {
                autoPaddingEnabled: false
                maskEnabled: true
                maskSource: maskPlane
            }

            RecorderPane {
                id: idle
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(root.width, Tokens.recorderIdleWidth)
                height: root.pillHeight
                selected: drop.landed && root.mode === "idle"
                sourceComponent: Item {
                    RecorderButton {
                        x: Tokens.recorderInset
                        anchors.verticalCenter: parent.verticalCenter
                        glyph: Settings.value("recorder.mic", false) ? "mic" : "mic-off"
                        label: selected ? "Mute microphone" : "Enable microphone"
                        selected: glyph === "mic"
                        ink: selected ? Theme.accent : Theme.fgDim
                        enabled: !root.controller.busy && root.interactive
                        onClicked: root.controller.setPreference("mic", !selected)
                    }
                    RecorderButton {
                        x: parent.width - Tokens.recorderInset - width
                        anchors.verticalCenter: parent.verticalCenter
                        glyph: "settings"
                        label: "Recorder settings"
                        enabled: !root.controller.busy && root.interactive
                        onClicked: root.controller.settings(true)
                    }
                }
            }

            Item {
                id: signalDot
                readonly property real pillWidth: root.toolsOpen ? root.toolsWidth : root.clockWidth
                readonly property real indicatorCenter: root.toolsOpen ? Tokens.recorderInset + Tokens.recorderButton / 2
                    : Tokens.recorderIndicatorInset + Motion.recorderDot / 2
                property real offset: root.recordingOn ? indicatorCenter - pillWidth / 2
                    : idle.width / 2 - Tokens.recorderInset - Tokens.recorderButton * 1.5
                property real dotMix: root.recordingOn ? 1 : 0
                x: (parent.width - width) / 2 + offset
                y: (root.pillHeight - height) / 2
                width: root.recordingOn ? Motion.recorderDot : Tokens.recorderIconSize
                height: width
                visible: opacity > 0
                opacity: Math.max(idle.opacity, clockPane.opacity)
                    * (root.controller.paused ? Motion.recorderPulseOpacity : 1 - (1 - Motion.recorderPulseOpacity) * pulse.level)
                scale: root.reduced ? 1 : 1 - (1 - Motion.recorderPulseScale) * pulse.level
                Behavior on offset { enabled: !root.reduced; RecorderSpring { horizontal: true } }
                Behavior on width { enabled: !root.reduced; RecorderSpring { horizontal: true } }
                Behavior on dotMix {
                    NumberAnimation {
                        duration: root.reduced ? root.fadeTime : Math.round(Motion.incomingDuration / Motion.timeScale)
                        easing.type: Motion.incomingEasing
                    }
                }
                AssetIcon {
                    anchors.fill: parent
                    asset: "recorder/record.svg"
                    tint: Tokens.recorderSignal
                    opacity: 1 - signalDot.dotMix
                    visible: opacity > 0
                }
                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: Tokens.recorderSignal
                    opacity: signalDot.dotMix
                    visible: opacity > 0
                }
            }

            MouseArea {
                x: signalDot.x + (signalDot.width - width) / 2
                y: (root.pillHeight - height) / 2
                width: Tokens.recorderButton
                height: width
                enabled: root.mode === "idle" && root.interactive && !root.controller.busy && idle.opacity > 0.5
                cursorShape: Qt.PointingHandCursor
                Accessible.role: Accessible.Button
                Accessible.name: "Start recording"
                onClicked: root.controller.begin(false)
            }

            QtObject {
                id: pulse
                property real level: 0
                property SequentialAnimation cycle: SequentialAnimation {
                    running: root.controller.shown && root.controller.started && !root.controller.paused
                        && root.controller.state === "recording" && !root.reduced && !root.shapeMoving
                    loops: Animation.Infinite
                    onRunningChanged: if (!running) pulse.level = 0
                    NumberAnimation {
                        target: pulse; property: "level"; from: 0; to: 1
                        duration: Math.round(Motion.recorderPulse / Motion.timeScale); easing.type: Easing.InOutSine
                    }
                    NumberAnimation {
                        target: pulse; property: "level"; from: 1; to: 0
                        duration: Math.round(Motion.recorderPulse / Motion.timeScale); easing.type: Easing.InOutSine
                    }
                }
            }

            RecorderPane {
                id: clockPane
                property real offset: root.toolsOpen ? -Tokens.recorderButton * 1.5 : 0
                width: root.clockWidth
                height: root.pillHeight
                x: (parent.width - width) / 2 + offset
                selected: drop.landed && root.controller.shown && root.recordingOn
                Behavior on offset { enabled: !root.reduced; RecorderSpring { horizontal: true } }
                sourceComponent: RecorderTimer {
                    seconds: Math.floor(root.controller.elapsed / 1000)
                }
            }

            RecorderPane {
                id: tools
                width: Tokens.recorderButton * 3
                height: root.pillHeight
                x: (parent.width + root.toolsWidth) / 2 - Tokens.recorderInset - width
                selected: root.mode === "tools"
                sourceComponent: Item {
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        RecorderButton {
                            glyph: "hide"; label: "Hide recorder"
                            onClicked: root.controller.setShown(false)
                        }
                        RecorderButton {
                            glyph: root.controller.paused ? "play" : "pause"
                            label: root.controller.paused ? "Resume recording" : "Pause recording"
                            onClicked: root.controller.setPaused(!root.controller.paused)
                        }
                        RecorderButton {
                            glyph: "stop"; label: "Stop recording"
                            ink: Tokens.recorderSignal
                            onClicked: root.controller.stop()
                        }
                    }
                }
            }

            RecorderPane {
                id: settingsPane
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.settingsWidth
                height: root.settingsHeight
                selected: drop.landed && root.mode === "settings"
                sourceComponent: Item {
                    implicitHeight: settings.implicitHeight + Tokens.recorderInset * 2
                    onImplicitHeightChanged: root.settingsExtent = implicitHeight
                    Component.onCompleted: root.settingsExtent = implicitHeight
                    Flickable {
                        anchors.fill: parent
                        anchors.margins: Tokens.recorderInset
                        contentWidth: width
                        contentHeight: settings.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds
                        clip: true
                        RecorderSettings {
                            id: settings
                            width: parent.width
                            capabilities: root.controller.capabilities
                            error: root.controller.settingsError
                            onBackRequested: root.controller.settings(false)
                            onPreferenceChanged: (key, value) => root.controller.setPreference(key, value)
                        }
                    }
                }
            }
        }
    }
}
