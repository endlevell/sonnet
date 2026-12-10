import QtQuick
import Quickshell
import Quickshell.Io
import "../core"

Scope {
    id: root
    required property var track

    property var lyrics: null
    property bool failed: false
    readonly property bool loading: request.active

    function load(): void {
        request.active = false;
        lyrics = null;
        failed = false;
        if (!track?.text && !(track?.title && track?.artist)) return;
        if (Daemon.connected) request.active = true;
        else failed = true;
    }

    onTrackChanged: Qt.callLater(load)
    Component.onCompleted: Qt.callLater(load)
    Connections {
        target: Daemon
        function onConnectedChanged(): void { Qt.callLater(root.load); }
    }

    // A slow lookup must never hold playback or other requests on Daemon's main socket.
    Loader {
        id: request
        active: false
        sourceComponent: Socket {
            path: Daemon.runtimeDir + "/sonnet.sock"
            connected: true
            onConnectedChanged: {
                if (!connected) return;
                write(JSON.stringify({version: 1, id: 1, target: "lyrics", fn: "get", args: [root.track]}) + "\n");
                flush();
            }
            parser: SplitParser {
                onRead: data => {
                    const reply = JSON.parse(data);
                    root.lyrics = reply.result ?? null;
                    root.failed = !root.lyrics;
                    request.active = false;
                }
            }
        }
    }
    Timer {
        running: request.active
        interval: Motion.mediaLyricsTimeout
        onTriggered: {
            request.active = false;
            root.failed = true;
        }
    }
}
