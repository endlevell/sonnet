import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Layouts
import "../core"
import "settings"

FocusScope {
    id: root
    required property string kind
    required property var snapshot
    required property var radioEnabled
    required property string error
    required property bool busy
    signal radioRequested(var args)
    signal powerRequested(bool enabled)
    signal done()

    readonly property bool wifi: kind === "wifi"
    readonly property string title: wifi ? "Wi-Fi" : "Bluetooth"
    readonly property string icon: wifi ? "control/wifi.svg" : "control/bluetooth.svg"
    readonly property var entries: snapshot?.items ?? []
    readonly property string passwordId: snapshot?.password_for ?? ""
    property bool passwordDismissed: false
    property bool showPassword: false
    property string forgetId: ""
    readonly property var forgetEntry: entries.find(entry => entry.id === forgetId) ?? null
    readonly property bool forgetOpen: forgetEntry !== null
    readonly property bool promptOpen: passwordId !== "" && !passwordDismissed && !forgetOpen
    readonly property bool hasPrompt: promptOpen || forgetOpen
    readonly property string savedTitle: wifi ? "Saved networks" : "Paired devices"
    readonly property string nearbyTitle: wifi ? "Nearby networks" : "Nearby devices"
    readonly property string passwordNetwork: entries.find(entry => entry.id === passwordId)?.name ?? "Wi-Fi network"

    function isKnown(entry: var): bool {
        return entry?.saved || entry?.paired || entry?.connected || false;
    }

    function cancelPrompt(): bool {
        if (forgetOpen) {
            forgetId = "";
            list.forceActiveFocus();
            return true;
        }
        if (!promptOpen) return false;
        password.clear();
        passwordDismissed = true;
        scan.forceActiveFocus();
        return true;
    }

    function submitPassword(): void {
        if (busy || !password.length) return;
        radioRequested(["connect", passwordId, password.text]);
        password.clear();
        showPassword = false;
    }

    onForgetOpenChanged: { if (forgetOpen) cancelButton.forceActiveFocus(); }

    onPasswordIdChanged: {
        password.clear();
        passwordDismissed = false;
        showPassword = false;
    }
    onPromptOpenChanged: {
        if (promptOpen) password.forceActiveFocus();
        else if (visible) scan.forceActiveFocus();
    }
    Component.onCompleted: doneButton.forceActiveFocus()

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.controlInset
        spacing: Tokens.controlGap

        Label {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: root.forgetOpen ? "Forget connection?" : root.promptOpen ? root.passwordNetwork : root.title
            font.pixelSize: Tokens.controlTimeFont
            font.weight: Font.DemiBold
        }

        RowLayout {
            visible: !root.hasPrompt
            Layout.fillWidth: true
            Label {
                text: typeof root.radioEnabled !== "boolean" ? root.title + " unavailable"
                    : root.title + (root.radioEnabled ? " is on" : " is off")
                color: Theme.fgDim
                Layout.fillWidth: true
            }
            SettingsToggle {
                label: root.title
                enabled: !root.busy && typeof root.radioEnabled === "boolean"
                checked: root.radioEnabled === true
                onClicked: root.powerRequested(checked)
            }
        }

        ListView {
            id: list
            visible: !root.hasPrompt
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: Tokens.grid
            model: root.entries
            boundsBehavior: Flickable.StopAtBounds
            keyNavigationEnabled: true
            Keys.onReturnPressed: event => {
                if (!event.isAutoRepeat) currentItem?.activate();
                event.accepted = true;
            }
            C.ScrollBar.vertical: C.ScrollBar { policy: C.ScrollBar.AsNeeded }

            Label {
                anchors.centerIn: parent
                width: parent.width
                visible: list.count === 0
                horizontalAlignment: Text.AlignHCenter
                color: Theme.fgDim
                text: root.busy ? "Looking for " + (root.wifi ? "networks…" : "devices…")
                    : root.radioEnabled === false ? root.title + " is off"
                    : typeof root.radioEnabled !== "boolean" ? root.title + " is unavailable"
                    : root.wifi ? "No networks found" : "No devices found"
            }

            delegate: Column {
                id: row
                required property var modelData
                required property int index
                readonly property bool known: root.isKnown(modelData)
                readonly property bool canForget: modelData.saved || modelData.paired

                width: list.width
                spacing: Tokens.grid

                function activate(): void {
                    if (entry.enabled) entry.click();
                }

                Label {
                    width: parent.width
                    leftPadding: Tokens.grid
                    bottomPadding: Tokens.grid
                    visible: row.index === 0 || row.known !== root.isKnown(root.entries[row.index - 1])
                    text: row.known ? root.savedTitle : root.nearbyTitle
                    color: Theme.fgDim
                    font.pixelSize: Tokens.fontCaption
                    font.weight: Font.DemiBold
                }

                Rectangle {
                    width: parent.width
                    height: Tokens.controlRadioRow
                    radius: Tokens.radiusMedium
                    color: row.modelData.connected ? Theme.surfaceRaised : Theme.surface
                    border.width: entry.visualFocus || forgetButton.visualFocus ? Tokens.hairline : 0
                    border.color: Theme.accent

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Tokens.grid
                        anchors.rightMargin: Tokens.controlGap
                        spacing: Tokens.grid

                        C.AbstractButton {
                            id: entry
                            objectName: "radioConnection-" + row.modelData.id
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            enabled: !root.busy && root.radioEnabled === true
                            hoverEnabled: true
                            focusPolicy: Qt.StrongFocus
                            text: row.modelData.name
                            Accessible.name: text
                            Accessible.description: summary.text
                            onClicked: {
                                list.currentIndex = row.index;
                                root.passwordDismissed = false;
                                root.radioRequested([row.modelData.connected ? "disconnect" : "connect", row.modelData.id]);
                            }
                            Keys.onReturnPressed: event => {
                                if (!event.isAutoRepeat) entry.click();
                                event.accepted = true;
                            }

                            contentItem: RowLayout {
                                spacing: Tokens.controlGap

                                Rectangle {
                                    Layout.preferredWidth: Tokens.controlBadge
                                    Layout.preferredHeight: width
                                    radius: width / 2
                                    color: row.modelData.connected ? Theme.accent : Theme.surfaceHighest
                                    AssetIcon {
                                        anchors.centerIn: parent
                                        asset: root.icon
                                        tint: row.modelData.connected ? Theme.widgetInk(Theme.accent) : Theme.fgDim
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    Label {
                                        Layout.fillWidth: true
                                        text: entry.text
                                        font.weight: Font.DemiBold
                                    }
                                    Label {
                                        id: summary
                                        Layout.fillWidth: true
                                        text: row.modelData.connected ? "Connected"
                                            : row.modelData.saved ? "Saved in NetworkManager"
                                            : row.modelData.paired ? "Paired"
                                            : row.modelData.strength != null
                                                ? (row.modelData.secured ? "Secured · " : "") + row.modelData.strength + "% signal"
                                            : row.modelData.secured ? "Secured network" : "Available"
                                        color: Theme.fgDim
                                        font.pixelSize: Tokens.fontCaption
                                    }
                                }

                                Label {
                                    visible: entry.enabled
                                    text: row.modelData.connected ? "Disconnect"
                                        : !root.wifi && !row.modelData.paired ? "Pair" : "Connect"
                                    color: entry.hovered ? Theme.accent : Theme.fgDim
                                    font.pixelSize: Tokens.fontCaption
                                }
                            }
                        }

                        ActionButton {
                            id: forgetButton
                            objectName: "radioForget-" + row.modelData.id
                            visible: row.canForget
                            enabled: !root.busy
                            text: "Forget"
                            Accessible.description: row.modelData.name
                            onClicked: root.forgetId = row.modelData.id
                        }
                    }
                }
            }
        }

        Item {
            visible: root.hasPrompt
            Layout.fillHeight: true
        }
        Label {
            visible: root.forgetOpen
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
            horizontalAlignment: Text.AlignHCenter
            font.weight: Font.DemiBold
            text: root.forgetEntry?.name ?? ""
        }
        Label {
            visible: root.forgetOpen
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
            horizontalAlignment: Text.AlignHCenter
            color: Theme.fgDim
            text: root.wifi ? "This removes the Wi-Fi profile and its saved credentials."
                : "This removes the pairing from this computer."
        }
        RowLayout {
            visible: root.promptOpen
            Layout.fillWidth: true
            spacing: Tokens.controlGap
            C.TextField {
                id: password
                objectName: "controlWifiPassword"
                Layout.fillWidth: true
                Layout.preferredHeight: Tokens.controlRadioRow
                enabled: !root.busy
                echoMode: root.showPassword ? TextInput.Normal : TextInput.Password
                inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhHiddenText
                placeholderText: "Password"
                Accessible.name: placeholderText
                maximumLength: 128
                color: Theme.fg
                placeholderTextColor: Theme.fgDim
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.fontBody
                leftPadding: Tokens.controlGap
                rightPadding: leftPadding
                selectByMouse: true
                onAccepted: root.submitPassword()
                background: Rectangle {
                    radius: Tokens.radiusMedium
                    color: Theme.surface
                }
            }
            ActionButton {
                text: root.showPassword ? "Hide" : "Show"
                onClicked: root.showPassword = !root.showPassword
            }
        }
        Label {
            visible: root.error !== ""
            Layout.fillWidth: true
            text: root.error
            color: Theme.fgDim
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
            maximumLineCount: 3
            onTextChanged: if (text) Accessible.announce(text, Accessible.Polite)
        }
        Item {
            visible: root.hasPrompt
            Layout.fillHeight: true
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.controlGap
            ActionButton {
                id: scan
                visible: !root.hasPrompt
                text: root.busy ? "Updating…" : root.wifi ? "Scan" : "Find devices"
                enabled: !root.busy && root.radioEnabled === true
                onClicked: root.radioRequested(["scan"])
            }
            ActionButton {
                id: cancelButton
                visible: root.hasPrompt
                text: "Cancel"
                onClicked: root.cancelPrompt()
            }
            Item { Layout.fillWidth: true }
            ActionButton {
                id: doneButton
                visible: !root.hasPrompt
                text: "Done"
                accented: true
                onClicked: root.done()
            }
            ActionButton {
                objectName: "radioForgetConfirm"
                visible: root.forgetOpen
                enabled: !root.busy
                text: "Forget"
                accented: true
                onClicked: {
                    root.radioRequested(["forget", root.forgetId]);
                    root.forgetId = "";
                    list.forceActiveFocus();
                }
            }
            ActionButton {
                visible: root.promptOpen
                text: root.busy ? "Connecting…" : "Connect"
                enabled: !root.busy && password.length > 0
                accented: true
                onClicked: root.submitPassword()
            }
        }
    }

    component Label: Text {
        color: Theme.fg
        textFormat: Text.PlainText
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.controlLabelFont
        elide: Text.ElideRight
    }

    component ActionButton: C.AbstractButton {
        id: button
        property bool accented: false
        implicitWidth: contentItem.implicitWidth + Tokens.controlGap * 3
        implicitHeight: Tokens.controlHeaderHeight
        hoverEnabled: true
        focusPolicy: Qt.StrongFocus
        Keys.onReturnPressed: event => {
            if (!event.isAutoRepeat) button.click();
            event.accepted = true;
        }
        contentItem: Label {
            text: button.text
            color: !button.enabled ? Theme.fgDim : button.accented ? Theme.widgetInk(Theme.accent) : Theme.fg
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.weight: Font.DemiBold
            scale: button.down && !Motion.reducedMotion ? Motion.controlPressScale : 1
            Behavior on scale {
                enabled: !Motion.reducedMotion
                NumberAnimation { duration: Motion.controlFeedbackDuration; easing.type: Motion.incomingEasing }
            }
        }
        background: Rectangle {
            radius: height / 2
            color: !button.enabled ? Theme.surface : button.accented ? Theme.accent
                : button.hovered || button.visualFocus || button.down ? Theme.surfaceHighest : Theme.surfaceRaised
        }
    }
}
