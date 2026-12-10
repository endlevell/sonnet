import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../../core"
import ".."
import "SettingsPages.js" as SettingsPages

PanelWindow {
    id: root
    required property bool opened
    required property string islandOutput
    signal closeRequested()
    signal dismissed()
    property bool ready: false
    readonly property bool presenting: ready && opened
    signal actionRequested(string action)
    property string hyprlandError: ""
    property string actionError: ""
    property bool hyprlandAvailable: false
    property var hyprlandDefaults: ({})
    property int schemaRequest: 0
    property int hyprlandRequest: 0
    property var pendingEdits: ({})
    property var history: ["island"]
    property int historyIndex: 0
    readonly property string pageId: history[historyIndex]
    readonly property bool compactRail: panel.width < Tokens.settingsCompactBreakpoint
    readonly property string query: search.text.trim().toLowerCase()
    property string lastSearch: ""
    property int direction: 1
    readonly property string destination: query.length ? "" : pageId
    onQueryChanged: { if (query.length) lastSearch = query; }
    onDestinationChanged: Qt.callLater(syncPage)
    onSelectedRailIndexChanged: railHighlight.target = railItems.itemAt(selectedRailIndex)
    readonly property int selectedRailIndex: pages.findIndex(entry => entry.id === pageId)
    onOpenedChanged: { if (!opened) Qt.callLater(finishClose); }

    function finishClose(): void {
        if (!opened && !panelExit.running && panel.opacity === 0)
            dismissed();
    }

    function syncPage(): void {
        const shown = pageStack.currentItem;
        if (!shown || shown.entry === destination) return;
        pageStack.replaceCurrentItem(pageContent, { entry: destination }, Controls.StackView.ReplaceTransition);
    }
    readonly property var pages: SettingsPages.pages

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "sonnet-settings"
    WlrLayershell.keyboardFocus: opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    color: "transparent"
    mask: Region { item: root.opened ? panel : null; radius: Tokens.settingsWindowRadius }

    function load(): void {
        schemaRequest = Daemon.call("settings", "schema", []);
        hyprlandRequest = Daemon.call("settings", "hyprland", []);
    }

    function clearSearch(): void {
        search.clear();
        smallSearch.clear();
    }

    function navigate(id: string): void {
        if (id !== pageId) {
            direction = pages.findIndex(entry => entry.id === id) < pages.findIndex(entry => entry.id === pageId) ? -1 : 1;
            history = history.slice(0, historyIndex + 1).concat([id]);
            historyIndex = history.length - 1;
        }
        clearSearch();
    }

    function stepHistory(step: int): void {
        direction = step;
        historyIndex += step;
        clearSearch();
    }

    function sendEdit(id: int): void {
        if (id === 0) return;
        pendingEdits[id] = true;
        actionError = "";
    }

    Component.onCompleted: {
        load();
        Qt.callLater(() => root.ready = true);
    }
    Connections {
        target: Daemon
        function onConnectedChanged(): void { if (Daemon.connected) root.load(); }
        function onEventReceived(name: string, data: var): void {
            if (name !== "settings.hyprland") return;
            root.hyprlandAvailable = data.available;
            root.hyprlandError = data.error ?? "";
            root.hyprlandDefaults = data.defaults ?? ({});
        }
        function onResponseReceived(id: int, result: var, error: var): void {
            if (id === root.schemaRequest && result)
                Settings.schema = result;
            if (id === root.hyprlandRequest && result) {
                root.hyprlandAvailable = result.available;
                root.hyprlandError = result.error ?? "";
                root.hyprlandDefaults = result.defaults ?? ({});
            }
            if (id in root.pendingEdits) {
                delete root.pendingEdits[id];
                if (error) root.actionError = error.message;
            }
        }
    }

    Rectangle {
        id: panel
        objectName: "sonnetSettingsPanel"
        anchors.centerIn: parent
        width: Math.min(Tokens.settingsWidth, parent.width - Tokens.settingsWindowInset * 2)
        height: Math.min(Tokens.settingsHeight, parent.height - Tokens.settingsWindowInset * 2)
        radius: Tokens.settingsWindowRadius
        color: Theme.bg
        clip: true
        opacity: 0
        scale: Motion.reducedMotion ? 1 : Motion.settingsPanelScale
        transform: Translate {
            id: panelOffset
            y: Motion.reducedMotion ? 0 : Motion.settingsPanelTravel
        }
        state: root.presenting ? "shown" : ""
        states: State {
            name: "shown"
            PropertyChanges { target: panel; opacity: 1; scale: 1 }
            PropertyChanges { target: panelOffset; y: 0 }
            PropertyChanges { target: keys; opacity: 1 }
        }
        transitions: [
            Transition {
                id: panelEnter
                from: ""
                to: "shown"
                ParallelAnimation {
                    NumberAnimation {
                        target: panel
                        property: "opacity"
                        duration: Motion.settingsPanelFadeIn
                        easing.type: Motion.settingsEaseOut
                    }
                    NumberAnimation {
                        target: keys
                        property: "opacity"
                        duration: Motion.settingsPanelIn
                        easing.type: Motion.settingsPanelDeparture
                    }
                    NumberAnimation {
                        properties: "scale,y"
                        duration: Motion.settingsPanelIn
                        easing.type: Motion.settingsPanelArrival
                        easing.overshoot: Motion.settingsPanelOvershoot
                    }
                }
            },
            Transition {
                id: panelExit
                from: "shown"
                to: ""
                NumberAnimation {
                    properties: "scale,y,opacity"
                    duration: Motion.settingsPanelOut
                    easing.type: Motion.settingsPanelDeparture
                }
                onRunningChanged: { if (!running) Qt.callLater(root.finishClose); }
            }
        ]

        FocusScope {
            id: keys
            anchors.fill: parent
            focus: true
            enabled: root.opened
            opacity: Motion.reducedMotion ? 1 : Motion.settingsPanelContentOpacity
            Keys.onEscapePressed: root.closeRequested()
            Keys.onPressed: event => {
                if (event.key === Qt.Key_F && event.modifiers & Qt.ControlModifier) {
                    if (root.compactRail) {
                        smallSearch.shown = true;
                        smallSearch.forceActiveFocus();
                        smallSearch.selectAll();
                    } else {
                        search.forceActiveFocus();
                        search.selectAll();
                    }
                    event.accepted = true;
                }
            }

            RowLayout {
                anchors.fill: parent
                spacing: 0

                Rectangle {
                    Layout.preferredWidth: root.compactRail ? Tokens.settingsRailCompact : Tokens.settingsRailWidth
                    Layout.fillHeight: true
                    color: Theme.surface
                    topLeftRadius: Tokens.settingsWindowRadius
                    bottomLeftRadius: Tokens.settingsWindowRadius
                    Rectangle {
                        anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
                        width: Tokens.hairline
                        color: Theme.surfaceHighest
                    }
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: Tokens.grid * 3
                        spacing: Tokens.grid * 2

                        Controls.TextField {
                            id: search
                            Layout.fillWidth: true
                            implicitHeight: Tokens.settingsControlHeight + Tokens.grid
                            focus: true
                            visible: !root.compactRail
                            placeholderText: "Search settings"
                            Accessible.name: "Search settings"
                            color: Theme.fg
                            placeholderTextColor: Theme.fgDim
                            selectionColor: Theme.accent
                            selectedTextColor: Theme.bg
                            font.family: Tokens.fontFamily
                            font.pixelSize: Tokens.settingsLabelFont
                            leftPadding: Tokens.grid * 8
                            rightPadding: Tokens.grid * 2
                            background: SettingsFieldSurface {
                                focused: search.activeFocus
                                hovered: search.hovered
                            }
                            AssetIcon {
                                anchors { left: parent.left; leftMargin: Tokens.grid * 2; verticalCenter: parent.verticalCenter }
                                asset: "ui/search.svg"
                            }
                        }
                        SettingsButton {
                            Layout.fillWidth: true
                            visible: root.compactRail
                            text: "Search settings"
                            iconAsset: "ui/search.svg"
                            iconOnly: true
                            onClicked: smallSearch.shown = !smallSearch.shown
                        }
                        Flickable {
                            id: railScroll
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            contentWidth: width
                            contentHeight: navigation.height
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            Rectangle {
                                id: railHighlight
                                property Item target: null
                                width: railScroll.width
                                height: target?.height ?? Tokens.settingsControlHeight
                                y: target?.y ?? 0
                                z: -1
                                radius: Tokens.radiusMedium
                                color: Qt.tint(Theme.surfaceHighest, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.19))
                                opacity: root.query.length ? 0 : 1
                                Behavior on y {
                                    enabled: root.ready && !Motion.reducedMotion
                                    SpringAnimation {
                                        spring: Motion.widthSpring
                                        damping: Motion.launcherHighlightDamping
                                        mass: Motion.mass
                                        epsilon: Motion.epsilon
                                    }
                                }
                                Behavior on opacity {
                                    NumberAnimation { duration: Motion.settingsFeedback }
                                }
                            }
                            Column {
                                id: navigation
                                width: parent.width
                                spacing: Tokens.grid
                                Repeater {
                                    id: railItems
                                    model: root.pages
                                    onItemAdded: (index, item) => {
                                        if (index === root.selectedRailIndex)
                                            railHighlight.target = item;
                                    }
                                    SettingsButton {
                                        required property var modelData
                                        width: navigation.width
                                        text: modelData.title
                                        iconAsset: modelData.icon ? "settings/" + modelData.icon + ".svg" : ""
                                        iconOnly: root.compactRail
                                        selected: root.pageId === modelData.id && !root.query
                                        sharedSelection: true
                                        alignment: Text.AlignLeft
                                        onClicked: root.navigate(modelData.id)
                                        onActiveFocusChanged: {
                                            if (!activeFocus) return;
                                            const viewport = railScroll;
                                            if (y < viewport.contentY) viewport.contentY = y;
                                            if (y + height > viewport.contentY + viewport.height)
                                                viewport.contentY = y + height - viewport.height;
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.margins: Tokens.settingsPageInset
                    spacing: Tokens.grid * 3
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.grid
                        SettingsButton {
                            text: "Back"
                            marker: "‹"
                            enabled: root.historyIndex > 0
                            onClicked: root.stepHistory(-1)
                        }
                        SettingsButton {
                            text: "Forward"
                            marker: "›"
                            enabled: root.historyIndex < root.history.length - 1
                            onClicked: root.stepHistory(1)
                        }
                        Item { Layout.fillWidth: true }
                        SettingsButton {
                            text: "Close settings"
                            iconAsset: "ui/dismiss.svg"
                            iconOnly: true
                            onClicked: root.closeRequested()
                        }
                    }
                    Controls.TextField {
                        id: smallSearch
                        property bool shown: false
                        Layout.fillWidth: true
                        visible: root.compactRail && shown
                        placeholderText: "Search settings"
                        Accessible.name: placeholderText
                        color: Theme.fg
                        placeholderTextColor: Theme.fgDim
                        font.family: Tokens.fontFamily
                        font.pixelSize: Tokens.settingsLabelFont
                        background: SettingsFieldSurface {
                            focused: smallSearch.activeFocus
                            hovered: smallSearch.hovered
                        }
                        onTextEdited: search.text = text
                        onVisibleChanged: {
                            if (visible) {
                                text = search.text;
                                forceActiveFocus();
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: text.length > 0
                        text: root.actionError || Settings.error
                            || (root.pageId === "hyprland" ? root.hyprlandError : "")
                            || (!Daemon.connected ? "Sonnet daemon disconnected" : "")
                        color: Theme.fg
                        font.family: Tokens.fontFamily
                        font.pixelSize: Tokens.settingsCaptionFont
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        Accessible.role: Accessible.AlertMessage
                    }
                    Controls.StackView {
                        id: pageStack
                        objectName: "settingsPages"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        initialItem: pageContent

                        replaceEnter: Transition {
                            ParallelAnimation {
                                SequentialAnimation {
                                    NumberAnimation { property: "opacity"; from: 0; to: 0; duration: Motion.settingsPageRevealDelay }
                                    NumberAnimation {
                                        property: "opacity"
                                        from: 0
                                        to: 1
                                        duration: Motion.settingsPageIn - Motion.settingsPageRevealDelay
                                        easing.type: Motion.settingsEaseOut
                                    }
                                }
                                NumberAnimation {
                                    property: "x"
                                    from: Motion.reducedMotion ? 0 : root.direction * Motion.settingsPageTravel
                                    to: 0
                                    duration: Motion.settingsPageIn
                                    easing.type: Motion.settingsEaseOut
                                }
                            }
                        }
                        replaceExit: Transition {
                            ParallelAnimation {
                                NumberAnimation {
                                    property: "opacity"
                                    to: 0
                                    duration: Motion.settingsPageFadeOut
                                    easing.type: Motion.settingsEaseOut
                                }
                                NumberAnimation {
                                    property: "x"
                                    to: Motion.reducedMotion ? 0 : -root.direction * Motion.settingsPageTravel
                                    duration: Motion.settingsPageOut
                                    easing.type: Motion.settingsEaseOut
                                }
                            }
                        }
                    }
                    Component {
                        id: pageContent
                        SettingsPage {
                            property string entry: "island"
                            readonly property bool searchPage: !entry.length
                            page: root.pages.find(candidate => candidate.id === entry) ?? root.pages[0]
                            groups: SettingsPages.groups(entry, Settings.schema.controls, query, root.pages)
                            query: searchPage ? root.lastSearch : ""
                            islandOutput: root.islandOutput
                            enabled: root.opened && Controls.StackView.status !== Controls.StackView.Deactivating
                            hyprlandDefaults: root.hyprlandDefaults
                            hyprlandAvailable: root.hyprlandAvailable
                            onEdited: (key, next) => root.sendEdit(Settings.setValue(key, next))
                            onResetGroup: keys => root.sendEdit(Settings.resetGroup(keys))
                            onAction: action => {
                                if (action === "system.reset")
                                    root.sendEdit(Daemon.call("settings", "reset", []));
                                else if (action === "dock.resetPinned")
                                    root.sendEdit(Settings.resetGroup(["dock.pinned"]));
                                else
                                    root.actionRequested(action);
                            }
                        }
                    }
                }
            }
        }
    }
}
