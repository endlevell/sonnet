import QtQuick
import QtQuick.Controls.Basic as C
import Quickshell.Hyprland
import "../../core"
import ".."

FocusScope {
    id: root
    objectName: "workspaceOverview"
    required property string outputName
    required property bool opened
    required property bool revealed
    required property bool reducedMotion
    property var snapshot: null
    property var frames: ({})
    property var attempted: ({})
    property int snapshotRequest: 0
    property int actionRequest: 0
    property bool dirty: false
    property string errorText: ""
    property real selectedId: 0
    property var dragged: null
    property var landing: null
    property Item tooltipAnchor: null
    property string tooltipTitle: ""
    property bool tooltipHovered: false
    property var optimistic: null
    property point dragPoint: Qt.point(0, 0)
    property point dragOffset: Qt.point(0, 0)
    property int dropIndex: -1
    readonly property var cards: snapshot?.cards ?? []
    readonly property int columns: Tokens.overviewColumns
    readonly property real cellWidth: Math.max(1, (view.width - Tokens.overviewGap * (columns - 1)) / columns)
    readonly property real cellHeight: cellWidth / (snapshot?.aspect ?? 16 / 9)
    readonly property int selectedIndex: cards.findIndex(card => card.id === selectedId)

    function refresh(): void {
        if (!opened || snapshotRequest || actionRequest || dragged) {
            dirty = true;
            return;
        }
        dirty = false;
        snapshotRequest = Daemon.call("overview", "snapshot", [outputName]);
    }

    onOpenedChanged: {
        if (opened) {
            attempted = ({});
            forceActiveFocus();
            refresh();
        } else {
            refreshDelay.stop();
            snapshotRequest = 0;
            actionRequest = 0;
            optimistic = null;
            endDrag(false);
            tooltipHovered = false;
            tooltipAnchor = null;
        }
    }
    Component.onCompleted: if (opened) { forceActiveFocus(); refresh(); }
    Connections {
        target: Hyprland
        enabled: root.opened
        function onRawEvent(event): void {
            if (["workspacev2", "activewindowv2", "openwindow", "closewindow", "movewindowv2",
                "createworkspacev2", "destroyworkspacev2", "moveworkspacev2", "renameworkspace",
                "windowtitlev2", "changefloatingmode", "fullscreen", "configreloaded",
                "monitoraddedv2", "monitorremoved"].includes(event.name))
                refreshDelay.restart();
        }
    }
    Connections {
        target: Settings
        enabled: root.opened
        function onValuesChanged(): void { refreshDelay.restart(); }
    }
    Connections {
        target: Daemon
        enabled: root.opened
        function onResponseReceived(id, result, error): void {
            if (id === root.snapshotRequest) {
                root.snapshotRequest = 0;
                if (error) {
                    root.errorText = error.message;
                } else if (root.dragged) {
                    root.dirty = true;
                } else {
                    const oldActive = root.snapshot?.active ?? 0;
                    root.snapshot = result;
                    if (!root.cards.some(card => card.id === root.selectedId) || oldActive !== result.active)
                        root.select(root.cards.findIndex(card => card.id === result.active));
                }
                if (!root.actionRequest) root.optimistic = null;
                if (root.dirty && !root.dragged) refreshDelay.restart();
            } else if (id === root.actionRequest) {
                root.actionRequest = 0;
                root.errorText = error?.message ?? "";
                if (error) root.optimistic = null;
                refreshDelay.restart();
            }
        }
    }
    Timer {
        id: refreshDelay
        interval: Motion.overviewRefreshDelay
        onTriggered: root.refresh()
    }

    function hoverWindow(anchor: Item, title: string): void {
        if (title) {
            tooltipAnchor = anchor;
            tooltipTitle = title;
            tooltipHovered = true;
        } else if (tooltipAnchor === anchor) {
            tooltipHovered = false;
        }
    }

    ShellTooltip {
        id: titleTooltip
        parent: root.tooltipAnchor ?? root
        text: root.tooltipTitle
        visible: root.opened && root.tooltipHovered && !!root.tooltipAnchor && !root.dragged
        // Give the top row its heading inside the viewport rather than
        // extending a tooltip beyond the layer surface.
        readonly property point topLeft: root.tooltipAnchor
            ? root.tooltipAnchor.mapToItem(root, 0, 0) : Qt.point(0, 0)
        y: topLeft.y >= height + Tokens.grid ? -height - Tokens.grid : (root.tooltipAnchor?.height ?? 0) + Tokens.grid
    }

    function select(index: int): void {
        if (!cards.length) return;
        index = Math.max(0, Math.min(cards.length - 1, index));
        selectedId = cards[index].id;
        const y = Math.floor(index / columns) * (cellHeight + Tokens.overviewGap);
        if (y < view.contentY) view.contentY = y;
        else if (y + cellHeight > view.contentY + view.height)
            view.contentY = Math.max(0, y + cellHeight - view.height);
    }

    function action(name: string, args: var): bool {
        if (!opened || actionRequest) return false;
        errorText = "";
        actionRequest = Daemon.call("overview", name, args);
        return actionRequest !== 0;
    }

    Keys.onPressed: event => {
        const index = Math.max(0, selectedIndex);
        switch (event.key) {
        case Qt.Key_Left: select(index - 1); break;
        case Qt.Key_Right: select(index + 1); break;
        case Qt.Key_Up: select(index - columns); break;
        case Qt.Key_Down: select(index + columns); break;
        case Qt.Key_Enter:
        case Qt.Key_Return:
            if (selectedId) action("switch", [selectedId]);
            break;
        case Qt.Key_Escape:
            if (dragged) endDrag(false);
            else Daemon.call("overview", "close", []);
            break;
        default: return;
        }
        event.accepted = true;
    }

    function rememberFrame(window: var, frame: var): void {
        if (!opened || !frame) return;
        if (window.cache_path) frame.saveToFile(window.cache_path);
        frames[window.address] = frame;
        framesChanged();
    }

    function startDrag(window: var, workspace: real, point: point, offset: point, size: size): void {
        if (!opened || actionRequest || dragged) return;
        dragged = { window, workspace, width: size.width, height: size.height };
        dragOffset = offset;
        moveDrag(point);
    }

    function moveDrag(point: point): void {
        if (!dragged) return;
        dragPoint = point;
        const local = view.mapFromItem(root, point.x, point.y);
        const x = local.x;
        const y = local.y + view.contentY;
        const col = Math.floor(x / (cellWidth + Tokens.overviewGap));
        const row = Math.floor(y / (cellHeight + Tokens.overviewGap));
        const index = row * columns + col;
        dropIndex = local.y >= 0 && local.y < view.height && x >= 0
            && col < columns && index < cards.length && y >= 0
            && x % (cellWidth + Tokens.overviewGap) < cellWidth
            && y % (cellHeight + Tokens.overviewGap) < cellHeight ? index : -1;
    }

    function endDrag(commit: bool): void {
        if (!dragged) return;
        const target = cards[dropIndex]?.id;
        const moved = commit && target && target !== dragged.workspace
            && action("move", [dragged.window.address, target]);
        if (moved)
            optimistic = { window: dragged.window, from: dragged.workspace, to: target };
        if (commit && !reducedMotion) {
            const index = moved ? dropIndex : cards.findIndex(card => card.id === dragged.workspace);
            if (index >= 0) {
                const slotX = (index % columns) * (cellWidth + Tokens.overviewGap);
                const slotY = Math.floor(index / columns) * (cellHeight + Tokens.overviewGap);
                const destination = grid.mapToItem(root, slotX + dragged.window.x * cellWidth,
                    slotY + dragged.window.y * cellHeight);
                landingMotion.stop();
                landing = dragged;
                landingMotion.startAt = Qt.point(dragPoint.x - dragOffset.x, dragPoint.y - dragOffset.y);
                landingMotion.endAt = destination;
                landingMotion.start();
            }
        }
        dragged = null;
        dropIndex = -1;
        if (opened && dirty && !actionRequest) refreshDelay.restart();
    }

    function windowsFor(card: var): var {
        if (!optimistic) return card.windows;
        const windows = card.windows.filter(window => card.id !== optimistic.from || window.address !== optimistic.window.address);
        if (card.id === optimistic.to && !windows.some(window => window.address === optimistic.window.address))
            return windows.concat([optimistic.window]);
        return windows;
    }

    Flickable {
        id: view
        anchors.fill: parent
        anchors.margins: Tokens.overviewInset
        clip: true
        contentWidth: width
        contentHeight: grid.height
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: C.ScrollBar { policy: C.ScrollBar.AsNeeded }

        Grid {
            id: grid
            columns: root.columns
            spacing: Tokens.overviewGap
            opacity: root.revealed ? 1 : 0
            Behavior on opacity {
                enabled: !root.reducedMotion
                NumberAnimation { duration: Motion.incomingDuration; easing.type: Motion.incomingEasing }
            }
            Repeater {
                model: root.cards
                delegate: WorkspaceCard {
                    required property var modelData
                    required property int index
                    width: root.cellWidth
                    height: root.cellHeight
                    card: modelData
                    windows: root.windowsFor(modelData)
                    selected: modelData.id === root.selectedId
                    active: modelData.id === root.snapshot?.active
                    dropTarget: root.dropIndex === index && root.dragged?.workspace !== modelData.id
                    liftedWindow: root.dragged?.window.address ?? ""
                    revealed: grid.opacity >= Motion.overviewCardReveal
                    reducedMotion: root.reducedMotion
                    controller: root
                }
            }
        }
        WheelHandler {
            target: null
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                if (root.dragged) return;
                const delta = event.angleDelta.y || event.angleDelta.x || event.pixelDelta.y || event.pixelDelta.x;
                if (delta === 0) return;
                const prior = root.cards.findIndex(card => card.id === root.snapshot?.active);
                const target = root.cards[prior + (delta < 0 ? 1 : -1)];
                if (target) root.action("scroll", [target.id]);
                event.accepted = true;
            }
        }
    }

    WindowPreview {
        visible: !!root.dragged
        z: 2
        window: root.dragged?.window ?? null
        frame: root.frames[window?.address]
        x: root.dragPoint.x - root.dragOffset.x
        y: root.dragPoint.y - root.dragOffset.y
        width: root.dragged?.width ?? 0
        height: root.dragged?.height ?? 0
        scale: root.reducedMotion ? 1 : Motion.overviewDragScale
        lifted: true
    }
    WindowPreview {
        id: landingGhost
        visible: !!root.landing
        z: 2
        window: root.landing?.window ?? null
        frame: root.frames[window?.address]
        width: root.landing?.width ?? 0
        height: root.landing?.height ?? 0
        lifted: true
    }
    ParallelAnimation {
        id: landingMotion
        property point startAt
        property point endAt
        onFinished: root.landing = null
        NumberAnimation {
            target: landingGhost
            property: "x"
            from: landingMotion.startAt.x
            to: landingMotion.endAt.x
            duration: Motion.incomingDuration
            easing.type: Motion.incomingEasing
        }
        NumberAnimation {
            target: landingGhost
            property: "y"
            from: landingMotion.startAt.y
            to: landingMotion.endAt.y
            duration: Motion.incomingDuration
            easing.type: Motion.incomingEasing
        }
        NumberAnimation {
            target: landingGhost
            property: "scale"
            from: Motion.overviewDragScale
            to: 1
            duration: Motion.incomingDuration
            easing.type: Motion.incomingEasing
        }
        NumberAnimation {
            target: landingGhost
            property: "opacity"
            from: 1
            to: 0
            duration: Motion.incomingDuration
            easing.type: Motion.incomingEasing
        }
    }
    Text {
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        visible: root.errorText !== "" || !root.snapshot
        text: root.errorText || "Loading workspaces…"
        textFormat: Text.PlainText
        color: Theme.fg
        font.family: Tokens.overviewFont
        font.pixelSize: Tokens.fontBody
    }
}
