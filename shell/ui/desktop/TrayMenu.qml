import QtQuick
import QtQuick.Controls.Basic as C
import Quickshell
import Quickshell.Services.SystemTray
import "../../core"
import ".."

IslandPane {
    id: root
    objectName: "trayContext"
    property SystemTrayItem trayItem: null
    property Item returnFocus: null
    property bool showing: false
    readonly property string appTitle: trayItem?.title || trayItem?.tooltipTitle || trayItem?.id || "Tray app"
    readonly property real actionsHeight: loadedItem?.actionsHeight ?? 0
    signal actionInvoked()

    selected: showing && trayItem !== null
    fadeOnly: true
    enterDelay: 0
    enterDuration: Math.round(Motion.incomingDuration / Motion.timeScale)
    exitDuration: Math.round(Motion.outgoingDuration / Motion.timeScale)

    function showFor(app: SystemTrayItem, origin: Item): void {
        if (!app) return;
        trayItem = app;
        returnFocus = origin;
        showing = true;
        Qt.callLater(() => { if (selected) loadedItem?.focusActions(); });
    }

    function back(): bool {
        if (!selected) return false;
        if (loadedItem?.backLevel()) return true;
        restoreFocus();
        return true;
    }

    function restoreFocus(): void {
        showing = false;
        const origin = returnFocus;
        Qt.callLater(() => { if (!selected && origin?.enabled) origin.forceActiveFocus(); });
    }

    onTrayItemChanged: if (!trayItem && showing) restoreFocus()
    onLoadedChanged: if (!loaded && !showing) {
        trayItem = null;
        returnFocus = null;
    }

    sourceComponent: FocusScope {
        id: menu
        readonly property real actionsHeight: levels.currentItem?.actionsHeight ?? 0
        function reset(): void {
            levels.clear(C.StackView.Immediate);
            levels.pushItem(actionPage, { handle: root.trayItem?.menu ?? null }, C.StackView.Immediate);
        }
        function backLevel(): bool {
            if (levels.depth < 2) return false;
            if (!levels.busy) levels.popCurrentItem();
            return true;
        }
        function focusActions(): void {
            levels.currentItem?.focusActions();
        }

        Component.onCompleted: reset()
        Connections {
            target: root
            function onTrayItemChanged(): void { if (root.trayItem) menu.reset(); }
        }

        Item {
            id: header
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: Tokens.trayAction

            TrayButton {
                id: backButton
                objectName: "trayMenuBack"
                anchors.left: parent.left
                width: parent.height
                height: width
                leftPadding: 0
                rightPadding: 0
                text: "‹"
                reducedMotion: root.reducedMotion
                Accessible.name: levels.depth > 1 ? "Back to previous menu" : "Back to tray apps"
                onClicked: root.back()
            }
            Text {
                anchors.left: backButton.right
                anchors.leftMargin: Tokens.controlGap
                anchors.right: appIcon.left
                anchors.rightMargin: Tokens.controlGap
                anchors.verticalCenter: parent.verticalCenter
                text: levels.currentItem?.heading || root.appTitle
                textFormat: Text.PlainText
                color: Theme.fg
                font.family: Tokens.fontDisplay
                font.pixelSize: Tokens.controlTimeFont
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Image {
                id: appIcon
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.trayIconTile
                height: width
                fillMode: Image.PreserveAspectFit
                source: root.trayItem?.icon || ""
                sourceSize: Qt.size(width, height)
            }
        }

        C.StackView {
            id: levels
            objectName: "trayMenuLevels"
            anchors.top: header.bottom
            anchors.topMargin: Tokens.controlGap
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            clip: true

            onBusyChanged: if (!busy && root.selected) menu.focusActions()

            pushEnter: LevelTransition { startX: Tokens.mixerPageTravel }
            pushExit: LevelTransition { entering: false; endX: -Tokens.mixerPageTravel }
            popEnter: LevelTransition { startX: -Tokens.mixerPageTravel }
            popExit: LevelTransition { entering: false; endX: Tokens.mixerPageTravel }
        }

        Component {
            id: actionPage
            FocusScope {
                id: page
                required property QsMenuHandle handle
                property string heading: ""
                property bool topLevel: !heading
                readonly property real actionsHeight: actions.count > 0 ? actions.contentHeight : emptyState.implicitHeight

                function focusActions(): void {
                    if (actions.count) actions.forceActiveFocus();
                    else if (openApp.visible) openApp.forceActiveFocus();
                    else backButton.forceActiveFocus();
                }

                QsMenuOpener { id: opener; menu: page.handle }
                ListView {
                    id: actions
                    objectName: "trayMenuActions"
                    anchors.fill: parent
                    visible: count > 0
                    model: opener.children
                    spacing: Tokens.spacing / 2
                    clip: true
                    keyNavigationEnabled: true
                    boundsBehavior: Flickable.StopAtBounds
                    C.ScrollBar.vertical: C.ScrollBar { policy: C.ScrollBar.AsNeeded }

                    Keys.onPressed: event => {
                        if (!currentItem || event.isAutoRepeat) return;
                        if (event.key === Qt.Key_Right && currentItem.modelData?.hasChildren
                            || [Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space].includes(event.key)) {
                            currentItem.activate();
                            event.accepted = true;
                        }
                    }
                    Keys.onLeftPressed: event => { event.accepted = menu.backLevel(); }

                    delegate: Item {
                        id: row
                        required property int index
                        required property QsMenuEntry modelData
                        readonly property bool separator: modelData?.isSeparator ?? false
                        readonly property bool operable: !separator && (modelData?.enabled ?? false)
                        readonly property string title: (modelData?.text || "").replace(/<\/?u>/g, "")
                        readonly property bool hasCheck: !separator && (modelData?.buttonType ?? QsMenuButtonType.None) !== QsMenuButtonType.None
                        readonly property bool checked: hasCheck && modelData?.checkState === Qt.Checked
                        readonly property bool mixed: hasCheck && modelData?.checkState === Qt.PartiallyChecked

                        width: actions.width - Tokens.grid
                        height: separator ? Tokens.spacing : Tokens.trayAction

                        function activate(): void {
                            if (!operable || levels.busy) return;
                            if (modelData.hasChildren) {
                                levels.pushItem(actionPage, { handle: modelData, heading: title || root.appTitle });
                            } else {
                                modelData.triggered();
                                root.showing = false;
                                root.actionInvoked();
                            }
                        }

                        Rectangle {
                            x: Tokens.controlGap
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - x * 2
                            height: Tokens.hairline
                            color: Theme.border
                            visible: row.separator
                        }
                        TrayButton {
                            objectName: "trayMenuAction"
                            anchors.fill: parent
                            visible: !row.separator
                            enabled: row.operable && !levels.busy
                            highlighted: actions.activeFocus && actions.currentIndex === row.index
                            reducedMotion: root.reducedMotion
                            text: row.title
                            Accessible.role: Accessible.MenuItem
                            Accessible.name: text
                            Accessible.checkable: row.hasCheck
                            Accessible.checked: row.checked
                            onClicked: row.activate()

                            contentItem: Item {
                                Rectangle {
                                    id: check
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: visible ? Tokens.iconSize : 0
                                    height: width
                                    visible: row.hasCheck
                                    radius: row.modelData?.buttonType === QsMenuButtonType.RadioButton ? width / 2 : Tokens.radiusSmall
                                    color: row.checked || row.mixed ? Theme.accent : "transparent"
                                    border.width: Tokens.hairline
                                    border.color: Theme.accent
                                    Text {
                                        anchors.centerIn: parent
                                        text: row.mixed ? "−" : row.checked ? "✓" : ""
                                        font.family: Tokens.fontFamily
                                        font.pixelSize: Tokens.fontCaption
                                        font.weight: Font.Bold
                                        color: Theme.widgetInk(Theme.accent)
                                    }
                                }
                                Image {
                                    id: entryIcon
                                    anchors.left: check.right
                                    anchors.leftMargin: check.visible && visible ? Tokens.grid : 0
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: visible ? Tokens.iconSize : 0
                                    height: width
                                    source: row.separator ? "" : row.modelData?.icon || ""
                                    visible: source.toString().length > 0
                                    fillMode: Image.PreserveAspectFit
                                    sourceSize: Qt.size(width, height)
                                }
                                Text {
                                    anchors.left: entryIcon.right
                                    anchors.leftMargin: check.visible || entryIcon.visible ? Tokens.controlGap : 0
                                    anchors.right: arrow.left
                                    anchors.rightMargin: arrow.visible ? Tokens.grid : 0
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: row.title
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    color: Theme.fg
                                    font.family: Tokens.fontFamily
                                    font.pixelSize: Tokens.controlLabelFont
                                }
                                Text {
                                    id: arrow
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: visible ? Tokens.grid * 2 : 0
                                    visible: !row.separator && (row.modelData?.hasChildren ?? false)
                                    text: "›"
                                    color: Theme.fgDim
                                    font.family: Tokens.fontFamily
                                    font.pixelSize: Tokens.controlTimeFont
                                }
                            }
                        }
                    }
                }

                Column {
                    id: emptyState
                    anchors.centerIn: parent
                    width: parent.width
                    spacing: Tokens.controlGap
                    visible: actions.count === 0

                    Text {
                        width: parent.width
                        text: page.handle ? "No actions available" : "This app has no tray menu"
                        textFormat: Text.PlainText
                        color: Theme.fgDim
                        font.family: Tokens.fontFamily
                        font.pixelSize: Tokens.controlLabelFont
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                    }
                    TrayButton {
                        id: openApp
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: page.topLevel && !page.handle && !(root.trayItem?.onlyMenu ?? true)
                        text: "Open app"
                        reducedMotion: root.reducedMotion
                        onClicked: {
                            root.trayItem?.activate();
                            root.showing = false;
                            root.actionInvoked();
                        }
                    }
                }
            }
        }
    }

    component LevelTransition: Transition {
        id: change
        property bool entering: true
        property real startX: 0
        property real endX: 0
        readonly property int duration: Math.round((entering ? Motion.incomingDuration : Motion.outgoingDuration) / Motion.timeScale)
        NumberAnimation {
            property: "x"
            from: root.reducedMotion ? 0 : change.startX
            to: root.reducedMotion ? 0 : change.endX
            duration: change.duration
            easing.type: Motion.incomingEasing
        }
        NumberAnimation {
            property: "opacity"
            from: change.entering ? 0 : 1
            to: change.entering ? 1 : 0
            duration: change.duration
            easing.type: Motion.incomingEasing
        }
    }
}
