import QtQuick
import "../core"

Rectangle {
    id: root
    objectName: "mediaVisualizer"
    required property bool opened
    required property bool playing
    required property bool reducedMotion
    property bool showStatus: true
    property bool compactStatus: false
    property int contentInset: Tokens.controlInset
    property color barAccent: Theme.accent
    property bool flatBars: false
    property SpectrumFeed sharedFeed: null
    readonly property var levels: (sharedFeed ?? localFeed).levels
    readonly property bool failed: (sharedFeed ?? localFeed).failed
    readonly property bool listening: opened && playing && Daemon.connected

    radius: Tokens.radiusLarge
    color: Theme.surface

    SpectrumFeed {
        id: localFeed
        listening: root.listening && !root.sharedFeed
    }

    Text {
        id: label
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.margins: root.contentInset
        text: "Visualizer"
        color: Theme.fg
        font.family: Tokens.fontFamily
        font.pixelSize: root.compactStatus ? Tokens.fontBody : Tokens.fontBody + Tokens.grid
        font.weight: Font.Bold
    }
    Text {
        visible: root.showStatus
        anchors.right: parent.right
        anchors.baseline: label.baseline
        anchors.rightMargin: root.contentInset
        width: Math.max(0, Math.min(implicitWidth, parent.width - label.width - root.contentInset * 3))
        elide: Text.ElideRight
        horizontalAlignment: Text.AlignRight
        text: root.failed || !Daemon.connected ? (root.compactStatus ? "Unavailable" : "Audio monitor unavailable")
            : !root.playing ? (root.compactStatus ? "No audio" : "Play media to start")
            : !root.levels.length ? "Listening…" : "System output"
        color: Theme.fgDim
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.fontCaption
    }
    Row {
        id: chart
        anchors.top: label.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: root.contentInset
        spacing: Tokens.mediaSpectrumGap
        Accessible.ignored: true
        Repeater {
            model: Tokens.mediaSpectrumBands
            delegate: Item {
                id: band
                required property int index
                readonly property real level: (root.levels[index] ?? 0) / 100
                width: Math.max(0, (chart.width - chart.spacing * (Tokens.mediaSpectrumBands - 1)) / Tokens.mediaSpectrumBands)
                height: chart.height
                Rectangle {
                    id: bar
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: Math.max(Tokens.mediaSpectrumFloor, parent.height * band.level)
                    radius: width / 2
                    color: root.barAccent
                    gradient: root.flatBars ? null : barGradient
                    property Gradient barGradient: Gradient {
                        GradientStop { position: 0; color: root.barAccent }
                        GradientStop { position: 1; color: Theme.surfaceHighest }
                    }
                    Behavior on height {
                        id: smoothing
                        enabled: !root.reducedMotion
                        NumberAnimation {
                            duration: smoothing.targetValue > bar.height ? Motion.mediaSpectrumAttack : Motion.mediaSpectrumDecay
                            easing.type: Motion.incomingEasing
                        }
                    }
                }
            }
        }
    }
}
