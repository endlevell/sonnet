import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pipewire
import "../../core"
import ".."

Scope {
    id: root
    required property ShellScreen screen
    property string kind: ""
    property int level: 0
    property bool muted: false
    property bool capsLock: false
    readonly property bool volumeEnabled: Settings.value("control.volumeFeedback", true)
    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property bool validSink: (sink?.audio?.channels.length ?? 0) > 0
    readonly property int volume: Math.round((sink?.audio?.volume ?? 0) * 100)
    readonly property bool sinkMuted: sink?.audio?.muted ?? false
    property int trackedSink: -1
    property int lastVolume: -1
    property bool lastMuted: false

    PwObjectTracker { objects: root.volumeEnabled && root.sink ? [root.sink] : [] }

    function present(nextKind: string): void {
        hold.restart();
        kind = nextKind;
    }

    function refreshVolume(): void {
        const sinkId = volumeEnabled && validSink ? sink.id : -1;
        if (sinkId === trackedSink && sinkId >= 0 && (volume !== lastVolume || sinkMuted !== lastMuted)) {
            level = volume;
            muted = sinkMuted;
            present("volume");
        }
        trackedSink = sinkId;
        lastVolume = volume;
        lastMuted = sinkMuted;
    }

    onValidSinkChanged: Qt.callLater(refreshVolume)
    onSinkChanged: Qt.callLater(refreshVolume)
    onVolumeChanged: Qt.callLater(refreshVolume)
    onSinkMutedChanged: Qt.callLater(refreshVolume)
    onVolumeEnabledChanged: Qt.callLater(refreshVolume)

    Connections {
        target: Daemon
        function onEventReceived(name: string, level: var): void {
            if (name === "brightness.changed") {
                root.level = level;
                root.present("brightness");
            }
        }
    }

    GlobalShortcut {
        appid: "sonnet"
        name: "caps-lock-feedback"
        description: "Show Caps Lock state"
        onReleased: {
            // XKB can clear the lock on release, so a press can still report On.
            if (keyboardQuery.running) keyboardQuery.refreshQueued = true;
            else keyboardQuery.running = true;
        }
    }

    Process {
        id: keyboardQuery
        property bool refreshQueued: false
        command: ["hyprctl", "-j", "devices"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const keyboard = JSON.parse(text).keyboards.find(device => device.main);
                    if (typeof keyboard?.capsLock === "boolean") {
                        root.capsLock = keyboard.capsLock;
                        root.present("caps-lock");
                    }
                } catch (_) {
                    // The compositor may disconnect before returning a snapshot.
                }
            }
        }
        onExited: {
            if (refreshQueued) {
                refreshQueued = false;
                Qt.callLater(() => { running = true; });
            }
        }
    }

    Timer { id: hold; interval: Motion.osdHold }

    Loader {
        active: root.kind !== ""
        sourceComponent: PanelWindow {
            id: window
            property bool ready: false
            readonly property bool opening: ready && hold.running
            readonly property bool moving: widthSpring.running || heightSpring.running
                || plateFade.running || content.transitioning

            function release(): void {
                if (ready && !opening && !moving)
                    root.kind = "";
            }

            Component.onCompleted: Qt.callLater(() => { ready = true; })
            onOpeningChanged: Qt.callLater(release)
            onMovingChanged: Qt.callLater(release)

            screen: root.screen
            anchors.bottom: true
            margins.bottom: Tokens.feedbackMargin
            implicitWidth: Tokens.osdWidth + Motion.horizontalHeadroom * 2
            implicitHeight: Tokens.osdHeight + Motion.verticalHeadroom
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "sonnet-osd"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            color: "transparent"
            mask: Region {}

            IslandSurface {
                id: plate
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Tokens.spacing
                width: window.opening ? Tokens.osdWidth : Tokens.osdSeedWidth
                height: window.opening ? Tokens.osdHeight : Tokens.islandCompactHeight
                radius: height / 2
                opacity: window.opening ? 1 : 0
                clip: true

                Behavior on width {
                    enabled: !Motion.reducedMotion
                    SpringAnimation {
                        id: widthSpring
                        spring: Motion.widthSpring
                        damping: Motion.widthDamping
                        mass: Motion.mass
                        epsilon: Motion.epsilon
                    }
                }
                Behavior on height {
                    enabled: !Motion.reducedMotion
                    SpringAnimation {
                        id: heightSpring
                        spring: Motion.heightSpring
                        damping: Motion.heightDamping
                        mass: Motion.mass
                        epsilon: Motion.epsilon
                    }
                }
                Behavior on opacity {
                    NumberAnimation {
                        id: plateFade
                        duration: Motion.reducedMotion ? Motion.controlFeedbackDuration
                            : window.opening ? Motion.incomingDuration : Motion.outgoingDuration
                        easing.type: window.opening ? Motion.incomingEasing : Motion.outgoingEasing
                    }
                }
                IslandPane {
                    id: content
                    anchors.centerIn: parent
                    width: Tokens.osdWidth - Tokens.osdInset * 2
                    height: Tokens.osdHeight
                    selected: window.opening
                    fadeOnly: Motion.reducedMotion
                    enterDelay: Motion.reducedMotion ? 0 : Motion.incomingDelay
                    enterDuration: Motion.reducedMotion ? Motion.controlFeedbackDuration : Motion.incomingDuration
                    exitDuration: Motion.reducedMotion ? Motion.controlFeedbackDuration : Motion.outgoingDuration
                    sourceComponent: Row {
                        id: feedback
                        spacing: Tokens.osdGap
                        readonly property bool caps: root.kind === "caps-lock"
                        readonly property bool isMuted: root.kind === "volume" && root.muted

                        Item {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Tokens.osdIcon
                            height: width
                            AssetIcon {
                                anchors.fill: parent
                                visible: !feedback.caps
                                asset: root.kind === "brightness" ? "control/brightness.svg" : "control/volume.svg"
                                tint: feedback.isMuted ? Theme.fgDim : Theme.accent
                            }
                            Text {
                                anchors.centerIn: parent
                                visible: feedback.caps
                                text: "⇪"
                                color: root.capsLock ? Theme.accent : Theme.fgDim
                                font.family: Tokens.fontFamily
                                font.pixelSize: Tokens.osdIcon
                                Accessible.ignored: true
                            }
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - parent.spacing - Tokens.osdIcon
                            spacing: Tokens.grid

                            Item {
                                width: parent.width
                                height: heading.implicitHeight
                                Text {
                                    id: heading
                                    text: root.kind === "brightness" ? "Brightness"
                                        : root.kind === "caps-lock" ? "Caps Lock" : "Volume"
                                    color: Theme.fg
                                    font.family: Tokens.fontFamily
                                    font.pixelSize: Tokens.fontBody
                                    font.weight: Font.DemiBold
                                }
                                Text {
                                    anchors.right: parent.right
                                    text: root.kind === "caps-lock" ? (root.capsLock ? "On" : "Off")
                                        : root.kind === "volume" && root.muted ? "Muted" : root.level + "%"
                                    color: Theme.fgDim
                                    font.family: Tokens.fontFamily
                                    font.pixelSize: Tokens.fontBody
                                }
                            }

                            Rectangle {
                                visible: root.kind !== "caps-lock"
                                width: parent.width
                                height: Tokens.osdTrack
                                radius: height / 2
                                color: Theme.surfaceHighest
                                clip: true

                                Rectangle {
                                    width: parent.width * (root.kind === "volume" && root.muted ? 0
                                        : Math.min(100, Math.max(0, root.level)) / 100)
                                    height: parent.height
                                    radius: parent.radius
                                    color: Theme.accent
                                    Behavior on width {
                                        enabled: !Motion.reducedMotion
                                        SpringAnimation {
                                            spring: Motion.widthSpring
                                            damping: Motion.widthDamping
                                            mass: Motion.mass
                                            epsilon: Motion.epsilon
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
