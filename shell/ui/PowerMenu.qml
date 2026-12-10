import QtQuick
import QtQuick.Templates as T
import "../core"

FocusScope {
    id: root
    objectName: "powerMenu"
    required property var snapshot
    property bool reducedMotion: Motion.reducedMotion
    readonly property string prompt: snapshot.prompt ?? ""
    readonly property bool busy: snapshot.busy === true
    property string displayedAction: ""
    readonly property string confirmationLabel: displayedAction === "lock" ? "Lock" : displayedAction === "logout" ? "Log out"
        : displayedAction === "reboot" ? "Reboot" : "Shut down"
    property real tilesProgress: prompt ? 0 : 1
    property real titleProgress: prompt ? 1 : 0
    property real buttonsProgress: prompt ? 1 : 0
    Behavior on tilesProgress {
        NumberAnimation { duration: root.reducedMotion ? 0 : Motion.powerTilesDuration; easing.type: Motion.incomingEasing }
    }
    Behavior on titleProgress {
        NumberAnimation {
            duration: root.reducedMotion ? 0 : root.prompt ? Motion.powerPromptTitleDuration : Motion.powerPromptExitDuration
            easing.type: Motion.incomingEasing
        }
    }
    Behavior on buttonsProgress {
        NumberAnimation {
            duration: root.reducedMotion ? 0 : root.prompt ? Motion.powerPromptButtonsDuration : Motion.powerPromptExitDuration
            easing.type: Motion.incomingEasing
        }
    }
    property Item lastTile: lockButton
    property point lastPointerPosition: Qt.point(-1, -1)

    signal actionRequested(string action)
    signal confirmationRequested(string action)
    signal cancelRequested()

    function focusCurrent(): void {
        if (!enabled || busy) return;
        (prompt ? cancelButton : lastTile).forceActiveFocus(Qt.ShortcutFocusReason);
    }

    Component.onCompleted: {
        if (prompt) displayedAction = prompt;
        focusCurrent();
    }
    onPromptChanged: {
        if (prompt) displayedAction = prompt;
        Qt.callLater(focusCurrent);
    }
    onEnabledChanged: { if (enabled) Qt.callLater(focusCurrent); }
    onBusyChanged: { if (!busy) Qt.callLater(focusCurrent); }

    Row {
        id: actions
        x: Tokens.powerInset
        y: Tokens.powerInset
        width: parent.width - x * 2
        height: Tokens.powerTileHeight
        spacing: Tokens.powerGap
        objectName: "powerActions"
        opacity: root.tilesProgress
        scale: Motion.powerTilesExitScale + (1 - Motion.powerTilesExitScale) * opacity
        visible: !root.prompt || opacity > 0
        enabled: !root.prompt && !root.busy
        Accessible.ignored: !enabled
        Tile {
            id: lockButton
            text: "Lock"
            asset: "powermenu/lock.svg"
            activeFill: Theme.powerLockHighlight
            KeyNavigation.right: logoutButton
            onClicked: root.actionRequested("lock")
        }
        Tile {
            id: logoutButton
            text: "Log out"
            asset: "powermenu/logout.svg"
            activeFill: Theme.powerLogoutHighlight
            KeyNavigation.right: rebootButton
            onClicked: root.actionRequested("logout")
        }
        Tile {
            id: rebootButton
            text: "Reboot"
            asset: "powermenu/reboot.svg"
            activeFill: Theme.powerRebootHighlight
            KeyNavigation.right: shutdownButton
            onClicked: root.actionRequested("reboot")
        }
        Tile {
            id: shutdownButton
            text: "Shut down"
            asset: "powermenu/shutdown.svg"
            activeFill: Theme.powerShutdownHighlight
            KeyNavigation.right: lockButton
            onClicked: root.actionRequested("shutdown")
        }
    }

    Item {
        x: Tokens.powerInset
        y: Tokens.powerInset
        width: parent.width - x * 2
        height: Tokens.powerTileHeight
        visible: !!root.prompt || root.titleProgress > 0 || root.buttonsProgress > 0
        enabled: !!root.prompt && !root.busy
        Accessible.ignored: !enabled

        Column {
            width: parent.width
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.powerGap
            Text {
                objectName: "powerPromptTitle"
                width: parent.width
                opacity: root.titleProgress
                transform: Translate { y: Motion.powerPromptTitleOffset * (1 - root.titleProgress) }
                text: root.busy ? "Working…" : root.confirmationLabel + "?"
                horizontalAlignment: Text.AlignHCenter
                color: Theme.fg
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.fontClock
                font.weight: Font.DemiBold
            }
            Row {
                objectName: "powerPromptButtons"
                anchors.horizontalCenter: parent.horizontalCenter
                opacity: root.buttonsProgress * root.buttonsProgress
                transform: Translate { y: Motion.powerPromptButtonsOffset * (1 - root.buttonsProgress) }
                spacing: Tokens.powerGap
                PowerButton {
                    id: cancelButton
                    objectName: "powerCancel"
                    width: Tokens.powerConfirmWidth
                    height: Tokens.powerConfirmHeight
                    text: "Cancel"
                    KeyNavigation.right: confirmButton
                    onClicked: root.cancelRequested()
                }
                PowerButton {
                    id: confirmButton
                    objectName: "powerConfirm"
                    // An accidental second click on a tile cannot activate a moving confirm button.
                    enabled: root.buttonsProgress === 1
                    width: Tokens.powerConfirmWidth
                    height: Tokens.powerConfirmHeight
                    text: root.confirmationLabel
                    onClicked: root.confirmationRequested(root.prompt)
                }
            }
        }
    }

    Text {
        x: Tokens.powerInset
        y: Tokens.powerBaseHeight - Tokens.powerInset
        width: parent.width - x * 2
        height: Tokens.powerStatusHeight
        visible: text.length > 0
        text: root.snapshot.error || ""
        textFormat: Text.PlainText
        elide: Text.ElideRight
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        color: Theme.fg
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.fontBody
        Accessible.role: Accessible.StaticText
        onTextChanged: { if (text) Accessible.announce(text, Accessible.Polite); }
    }

    component Tile: PowerButton {
        id: tile
        width: (actions.width - Tokens.powerGap * 3) / 4
        height: actions.height
        KeyNavigation.priority: KeyNavigation.BeforeItem
        onActiveFocusChanged: { if (activeFocus) root.lastTile = tile; }
        HoverHandler {
            enabled: tile.enabled
            cursorShape: Qt.PointingHandCursor
            function selectTile(): void {
                if (!hovered) return;
                const position = point.scenePosition;
                // Qt can refresh hover after a focus change even with the pointer at rest.
                if (position.x === root.lastPointerPosition.x && position.y === root.lastPointerPosition.y) return;
                root.lastPointerPosition = position;
                if (!tile.activeFocus)
                    tile.forceActiveFocus(Qt.MouseFocusReason);
            }
            onHoveredChanged: selectTile()
            onPointChanged: selectTile()
        }
    }

    component PowerButton: T.AbstractButton {
        id: button
        property string asset: ""
        property color activeFill: "transparent"
        readonly property bool highlightedAction: activeFocus && asset.length > 0
        readonly property bool focusedConfirmation: visualFocus && asset.length === 0
        Accessible.name: text
        focusPolicy: Qt.StrongFocus
        hoverEnabled: true
        Keys.onReturnPressed: event => {
            if (!event.isAutoRepeat) button.click();
            event.accepted = true;
        }
        Keys.onEnterPressed: event => {
            if (!event.isAutoRepeat) button.click();
            event.accepted = true;
        }
        background: Rectangle {
            radius: Tokens.radiusMedium
            color: button.asset.length > 0 ? (button.highlightedAction ? button.activeFill : Theme.surface)
                : button.focusedConfirmation ? Theme.fg
                : button.visualFocus || button.pressed ? Theme.surfaceHighest
                : button.hovered ? Theme.surfaceRaised : Theme.surface
            Behavior on color {
                enabled: button.asset.length > 0 && !root.reducedMotion
                ColorAnimation { duration: Motion.powerNavigationDuration; easing.type: Motion.incomingEasing }
            }
        }
        contentItem: Item {
            scale: root.reducedMotion ? 1 : button.pressed ? Motion.controlPressScale
                : button.highlightedAction ? Motion.powerSelectionScale : 1
            Behavior on scale {
                enabled: !root.reducedMotion
                NumberAnimation { duration: Motion.powerNavigationDuration; easing.type: Motion.incomingEasing }
            }
            Column {
                width: parent.width
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.powerGap
                Loader {
                    active: button.asset.length > 0
                    visible: active
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Tokens.powerIconSize
                    height: width
                    sourceComponent: AssetIcon {
                        asset: button.asset
                        tint: Theme.fg
                    }
                }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: button.text
                    font.family: Tokens.fontFamily
                    font.pixelSize: Tokens.fontBody
                    font.weight: Font.Medium
                    color: button.focusedConfirmation ? Theme.bg : button.enabled ? Theme.fg : Theme.fgDim
                    elide: Text.ElideRight
                }
            }
        }
    }
}
