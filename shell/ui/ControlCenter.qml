import QtQuick
import QtQuick.Templates as T
import "../core"

FocusScope {
    id: root
    objectName: "controlCenter"
    required property var snapshot
    required property string timeText
    required property string batteryDetail
    required property string batteryText
    required property int batteryPercent
    required property bool batteryAvailable
    required property bool charging
    required property bool batteryPluggedIn
    required property int batteryHealth
    required property int batteryCycles
    required property string batteryEstimate
    readonly property real notificationsHeight: Math.max(0, height - Tokens.controlFixedHeight
        - (snapshot.error ? Tokens.controlStatusSpace : 0))
    property bool opened: true
    property bool reducedMotion: Motion.reducedMotion
    property string radioKind: ""
    property bool radioOpen: false
    property bool mixerOpen: false
    property bool historyOpen: false
    readonly property bool detailOpen: radioOpen || mixerOpen || batteryOpen || historyOpen
    property bool batteryOpen: false
    readonly property int preferredPageHeight: batteryOpen ? Math.min(Tokens.controlPageHeight, Tokens.batteryPowerPageHeight)
        : Tokens.controlPageHeight
    property real batteryProgress: batteryOpen ? 1 : 0
    property real mixerProgress: mixerOpen ? 1 : 0
    property real radioVisibility: radioOpen ? 0 : 1
    signal settingRequested(string key, var value)
    signal radioRequested(var args)
    signal notificationDismissRequested(real notificationId)
    signal powerMenuRequested()
    readonly property var alerts: snapshot.notifications?.slice(0, Tokens.controlPreviewRows) ?? []
    readonly property bool busy: snapshot.busy === true
    readonly property bool wired: snapshot.network_transport === "ethernet"
    property bool notificationRowsReady: false
    onOpenedChanged: if (opened) {
        radioOpen = false;
        mixerOpen = false;
        batteryOpen = false;
        historyOpen = false;
    }
    Behavior on mixerProgress {
        NumberAnimation {
            duration: Math.round((root.reducedMotion ? Motion.controlFeedbackDuration
                : root.mixerOpen ? Motion.mixerEnterDuration : Motion.mixerExitDuration) / Motion.timeScale)
            easing.type: root.mixerOpen ? Motion.incomingEasing : Motion.outgoingEasing
        }
    }
    Behavior on batteryProgress {
        NumberAnimation {
            duration: Math.round((root.reducedMotion ? Motion.controlFeedbackDuration
                : root.batteryOpen ? Motion.mixerEnterDuration : Motion.mixerExitDuration) / Motion.timeScale)
            easing.type: root.batteryOpen ? Motion.incomingEasing : Motion.outgoingEasing
        }
    }
    Behavior on radioVisibility {
        enabled: !root.reducedMotion
        NumberAnimation { duration: Motion.controlFeedbackDuration; easing.type: Motion.incomingEasing }
    }
    onAlertsChanged: if (notificationRowsReady) synchronizeNotifications()
    Component.onCompleted: {
        synchronizeNotifications();
        notificationRowsReady = true;
    }

    function synchronizeNotifications(): void {
        for (let i = notificationRows.count - 1; i >= 0; --i) {
            const id = notificationRows.get(i).notificationId;
            if (!alerts.some(alert => alert.id === id)) notificationRows.remove(i);
        }
        for (let i = 0; i < alerts.length; ++i) {
            const alert = alerts[i];
            let existing = i;
            while (existing < notificationRows.count && notificationRows.get(existing).notificationId !== alert.id) ++existing;
            const row = { notificationId: alert.id, appName: alert.app ?? "", summary: alert.summary, body: alert.body ?? "" };
            if (existing === notificationRows.count) {
                notificationRows.insert(i, row);
            } else {
                if (existing !== i) notificationRows.move(existing, i, 1);
                notificationRows.set(i, row);
            }
        }
    }

    function stateText(value: var): string {
        return value === true ? "On" : value === false ? "Off" : busy ? "Reading…" : "Unavailable";
    }

    function openRadio(kind: string): void {
        if (busy) return;
        radioKind = kind;
        radioOpen = true;
        radioRequested([kind]);
    }

    function closeRadio(): void {
        if (!radioOpen) return;
        const focusTile = radioKind === "wifi" ? networkTile : bluetoothTile;
        radioOpen = false;
        radioRequested(["close"]);
        focusTile.forceActiveFocus();
    }

    function back(): void {
        if (historyOpen) {
            if (!historyPane.loadedItem?.cancelPrompt()) closeHistory();
        }
        else if (batteryOpen) closeBattery();
        else if (mixerOpen) closeMixer();
        else if (!radioPane.loadedItem?.cancelPrompt()) closeRadio();
    }

    function closeDetail(): void {
        if (historyOpen) closeHistory();
        else if (batteryOpen) closeBattery();
        else if (mixerOpen) closeMixer();
        else closeRadio();
    }

    function closeHistory(): void {
        historyOpen = false;
        historyButton.forceActiveFocus();
    }

    function openBattery(): void {
        batteryOpen = true;
        Qt.callLater(() => { if (batteryOpen) batteryPane.item?.focusBack(); });
    }

    function closeBattery(): void {
        batteryOpen = false;
        batteryButton.forceActiveFocus();
    }

    function closeMixer(): void {
        mixerOpen = false;
        soundLevel.focusSlider();
    }

    Column {
        objectName: "controlMainPage"
        enabled: !root.detailOpen
        visible: !root.detailOpen || opacity > 0
        opacity: root.radioVisibility * (1 - root.mixerProgress) * (1 - root.batteryProgress) * (1 - historyPane.opacity)
        transform: Translate {
            x: root.reducedMotion ? 0 : -Tokens.mixerPageTravel * Math.max(root.mixerProgress, root.batteryProgress) / 2
        }
        x: Tokens.controlInset
        y: Tokens.controlInset
        width: parent.width - x * 2
        spacing: Tokens.controlGap
        Item {
            width: parent.width
            height: Tokens.controlHeaderHeight
            Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: root.timeText
                color: Theme.fg
                font.family: Tokens.fontDisplay
                font.pixelSize: Tokens.controlTimeFont
                font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
            }
            Text {
                anchors.centerIn: parent
                visible: root.busy
                text: "Updating…"
                color: Theme.fgDim
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.fontCaption
            }
            T.AbstractButton {
                id: batteryButton
                objectName: "controlBatteryButton"
                hoverEnabled: true
                focusPolicy: Qt.StrongFocus
                rightPadding: Tokens.grid
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.grid * 20
                height: Tokens.controlHeaderHeight
                text: "Battery"
                Accessible.name: "Battery and power"
                Accessible.description: root.batteryText + ", " + root.batteryDetail
                onClicked: root.openBattery()
                background: Rectangle {
                    radius: Tokens.radiusSmall
                    color: batteryButton.pressed || batteryButton.visualFocus ? Theme.surfaceHighest
                        : batteryButton.hovered ? Theme.surfaceRaised : "transparent"
                }
                contentItem: Item {
                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Tokens.controlGap
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.batteryText
                            color: Theme.fgDim
                            font.family: Tokens.fontFamily
                            font.pixelSize: Tokens.fontBody
                            font.features: { "tnum": 1 }
                        }
                        BatteryIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Tokens.batteryWidth
                            height: Tokens.batteryHeight
                            available: root.batteryAvailable
                            percent: root.batteryPercent
                            charging: root.charging
                            pluggedIn: root.batteryPluggedIn
                        }
                    }
                }
            }
        }
        Row {
            width: parent.width
            spacing: Tokens.controlGap
            Tile {
                id: networkTile
                objectName: "controlNetworkTile"
                label: root.wired ? "Ethernet" : "Wi-Fi"
                detail: root.wired ? "Connected" : root.snapshot.network
                    || (root.snapshot.network_transport === "wifi" ? "Connected" : root.stateText(root.snapshot.wifi))
                asset: root.wired ? "control/ethernet.svg" : "control/wifi.svg"
                active: root.wired || root.snapshot.wifi === true || root.snapshot.network_transport === "wifi"
                interactive: !root.wired && typeof root.snapshot.wifi === "boolean"
                advanced: true
                onClicked: { if (interactive && !root.busy) root.settingRequested("wifi", !active); }
                onAdvancedRequested: root.openRadio("wifi")
            }
            Tile {
                label: "Focus"
                detail: root.stateText(root.snapshot.focus)
                asset: "control/dnd.svg"
                active: root.snapshot.focus === true
                enabled: typeof root.snapshot.focus === "boolean"
                onClicked: { if (!root.busy) root.settingRequested("focus", !active); }
            }
        }
        Row {
            width: parent.width
            spacing: Tokens.controlGap
            Tile {
                id: bluetoothTile
                objectName: "controlBluetoothTile"
                label: "Bluetooth"
                detail: root.stateText(root.snapshot.bluetooth)
                asset: "control/bluetooth.svg"
                active: root.snapshot.bluetooth === true
                interactive: typeof root.snapshot.bluetooth === "boolean"
                advanced: true
                onClicked: { if (interactive && !root.busy) root.settingRequested("bluetooth", !active); }
                onAdvancedRequested: root.openRadio("bluetooth")
            }
            Tile {
                objectName: "controlGameModeTile"
                label: "GameMode"
                detail: root.stateText(root.snapshot.gamemode)
                asset: "control/gamemode.svg"
                active: root.snapshot.gamemode === true
                interactive: typeof root.snapshot.gamemode === "boolean"
                onClicked: { if (interactive && !root.busy) root.settingRequested("gamemode", !active); }
            }
        }
        Rectangle {
            width: parent.width
            height: Tokens.controlLevelHeight * 2
            radius: Tokens.radiusMedium
            color: Theme.surface
            ControlLevel {
                width: parent.width
                height: Tokens.controlLevelHeight
                label: "Display"
                asset: "control/brightness.svg"
                minimum: 1
                level: root.snapshot.brightness ?? minimum
                available: typeof root.snapshot.brightness === "number"
                reducedMotion: root.reducedMotion
                busy: root.busy
                onCommitted: value => root.settingRequested("brightness", value)
            }
            Rectangle {
                x: Tokens.controlGap
                y: Tokens.controlLevelHeight
                width: parent.width - x * 2
                height: Tokens.hairline
                color: Theme.border
            }
            ControlLevel {
                id: soundLevel
                objectName: "controlSoundLevel"
                width: parent.width
                height: Tokens.controlLevelHeight
                y: height
                label: root.snapshot.muted ? "Sound · Muted" : "Sound"
                asset: "control/volume.svg"
                iconActionLabel: root.snapshot.muted ? "Unmute sound" : "Mute sound"
                advancedActionLabel: "Open audio mixer with Menu or Shift+F10"
                level: root.snapshot.volume ?? 0
                available: typeof root.snapshot.volume === "number"
                reducedMotion: root.reducedMotion
                busy: root.busy
                onCommitted: value => root.settingRequested("volume", value)
                onAdvancedRequested: root.mixerOpen = true
                onIconActivated: {
                    if (!root.busy) root.settingRequested("muted", !root.snapshot.muted);
                }
            }
        }
        Rectangle {
            objectName: "controlNotifications"
            width: parent.width
            height: root.notificationsHeight
            radius: Tokens.radiusMedium
            color: Theme.surface
            Text {
                x: Tokens.controlGap
                y: (Tokens.controlNotificationTop - height) / 2
                text: "Notifications"
                color: Theme.fg
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.controlLabelFont
                font.weight: Font.DemiBold
            }
            T.AbstractButton {
                id: historyButton
                objectName: "controlNotificationHistoryButton"
                anchors.right: parent.right
                anchors.rightMargin: Tokens.controlGap
                y: (Tokens.controlNotificationTop - height) / 2
                height: Tokens.controlIconButton
                implicitWidth: implicitContentWidth + Tokens.controlGap * 2
                text: "History"
                hoverEnabled: true
                focusPolicy: Qt.StrongFocus
                Accessible.name: "Notification history"
                onClicked: {
                    root.historyOpen = true;
                    Qt.callLater(() => { if (root.historyOpen) historyPane.loadedItem?.focusBack(); });
                }
                background: Rectangle {
                    radius: height / 2
                    color: historyButton.pressed || historyButton.visualFocus ? Theme.surfaceHighest
                        : historyButton.hovered ? Theme.surfaceRaised : "transparent"
                }
                contentItem: Text {
                    text: historyButton.text
                    color: historyButton.hovered || historyButton.visualFocus ? Theme.fg : Theme.fgDim
                    font.family: Tokens.fontFamily
                    font.pixelSize: Tokens.fontBody
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }
            Column {
                objectName: "controlNotificationsEmpty"
                anchors.centerIn: parent
                anchors.verticalCenterOffset: Tokens.controlNotificationTop / 2
                spacing: Tokens.grid
                opacity: notificationRows.count === 0 ? 1 : 0
                visible: opacity > 0
                Behavior on opacity {
                    enabled: root.notificationRowsReady && root.opened
                    NotificationFade {}
                }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Tokens.controlBadge
                    height: width
                    radius: width / 2
                    color: Theme.surfaceHighest
                    AssetIcon {
                        anchors.centerIn: parent
                        asset: "control/bell.svg"
                    }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.snapshot.notifications != null ? "All caught up" : root.busy ? "Reading notifications…" : "Notifications unavailable"
                    color: Theme.fgDim
                    font.family: Tokens.fontFamily
                    font.pixelSize: Tokens.fontBody
                }
            }
            ListView {
                id: notificationList
                objectName: "controlNotificationList"
                x: Tokens.controlGap
                y: Tokens.controlNotificationTop
                width: parent.width - x * 2
                height: Math.max(0, parent.height - y)
                spacing: Tokens.grid
                clip: true
                interactive: false
                keyNavigationEnabled: false
                model: ListModel { id: notificationRows }
                add: Transition {
                    enabled: root.opened
                    NotificationFade { property: "opacity"; from: 0; to: 1 }
                    NumberAnimation {
                        property: "scale"
                        from: root.reducedMotion ? 1 : Motion.controlPressScale
                        to: 1
                        duration: Math.round(Motion.incomingDuration / Motion.timeScale)
                        easing.type: Motion.incomingEasing
                    }
                }
                remove: Transition {
                    enabled: root.opened
                    NumberAnimation { property: "opacity"; to: 0; duration: Math.round(Motion.outgoingDuration / Motion.timeScale); easing.type: Motion.outgoingEasing }
                    NumberAnimation {
                        property: "scale"
                        to: root.reducedMotion ? 1 : Motion.outgoingScale
                        duration: Math.round(Motion.outgoingDuration / Motion.timeScale)
                        easing.type: Motion.outgoingEasing
                    }
                }
                move: NotificationSlide {}
                displaced: NotificationSlide {}
                removeDisplaced: NotificationSlide {
                    delay: Math.round(Motion.outgoingDuration / (2 * Motion.timeScale))
                }
                delegate: NotificationCard {
                    width: notificationList.width
                    enabled: index >= 0 && root.opened && !root.busy
                    z: index < 0 ? 2 : 1
                    onDismissRequested: id => root.notificationDismissRequested(id)
                }
            }
        }
        Text {
            width: parent.width
            height: Tokens.controlStatusHeight
            visible: text.length > 0
            text: root.snapshot.error || ""
            textFormat: Text.PlainText
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            color: root.snapshot.error ? Theme.fg : Theme.fgDim
            font.family: Tokens.fontFamily
            font.pixelSize: Tokens.fontBody
            Accessible.role: Accessible.StaticText
            onTextChanged: { if (root.snapshot.error) Accessible.announce(text, Accessible.Polite); }
        }
    }

    IslandPane {
        id: historyPane
        objectName: "controlNotificationHistoryPane"
        anchors.fill: parent
        selected: root.historyOpen && root.opened
        reducedMotion: root.reducedMotion
        fadeOnly: true
        enterDelay: 0
        enterDuration: Math.round(Motion.incomingDuration / Motion.timeScale)
        exitDuration: Math.round(Motion.outgoingDuration / Motion.timeScale)
        sourceComponent: NotificationHistoryPane {
            reducedMotion: root.reducedMotion
            onBackRequested: root.closeHistory()
            onDismissRequested: id => root.notificationDismissRequested(id)
        }
    }

    IslandPane {
        id: radioPane
        objectName: "controlRadioPane"
        anchors.fill: parent
        selected: root.radioOpen
        reducedMotion: root.reducedMotion
        sourceComponent: RadioControls {
            kind: root.radioKind
            snapshot: root.snapshot.radio?.kind === kind ? root.snapshot.radio : null
            radioEnabled: kind === "wifi" ? root.snapshot.wifi : root.snapshot.bluetooth
            error: root.snapshot.error ?? ""
            busy: root.busy
            onRadioRequested: args => root.radioRequested(args)
            onPowerRequested: enabled => root.settingRequested(kind, enabled)
            onDone: root.closeRadio()
        }
    }

    Loader {
        objectName: "controlMixerTransition"
        anchors.fill: parent
        active: root.mixerOpen || root.mixerProgress > 0
        enabled: root.mixerOpen
        opacity: root.mixerProgress
        transform: Translate {
            x: root.reducedMotion ? 0 : Tokens.mixerPageTravel * (1 - root.mixerProgress)
        }
        sourceComponent: AudioMixer {
            active: root.mixerOpen && root.opened
            reducedMotion: root.reducedMotion
            onDone: root.closeMixer()
        }
    }

    Loader {
        id: batteryPane
        objectName: "controlBatteryPowerTransition"
        width: parent.width
        height: Math.min(Tokens.controlPageHeight, Tokens.batteryPowerPageHeight)
        active: root.batteryOpen || root.batteryProgress > 0
        enabled: root.batteryOpen
        opacity: root.batteryProgress
        transform: Translate {
            x: root.reducedMotion ? 0 : Tokens.mixerPageTravel * (1 - root.batteryProgress)
        }
        sourceComponent: BatteryPowerPane {
            snapshot: root.snapshot
            batteryText: root.batteryText
            batteryPercent: root.batteryPercent
            batteryDetail: root.batteryDetail
            batteryAvailable: root.batteryAvailable
            batteryHealth: root.batteryHealth
            batteryCycles: root.batteryCycles
            batteryEstimate: root.batteryEstimate
            charging: root.charging
            batteryPluggedIn: root.batteryPluggedIn
            reducedMotion: root.reducedMotion
            onSettingRequested: (key, value) => root.settingRequested(key, value)
            onBackRequested: root.closeBattery()
            onPowerMenuRequested: root.powerMenuRequested()
        }
    }

    component NotificationFade: NumberAnimation {
        duration: Math.round((root.reducedMotion ? Motion.outgoingDuration : Motion.incomingDuration) / Motion.timeScale)
        easing.type: Motion.incomingEasing
    }

    component NotificationSlide: Transition {
        id: slide
        property int delay: 0
        enabled: root.opened && !root.reducedMotion
        SequentialAnimation {
            PauseAnimation { duration: slide.delay }
            NumberAnimation { property: "y"; duration: Math.round(Motion.incomingDuration / Motion.timeScale); easing.type: Motion.incomingEasing }
        }
    }

    component NotificationCard: Rectangle {
        id: card
        required property int index
        required property real notificationId
        required property string appName
        required property string summary
        required property string body
        signal dismissRequested(real notificationId)
        objectName: "controlNotificationCard"
        height: Tokens.controlNotificationRow
        radius: Tokens.radiusMedium
        color: Theme.surfaceRaised

        Rectangle {
            id: badge
            x: Tokens.controlGap
            anchors.verticalCenter: parent.verticalCenter
            width: Tokens.controlNotificationBadge
            height: width
            radius: width / 2
            color: Theme.surfaceHighest
            AssetIcon {
                anchors.centerIn: parent
                asset: "control/bell.svg"
                tint: Theme.accent
            }
        }
        Column {
            anchors.left: badge.right
            anchors.leftMargin: Tokens.controlGap
            anchors.right: dismiss.left
            anchors.rightMargin: Tokens.grid
            anchors.verticalCenter: parent.verticalCenter
            CardLabel {
                visible: text.length > 0 && text !== card.summary
                text: card.appName
                color: Theme.fgDim
                font.pixelSize: Tokens.fontCaption
            }
            CardLabel {
                text: card.summary
                color: Theme.fg
                font.pixelSize: Tokens.controlLabelFont
                font.weight: Font.DemiBold
            }
            CardLabel {
                objectName: "controlNotificationBody"
                visible: text.length > 0
                text: card.body
                color: Theme.fgDim
                font.pixelSize: Tokens.fontBody
            }
        }
        IconButton {
            id: dismiss
            objectName: "controlNotificationDismiss"
            anchors.right: parent.right
            anchors.rightMargin: Tokens.controlGap
            anchors.verticalCenter: parent.verticalCenter
            label: "Dismiss " + card.summary
            asset: "ui/dismiss.svg"
            onClicked: card.dismissRequested(card.notificationId)
        }
    }

    component CardLabel: Text {
        width: parent.width
        textFormat: Text.PlainText
        elide: Text.ElideRight
        maximumLineCount: 1
        font.family: Tokens.fontFamily
    }

    component Tile: ControlTile {
        width: (parent.width - Tokens.controlGap) / 2
        height: Tokens.controlTileHeight
        reducedMotion: root.reducedMotion
    }

    component IconButton: T.AbstractButton {
        id: button
        required property string label
        required property string asset
        width: Tokens.controlIconButton
        height: width
        text: label
        Accessible.name: label
        hoverEnabled: true
        focusPolicy: Qt.StrongFocus
        background: Rectangle {
            radius: width / 2
            color: button.visualFocus || button.pressed ? Theme.surfaceHighest
                : button.hovered ? Theme.surfaceRaised : "transparent"
        }
        contentItem: AssetIcon {
            asset: button.asset
            tint: button.enabled ? Theme.fg : Theme.fgFaint
        }
    }
}
