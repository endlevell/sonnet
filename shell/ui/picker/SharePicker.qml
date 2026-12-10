import QtQuick
import QtQuick.Controls as C
import QtQuick.Layouts
import Quickshell
import "../../core"
import "../settings"

FocusScope {
    id: root
    required property var snapshot
    required property bool opened
    required property bool reducedMotion
    required property bool showThumbnails
    property int tab: 0
    property int selected: -1
    property bool remember: false
    property bool submitted: false
    property var thumbnails: ({})
    readonly property real requestId: snapshot?.id ?? 0
    readonly property var windows: snapshot?.windows ?? []
    readonly property var displays: snapshot?.displays ?? []
    readonly property var items: tab === 0 ? windows : displays
    readonly property string target: items[selected]?.target ?? ""
    readonly property var activeGrid: tab === 0 ? windowGrid : displayGrid

    signal readyForRequest(real id)
    signal choice(real id, string target, bool remember)
    signal cancelled(real id)

    function prepare(): void {
        tab = 0;
        selected = -1;
        remember = snapshot?.remember ?? false;
        submitted = false;
        thumbnails = ({});
        if (opened && requestId) {
            forceActiveFocus();
            readyForRequest(requestId);
        }
    }

    function navigate(key: int): void {
        if (!items.length) return;
        if (selected < 0) {
            selected = 0;
        } else {
            const columns = activeGrid.columns;
            const offset = key === Qt.Key_Up ? -columns : key === Qt.Key_Down ? columns
                : key === Qt.Key_Left ? -1 : 1;
            selected = Math.min(items.length - 1, Math.max(0, selected + offset));
        }
        activeGrid.positionViewAtIndex(selected, GridView.Contain);
    }

    function activate(): void {
        if (!opened || submitted || !target) return;
        submitted = true;
        confirmPress.start();
    }

    function cancel(): void {
        if (!opened || submitted) return;
        submitted = true;
        cancelPress.start();
    }

    function cacheThumbnail(id: real, source: string, grab: var): void {
        if (id === requestId)
            thumbnails = Object.assign({}, thumbnails, { [source]: grab });
    }

    onRequestIdChanged: {
        confirmPress.stop();
        cancelPress.stop();
        if (opened) Qt.callLater(prepare);
    }
    Component.onCompleted: if (opened) Qt.callLater(prepare)
    onOpenedChanged: if (opened) Qt.callLater(prepare)
    onTabChanged: selected = -1

    Keys.priority: Keys.BeforeItem
    Keys.onPressed: event => {
        if (submitted) { event.accepted = true; return; }
        switch (event.key) {
        case Qt.Key_Left: case Qt.Key_Right: case Qt.Key_Up: case Qt.Key_Down:
            navigate(event.key);
            break;
        case Qt.Key_Tab: case Qt.Key_Backtab: tab = 1 - tab; break;
        case Qt.Key_1: tab = 0; break;
        case Qt.Key_2: tab = 1; break;
        case Qt.Key_Space: if (!event.isAutoRepeat) remember = !remember; break;
        case Qt.Key_Return: case Qt.Key_Enter: if (!event.isAutoRepeat) activate(); break;
        case Qt.Key_Escape: cancel(); break;
        default: return;
        }
        event.accepted = true;
    }

    Timer {
        id: confirmPress
        interval: root.reducedMotion ? 0 : Motion.pickerPressDuration / Motion.timeScale
        onTriggered: if (root.opened && root.target) root.choice(root.requestId, root.target, root.remember)
    }
    Timer {
        id: cancelPress
        interval: confirmPress.interval
        onTriggered: if (root.opened) root.cancelled(root.requestId)
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.pickerInset
        spacing: Tokens.pickerGap

        Rectangle {
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: Tokens.pickerTabsWidth
            Layout.preferredHeight: Tokens.pickerControlHeight
            color: Theme.surface
            radius: height / 2
            Rectangle {
                x: root.tab * width
                width: parent.width / 2
                height: parent.height
                radius: height / 2
                color: Theme.surfaceHighest
                Behavior on x { enabled: !root.reducedMotion; PickerSpring {} }
            }
            Row {
                anchors.fill: parent
                Repeater {
                    model: ["Windows", "Display"]
                    delegate: C.AbstractButton {
                        required property int index
                        required property string modelData
                        width: parent.width / 2
                        height: parent.height
                        text: modelData
                        checkable: true
                        checked: root.tab === index
                        focusPolicy: Qt.NoFocus
                        onClicked: root.tab = index
                        contentItem: C.Label {
                            text: parent.text
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            font.family: Tokens.pickerFont
                            font.pixelSize: Tokens.fontBody
                            color: parent.checked ? Theme.fg : Theme.fgDim
                        }
                    }
                }
            }
        }

        Item {
            id: viewport
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            PickerGrid { id: windowGrid; page: 0; model: root.windows; empty: "No windows are available to share." }
            PickerGrid { id: displayGrid; page: 1; model: root.displays; empty: "No displays are available to share." }

            Rectangle {
                visible: root.selected >= 0
                x: (Math.max(0, root.selected) % root.activeGrid.columns) * root.activeGrid.cellWidth
                y: Math.floor(Math.max(0, root.selected) / root.activeGrid.columns) * root.activeGrid.cellHeight - root.activeGrid.contentY
                width: root.activeGrid.cellWidth - Tokens.pickerGap
                height: root.activeGrid.cellHeight - Tokens.pickerGap
                color: "transparent"
                border.width: Tokens.pickerOutline
                border.color: Theme.accent
                radius: Tokens.radiusMedium
                Behavior on x { enabled: visible && !root.reducedMotion; PickerSpring {} }
                Behavior on y { enabled: visible && !root.reducedMotion && !root.activeGrid.moving; PickerSpring {} }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.pickerGap
            C.Label {
                text: "Remember this choice"
                color: Theme.fg
                font.family: Tokens.pickerFont
                font.pixelSize: Tokens.fontBody
            }
            SettingsToggle {
                label: "Remember this choice"
                checked: root.remember
                onToggled: root.remember = checked
                focusPolicy: Qt.NoFocus
            }
            Item { Layout.fillWidth: true }
            FooterButton {
                text: "Cancel"
                pressedFeedback: cancelPress.running
                onClicked: root.cancel()
            }
            FooterButton {
                text: "Share"
                primary: true
                enabled: !!root.target && !root.submitted && root.opened
                pressedFeedback: confirmPress.running
                onClicked: root.activate()
            }
        }
    }

    component PickerGrid: GridView {
        id: grid
        required property int page
        required property string empty
        readonly property int columns: page === 0 ? 2 : 1
        readonly property bool currentPage: root.tab === page
        anchors.fill: parent
        clip: true
        interactive: currentPage
        enabled: currentPage && root.opened && !root.submitted
        visible: true
        opacity: currentPage ? 1 : 0
        transform: Translate {
            x: root.reducedMotion ? 0 : (grid.page === 0 ? -1 : 1) * (1 - grid.opacity) * Motion.pickerTabOffset
        }
        Behavior on opacity {
            NumberAnimation {
                duration: (root.reducedMotion ? Motion.pickerReducedDuration : Motion.pickerTabDuration) / Motion.timeScale
                easing.type: Easing.OutCubic
            }
        }
        cellWidth: Math.floor((width - Tokens.pickerScrollbarGutter) / columns)
        cellHeight: Tokens.pickerCardHeight
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: C.ScrollBar {
            width: Tokens.pickerScrollbarGutter
            policy: grid.currentPage && grid.contentHeight > grid.height
                ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff
            contentItem: Rectangle {
                implicitWidth: Tokens.pickerOutline * 2
                radius: width / 2
                color: Theme.fgDim
            }
        }
        C.Label {
            anchors.centerIn: parent
            visible: grid.count === 0
            text: grid.empty
            font.family: Tokens.pickerFont
            font.pixelSize: Tokens.fontBody
            color: Theme.fgDim
        }
        delegate: ShareSourceCard {
            required property int index
            required property var modelData
            width: grid.cellWidth - Tokens.pickerGap
            height: grid.cellHeight - Tokens.pickerGap
            source: modelData
            preview: root.snapshot?.preview ?? true
            requestId: root.requestId
            selected: grid.currentPage && root.selected === index
            reducedMotion: root.reducedMotion
            showThumbnail: root.showThumbnails
            captureEnabled: root.opened && (grid.currentPage || grid.page === 1)
            cachedFrame: root.thumbnails[modelData.target]
            onFrameReady: (id, target, grab) => root.cacheThumbnail(id, target, grab)
            onPicked: {
                root.selected = index;
                root.forceActiveFocus();
            }
            onShared: {
                root.selected = index;
                root.activate();
            }
        }
    }

    component PickerSpring: SpringAnimation {
        spring: Motion.launcherHighlightSpring * Motion.timeScale * Motion.timeScale
        damping: Motion.launcherHighlightDamping * Motion.timeScale
        mass: Motion.mass
        epsilon: Motion.epsilon
    }

    component FooterButton: C.AbstractButton {
        property bool primary: false
        property bool pressedFeedback: false
        implicitWidth: Tokens.pickerButtonWidth
        implicitHeight: Tokens.pickerControlHeight
        focusPolicy: Qt.NoFocus
        scale: !root.reducedMotion && (down || pressedFeedback) ? Motion.pickerPressScale : 1
        Behavior on scale {
            NumberAnimation { duration: confirmPress.interval; easing.type: Easing.OutCubic }
        }
        background: Rectangle {
            color: !parent.enabled ? Theme.surface : parent.primary ? Theme.accent
                : parent.hovered ? Theme.surfaceHighest : Theme.surfaceRaised
            radius: Tokens.radiusMedium
        }
        contentItem: C.Label {
            text: parent.text
            color: !parent.enabled ? Theme.fgFaint : parent.primary ? Theme.bg : Theme.fg
            font.family: Tokens.pickerFont
            font.pixelSize: Tokens.fontBody
            font.weight: Font.DemiBold
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
}
