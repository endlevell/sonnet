pragma Singleton
import QtQuick
import Quickshell.Io

QtObject {
    id: root

    property var listeners: []
    readonly property bool listening: listeners.length > 0 && Daemon.connected
    property var levels: []
    property bool failed: false

    function subscribe(listener: QtObject, active: bool): void {
        const index = listeners.indexOf(listener);
        if (active && index < 0) listeners = listeners.concat([listener]);
        else if (!active && index >= 0) listeners = listeners.filter(entry => entry !== listener);
    }

    onListeningChanged: {
        levels = [];
        failed = false;
    }

    property Socket stream: Socket {
        path: Daemon.runtimeDir + "/sonnet.sock"
        connected: root.listening && !root.failed
        onConnectedChanged: {
            if (connected) {
                write(JSON.stringify({version: 1, id: 1, target: "visualizer", fn: "stream", args: []}) + "\n");
                flush();
            } else if (root.listening) {
                root.levels = [];
                root.failed = true;
            }
        }
        parser: SplitParser {
            onRead: data => {
                const message = JSON.parse(data);
                if (message.event === "visualizer.levels") root.levels = message.data;
                else if (message.error || message.event === "visualizer.unavailable") {
                    root.levels = [];
                    root.failed = true;
                }
            }
        }
    }
}
