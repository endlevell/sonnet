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
    readonly property bool promptOpen: passwordId !== "" && !passwordDismissed
    readonly property string passwordNetwork: entries.find(entry => entry.id === passwordId)?.name ?? "Wi-Fi network"

    function cancelPassword(): bool {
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
            text: root.promptOpen ? root.passwordNetwork : root.title
            font.pixelSize: Tokens.controlTimeFont
            font.weight: Font.DemiBold
        }

        RowLayout {
            visible: !root.promptOpen
            Layout.fillWidth: true
            Label {
                text: root.title
                Layout.fillWidth: true
                font.weight: Font.DemiBold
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
            visible: !root.promptOpen
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: Tokens.grid
            model: root.radioEnabled === true ? root.entries : []
            boundsBehavior: Flickable.StopAtBounds
            keyNavigationEnabled: true
            Keys.onReturnPressed: if (currentItem?.enabled) currentItem.clicked()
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

            delegate: C.AbstractButton {
                id: entry
                required property var modelData
                required property int index
                width: list.width
                height: Tokens.controlRadioRow
                enabled: !root.busy
                hoverEnabled: true
                focusPolicy: Qt.StrongFocus
                text: modelData.name
                Accessible.description: summary.text
                onClicked: {
                    list.currentIndex = index;
                    root.passwordDismissed = false;
                    root.radioRequested([modelData.connected ? "disconnect" : "connect", modelData.id]);
                }

                background: Rectangle {
                    radius: Tokens.radiusMedium
                    color: entry.modelData.connected ? Theme.surfaceRaised
                        : entry.hovered || entry.visualFocus || entry.down ? Theme.surface : "transparent"
                    Behavior on color {
                        enabled: !Motion.reducedMotion
                        ColorAnimation { duration: Motion.controlFeedbackDuration }
                    }
                }
                contentItem: RowLayout {
                    spacing: Tokens.controlGap
                    Rectangle {
                        Layout.leftMargin: Tokens.grid
                        Layout.preferredWidth: Tokens.controlBadge
                        Layout.preferredHeight: width
                        radius: width / 2
                        color: entry.modelData.connected ? Theme.accent : Theme.surfaceHighest
                        AssetIcon {
                            anchors.centerIn: parent
                            asset: root.icon
                            tint: entry.modelData.connected ? Theme.bg : Theme.fgDim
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
                            text: entry.modelData.connected ? "Connected"
                                : !root.wifi ? entry.modelData.paired ? "Paired" : "Available"
                                : entry.modelData.strength == null ? "" : entry.modelData.strength + "% signal"
                            color: Theme.fgDim
                            font.pixelSize: Tokens.fontCaption
                        }
                    }
                    AssetIcon {
                        visible: root.wifi && !entry.modelData.connected && entry.modelData.secured
                        Layout.rightMargin: Tokens.controlGap
                        asset: "powermenu/lock.svg"
                        tint: Theme.fgDim
                    }
                    Label {
                        visible: entry.modelData.connected
                        Layout.rightMargin: Tokens.controlGap
                        text: "Disconnect"
                        color: Theme.fgDim
                        font.pixelSize: Tokens.fontCaption
                    }
                }
            }
        }

        Item {
            visible: root.promptOpen
            Layout.fillHeight: true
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
            visible: root.promptOpen
            Layout.fillHeight: true
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.controlGap
            ActionButton {
                id: scan
                visible: !root.promptOpen
                text: root.busy ? "Updating…" : root.wifi ? "Scan" : "Find devices"
                enabled: !root.busy && root.radioEnabled === true
                onClicked: root.radioRequested(["scan"])
            }
            ActionButton {
                visible: root.promptOpen
                text: "Cancel"
                onClicked: root.cancelPassword()
            }
            Item { Layout.fillWidth: true }
            ActionButton {
                id: doneButton
                visible: !root.promptOpen
                text: "Done"
                accented: true
                onClicked: root.done()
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
        contentItem: Label {
            text: button.text
            color: !button.enabled ? Theme.fgDim : button.accented ? Theme.bg : Theme.fg
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.weight: Font.DemiBold
        }
        background: Rectangle {
            radius: height / 2
            color: !button.enabled ? Theme.surface : button.accented ? Theme.accent
                : button.hovered || button.visualFocus || button.down ? Theme.surfaceHighest : Theme.surfaceRaised
        }
    }
}
