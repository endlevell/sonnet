import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import "../../core"
import ".."

Scope {
    id: root
    required property bool available
    required property ShellScreen islandScreen
    readonly property bool enabled: available && Settings.value("visualizer.enabled", false)
    readonly property string output: Settings.value("visualizer.output", "")
    readonly property ShellScreen screen: output
        ? Quickshell.screens.find(item => item.name === output) ?? null
        : islandScreen
    readonly property var monitor: screen ? Hyprland.monitors.values.find(item => item.name === screen.name) : null
    readonly property bool covered: monitor?.activeWorkspace?.hasFullscreen ?? false
    property bool retained: false

    onEnabledChanged: {
        if (enabled) retained = true;
        else if (!screen || covered || !surfaces.instances[0]?.visualOpacity) retained = false;
    }
    Component.onCompleted: if (enabled) retained = true

    Variants {
        id: surfaces
        model: root.available && root.screen && (root.enabled || root.retained) ? [root.screen] : []
        delegate: PanelWindow {
            id: panel
            required property ShellScreen modelData
            screen: modelData
            readonly property string position: Settings.value("visualizer.anchor", "bottom")
            readonly property bool present: !root.covered
            readonly property bool sampling: present && root.enabled
            readonly property real visualOpacity: content.opacity
            readonly property int offsetX: Settings.value("visualizer.offsetX", 0)
            readonly property int offsetY: Settings.value("visualizer.offsetY", 0)
            readonly property int remainingWidth: Math.max(0, screen.width - implicitWidth)
            readonly property int remainingHeight: Math.max(0, screen.height - implicitHeight)
            readonly property string style: Settings.value("visualizer.style", "bars")
            readonly property bool peaks: style !== "wave" && !Motion.reducedMotion && Settings.value("visualizer.peakHold", true)

            visible: present && (root.enabled || content.opacity > 0)
            anchors { top: true; left: true }
            margins.left: Math.max(0, Math.min(remainingWidth, offsetX
                + (position.includes("left") ? 0 : position.includes("right") ? remainingWidth : remainingWidth / 2)))
            margins.top: Math.max(0, Math.min(remainingHeight, offsetY
                + (position.includes("top") ? 0 : position.includes("bottom") ? remainingHeight : remainingHeight / 2)))
            implicitWidth: Math.min(screen.width, Settings.value("visualizer.width", 1600))
            implicitHeight: Math.min(screen.height, Settings.value("visualizer.height", 320))
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Background
            WlrLayershell.namespace: "sonnet-desktop-visualizer"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            mask: Region {}

            SpectrumFeed { id: feed; listening: panel.sampling && Daemon.connected }
            DesktopSpectrum {
                id: spectrum
                active: panel.sampling
                samples: feed.levels
                count: Settings.value("visualizer.barCount", 48)
                frameRate: Number(Settings.value("visualizer.frameRate", "60"))
                idleDelay: Settings.value("visualizer.idleDelay", 2500)
                showPeaks: panel.peaks
            }

            Item {
                id: content
                anchors.fill: parent
                clip: true
                opacity: 0
                Component.onCompleted: opacity = Qt.binding(() => !root.enabled ? 0
                    : spectrum.quiet ? Settings.value("visualizer.idleOpacity", 0.18) : 1)
                onOpacityChanged: if (opacity === 0 && !root.enabled) root.retained = false
                Behavior on opacity {
                    NumberAnimation {
                        duration: Math.round((root.enabled && !spectrum.quiet ? Motion.incomingDuration
                            : Motion.outgoingDuration) / Motion.timeScale)
                        easing.type: Motion.incomingEasing
                    }
                }

                DesktopVisualizerShape {
                    anchors.fill: parent
                    style: panel.style
                    fullWidth: panel.remainingWidth === 0
                    bottomPadding: fullWidth && panel.position.includes("bottom")
                        ? Math.min(height / 4, Math.round(panel.screen.height * Tokens.desktopSpectrumBottomInsetRatio))
                        : 0
                    values: spectrum.values
                    peaks: panel.peaks ? spectrum.peaks : []
                    count: spectrum.count
                    bandWidth: Settings.value("visualizer.barWidth", 24)
                    gap: Settings.value("visualizer.gap", 8)
                    rounded: Settings.value("visualizer.rounded", true)
                    mirror: Settings.value("visualizer.mirror", false)
                    radialRadius: Settings.value("visualizer.radialRadius", 72)
                    radialRotation: Settings.value("visualizer.radialRotation", 0)
                    waveFill: Settings.value("visualizer.waveFill", false)
                    accent: Theme.accent
                    secondary: Settings.value("visualizer.colorMode", "accent") === "gradient"
                        ? Theme.widgetMedia : Theme.accent
                    glow: Settings.value("visualizer.glow", false) ? Settings.value("visualizer.glowStrength", 0.32) : 0
                }
            }
        }
    }

    onScreenChanged: if (!screen && !enabled) retained = false
    onAvailableChanged: if (!available) retained = false
}
