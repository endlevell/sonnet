import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Layouts
import QtQuick.Templates as T
import Quickshell.Io
import "../core"

Rectangle {
    id: root
    objectName: "mediaQueue"
    required property bool opened
    required property bool reducedMotion
    required property string playerName
    required property int trackId
    required property bool canControl

    property var snapshot: null
    property string error: ""
    property int nextId: 0
    property int lookupId: 0
    property int selectionId: 0
    readonly property bool loading: lookupId !== 0
    readonly property var tracks: snapshot?.tracks ?? []

    color: Theme.surface
    radius: Tokens.radiusLarge

    function send(action: string, args: var): int {
        if (!socket.connected || !opened) return 0;
        const id = ++nextId;
        socket.write(JSON.stringify({version: 1, id: id, target: "queue", fn: action, args: args}) + "\n");
        socket.flush();
        return id;
    }

    function refresh(): void {
        if (!opened || !socket.connected) return;
        error = "";
        lookupId = send("get", [playerName]);
    }

    onTrackIdChanged: Qt.callLater(refresh)
    onPlayerNameChanged: {
        snapshot = null;
        error = "";
        lookupId = 0;
        selectionId = 0;
        Qt.callLater(refresh);
    }

    // Use the queue's own connection so a slow player never delays island input.
    Socket {
        id: socket
        path: Daemon.runtimeDir + "/sonnet.sock"
        connected: root.opened && root.playerName !== "" && Daemon.connected
        onConnectedChanged: {
            if (connected) root.refresh();
            else {
                root.lookupId = 0;
                root.selectionId = 0;
            }
        }
        parser: SplitParser {
            onRead: data => {
                const reply = JSON.parse(data);
                if (reply.id === root.lookupId) {
                    root.lookupId = 0;
                    root.snapshot = reply.result ?? null;
                    root.error = reply.error ? "Couldn’t read the queue" : "";
                } else if (reply.id === root.selectionId) {
                    root.selectionId = 0;
                    if (reply.error) root.error = "Couldn’t play that track";
                    else root.refresh();
                }
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.controlInset
        spacing: Tokens.grid
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.grid
            Text {
                Layout.fillWidth: true
                text: root.snapshot?.supported ? (root.snapshot.upNext ? "Up next" : "Track list") : "Queue"
                color: Theme.fg
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.fontBody + Tokens.grid
                font.weight: Font.Bold
            }
            T.Button {
                objectName: "mediaQueueRefresh"
                text: "Refresh"
                enabled: socket.connected && !root.loading && !root.selectionId
                hoverEnabled: true
                implicitWidth: implicitContentWidth + Tokens.controlGap
                implicitHeight: implicitContentHeight + Tokens.grid
                Accessible.name: text
                onClicked: root.refresh()
                contentItem: Text {
                    text: parent.text
                    color: !parent.enabled ? Theme.fgFaint : parent.hovered ? Theme.accent : Theme.fgDim
                    font.family: Tokens.fontFamily
                    font.pixelSize: Tokens.fontCaption
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    radius: Tokens.radiusSmall
                    color: parent.visualFocus || parent.down ? Theme.surfaceRaised : "transparent"
                }
            }
        }
        ListView {
            id: list
            objectName: "mediaQueueTracks"
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: count > 0
            clip: true
            spacing: Tokens.grid
            model: root.tracks
            boundsBehavior: Flickable.StopAtBounds
            Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }
            delegate: T.Button {
                id: row
                required property var modelData
                required property int index
                objectName: "mediaQueueTrack"
                width: list.width - Tokens.grid
                height: Tokens.mediaQueueRowHeight
                enabled: socket.connected && root.canControl && !root.selectionId
                leftPadding: Tokens.controlGap
                rightPadding: Tokens.controlGap
                text: modelData.title
                Accessible.name: modelData.artist ? text + ", " + modelData.artist : text
                hoverEnabled: true
                scale: down && !root.reducedMotion ? Motion.controlPressScale : 1
                Behavior on scale {
                    enabled: !root.reducedMotion
                    NumberAnimation { duration: Motion.controlFeedbackDuration; easing.type: Motion.incomingEasing }
                }
                onClicked: {
                    root.error = "";
                    root.selectionId = root.send("go-to", [root.playerName, modelData.id]);
                }
                background: Rectangle {
                    radius: Tokens.radiusMedium
                    color: row.hovered || row.visualFocus || row.down ? Theme.surfaceHighest : Theme.surfaceRaised
                    Behavior on color {
                        enabled: !root.reducedMotion
                        ColorAnimation { duration: Motion.controlFeedbackDuration }
                    }
                }
                contentItem: RowLayout {
                    spacing: Tokens.controlGap
                    Text {
                        text: String(row.index + 1)
                        color: Theme.fgDim
                        font.family: Tokens.fontFamily
                        font.pixelSize: Tokens.fontCaption
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 0
                        Text {
                            Layout.fillWidth: true
                            text: row.text
                            color: Theme.fg
                            font.family: Tokens.fontFamily
                            font.pixelSize: Tokens.fontBody
                            font.weight: Font.DemiBold
                            maximumLineCount: 1
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                        }
                        Text {
                            Layout.fillWidth: true
                            visible: text !== ""
                            text: row.modelData.artist
                            color: Theme.fgDim
                            font.family: Tokens.fontFamily
                            font.pixelSize: Tokens.fontCaption
                            maximumLineCount: 1
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                        }
                    }
                }
            }
        }
        Text {
            Layout.fillWidth: true
            Layout.fillHeight: !list.visible
            visible: !list.visible || root.error !== "" || (root.snapshot?.total ?? 0) > list.count
            text: root.error || (root.loading ? "Reading queue…"
                : !root.playerName ? "Play a track to see its queue"
                : !Daemon.connected ? "Queue unavailable"
                : !root.snapshot?.supported ? "The player keeps its queue in the app or website"
                : !list.count ? "No tracks queued"
                : "Showing " + list.count + " of " + root.snapshot.total)
            color: Theme.fgDim
            font.family: Tokens.fontFamily
            font.pixelSize: Tokens.fontCaption
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.WordWrap
        }
    }
}
