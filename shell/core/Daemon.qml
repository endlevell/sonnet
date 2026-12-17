pragma Singleton
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io

QtObject {
    id: root
    readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || ""
    readonly property bool connected: socket.connected
    property var palette: null
    property string islandState: ""
    property var glance: null
    property var settings: ({ values: {}, error: null })
    property var launcher: ({ session: 0, query: "", items: [], selected: null, total: 0, error: null, launching: false })
    property int launcherSnapshotId: 0
    property var wallpaper: ({session:0,position:0,selected:null,total:0,name:"",directory:"~/Pictures/Wallpaper",items:[],applying:false,error:null})
    property int wallpaperSnapshotId: 0
    property var picker: null
    property bool dockExpanded: false
    property int dockSnapshotId: 0
    property var notification: null
    property int notificationSnapshotId: 0
    property var control: ({})
    property int controlSnapshotId: 0
    property var power: ({})
    property int powerSnapshotId: 0
    readonly property string clockTime: glance ? glance.clock.time : "—:—"
    readonly property string temperature: glance ? glance.weather.temperature : "—°"
    readonly property string weatherLocation: glance ? glance.weather.location : "Tangerang"
    readonly property bool batteryAvailable: glance !== null && glance.battery.percent !== null
    readonly property int batteryPercent: batteryAvailable ? glance.battery.percent : 0
    readonly property bool batteryCharging: glance ? glance.battery.charging : false
    readonly property bool batteryPluggedIn: glance?.battery?.plugged_in ?? false
    readonly property string batteryLabel: glance ? glance.battery.label : "No battery"
    readonly property string batteryDetail: glance ? glance.battery.detail : "Unavailable"
    readonly property int batteryHealth: glance?.battery?.health ?? -1
    readonly property int batteryCycles: glance?.battery?.cycle_count ?? -1
    readonly property string batteryEstimate: glance?.battery?.estimate ?? ""
    property int nextId: 0
    property int subscriptionId: 0
    property bool established: false
    readonly property bool trace: Quickshell.env("SONNET_TRACE") === "1"
    signal wallpaperPicked()
    signal eventReceived(string name, var data)
    signal responseReceived(int requestId, var result, var error)

    function connectSocket(): void {
        if (runtimeDir && !socket.connected)
            socket.connected = true;
    }

    function call(target: string, fnName: string, args: var): int {
        if (!socket.connected)
            return 0;
        const requestId = ++nextId;
        socket.write(JSON.stringify({ version: 1, id: requestId, target: target, fn: fnName, args: args }) + "\n");
        socket.flush();
        return requestId;
    }

    function updateIsland(state: string): void {
        if (state === islandState)
            return;
        if (state === "power-menu") {
            power = ({});
            powerSnapshotId = call("power", "get", []);
        } else {
            powerSnapshotId = 0;
        }
        islandState = state;
    }

    function receive(data: string): void {
        try {
            const message = JSON.parse(data);
            if (message.version !== 1)
                throw new Error("unsupported Sonnet protocol version");
            if (message.event !== undefined) {
                if (message.event === "theme.changed")
                    palette = message.data;
                else if (message.event === "island.glance")
                    glance = message.data;
                else if (message.event === "island.changed")
                    updateIsland(message.data);
                else if (message.event === "launcher.changed")
                    launcher = message.data;
                else if (message.event === "island.wallpaper-picked")
                    wallpaperPicked();
                else if (message.event === "wallpaper.changed")
                    wallpaper = message.data;
                else if (message.event === "picker.changed")
                    picker = message.data;
                else if (message.event === "notification.changed")
                    notification = message.data;
                else if (message.event === "control.changed")
                    control = message.data;
                else if (message.event === "power.changed" && islandState === "power-menu")
                    power = message.data;
                else if (message.event === "dock.changed")
                    dockExpanded = message.data;
                else if (message.event === "settings.changed")
                    settings = message.data;
                eventReceived(message.event, message.data);
                // Keep network names and notification content out of trace logs.
                if (trace && !["control.changed", "notification.changed", "picker.changed", "picker.ready", "notify"].includes(message.event))
                    console.log("sonnet event", message.event, JSON.stringify(message.data));
            } else {
                if (message.id === launcherSnapshotId && message.result !== undefined)
                    launcher = message.result;
                if (message.id === wallpaperSnapshotId && message.result !== undefined)
                    wallpaper = message.result;
                if (message.id === notificationSnapshotId && message.result !== undefined)
                    notification = message.result;
                if (message.id === controlSnapshotId && message.result !== undefined)
                    control = message.result;
                if (message.id === powerSnapshotId && message.result !== undefined)
                    power = message.result;
                if (message.id === subscriptionId && message.result !== undefined) {
                    settings = message.result.settings || ({ values: {}, error: null });
                    palette = message.result.theme;
                    updateIsland(message.result.island);
                    glance = message.result.glance || null;
                    if (trace)
                        console.log("sonnet snapshot", JSON.stringify(message.result));
                }
                if (message.id === dockSnapshotId && message.result !== undefined)
                    dockExpanded = message.result.expanded;
                responseReceived(message.id, message.result, message.error);
                if (message.error)
                    console.warn("sonnet response", message.error.message);
            }
        } catch (error) {
            console.warn("sonnet protocol:", error);
            socket.connected = false;
        }
    }

    // Native directory/file notifications wake reconnect only when a daemon appears.
    // The daemon retains its lock file and writes it after every successful startup.
    property FolderListModel discovery: FolderListModel {
        folder: root.runtimeDir ? "file://" + root.runtimeDir : ""
        nameFilters: ["sonnet.lock"]
        showDirs: false
        onCountChanged: {
            announcement.reload();
            root.connectSocket();
        }
    }
    property FileView announcement: FileView {
        path: root.runtimeDir ? root.runtimeDir + "/sonnet.lock" : ""
        preload: false
        printErrors: false
        watchChanges: true
        onLoaded: root.connectSocket()
        onFileChanged: root.connectSocket()
    }
    property Socket socket: Socket {
        path: root.runtimeDir ? root.runtimeDir + "/sonnet.sock" : ""
        parser: SplitParser { onRead: data => root.receive(data) }
        onConnectedChanged: {
            if (connected) {
                root.established = true;
                root.subscriptionId = root.call("daemon", "subscribe", [{ events: ["*"], client: "qml" }]);
                root.launcherSnapshotId = root.call("launcher", "get", []);
                root.wallpaperSnapshotId = root.call("wallpaper", "get", []);
                root.dockSnapshotId = root.call("dock", "get", []);
                root.controlSnapshotId = root.call("control", "get", []);
                root.notificationSnapshotId = root.call("notification", "get", []);
            } else {
                root.palette = null;
                root.updateIsland("");
                root.glance = null;
                root.control = ({});
                root.notification = null;
                root.picker = null;
                root.dockExpanded = false;
                root.power = ({});
                root.settings = ({ values: {}, error: null });
                // One retry after an established stream closes, then await discovery.
                if (root.established) {
                    root.established = false;
                    Qt.callLater(root.connectSocket);
                }
            }
        }
        onError: error => {
            if (root.trace)
                console.log("sonnet socket:", error);
        }
    }
    Component.onCompleted: connectSocket()
}
