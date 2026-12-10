import QtQuick
import "../core"

Item {
    id: root
    required property bool active
    property var items: []
    property string error: ""
    property var previews: ({})
    readonly property bool loading: listRequest !== 0
    readonly property bool copying: copyRequest !== 0
    property int listRequest: 0
    property int copyRequest: 0

    function load(category: string): void {
        if (!active || copying) return;
        items = [];
        error = "";
        listRequest = Daemon.call("clipboard", "list", [category]);
        if (!listRequest) error = "Sonnet is disconnected";
    }

    function requestPreview(id: string): void {
        if (!active || previews[id]) return;
        const request = Daemon.call("clipboard", "preview", [id]);
        const next = Object.assign({}, previews);
        next[id] = { request: request, source: "" };
        previews = next;
    }

    function releasePreview(id: string): void {
        if (!previews[id]) return;
        const remaining = Object.assign({}, previews);
        delete remaining[id];
        previews = remaining;
        Daemon.call("clipboard", "release-preview", [id]);
    }

    function copy(id: string): void {
        if (!active || copying || !id) return;
        error = "";
        copyRequest = Daemon.call("clipboard", "copy", [id]);
        if (!copyRequest) error = "Sonnet is disconnected";
    }

    onActiveChanged: {
        if (active) load("all");
        else {
            for (const id of Object.keys(previews)) releasePreview(id);
            listRequest = 0;
            copyRequest = 0;
            error = "";
            items = [];
        }
    }

    Connections {
        target: Daemon
        enabled: root.active
        function onResponseReceived(id: int, result: var, error: var): void {
            if (id === root.listRequest) {
                root.listRequest = 0;
                if (error) root.error = error.message;
                else root.items = result;
            } else if (id === root.copyRequest) {
                root.copyRequest = 0;
                if (error) root.error = error.message;
                else Daemon.call("island", "set", ["collapsed"]);
            } else {
                const item = Object.keys(root.previews).find(key => root.previews[key].request === id);
                if (item === undefined) return;
                const source = error ? "" : "file://" + encodeURI(result.path).replace(/#/g, "%23").replace(/\?/g, "%3F");
                const next = Object.assign({}, root.previews);
                next[item] = { request: 0, source: source };
                root.previews = next;
            }
        }
    }
}
