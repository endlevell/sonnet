import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import "../../core"
import ".."

Scope {
    id: root
    required property bool editing
    required property bool available
    property bool inputSuspended: false
    readonly property var catalog: [
        {kind: "clock", title: "Clock", category: "Essentials"},
        {kind: "weather", title: "Weather", category: "Essentials"},
        {kind: "calendar", title: "Calendar", category: "Essentials"},
        {kind: "system", title: "System Monitor", category: "System"},
        {kind: "memory", title: "RAM Usage", category: "System"},
        {kind: "music", title: "Music Player", category: "Media"},
        {kind: "lyrics", title: "Lyrics", category: "Media", width: Tokens.widgetLyricsWidth, height: Tokens.widgetLyricsHeight},
        {kind: "visualizer", title: "Visualizer", category: "Media"}
    ]
    readonly property var layout: Settings.value("widgets.layout", [])
    readonly property var screens: Quickshell.screens.filter(screen =>
        root.layout.some(widget => widget.output === screen.name))
    readonly property var editingScreens: Quickshell.screens.filter(screen =>
        editMounted || closingOutputs.includes(screen.name))
    property bool editMounted: false
    property var closingOutputs: []
    required property string libraryOutput
    readonly property bool snap: Settings.value("widgets.snap", true)
    readonly property bool needsStats: available && (editing || layout.some(widget =>
        (widget.kind === "system" || widget.kind === "memory")
        && Quickshell.screens.some(screen => screen.name === widget.output)))
    readonly property MprisPlayer player: Mpris.players.values.find(entry => entry.isPlaying)
        ?? Mpris.players.values[0] ?? null
    property var statistics: ({})
    readonly property SpectrumFeed spectrum: audioFeed
    readonly property MediaLyricsSource lyricsSource: lyricsFeed.item?.source ?? null
    readonly property real lyricsPosition: lyricsFeed.item?.position ?? -1
    property var undoLayout: null
    property var priorUndo: null
    property int editRequest: 0
    property string error: ""
    property int statsRequest: 0
    property double minuteSample: -1
    property int keySeed: 0
    property var carried: null
    property ShellScreen dragScreen: null
    property point origin
    property point offset
    property rect floatingBox
    property rect targetBox
    property bool resizing: false
    property bool settling: false
    readonly property real dropProgress: dragPreviews.instances[0]?.dropProgress ?? 1
    readonly property bool dragging: carried !== null && !settling

    onEditingChanged: {
        if (editing) {
            editMounted = true;
            closingOutputs = [];
        } else if (editMounted) {
            closingOutputs = available ? Quickshell.screens.map(screen => screen.name) : [];
            editMounted = false;
            if (!settling) cancel();
            undoLayout = null;
            error = "";
        }
    }
    onAvailableChanged: if (!available) {
        editMounted = false;
        closingOutputs = [];
        cancel();
    }
    onEditingScreensChanged: if (!editMounted) {
        const remaining = closingOutputs.filter(name => editingScreens.some(screen => screen.name === name));
        if (remaining.length !== closingOutputs.length) closingOutputs = remaining;
    }
    onDragScreenChanged: if (!dragScreen && settling) cancel()
    onNeedsStatsChanged: if (needsStats) sample(true)

    function sample(force: bool): void {
        if (!needsStats || statsRequest) return;
        const minute = Math.floor(Date.now() / 60000);
        if (!force && minute === minuteSample) return;
        minuteSample = minute;
        statsRequest = Daemon.call("island", "widget-stats", []);
    }

    Connections {
        target: Daemon
        function onGlanceChanged(): void { root.sample(false); }
        function onResponseReceived(id: int, result: var, error: var): void {
            if (id === root.statsRequest) {
                root.statsRequest = 0;
                if (!error) root.statistics = result;
            }
            if (id === root.editRequest) {
                root.editRequest = 0;
                if (error) {
                    root.error = error.message;
                    root.undoLayout = root.editing ? root.priorUndo : null;
                    root.cancel();
                }
                root.priorUndo = null;
            }
        }
        function onConnectedChanged(): void {
            if (Daemon.connected) root.sample(true);
            else {
                root.statsRequest = 0;
                root.editRequest = 0;
                root.cancel();
            }
        }
    }

    SpectrumFeed {
        id: audioFeed
        listening: root.available && Daemon.connected && !!root.player?.isPlaying
            && (root.editing || root.layout.some(widget => widget.kind === "visualizer"
                && root.screens.some(screen => screen.name === widget.output)))
    }

    Loader {
        id: lyricsFeed
        active: root.available && (root.editing || root.layout.some(widget => widget.kind === "lyrics"
            && root.screens.some(screen => screen.name === widget.output)))
        sourceComponent: Scope {
            readonly property alias source: source
            readonly property real position: playback.length > 0 ? playback.elapsed : -1
            MediaLyricsSource {
                id: source
                track: playback.track
            }
            MediaPlayback {
                id: playback
                player: root.player
                opened: source.lyrics?.synced === true
            }
        }
    }

    function save(next: var, remember: bool): bool {
        if (!editing || editRequest || settling) return false;
        error = "";
        editRequest = Settings.setValue("widgets.layout", next);
        if (!editRequest) {
            error = "Could not save widgets";
            return false;
        }
        priorUndo = undoLayout;
        undoLayout = remember ? layout : null;
        return true;
    }

    function undo(): void {
        if (undoLayout !== null) save(undoLayout, false);
    }
    function remove(key: string): void { save(layout.filter(widget => widget.key !== key), true); }
    function clear(output: string): void { save(layout.filter(widget => widget.output !== output), true); }
    function toggleSnap(): void { Settings.setValue("widgets.snap", !snap); }
    function dismiss(): void {
        if (dragging) cancel();
        else Daemon.call("island", "set", ["collapsed"]);
    }
    function toolbarClosed(output: string): void {
        closingOutputs = closingOutputs.filter(name => name !== output);
    }

    function monitorAt(point: point): ShellScreen {
        return Quickshell.screens.find(screen => point.x >= screen.x && point.x < screen.x + screen.width
            && point.y >= screen.y && point.y < screen.y + screen.height) ?? null;
    }

    function clamp(value: real, min: real, max: real): real {
        return Math.round(Math.max(min, Math.min(Math.max(min, max), value)));
    }
    function snapped(value: real, align: bool): real {
        return align ? Math.round(value / Tokens.widgetGrid) * Tokens.widgetGrid : value;
    }

    function fit(screen: ShellScreen, x: real, y: real, w: real, h: real, align: bool): rect {
        const inset = Tokens.widgetGrid;
        const maxWidth = Math.min(Tokens.widgetMaxWidth, screen.width - inset * 2);
        const maxHeight = Math.min(Tokens.widgetMaxHeight, screen.height - inset * 2);
        const width = clamp(w, Math.min(maxWidth, Tokens.widgetMinWidth), maxWidth);
        const height = clamp(h, Math.min(maxHeight, Tokens.widgetMinHeight), maxHeight);
        return Qt.rect(clamp(snapped(x, align), inset, screen.width - inset - width),
            clamp(snapped(y, align), inset, screen.height - inset - height), width, height);
    }

    function bounds(widget: var, screen: ShellScreen): rect {
        return fit(screen, widget.x, widget.y, widget.w, widget.h, false);
    }

    function libraryBox(screen: ShellScreen): rect {
        if (screen.name !== libraryOutput) return Qt.rect(0, 0, 0, 0);
        const width = Math.min(Tokens.widgetEditorWidth, screen.width);
        return Qt.rect((screen.width - width) / 2, 0, width,
            Tokens.islandTopGap + Tokens.widgetEditorHeight + Motion.verticalHeadroom);
    }

    function editBox(box: rect, screen: ShellScreen): rect {
        const shelf = libraryBox(screen);
        const grid = Tokens.widgetGrid;
        let y = box.y;
        if (shelf.width && box.x < shelf.right && box.right > shelf.x && y < shelf.bottom)
            y = Math.ceil(shelf.bottom / grid) * grid;
        const toolbarY = screen.height - grid - Tokens.widgetToolbarHeight;
        if (box.x < screen.width / 2 + Tokens.widgetWidth && box.right > screen.width / 2 - Tokens.widgetWidth
                && y + box.height > toolbarY)
            y = Math.floor((toolbarY - grid - box.height) / grid) * grid;
        return fit(screen, box.x, y, box.width, box.height, false);
    }

    function newWidget(kind: string): var {
        const entry = catalog.find(widget => widget.kind === kind);
        return { key: Date.now().toString(36) + "-" + (++keySeed), kind, output: "", x: 0, y: 0,
            w: entry?.width ?? Tokens.widgetWidth, h: entry?.height ?? Tokens.widgetHeight };
    }

    function canAdd(): bool {
        if (layout.length < 24) return true;
        error = "Remove a widget before adding another";
        return false;
    }

    function add(kind: string, output: string): void {
        const screen = Quickshell.screens.find(item => item.name === output);
        if (!screen || !canAdd()) return;
        const widget = newWidget(kind);
        const occupied = layout.filter(item => item.output === output).map(item => bounds(item, screen));
        const step = Tokens.widgetGrid;
        const island = IslandGeometry.frame;
        const start = Math.max(step, Math.ceil(((island.y ?? screen.y) + (island.height ?? 0) / 2 - screen.y + step) / step) * step);
        const first = fit(screen, step, start, widget.w, widget.h, snap);
        for (let y = first.y; y + first.height <= screen.height - step; y += step) {
            for (let x = first.x; x + first.width <= screen.width - step; x += step) {
                if (!occupied.some(box => x < box.x + box.width && x + first.width > box.x
                        && y < box.y + box.height && y + first.height > box.y)) {
                    place(widget, screen, Qt.rect(x, y, first.width, first.height));
                    return;
                }
            }
        }
        error = "No free space on this display";
    }

    function beginLibrary(kind: string, point: point): void {
        if (!editing || editRequest || settling || !canAdd()) return;
        const widget = newWidget(kind);
        begin(widget, point, Qt.point(widget.w / 2, widget.h / 2), false);
    }
    function beginPlaced(widget: var, screen: ShellScreen, point: point, resize: bool): void {
        if (!editing || editRequest || settling) return;
        const box = editBox(bounds(widget, screen), screen);
        const visible = { key: widget.key, kind: widget.kind, output: widget.output,
            x: box.x, y: box.y, w: box.width, h: box.height };
        begin(visible, point, Qt.point(point.x - screen.x - box.x, point.y - screen.y - box.y), resize);
    }
    function begin(widget: var, point: point, grab: point, resize: bool): void {
        cancel();
        origin = point;
        offset = grab;
        resizing = resize;
        carried = widget;
        move(point);
    }

    function move(point: point): void {
        if (!dragging) return;
        const screen = resizing ? Quickshell.screens.find(item => item.name === carried.output) : monitorAt(point);
        dragScreen = screen ?? null;
        if (!screen) return;
        const widget = carried;
        if (resizing) {
            const maxWidth = screen.width - widget.x - Tokens.widgetGrid;
            const maxHeight = screen.height - widget.y - Tokens.widgetGrid;
            const minW = Math.min(maxWidth, Tokens.widgetMinWidth);
            const maxW = Math.min(maxWidth, Tokens.widgetMaxWidth);
            const minH = Math.min(maxHeight, Tokens.widgetMinHeight);
            const maxH = Math.min(maxHeight, Tokens.widgetMaxHeight);
            const w = widget.w + point.x - origin.x;
            const h = widget.h + point.y - origin.y;
            floatingBox = Qt.rect(widget.x, widget.y, clamp(w, minW, maxW), clamp(h, minH, maxH));
            targetBox = editBox(Qt.rect(widget.x, widget.y, clamp(snapped(w, snap), minW, maxW),
                clamp(snapped(h, snap), minH, maxH)), screen);
        } else {
            const x = point.x - screen.x - offset.x;
            const y = point.y - screen.y - offset.y;
            targetBox = editBox(fit(screen, x, y, widget.w, widget.h, snap), screen);
            floatingBox = Qt.rect(x, y, targetBox.width, targetBox.height);
        }
    }

    function place(widget: var, screen: ShellScreen, box: rect): bool {
        const entry = {key: widget.key, kind: widget.kind, output: screen.name,
            x: box.x, y: box.y, w: box.width, h: box.height};
        const exists = layout.some(item => item.key === entry.key);
        const next = exists ? layout.map(item => item.key === entry.key ? entry : item) : layout.concat([entry]);
        return save(next, true);
    }

    function release(point: point): void {
        if (!dragging) return;
        move(point);
        const frame = IslandGeometry.frame;
        const overShelf = Math.abs(point.x - frame.x) < frame.width / 2
            && Math.abs(point.y - frame.y) < frame.height / 2;
        if (!dragScreen || (!resizing && overShelf) || !place(carried, dragScreen, targetBox)) {
            cancel();
            return;
        }
        settling = true;
    }

    function cancel(): void {
        carried = null;
        settling = false;
        dragScreen = null;
        resizing = false;
    }

    Variants {
        model: root.available ? Quickshell.screens.filter(screen =>
            root.screens.includes(screen) || root.editingScreens.includes(screen)) : []
        delegate: WidgetCanvas {
            required property ShellScreen modelData
            screen: modelData
            editor: root
        }
    }
    Variants {
        model: root.available ? root.editingScreens : []
        delegate: WidgetToolbarWindow {
            required property ShellScreen modelData
            screen: modelData
            editor: root
        }
    }
    Variants {
        id: dragPreviews
        model: root.available && root.carried && root.dragScreen ? [root.dragScreen] : []
        delegate: WidgetDragPreview {
            required property ShellScreen modelData
            screen: modelData
            editor: root
        }
    }
}
