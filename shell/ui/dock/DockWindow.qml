import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import "../../core"
import ".."

PanelWindow {
    id: window
    objectName: "sonnetDockWindow"
    readonly property string edge: Settings.value("dock.position", "bottom")
    readonly property bool sideways: edge !== "bottom"
    readonly property bool leftSide: edge === "left"
    readonly property bool expanded: Daemon.dockExpanded
    readonly property bool autoHide: Settings.value("dock.autoHide", false)
    readonly property bool magnify: Settings.value("dock.magnify", false)
    readonly property bool edgeHovered: bodyHover.hovered || handleHover.hovered
    readonly property bool handleOnly: autoHide && !shapeExpanded && !edgeRevealed
    property bool edgeRevealed: false
    readonly property real edgeOffset: !autoHide ? Tokens.dockMargin
        : Tokens.dockMargin * Math.max(0, Math.min(1,
            ((sideways ? body.width : body.height) - Tokens.dockHandleDepth) / (rowDepth - Tokens.dockHandleDepth)))
    readonly property bool reserve: Settings.value("dock.reserve", false)
    readonly property var pins: Settings.value("dock.pinned", [])
    property var currentApps: []
    property int rowRequest: 0
    property int actionRequest: 0
    property int editRequest: 0
    property int lastEditReply: 0
    property string actionError: ""
    property Item jumpingTile: null
    property real jumpOffset: 0
    property bool refreshCatalog: true
    property bool rowDirty: false
    property bool shapeExpanded: false
    property bool ready: false
    readonly property bool shapeMoving: widthMotion.moving || heightMotion.moving || radiusMotion.moving
    readonly property int rowDepth: Tokens.dockCell
    readonly property int inset: Tokens.dockInset
    readonly property int roomWidth: Math.max(rowDepth, width - (sideways ? Tokens.dockMargin : 0) - inset * 2)
    readonly property int roomHeight: Math.max(rowDepth, height - (sideways ? 0 : Tokens.dockMargin) - inset * 2)
    readonly property int panelWidth: Math.min(roomWidth, sideways ? Tokens.dockPanelHeight : Tokens.dockPanelWidth)
    readonly property int panelHeight: Math.min(roomHeight, sideways ? Tokens.dockPanelWidth : Tokens.dockPanelHeight)
    readonly property var layoutEntries: {
        if (dragProxy.proposed !== null) return dragProxy.proposed;
        const base = dragProxy.frozen ?? currentApps;
        if (!dragProxy.held || !dragProxy.app) return base;
        const entries = base.filter(app => app.id !== dragProxy.app.id);
        if (dragProxy.gap >= 0) entries.splice(dragProxy.gap, 0, dragProxy.app);
        return entries;
    }
    readonly property var ids: currentApps.map(app => app.id)
    readonly property int step: Tokens.dockCell + Tokens.dockSpacing
    readonly property int count: layoutEntries.length
    readonly property real rowLengthLimit: sideways ? roomHeight : roomWidth
    readonly property real naturalLength: lengthFor(count)
    readonly property real rowLength: Math.min(rowLengthLimit, naturalLength)
    property real stripLength: rowLength
    IslandBehavior on stripLength {
        enabled: window.ready && window.shapeExpanded && !Motion.reducedMotion
        vertical: window.sideways
    }
    ListModel { id: tiles }
    onLayoutEntriesChanged: Qt.callLater(syncTiles)

    function lengthFor(size: int): real {
        return size ? size * step - Tokens.dockSpacing + inset * 2 : Tokens.dockHintLength;
    }

    function syncTiles(): void {
        // The slot changes independently of the delegate's identity. Keep the source
        // item alive while it owns the pointer grab, even when it has left the row.
        const positions = new Map(layoutEntries.map((app, slot) => [app.id, slot]));
        for (let index = tiles.count - 1; index >= 0; --index) {
            const tile = tiles.get(index);
            if (!positions.has(tile.appId)) {
                if (tile.appId !== dragProxy.app?.id) tiles.remove(index);
                continue;
            }
            const slot = positions.get(tile.appId);
            const app = layoutEntries[slot];
            if (tile.slot !== slot) tiles.setProperty(index, "slot", slot);
            if (tile.name !== app.name) tiles.setProperty(index, "name", app.name);
            if (tile.iconName !== app.icon) tiles.setProperty(index, "iconName", app.icon);
            if (tile.address !== (app.address ?? "")) tiles.setProperty(index, "address", app.address ?? "");
            positions.delete(tile.appId);
        }
        for (const slot of positions.values()) {
            const app = layoutEntries[slot];
            tiles.append({appId: app.id, name: app.name, iconName: app.icon, address: app.address ?? "", slot: slot});
        }
    }

    anchors { bottom: !window.sideways; left: window.leftSide; right: window.sideways && !window.leftSide }
    implicitWidth: Math.min(screen?.width ?? Tokens.dockFootprintWidth,
        sideways ? Tokens.dockFootprintHeight : Tokens.dockFootprintWidth)
    implicitHeight: Math.min(screen?.height ?? Tokens.dockFootprintHeight,
        sideways ? Tokens.dockFootprintWidth : Tokens.dockFootprintHeight)
    exclusiveZone: reserve ? rowDepth + Tokens.dockMargin : 0
    exclusionMode: reserve ? ExclusionMode.Normal : ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "sonnet-dock"
    WlrLayershell.keyboardFocus: expanded ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    mask: Region {
        item: body
        radius: Math.min(body.radius, body.width / 2, body.height / 2)
        Region { item: edgeHandle.visible ? edgeHandle : null; radius: Tokens.dockHandleDepth / 2 }
    }

    function requestRow(): void {
        if (rowRequest || editRequest) {
            rowDirty = true;
            return;
        }
        rowDirty = false;
        rowRequest = Daemon.call("dock", "row", [refreshCatalog]);
        refreshCatalog = false;
    }

    function retarget(): void {
        if (!ready) return;
        if (!retract.defer(!expanded && shapeExpanded, shapeMoving, Motion.reducedMotion))
            shapeExpanded = expanded;
    }

    function dismiss(): void {
        if (dragProxy.held) finishDrag(Qt.point(0, 0), true);
        else Daemon.call("dock", "collapse", []);
    }

    onExpandedChanged: {
        retarget();
        if (!expanded && dragProxy.held) finishDrag(Qt.point(0, 0), true);
        if (expanded) {
            requestRow();
            if (appPane.loadedItem) appPane.loadedItem.focusSearch();
        }
    }
    onEdgeHoveredChanged: {
        if (!autoHide) return;
        if (edgeHovered) {
            hideDelay.stop();
            edgeRevealed = true;
        } else {
            hideDelay.restart();
        }
    }
    onAutoHideChanged: {
        hideDelay.stop();
        edgeRevealed = autoHide && edgeHovered;
    }

    Component.onCompleted: {
        shapeExpanded = expanded;
        ready = true;
        syncTiles();
        requestRow();
    }
    Connections {
        target: Motion
        function onReducedMotionChanged(): void { window.retarget(); }
    }
    Connections {
        target: Settings
        function onValuesChanged(): void {
            const snapshot = JSON.stringify([window.pins, Settings.value("dock.hidden", [])]);
            if (snapshot !== window.observedDockPreferences) {
                window.observedDockPreferences = snapshot;
                refreshDelay.restart();
            }
        }
    }
    Connections {
        target: Hyprland
        function onRawEvent(event): void {
            if (["openwindow", "closewindow", "activewindowv2", "workspacev2",
                "movewindowv2", "changefloatingmode", "configreloaded"].includes(event.name)) {
                if (event.name === "openwindow" || event.name === "configreloaded") window.refreshCatalog = true;
                refreshDelay.restart();
            }
        }
    }
    Connections {
        target: Daemon
        function onResponseReceived(id, result, error): void {
            if (!id) return;
            if (id === window.rowRequest) {
                window.rowRequest = 0;
                if (!error && !window.editRequest && id > window.lastEditReply) window.currentApps = result;
                if (window.rowDirty) window.requestRow();
            } else if (id === window.editRequest || id === window.actionRequest) {
                if (id === window.editRequest) {
                    window.editRequest = 0;
                    if (!error) {
                        window.lastEditReply = id;
                        window.currentApps = result;
                    }
                    if (window.rowDirty) window.requestRow();
                    if (dragProxy.proxySettled) window.endDrag();
                } else {
                    window.actionRequest = 0;
                }
                window.actionError = error?.message ?? "";
                if (window.actionError) errorDismiss.restart();
            }
        }
    }
    Timer { id: refreshDelay; interval: Motion.overviewRefreshDelay; onTriggered: window.requestRow() }
    Timer { id: errorDismiss; interval: Motion.workspaceHold * 3; onTriggered: window.actionError = "" }
    Timer {
        id: hideDelay
        interval: Motion.dock.hideDelay
        onTriggered: if (!window.edgeHovered) window.edgeRevealed = false
    }
    IslandRetraction { id: retract; onTriggered: window.shapeExpanded = window.expanded }
    HyprlandFocusGrab {
        windows: [window]
        active: window.expanded
        onCleared: if (window.expanded) Daemon.call("dock", "collapse", [])
    }
    Shortcut {
        sequence: "Esc"
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: window.expanded
        onActivated: window.dismiss()
    }

    Item {
        id: canvas
        anchors.fill: parent

        IslandSurface {
            id: edgeHandle
            visible: window.autoHide && (window.handleOnly || handleHover.hovered)
            width: window.sideways ? Tokens.dockHandleDepth : Tokens.dockHandleLength
            height: window.sideways ? Tokens.dockHandleLength : Tokens.dockHandleDepth
            x: window.leftSide ? 0 : window.sideways ? canvas.width - width : (canvas.width - width) / 2
            y: window.sideways ? (canvas.height - height) / 2 : canvas.height - height
            radius: Tokens.dockHandleDepth / 2
            HoverHandler { id: handleHover }
        }

        IslandSurface {
            id: body
            objectName: "dockSurface"
            width: window.handleOnly ? (window.sideways ? Tokens.dockHandleDepth : Tokens.dockHandleLength)
                : window.shapeExpanded ? Math.max(window.panelWidth, window.sideways ? window.rowDepth : window.rowLength)
                : window.sideways ? window.rowDepth : window.rowLength
            height: window.handleOnly ? (window.sideways ? Tokens.dockHandleLength : Tokens.dockHandleDepth)
                : window.shapeExpanded ? Math.max(window.panelHeight, window.sideways ? window.rowLength : window.rowDepth)
                : window.sideways ? window.rowLength : window.rowDepth
            x: window.leftSide ? window.edgeOffset
                : window.sideways ? canvas.width - width - window.edgeOffset : (canvas.width - width) / 2
            y: window.sideways ? (canvas.height - height) / 2 : canvas.height - height - window.edgeOffset
            radius: window.handleOnly ? Tokens.dockHandleDepth / 2
                : window.shapeExpanded ? Tokens.dockRadius : Math.min(Tokens.dockRadius, window.rowDepth / 2)
            clip: true
            HoverHandler { id: bodyHover }
            IslandBehavior on width { id: widthMotion; enabled: window.ready && !Motion.reducedMotion }
            IslandBehavior on height { id: heightMotion; vertical: true; enabled: window.ready && !Motion.reducedMotion }
            IslandBehavior on radius { id: radiusMotion; vertical: true; enabled: window.ready && !Motion.reducedMotion }

            IslandPane {
                id: appPane
                selected: window.expanded
                reducedMotion: Motion.reducedMotion
                effects: GraphicsInfo.api !== GraphicsInfo.Software && GraphicsInfo.api !== GraphicsInfo.Unknown
                transformOrigin: window.leftSide ? Item.Left : window.sideways ? Item.Right : Item.Bottom
                width: Math.max(0, window.panelWidth - window.inset * 2 - (window.sideways ? window.rowDepth : 0))
                height: Math.max(0, window.panelHeight - window.inset * 2 - (window.sideways ? 0 : window.rowDepth))
                x: window.leftSide ? window.rowDepth + window.inset
                    : window.sideways ? body.width - window.rowDepth - width - window.inset : (body.width - width) / 2
                y: window.sideways ? (body.height - height) / 2 : body.height - window.rowDepth - height - window.inset
                textureWidth: Math.ceil(width)
                sourceComponent: DockGrid {
                    dragSpace: canvas
                    dockIds: window.ids
                    dragging: dragProxy.held
                    dragEnabled: window.editRequest === 0
                    opened: window.expanded
                    onDragStarted: (app, origin, pointer, grabPoint) => window.beginDrag(app, origin, pointer, grabPoint, false)
                    onDragMoved: pointer => window.moveDrag(pointer)
                    onDragFinished: pointer => window.finishDrag(pointer, false)
                    onDragCancelled: window.finishDrag(Qt.point(0, 0), true)
                }
            }

            Flickable {
                id: row
                objectName: "dockRow"
                width: window.sideways ? window.rowDepth : Math.min(window.stripLength, body.width)
                height: window.sideways ? Math.min(window.stripLength, body.height) : window.rowDepth
                x: window.leftSide ? 0 : window.sideways ? body.width - width : (body.width - width) / 2
                y: window.sideways ? (body.height - height) / 2 : body.height - height
                contentWidth: window.sideways ? width : Math.max(width, window.naturalLength)
                contentHeight: window.sideways ? Math.max(height, window.naturalLength) : height
                flickableDirection: window.sideways ? Flickable.VerticalFlick : Flickable.HorizontalFlick
                opacity: window.handleOnly ? 0 : 1
                enabled: !window.handleOnly
                Behavior on opacity {
                    enabled: !Motion.reducedMotion
                    NumberAnimation { duration: Motion.outgoingDuration; easing.type: Motion.outgoingEasing }
                }
                interactive: !dragProxy.held
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                WheelHandler {
                    onWheel: event => {
                        const delta = event.pixelDelta.y || event.angleDelta.y;
                        if (window.sideways) row.contentY = Math.max(0, Math.min(row.contentHeight - row.height, row.contentY - delta));
                        else row.contentX = Math.max(0, Math.min(row.contentWidth - row.width, row.contentX - delta));
                        event.accepted = true;
                    }
                }

                Text {
                    anchors.centerIn: parent
                    visible: window.count === 0
                    rotation: window.sideways ? (window.leftSide ? -90 : 90) : 0
                    text: window.expanded ? "Drop apps here" : "Super+X to add apps"
                    color: Theme.fgDim
                    font.family: Tokens.pickerFont
                    font.pixelSize: Tokens.settingsCaptionFont
                }

                Rectangle {
                    id: insertionGap
                    width: Tokens.dockCell - Tokens.grid * 2
                    height: width
                    x: window.sideways ? Tokens.grid : window.inset + Math.max(0, dragProxy.gap) * window.step + Tokens.grid
                    y: window.sideways ? window.inset + Math.max(0, dragProxy.gap) * window.step + Tokens.grid : Tokens.grid
                    radius: Tokens.radiusMedium
                    color: Theme.surfaceRaised
                    opacity: dragProxy.held && dragProxy.gap >= 0 ? 1 : 0
                    IslandBehavior on x { enabled: !Motion.reducedMotion && insertionGap.opacity > 0 }
                    IslandBehavior on y { enabled: !Motion.reducedMotion && insertionGap.opacity > 0; vertical: true }
                    Behavior on opacity {
                        enabled: !Motion.reducedMotion
                        NumberAnimation { duration: Motion.controlFeedbackDuration; easing.type: Motion.incomingEasing }
                    }
                }
                Repeater {
                    model: tiles
                    delegate: Item {
                        id: tile
                        required property string appId
                        required property string name
                        required property string iconName
                        required property string address
                        required property int slot
                        readonly property var app: ({id: appId, name: name, icon: iconName, address: address})
                        readonly property bool carried: dragProxy.app?.id === appId
                        width: Tokens.dockCell
                        height: width
                        x: window.sideways ? 0 : window.inset + slot * window.step
                        y: window.sideways ? window.inset + slot * window.step : 0
                        opacity: carried ? 0 : 1
                        IslandBehavior on x { enabled: !Motion.reducedMotion }
                        IslandBehavior on y { vertical: true; enabled: !Motion.reducedMotion }

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: Tokens.grid
                            radius: Tokens.radiusMedium
                            color: pointer.containsMouse && !dragProxy.held ? Theme.surfaceRaised : "transparent"
                        }
                        AppIcon {
                            id: appIcon
                            anchors.centerIn: parent
                            width: Tokens.dockIconSize
                            height: width
                            icon: tile.iconName
                            visible: window.jumpingTile !== tile || !jumpIcon.active
                            readonly property int hoverDistance: window.hovered
                                ? Math.abs(tile.slot - window.hovered.slot) : 2
                            scale: !window.magnify || window.expanded || Motion.reducedMotion ? 1
                                : hoverDistance === 0 ? Motion.dock.hoverScale
                                : hoverDistance === 1 ? 1 + (Motion.dock.hoverScale - 1) / 2 : 1
                            IslandBehavior on scale { enabled: !Motion.reducedMotion }
                        }
                        Rectangle {
                            anchors.bottom: parent.bottom
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottomMargin: Tokens.grid / 2
                            width: Tokens.dockDot
                            height: width
                            radius: width / 2
                            color: Theme.accent
                            visible: !!tile.address && Settings.value("dock.indicators", true)
                        }
                        Accessible.role: Accessible.Button
                        Accessible.name: tile.name
                        Accessible.onPressAction: window.activate(tile)
                        MouseArea {
                            id: pointer
                            anchors.fill: parent
                            hoverEnabled: true
                            preventStealing: window.expanded
                            cursorShape: !window.expanded ? Qt.PointingHandCursor
                                : held ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                            property point pressedAt
                            property bool held: false
                            property bool moved: false

                            function pastThreshold(point: point): bool {
                                return Math.hypot(point.x - pressedAt.x, point.y - pressedAt.y) >= Tokens.dockDragThreshold;
                            }

                            onEntered: window.hovered = tile
                            onExited: if (window.hovered === tile) window.hovered = null
                            onPressed: mouse => {
                                pressedAt = mapToItem(canvas, mouse.x, mouse.y);
                                held = false;
                                moved = false;
                            }
                            onPositionChanged: mouse => {
                                if (!pressed) return;
                                const point = mapToItem(canvas, mouse.x, mouse.y);
                                if (!moved && pastThreshold(point)) {
                                    moved = true;
                                    if (window.expanded && !window.editRequest) {
                                        window.beginDrag(tile.app,
                                            appIcon.mapToItem(canvas, appIcon.width / 2, appIcon.height / 2), point, pressedAt, true);
                                        held = dragProxy.held && dragProxy.app?.id === tile.appId;
                                    }
                                }
                                if (held) window.moveDrag(point);
                            }
                            onReleased: mouse => {
                                const point = mapToItem(canvas, mouse.x, mouse.y);
                                // One release either drops the icon or activates it. Proxy
                                // cleanup and delegate movement cannot turn a drop into a click.
                                if (held) {
                                    held = false;
                                    window.finishDrag(point, false);
                                } else if (!moved && !pastThreshold(point) && contains(Qt.point(mouse.x, mouse.y))) {
                                    window.activate(tile);
                                }
                            }
                            onCanceled: {
                                if (held) window.finishDrag(Qt.point(0, 0), true);
                                held = false;
                            }
                        }
                    }
                }
            }
        }

        Rectangle {
            id: label
            readonly property Item tile: window.hovered
            readonly property point center: tile ? tile.mapToItem(canvas, tile.width / 2, tile.height / 2) : Qt.point(0, 0)
            visible: !!text.text
            width: text.width + window.inset * 2
            height: text.height + window.inset
            radius: Tokens.radiusMedium
            color: Theme.surfaceRaised
            x: window.leftSide ? body.x + body.width + window.inset
                : window.sideways ? body.x - width - window.inset
                : Math.max(0, Math.min(canvas.width - width, center.x - width / 2))
            y: window.sideways ? center.y - height / 2 : body.y - height - window.inset
            Text {
                id: text
                anchors.centerIn: parent
                text: window.actionError || (!window.expanded && !dragProxy.app && Settings.value("dock.labels", true)
                    ? (label.tile?.name ?? "") : "")
                width: Math.min(implicitWidth, Tokens.dockHintLength * 2)
                elide: Text.ElideRight
                color: Theme.fg
                font.family: Tokens.pickerFont
                font.pixelSize: Tokens.settingsCaptionFont
            }
        }

        // Lift the clicked icon above the clipped row without moving its hit target.
        Loader {
            id: jumpIcon
            objectName: "dockJumpIcon"
            active: window.jumpingTile !== null && !Motion.reducedMotion
            width: Tokens.dockIconSize
            height: width
            x: body.x + row.x - row.contentX
                + (window.jumpingTile?.x ?? 0) + (window.jumpingTile ? (window.jumpingTile.width - width) / 2 : 0)
            y: body.y + row.y - row.contentY
                + (window.jumpingTile?.y ?? 0) + (window.jumpingTile ? (window.jumpingTile.height - height) / 2 : 0)
            transform: Translate {
                x: window.sideways ? window.jumpOffset * (window.leftSide ? 1 : -1) : 0
                y: window.sideways ? 0 : -window.jumpOffset
            }
            sourceComponent: AppIcon { icon: window.jumpingTile?.iconName ?? "" }
        }

        DockDragProxy {
            id: dragProxy
            onSettled: {
                proxySettled = true;
                if (!window.editRequest) window.endDrag();
            }
        }
    }

    property Item hovered: null
    property string observedDockPreferences: ""

    SequentialAnimation {
        id: iconJump
        NumberAnimation {
            target: window
            property: "jumpOffset"
            to: Motion.dock.jumpHeight
            duration: Motion.dock.jumpLift
            easing.type: Easing.OutQuad
        }
        NumberAnimation {
            target: window
            property: "jumpOffset"
            to: 0
            duration: Motion.dock.jumpLand
            easing.type: Easing.InOutSine
        }
        onFinished: window.jumpingTile = null
    }

    function activate(tile): void {
        if (!Motion.reducedMotion) {
            iconJump.stop();
            if (jumpingTile !== tile) jumpOffset = 0;
            jumpingTile = tile;
            iconJump.start();
        }
        if (expanded) Daemon.call("dock", "collapse", []);
        actionRequest = Daemon.call("dock", "activate", [tile.appId, tile.address]);
    }

    function beginDrag(app, origin, pointer, grabPoint, fromDock): void {
        if (!expanded || dragProxy.held || editRequest) return;
        endDrag();
        dragProxy.frozen = currentApps;
        dragProxy.app = app;
        dragProxy.fromDock = fromDock;
        dragProxy.origin = origin;
        dragProxy.grabOffset = Qt.point(origin.x - grabPoint.x, origin.y - grabPoint.y);
        dragProxy.held = true;
        canvas.forceActiveFocus();
        moveDrag(pointer);
    }

    function destinationLength(): real {
        return lengthFor(dragProxy.frozen.length + (dragProxy.fromDock ? 0 : 1));
    }

    function insertion(pointer): int {
        const point = body.mapFromItem(canvas, pointer.x, pointer.y);
        const cross = leftSide ? point.x : sideways ? body.width - point.x : body.height - point.y;
        const viewport = Math.min(rowLengthLimit, destinationLength());
        const along = (sideways ? point.y : point.x)
            - ((sideways ? body.height : body.width) - viewport) / 2;
        if (cross < -inset || cross > rowDepth + inset || along < -inset || along > viewport + inset)
            return -1;
        // Measure against the settled strip. Its animated width cannot move the
        // insertion boundaries back under a stationary pointer.
        const scroll = sideways ? row.contentY : row.contentX;
        const position = (along + scroll - inset - rowDepth / 2) / step;
        let slot = Math.round(position);
        if (dragProxy.gap >= 0 && slot > dragProxy.gap) slot = Math.round(position - Tokens.dockGapHysteresis);
        if (dragProxy.gap >= 0 && slot < dragProxy.gap) slot = Math.round(position + Tokens.dockGapHysteresis);
        return Math.max(0, Math.min(dragProxy.frozen.length - (dragProxy.fromDock ? 1 : 0), slot));
    }

    function moveDrag(pointer): void {
        if (!dragProxy.held) return;
        dragProxy.move(pointer);
        dragProxy.gap = insertion(pointer);
    }

    function finishDrag(pointer, cancelled): void {
        if (!dragProxy.held) return;
        if (!cancelled) moveDrag(pointer);
        const dropping = !cancelled && dragProxy.gap >= 0;
        const removing = !cancelled && dragProxy.gap < 0 && dragProxy.fromDock;
        let destination = dragProxy.origin;
        if (dropping) {
            const entries = dragProxy.frozen.filter(app => app.id !== dragProxy.app.id);
            editRequest = Daemon.call("dock", "place", [dragProxy.app.id, entries[dragProxy.gap]?.id ?? null, !dragProxy.fromDock]);
            entries.splice(dragProxy.gap, 0, dragProxy.app);
            dragProxy.proposed = entries;
            const viewport = Math.min(rowLengthLimit, destinationLength());
            const along = inset + dragProxy.gap * step + rowDepth / 2;
            if (sideways) {
                const edgeCenter = Tokens.dockMargin + rowDepth / 2;
                destination = Qt.point(leftSide ? edgeCenter : canvas.width - edgeCenter,
                    (canvas.height - viewport) / 2 + along - row.contentY);
            } else {
                destination = Qt.point((canvas.width - viewport) / 2 + along - row.contentX,
                    canvas.height - Tokens.dockMargin - rowDepth / 2);
            }
        } else if (removing) {
            dragProxy.proposed = dragProxy.frozen.filter(app => app.id !== dragProxy.app.id);
            editRequest = Daemon.call("dock", "remove", [dragProxy.app.id]);
        }
        dragProxy.release(destination, removing);
    }

    function endDrag(): void {
        const restoreFocus = dragProxy.settling && expanded;
        dragProxy.clear();
        if (restoreFocus) appPane.loadedItem?.focusSearch();
    }
}
