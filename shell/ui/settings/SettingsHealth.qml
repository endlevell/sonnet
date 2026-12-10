import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../core"

SettingsSection {
    id: root
    title: "System Health"
    description: "Check the desktop services Sonnet uses."
    property var checks: []
    property string message: ""

    Component.onCompleted: probe.running = true

    Process {
        id: probe
        command: [Quickshell.shellPath("../integrations/hyprland/desktop"), "session", "health", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.checks = JSON.parse(text);
                } catch (_) {
                    root.message = "Health checks couldn’t run. Try desktop session health in a terminal.";
                }
            }
        }
        onExited: exitCode => {
            if (exitCode !== 0) root.message = "Health checks couldn’t run. Try desktop session health in a terminal.";
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.margins: Tokens.grid * 3
        spacing: Tokens.grid * 2
        SettingsButton {
            text: probe.running ? "Checking…" : "Run checks"
            enabled: !probe.running
            onClicked: {
                root.message = "";
                probe.running = true;
            }
        }
        SettingsButton {
            text: "Copy report"
            enabled: !probe.running && root.checks.length > 0 && !copy.running
            onClicked: copy.running = true
        }
    }
    Process {
        id: copy
        command: ["wl-copy", root.checks.map(check => check.title + " · " + check.status
            + (check.detail ? "\n" + check.detail : "")).join("\n")]
        onExited: exitCode => root.message = exitCode === 0 ? "Report copied." : "Couldn’t copy the report. Check that wl-copy is installed."
    }
    Text {
        Layout.fillWidth: true
        text: root.message
        visible: text.length > 0
        color: Theme.fgDim
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.settingsCaptionFont
        wrapMode: Text.Wrap
        Accessible.role: Accessible.AlertMessage
    }
    Repeater {
        model: root.checks
        delegate: SettingsRow {
            required property var modelData
            Layout.fillWidth: true
            label: modelData.title
            description: modelData.detail
            divider: index + 1 < root.checks.length
            required property int index
            Text {
                anchors.right: parent.right
                text: modelData.status
                color: text === "Ready" ? Theme.accent : Theme.fgDim
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.settingsCaptionFont
            }
        }
    }
}
