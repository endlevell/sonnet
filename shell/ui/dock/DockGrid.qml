import QtQuick
import QtQuick.Controls.Basic as Controls
import "../../core"
import ".."

Item {
    id: root
    required property Item dragSpace
    required property var dockIds
    property bool dragEnabled: true
    property bool dragging: false
    property bool opened: true
    property int request: 0
    property var next: null
    property var pending: null
    property bool replacing: true
    property string error: ""
    signal dragStarted(var app, point origin, point pointer, point grabPoint)
    signal dragMoved(point pointer)
    signal dragFinished(point pointer)
    signal dragCancelled()

    function search(): void {
        if (!opened) return;
        grid.positionViewAtBeginning();
        pending = null;
        error = "";
        replacing = true;
        request = Daemon.call("dock", "apps", [searchField.text, 0]);
    }

    function applyPage(result): void {
        if (replacing) apps.clear();
        for (const app of result.items) apps.append({ appId: app.id, name: app.name, iconName: app.icon });
        if (replacing) {
            grid.forceLayout();
            grid.positionViewAtBeginning();
        }
        next = result.next;
        replacing = false;
        Qt.callLater(loadMore);
    }

    function loadMore(): void {
        if (opened && !dragging && next !== null && !request
                && grid.contentY + grid.height + grid.cellHeight >= grid.contentHeight)
            request = Daemon.call("dock", "apps", [searchField.text, next]);
    }

    onDraggingChanged: {
        if (dragging || !pending) return;
        const result = pending;
        pending = null;
        applyPage(result);
    }
    function focusSearch(): void { searchField.forceActiveFocus(); }
    Component.onCompleted: {
        searchField.forceActiveFocus();
        search();
    }
    Connections {
        target: Daemon
        function onResponseReceived(id, result, error): void {
            if (!id || id !== root.request) return;
            root.request = 0;
            if (error) root.error = error.message;
            else if (root.dragging) root.pending = result;
            else root.applyPage(result);
        }
    }

    Controls.TextField {
        id: searchField
        objectName: "dockSearch"
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: Tokens.launcherSearchHeight
        leftPadding: Tokens.launcherRowInset
        placeholderText: "Search apps"
        selectByMouse: true
        maximumLength: 64
        color: Theme.fg
        placeholderTextColor: Theme.fgDim
        font.family: Tokens.pickerFont
        font.pixelSize: Tokens.fontBody
        background: Rectangle { radius: Tokens.radiusMedium; color: Theme.surface }
        onTextEdited: root.search()
    }

    GridView {
        id: grid
        objectName: "dockAppGrid"
        anchors { top: searchField.bottom; topMargin: Tokens.dockInset; bottom: parent.bottom; left: parent.left; right: parent.right }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        cellWidth: width / Math.max(1, Math.floor(width / Tokens.dockGridCell))
        cellHeight: Tokens.dockGridCell
        model: ListModel { id: apps }
        interactive: !root.dragging
        keyNavigationEnabled: false
        currentIndex: -1
        onContentYChanged: root.loadMore()
        onHeightChanged: Qt.callLater(root.loadMore)
        Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }
        delegate: Item {
            id: cell
            required property string appId
            required property string name
            required property string iconName
            readonly property bool inDock: root.dockIds.includes(appId)
            width: GridView.view.cellWidth
            height: GridView.view.cellHeight
            Accessible.role: Accessible.ListItem
            Accessible.name: name
            Rectangle {
                anchors.fill: parent
                anchors.margins: Tokens.grid
                radius: Tokens.radiusMedium
                color: pointer.containsMouse ? Theme.surfaceRaised : Theme.surface
                opacity: pointer.held ? Tokens.overviewLiftedOpacity : 1
            }
            AppIcon {
                id: icon
                anchors.horizontalCenter: parent.horizontalCenter
                y: Tokens.dockInset + Tokens.grid
                width: Tokens.dockIconSize
                height: width
                icon: cell.iconName
                opacity: pointer.held ? Tokens.overviewLiftedOpacity : 1
            }
            Text {
                anchors { bottom: parent.bottom; left: parent.left; right: parent.right; margins: Tokens.dockInset }
                horizontalAlignment: Text.AlignHCenter
                text: cell.name
                elide: Text.ElideRight
                color: Theme.fg
                font.family: Tokens.pickerFont
                font.pixelSize: Tokens.settingsCaptionFont
            }
            Text {
                anchors { right: parent.right; top: parent.top; margins: Tokens.dockInset }
                visible: cell.inDock
                text: "✓"
                color: Theme.accent
                font.pixelSize: Tokens.fontBody
            }
            MouseArea {
                id: pointer
                anchors.fill: parent
                hoverEnabled: true
                preventStealing: true
                cursorShape: cell.inDock ? Qt.ArrowCursor : Qt.OpenHandCursor
                property point pressedAt
                property bool held: false
                onPressed: mouse => {
                    pressedAt = mapToItem(root.dragSpace, mouse.x, mouse.y);
                    held = false;
                }
                onPositionChanged: mouse => {
                    if (!pressed || cell.inDock || !root.dragEnabled) return;
                    const point = mapToItem(root.dragSpace, mouse.x, mouse.y);
                    if (!held && Math.hypot(point.x - pressedAt.x, point.y - pressedAt.y) >= Tokens.dockDragThreshold) {
                        held = true;
                        root.dragStarted({id: cell.appId, name: cell.name, icon: cell.iconName},
                            icon.mapToItem(root.dragSpace, icon.width / 2, icon.height / 2), point, pressedAt);
                    }
                    if (held) root.dragMoved(point);
                }
                onReleased: mouse => {
                    if (held) root.dragFinished(mapToItem(root.dragSpace, mouse.x, mouse.y));
                    held = false;
                }
                onCanceled: {
                    if (held) root.dragCancelled();
                    held = false;
                }
            }
        }
    }

    Text {
        anchors.centerIn: grid
        visible: !!root.error || (!root.request && apps.count === 0)
        text: root.error || "No matching apps"
        color: Theme.fgDim
        font.family: Tokens.pickerFont
        font.pixelSize: Tokens.fontBody
    }
}
