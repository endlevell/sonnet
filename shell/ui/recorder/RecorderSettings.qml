import QtQuick
import "../../core"

Column {
    id: root
    required property var capabilities
    required property string error
    readonly property var available: capabilities?.choices ?? ({})
    readonly property var codecs: available.codecs ?? []
    readonly property string preferredCodec: Settings.value("recorder.codec", "")
    readonly property string codec: codecs.includes(preferredCodec) ? preferredCodec : (codecs[0] ?? "")
    readonly property var formats: capabilities?.formats?.[codec] ?? []
    readonly property var microphones: (available.microphones ?? []).some(input => input.id === "default_input")
        ? available.microphones : [{ id: "default_input", label: "Default input" }].concat(available.microphones ?? [])
    signal backRequested()
    signal preferenceChanged(string key, var value)
    spacing: Tokens.spacing

    function options(names: var): var {
        return names.map(name => ({ id: name, label: name }));
    }

    component Heading: Text {
        color: Theme.accent
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.fontCaption
        font.weight: Font.DemiBold
        topPadding: Tokens.spacing
    }

    component Setting: RecorderSetting {
        width: root.width
        onChanged: (key, value) => root.preferenceChanged(key, value)
    }

    Item {
        width: parent.width
        height: Tokens.recorderButton
        RecorderButton {
            id: back
            glyph: "back"
            label: "Back to recorder"
            onClicked: root.backRequested()
        }
        Text {
            anchors.left: back.right
            anchors.leftMargin: Tokens.spacing
            anchors.verticalCenter: parent.verticalCenter
            text: "Recorder settings"
            color: Theme.fg
            font.family: Tokens.fontDisplay
            font.pixelSize: Tokens.fontClock
            font.weight: Font.DemiBold
        }
    }

    Text {
        width: parent.width
        text: root.error || "Checking capture options…"
        visible: !!root.error || !root.capabilities
        wrapMode: Text.Wrap
        color: Theme.fgDim
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.fontCaption
    }

    Heading { text: "Capture" }
    Setting {
        label: "Source"; keyName: "source"; fallback: ""
        choices: (root.available.monitors ?? []).map(monitor => monitor)
            .concat(root.available.region ? [{ id: "region", label: "Select region" }] : [])
            .concat(root.available.monitors?.length ? [{ id: "", label: "Island display" }] : [])
    }
    Setting {
        label: "Show cursor"; keyName: "cursor"; fallback: true
        choices: [{ id: false, label: "Off" }, { id: true, label: "On" }]
    }

    Heading { text: "Video" }
    Setting {
        label: "Video codec"; keyName: "codec"; fallback: ""
        choices: root.codecs.length ? [{ id: "", label: "Auto · " + root.codecs[0] }].concat(root.options(root.codecs)) : []
    }
    Setting {
        label: "File format"; keyName: "container"; fallback: root.formats[0] ?? ""
        choices: root.options(root.formats)
    }
    Setting {
        label: "Quality"; keyName: "quality"; fallback: "high"
        choices: [{ id: "medium", label: "Medium" }, { id: "high", label: "High" },
            { id: "very_high", label: "Very high" }, { id: "ultra", label: "Ultra" }]
    }
    Setting {
        label: "Frame rate"; keyName: "fps"; fallback: "60"
        choices: ["30", "60", "120"].map(rate => ({ id: rate, label: rate + " fps" }))
    }

    Heading { text: "Audio" }
    Setting {
        label: "System audio"; keyName: "systemAudio"; fallback: false
        choices: [{ id: false, label: "Off" }, { id: true, label: "On" }]
    }
    Setting {
        label: "Microphone"; keyName: "microphone"; fallback: "default_input"
        choices: root.microphones
    }
    Setting {
        label: "Audio codec"; keyName: "audioCodec"; fallback: "aac"
        choices: root.options((root.formats.includes(Settings.value("recorder.container", "mp4"))
            ? Settings.value("recorder.container", "mp4") : root.formats[0]) === "webm" ? ["opus"] : ["aac", "opus"])
    }

    Heading { text: "Save to" }
    Setting {
        label: "Folder"; keyName: "directory"; fallback: "~/Videos/Recordings"
        choices: root.options(["~/Videos/Recordings", "~/Videos"])
    }
    Setting {
        label: "Filename"; keyName: "filename"; fallback: "recording-YYYY-MM-DD_HH-MM-SS"
        choices: root.options(["recording-YYYY-MM-DD_HH-MM-SS", "capture-YYYY-MM-DD_HH-MM-SS"])
    }
}
