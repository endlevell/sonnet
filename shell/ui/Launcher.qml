import QtQuick
import QtQml.Models
import "../core"

FocusScope {
    id: root
    objectName: "launcher"
    property var snapshot: ({ session: 0, query: "", items: [], selected: null, total: 0, error: null, launching: false })
    property bool reducedMotion: Motion.reducedMotion
    property var sessionSeen: null
    property bool inputReady: false
    property string pendingAppId: ""
    signal queryEdited(string query)
    signal moveRequested(int direction)
    signal launchRequested(string appId)
    signal closeRequested()
    readonly property int resultCount: rows.count
    readonly property bool hasSelection: snapshot.selected !== null && snapshot.selected >= 0
        && snapshot.selected < resultCount
    readonly property bool searchFocused: search.activeFocus
    readonly property string selectionAnnouncement: snapshot.error || (snapshot.selected !== null && snapshot.items[snapshot.selected] ? snapshot.items[snapshot.selected].name : "No matching applications")
    onSelectionAnnouncementChanged: {
        if (inputReady && enabled) Accessible.announce(selectionAnnouncement, Accessible.Polite);
    }
    function focusSearch(): void { search.forceActiveFocus(); }
    function synchronizeSession(): void {
        if (snapshot.session === sessionSeen) return;
        sessionSeen = snapshot.session;
        cancelActivation();
        search.text = snapshot.query;
        if (enabled) focusSearch();
    }
    // Reconcile only the bounded display slice. Matching and selection stay in the daemon.
    function synchronizeRows(): void {
        const items = snapshot.items;
        for (let i = rows.count - 1; i >= 0; --i) {
            const id = rows.get(i).appId;
            if (!items.some(app => app.id === id)) {
                if (!reducedMotion && Motion.launcherRowExitDuration > 0) exitWindow.restart();
                rows.remove(i);
            }
        }
        for (let i = 0; i < items.length; ++i) {
            const app = items[i];
            let existing = i;
            while (existing < rows.count && rows.get(existing).appId !== app.id) ++existing;
            const row = { appId: app.id, appName: app.name, appDetail: app.detail, appIconSource: app.icon };
            if (existing === rows.count) {
                rows.insert(i, row);
            } else {
                if (existing !== i) rows.move(existing, i, 1);
                const current = rows.get(i);
                if (current.appName !== row.appName || current.appDetail !== row.appDetail || current.appIconSource !== row.appIconSource)
                    rows.set(i, row);
            }
        }
    }
    onSnapshotChanged: {
        if (!inputReady) return;
        synchronizeSession();
        synchronizeRows();
    }
    onEnabledChanged: {
        if (enabled && inputReady) focusSearch();
        if (!enabled) cancelActivation();
    }
    function cancelActivation(): void {
        pressDelay.stop();
        pendingAppId = "";
    }
    function activateRow(appId: string): void {
        if (!enabled || snapshot.launching || pendingAppId) return;
        if (reducedMotion || Motion.launcherPressDuration === 0) {
            launchRequested(appId);
        } else {
            pendingAppId = appId;
            pressDelay.start();
        }
    }
    function acceptSelection(): void {
        if (hasSelection) activateRow(snapshot.items[snapshot.selected].id);
    }
    Timer {
        id: pressDelay
        interval: Motion.launcherPressDuration
        onTriggered: {
            const appId = root.pendingAppId;
            root.pendingAppId = "";
            if (appId && root.enabled && !root.snapshot.launching) root.launchRequested(appId);
        }
    }
    Timer {
        id: exitWindow
        interval: Motion.launcherRowExitDuration
    }
    onReducedMotionChanged: { if (reducedMotion) exitWindow.stop(); }

    AssetIcon {
        x: Tokens.launcherInset
        y: (Tokens.launcherSearchHeight - height) / 2
        width: Tokens.launcherSearchIcon
        height: width
        asset: "ui/search.svg"
        tint: Theme.fgDim
    }
    TextInput {
        id: search
        objectName: "launcherSearch"
        x: Tokens.launcherInset + Tokens.launcherSearchIcon + Tokens.launcherRowInset
        width: parent.width - x - Tokens.launcherInset
        height: Tokens.launcherSearchHeight
        verticalAlignment: TextInput.AlignVCenter
        color: Theme.fg
        selectionColor: Theme.fg
        selectedTextColor: Theme.bg
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.launcherSearchFont
        maximumLength: Tokens.launcherQueryLimit
        clip: true
        focus: true
        selectByMouse: true
        Accessible.name: "Search applications"
        onTextEdited: root.queryEdited(text)
        cursorDelegate: Rectangle { width: Tokens.hairline; color: Theme.accent }
        Keys.onDownPressed: event => { if (!inputMethodComposing) { root.moveRequested(1); event.accepted = true; } }
        Keys.onUpPressed: event => { if (!inputMethodComposing) { root.moveRequested(-1); event.accepted = true; } }
        Keys.onReturnPressed: event => { if (!inputMethodComposing && !event.isAutoRepeat) { root.acceptSelection(); event.accepted = true; } }
        Keys.onEnterPressed: event => { if (!inputMethodComposing && !event.isAutoRepeat) { root.acceptSelection(); event.accepted = true; } }
        Keys.onEscapePressed: event => { if (!inputMethodComposing) { root.closeRequested(); event.accepted = true; } }
        Text {
            anchors.fill: parent
            verticalAlignment: Text.AlignVCenter
            visible: search.text.length === 0
            text: "Search…"
            color: Theme.fgDim
            font: search.font
        }
    }
    Rectangle {
        x: Tokens.launcherInset
        y: Tokens.launcherSearchHeight
        width: parent.width - x * 2
        height: Tokens.hairline
        color: Theme.border
    }
    ListModel { id: rows }
    Item {
        id: viewport
        x: Tokens.launcherRowInset
        y: Tokens.launcherSearchHeight + Tokens.launcherRowInset
        width: parent.width - x * 2
        // The island clips the viewport as it springs to its new height. Keep the
        // previous slots available briefly so removed content can fade in place.
        height: Tokens.launcherMaxRows * Tokens.launcherRowHeight
        Rectangle {
            objectName: "launcherHighlight"
            width: parent.width
            y: root.hasSelection ? root.snapshot.selected * Tokens.launcherRowHeight : 0
            height: root.hasSelection ? Tokens.launcherRowHeight : 0
            visible: height > 0
            radius: Tokens.launcherRowRadius
            color: Theme.surfaceRaised
            Behavior on y {
                enabled: !root.reducedMotion
                HighlightSpring {}
            }
            Behavior on height {
                enabled: !root.reducedMotion
                HighlightSpring {}
            }
            Rectangle {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.hairline
                height: Math.min(parent.height, Tokens.iconSize)
                radius: width / 2
                color: Theme.accent
            }
        }
        ListView {
            id: results
            objectName: "launcherResults"
            anchors.fill: parent
            model: rows
            interactive: false
            clip: true
            move: RowMove {}
            displaced: RowMove {}
            remove: Transition {
                enabled: !root.reducedMotion
                NumberAnimation { property: "opacity"; to: 0; duration: Motion.launcherRowExitDuration; easing.type: Motion.outgoingEasing }
            }
            delegate: LauncherResult {
                width: results.width
                selected: index >= 0 && index === root.snapshot.selected
                enabled: index >= 0 && !root.snapshot.launching
                activating: appId === root.pendingAppId
                holdEntrance: exitWindow.running
                reducedMotion: root.reducedMotion
                onLaunchRequested: appId => root.activateRow(appId)
            }
        }
    }
    component HighlightSpring: SpringAnimation {
        spring: Motion.launcherHighlightSpring
        damping: Motion.launcherHighlightDamping
        mass: Motion.mass
        epsilon: Motion.epsilon
    }
    component RowMove: Transition {
        enabled: !root.reducedMotion
        SpringAnimation {
            property: "y"
            spring: Motion.launcherRowSpring
            damping: Motion.launcherRowDamping
            mass: Motion.mass
            epsilon: Motion.epsilon
        }
    }
    Text {
        x: Tokens.launcherInset
        y: Tokens.launcherSearchHeight + Tokens.launcherRowInset
        width: parent.width - x * 2
        height: Tokens.launcherRowHeight
        visible: root.resultCount === 0 && !exitWindow.running
        text: root.snapshot.query ? "No apps match your search" : "No applications found"
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        color: Theme.fgDim
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.fontBody
        Accessible.role: Accessible.StaticText
    }
    Text {
        x: Tokens.launcherInset
        y: root.height - Tokens.launcherRowInset - Tokens.launcherStatusHeight
        width: parent.width - x * 2
        height: Tokens.launcherStatusHeight
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        text: root.snapshot.error || ""
        visible: text.length > 0
        color: root.snapshot.error ? Theme.fg : Theme.fgDim
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.fontCaption
        Accessible.role: Accessible.StaticText
    }
    Component.onCompleted: { inputReady = true; synchronizeSession(); synchronizeRows(); focusSearch(); }
}
