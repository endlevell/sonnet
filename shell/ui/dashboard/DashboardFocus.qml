import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import "../../core"

Rectangle {
    id: root
    objectName: "dashboardFocus"
    required property bool opened
    required property bool reducedMotion
    property var snapshot: null
    property int pending: 0
    property real remaining: 0
    property bool error: false
    readonly property bool running: snapshot?.status === "running" && remaining > 0
    readonly property int seconds: Math.ceil(remaining / 1000)

    radius: Tokens.radiusLarge
    color: Theme.surface

    function command(action: string, args: var): void {
        if (!opened || pending) return;
        pending = Daemon.call("focus", action, args);
        error = pending === 0;
    }

    onOpenedChanged: {
        if (opened) command("get", []);
        else countdown.stop();
    }
    Component.onCompleted: command("get", [])

    Connections {
        target: Daemon
        function onConnectedChanged(): void {
            root.pending = 0;
            if (Daemon.connected) root.command("get", []);
            else {
                countdown.stop();
                root.snapshot = null;
                root.error = true;
            }
        }
        function onResponseReceived(id: int, result: var, error: var): void {
            if (id !== root.pending || !root.pending) return;
            root.pending = 0;
            root.error = !!error;
            if (!result) return;
            countdown.stop();
            root.snapshot = result;
            root.remaining = result.remainingMs;
            if (root.opened && root.running) countdown.start();
        }
    }

    NumberAnimation {
        id: countdown
        target: root
        property: "remaining"
        to: 0
        duration: Math.max(1, Math.round(root.snapshot?.remainingMs ?? 0))
        onFinished: root.command("get", [])
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: Tokens.dashboardInset
        spacing: Tokens.dashboardGap + Tokens.grid
        Item {
            id: dial
            Layout.preferredWidth: Tokens.dashboardDialSize
            Layout.preferredHeight: Tokens.dashboardDialSize
            readonly property real dialRadius: (width - Tokens.dashboardDialStroke) / 2
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeWidth: Tokens.dashboardDialStroke
                    strokeColor: Theme.surfaceHighest
                    fillColor: "transparent"
                    PathAngleArc {
                        centerX: dial.width / 2
                        centerY: dial.height / 2
                        radiusX: dial.dialRadius
                        radiusY: dial.dialRadius
                        startAngle: -90
                        sweepAngle: 360
                    }
                }
                ShapePath {
                    strokeWidth: Tokens.dashboardDialStroke
                    strokeColor: Theme.accent
                    capStyle: ShapePath.RoundCap
                    fillColor: "transparent"
                    PathAngleArc {
                        centerX: dial.width / 2
                        centerY: dial.height / 2
                        radiusX: dial.dialRadius
                        radiusY: dial.dialRadius
                        startAngle: -90
                        sweepAngle: root.snapshot ? Math.min(360, 360 * root.seconds * 1000 / root.snapshot.totalMs) : 0
                        Behavior on sweepAngle {
                            enabled: !root.reducedMotion
                            NumberAnimation { duration: Motion.controlFeedbackDuration; easing.type: Motion.incomingEasing }
                        }
                    }
                }
            }
            Text {
                anchors.centerIn: parent
                text: !root.snapshot ? "—:—" : Math.floor(root.seconds / 60) + ":" + String(root.seconds % 60).padStart(2, "0")
                color: Theme.fg
                font.family: Tokens.fontDisplay
                font.pixelSize: Tokens.dashboardDialFont
                font.weight: Font.Bold
                font.features: { "tnum": 1 }
                Accessible.name: "Time remaining " + text
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.grid
            Text {
                Layout.fillWidth: true
                text: root.error ? "Focus timer unavailable"
                    : root.snapshot?.status === "finished" ? "Session complete" : "Focus session"
                color: Theme.fgDim
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.fontCaption
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            RowLayout {
                spacing: Tokens.grid
                DashboardButton {
                    text: "Focus"
                    quiet: true
                    selected: root.snapshot?.mode === "focus"
                    enabled: !!root.snapshot && !root.running && !root.pending
                    reducedMotion: root.reducedMotion
                    onClicked: root.command("select", ["focus"])
                }
                DashboardButton {
                    text: "Break"
                    quiet: true
                    selected: root.snapshot?.mode === "break"
                    enabled: !!root.snapshot && !root.running && !root.pending
                    reducedMotion: root.reducedMotion
                    onClicked: root.command("select", ["break"])
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.grid
                DashboardButton {
                    Layout.fillWidth: true
                    text: root.running ? "Pause" : root.snapshot?.status === "paused" ? "Resume" : "Start"
                    primary: true
                    enabled: !!root.snapshot && !root.pending
                    reducedMotion: root.reducedMotion
                    onClicked: root.command(root.running ? "pause" : "start", [])
                }
                DashboardButton {
                    text: "Reset"
                    enabled: !!root.snapshot && root.snapshot.status !== "ready" && !root.pending
                    reducedMotion: root.reducedMotion
                    onClicked: root.command("reset", [])
                }
            }
        }
    }
}
