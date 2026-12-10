import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Layouts
import Quickshell.Io
import "../core"
import "settings"

FocusScope {
    id: root
    objectName: "controlAudioMixer"
    required property bool active
    required property bool reducedMotion
    signal done()
    property int readId: 0
    property int writeId: 0
    property bool refreshQueued: false
    property bool loaded: false
    property bool liveUpdatesLost: false
    property bool outputChanging: false
    property bool awaitingWriteSnapshot: false
    property bool ready: false
    readonly property bool writing: writeId !== 0 || awaitingWriteSnapshot
    property string readError: ""
    property string writeError: ""

    function start(): void {
        liveUpdatesLost = false;
        subscription.running = true;
        refresh();
    }

    function refresh(): void {
        if (!active) return;
        if (readId || writeId) {
            refreshQueued = true;
            return;
        }
        refreshQueued = false;
        readId = Daemon.call("control", "mixer", ["get"]);
        if (!readId) readError = "Sonnet is disconnected";
    }

    function change(args: var): void {
        if (!active || writing) return;
        writeError = "";
        writeId = Daemon.call("control", "mixer", args);
        outputChanging = writeId !== 0 && args[0] === "output";
        if (!writeId) writeError = "Sonnet is disconnected";
    }

    function updateRows(model: ListModel, items: var): void {
        for (let i = model.count - 1; i >= 0; --i) {
            const key = model.get(i).key;
            if (!items.some(item => item.key === key)) model.remove(i);
        }
        for (let i = 0; i < items.length; ++i) {
            let from = i;
            while (from < model.count && model.get(from).key !== items[i].key) ++from;
            if (from === model.count) model.insert(i, items[i]);
            else {
                if (from !== i) model.move(from, i, 1);
                model.set(i, items[i]);
            }
        }
    }

    function reveal(item: Item): void {
        const y = item.mapToItem(rows, 0, 0).y;
        if (y < viewport.contentY) viewport.contentY = y;
        else if (y + item.height > viewport.contentY + viewport.height)
            viewport.contentY = y + item.height - viewport.height;
    }

    Component.onCompleted: {
        ready = true;
        if (active) start();
        back.forceActiveFocus();
    }
    onActiveChanged: {
        if (!ready) return;
        if (active) {
            start();
            back.forceActiveFocus();
        } else {
            subscription.running = false;
            refreshDelay.stop();
            readId = 0;
            writeId = 0;
            outputChanging = false;
            awaitingWriteSnapshot = false;
        }
    }

    ListModel { id: outputs }
    ListModel { id: applications }

    Process {
        id: subscription
        command: ["pactl", "subscribe"]
        environment: ({LC_ALL: "C"})
        stdout: SplitParser {
            onRead: line => {
                if (root.active && / on (sink-input|sink|card|server)(?:\s|$)/.test(line))
                    refreshDelay.start();
            }
        }
        onExited: if (root.active) root.liveUpdatesLost = true
    }

    Timer {
        id: refreshDelay
        interval: Math.max(1, Motion.controlFeedbackDuration)
        onTriggered: root.refresh()
    }

    Connections {
        target: Daemon
        enabled: root.active
        function onResponseReceived(id: int, result: var, error: var): void {
            if (id === root.readId) {
                root.readId = 0;
                root.readError = error?.message ?? "";
                if (!error) {
                    root.updateRows(outputs, result.outputs);
                    root.updateRows(applications, result.streams);
                    root.loaded = true;
                }
                root.awaitingWriteSnapshot = false;
                if (root.refreshQueued) root.refresh();
            } else if (id === root.writeId) {
                root.writeId = 0;
                root.awaitingWriteSnapshot = !root.readId;
                root.writeError = error?.message ?? "";
                if (root.outputChanging && !error) Daemon.call("control", "refresh", []);
                root.outputChanging = false;
                refreshDelay.stop();
                root.refresh();
                if (!root.readId) root.awaitingWriteSnapshot = false;
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.controlInset
        spacing: Tokens.controlGap

        Item {
            objectName: "mixerHeader"
            Layout.fillWidth: true
            implicitHeight: back.implicitHeight
            opacity: headerReveal.progress
            transform: MixerReveal { id: headerReveal }

            SettingsButton {
                id: back
                anchors.verticalCenter: parent.verticalCenter
                text: "Back"
                onClicked: root.done()
            }
            MixerLabel {
                anchors.centerIn: parent
                text: "Audio Mixer"
                font.pixelSize: Tokens.controlTimeFont
                font.weight: Font.DemiBold
            }
        }

        Flickable {
            id: viewport
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: rows.height
            boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: C.ScrollBar { policy: C.ScrollBar.AsNeeded }

            Column {
                id: rows
                width: viewport.width - Tokens.grid
                spacing: Tokens.controlGap
                move: Transition {
                    enabled: root.active && !root.reducedMotion
                    NumberAnimation {
                        property: "y"
                        duration: Math.round(Motion.incomingDuration / Motion.timeScale)
                        easing.type: Motion.incomingEasing
                    }
                }

                MixerLabel {
                    text: "Output"
                    font.weight: Font.DemiBold
                    opacity: outputTitleReveal.progress
                    transform: MixerReveal { id: outputTitleReveal; step: 1 }
                }
                Repeater {
                    model: outputs
                    delegate: SettingsButton {
                        id: output
                        required property int index
                        required property string sink
                        required property string port
                        required property string title
                        required property string detail
                        required property bool current
                        objectName: "mixerOutput"
                        width: rows.width
                        opacity: outputReveal.progress
                        transform: MixerReveal { id: outputReveal; step: 1 + Math.min(output.index, 2) }
                        alignment: Text.AlignLeft
                        iconAsset: "control/volume.svg"
                        selected: current
                        text: detail ? title + " · " + detail : title
                        enabled: !root.writing
                        Accessible.checkable: true
                        Accessible.checked: current
                        onActiveFocusChanged: if (activeFocus) root.reveal(output)
                        onClicked: if (!current) root.change(["output", sink, port || null])
                    }
                }
                Loader {
                    active: root.loaded && outputs.count === 0
                    visible: active
                    sourceComponent: MixerLabel {
                        text: "No audio outputs available"
                        color: Theme.fgDim
                        opacity: emptyOutputReveal.progress
                        transform: MixerReveal { id: emptyOutputReveal; step: 1 }
                    }
                }

                MixerLabel {
                    text: "Applications"
                    font.weight: Font.DemiBold
                    opacity: appsTitleReveal.progress
                    transform: MixerReveal { id: appsTitleReveal; step: 2 }
                }
                Repeater {
                    model: applications
                    delegate: FocusScope {
                        id: stream
                        required property int index
                        required property real streamId
                        required property string title
                        required property int level
                        required property bool muted
                        required property bool adjustable
                        objectName: "mixerStream"
                        width: rows.width
                        height: Tokens.controlLevelHeight
                        opacity: streamReveal.progress
                        transform: MixerReveal { id: streamReveal; step: 2 + Math.min(stream.index, 2) }
                        onActiveFocusChanged: if (activeFocus) root.reveal(stream)

                        Rectangle {
                            anchors.fill: parent
                            radius: Tokens.radiusMedium
                            color: Theme.surface
                        }
                        ControlLevel {
                            anchors.fill: parent
                            label: stream.muted ? stream.title + " · Muted" : stream.title
                            asset: "control/volume.svg"
                            iconActionLabel: stream.muted ? "Unmute " + stream.title : "Mute " + stream.title
                            level: Math.min(100, stream.level)
                            available: stream.adjustable
                            muted: stream.muted
                            busy: root.writing
                            reducedMotion: root.reducedMotion
                            onCommitted: value => root.change(["volume", stream.streamId, value])
                            onIconActivated: root.change(["mute", stream.streamId, !stream.muted])
                        }
                        SettingsButton {
                            visible: !stream.adjustable
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            enabled: !root.writing
                            text: stream.muted ? "Unmute" : "Mute"
                            onClicked: root.change(["mute", stream.streamId, !stream.muted])
                        }
                    }
                }
                Loader {
                    active: (root.loaded && applications.count === 0) || (!root.loaded && root.readId !== 0)
                    visible: active
                    sourceComponent: MixerLabel {
                        text: root.loaded ? "Play audio in an app to adjust it here." : "Reading audio devices…"
                        color: Theme.fgDim
                        opacity: hintReveal.progress
                        transform: MixerReveal { id: hintReveal; step: 2 }
                    }
                }
            }
        }

        RowLayout {
            visible: opacity > 0 || status.text.length > 0
            Layout.fillWidth: true
            opacity: status.text.length > 0 ? 1 : 0
            Behavior on opacity {
                NumberAnimation { duration: Math.round(Motion.controlFeedbackDuration / Motion.timeScale) }
            }
            MixerLabel {
                id: status
                Layout.fillWidth: true
                color: Theme.fgDim
                wrapMode: Text.Wrap
                text: root.writeError || root.readError || (root.liveUpdatesLost ? "Live audio updates unavailable" : "")
            }
            SettingsButton {
                visible: root.liveUpdatesLost || root.readError.length > 0
                text: "Retry"
                onClicked: root.start()
            }
        }
    }

    component MixerReveal: Translate {
        id: reveal
        property int step: 0
        property real progress: 1
        y: root.reducedMotion ? 0 : Tokens.mixerRevealTravel * (1 - progress)
        Component.onCompleted: if (root.active) {
            progress = 0;
            arrival.start();
        }
        property SequentialAnimation arrival: SequentialAnimation {
            PauseAnimation {
                duration: root.reducedMotion ? 0 : Math.round(reveal.step * Motion.mixerRevealStep / Motion.timeScale)
            }
            NumberAnimation {
                target: reveal
                property: "progress"
                to: 1
                duration: Math.round((root.reducedMotion ? Motion.controlFeedbackDuration : Motion.incomingDuration)
                    / Motion.timeScale)
                easing.type: Motion.incomingEasing
            }
        }
    }

    component MixerLabel: Text {
        color: Theme.fg
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.controlLabelFont
        textFormat: Text.PlainText
    }
}
