import QtQuick
import QtQuick.Templates as T
import "../core"

FocusScope {
    id: root
    required property var snapshot
    required property string batteryText
    required property int batteryPercent
    required property string batteryDetail
    required property bool batteryAvailable
    required property int batteryHealth
    required property int batteryCycles
    required property string batteryEstimate
    required property bool charging
    required property bool batteryPluggedIn
    required property bool reducedMotion
    signal settingRequested(string key, var value)
    signal backRequested()
    signal powerMenuRequested()

    function profileLabel(value: string): string {
        if (value === "power-saver") return "Power saver";
        if (value === "balanced") return "Balanced";
        if (value === "performance") return "Performance";
        return value.replace("-", " ");
    }

    function focusBack(): void {
        back.forceActiveFocus(Qt.TabFocusReason);
    }

    function keepVisible(item: Item): void {
        const top = item.mapToItem(content, 0, 0).y;
        if (top < scroll.contentY)
            scroll.contentY = top;
        else if (top + item.height > scroll.contentY + scroll.height)
            scroll.contentY = Math.min(top + item.height - scroll.height, scroll.contentHeight - scroll.height);
    }

    Flickable {
        id: scroll
        anchors.fill: parent
        anchors.margins: Tokens.controlInset
        clip: true
        contentWidth: width
        contentHeight: content.implicitHeight
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: content
            width: scroll.width
            spacing: Tokens.controlGap

            Row {
                width: parent.width
                height: Math.max(Tokens.controlBadge, title.implicitHeight)
                spacing: Tokens.controlGap
                T.AbstractButton {
                    id: back
                    anchors.verticalCenter: parent.verticalCenter
                    hoverEnabled: true
                    width: Tokens.controlBadge
                    height: width
                    text: "Back"
                    Accessible.name: "Back to control center"
                    focusPolicy: Qt.StrongFocus
                    onActiveFocusChanged: { if (activeFocus) root.keepVisible(back); }
                    onClicked: root.backRequested()
                    background: Rectangle {
                        radius: width / 2
                        color: back.visualFocus || back.pressed ? Theme.surfaceHighest
                            : back.hovered ? Theme.surfaceRaised : Theme.surface
                    }
                    contentItem: Text {
                        text: "‹"
                        color: Theme.fg
                        font.family: Tokens.fontDisplay
                        font.pixelSize: Tokens.mediaTitle
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Column {
                    id: title
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.grid / 2
                    Text {
                        text: "Battery & power"
                        color: Theme.fg
                        font.family: Tokens.fontDisplay
                        font.pixelSize: Tokens.controlLabelFont
                        font.weight: Font.DemiBold
                    }
                    Text {
                        text: root.batteryDetail
                        color: Theme.fgDim
                        font.family: Tokens.fontFamily
                        font.pixelSize: Tokens.fontCaption
                    }
                }
            }

            Rectangle {
                objectName: "batteryPowerReading"
                width: parent.width
                height: Tokens.batteryPowerHero
                radius: Tokens.radiusMedium
                color: Theme.surface
                Row {
                    anchors.fill: parent
                    anchors.margins: Tokens.controlGap
                    spacing: Tokens.controlGap
                    BatteryIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Tokens.grid * 9
                        height: Tokens.grid * 4.5
                        available: root.batteryAvailable
                        percent: root.batteryPercent
                        charging: root.charging
                        pluggedIn: root.batteryPluggedIn
                    }
                    Column {
                        width: parent.width - Tokens.grid * 9 - Tokens.controlGap
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Tokens.grid / 2
                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            text: root.batteryAvailable ? root.batteryText : "No battery detected"
                            color: Theme.fg
                            font.family: Tokens.fontDisplay
                            font.pixelSize: Tokens.mediaTitle
                            font.weight: Font.DemiBold
                        }
                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            text: root.batteryEstimate.length > 0
                                ? (root.charging ? root.batteryEstimate + " until full" : root.batteryEstimate + " remaining")
                                : root.batteryDetail
                            color: Theme.fgDim
                            font.family: Tokens.fontFamily
                            font.pixelSize: Tokens.fontBody
                        }
                    }
                }
            }

            Row {
                width: parent.width
                spacing: Tokens.controlGap
                InfoCard { label: "Health"; value: root.batteryHealth >= 0 ? root.batteryHealth + "%" : "Unavailable" }
                InfoCard { label: "Cycles"; value: root.batteryCycles >= 0 ? String(root.batteryCycles) : "Unavailable" }
            }

            Text {
                text: "Power profile"
                color: Theme.fg
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.controlLabelFont
                font.weight: Font.DemiBold
            }
            Row {
                width: parent.width
                spacing: Tokens.grid
                Repeater {
                    id: profileList
                    model: root.snapshot.power_profiles ?? []
                    delegate: T.AbstractButton {
                        id: profileButton
                        objectName: "batteryProfile-" + modelData
                        hoverEnabled: true
                        focusPolicy: Qt.StrongFocus
                        Accessible.checkable: true
                        Accessible.checked: root.snapshot.power_profile === modelData
                        required property string modelData
                        width: (parent.width - Tokens.grid * (profileList.count - 1)) / profileList.count
                        height: Tokens.batteryPowerRow
                        text: modelData
                        Accessible.name: root.profileLabel(modelData)
                        enabled: root.snapshot.busy !== true
                        onActiveFocusChanged: { if (activeFocus) root.keepVisible(profileButton); }
                        onClicked: root.settingRequested("power_profile", modelData)
                        background: Rectangle {
                            radius: Tokens.radiusMedium
                            color: root.snapshot.power_profile === modelData ? Theme.accent
                                : profileButton.hovered || profileButton.visualFocus ? Theme.surfaceHighest : Theme.surface
                            Behavior on color {
                                enabled: !root.reducedMotion
                                ColorAnimation { duration: Motion.controlFeedbackDuration }
                            }
                        }
                        contentItem: Text {
                            text: root.profileLabel(modelData)
                            color: root.snapshot.power_profile === modelData ? Theme.bg : Theme.fg
                            font.family: Tokens.fontFamily
                            font.pixelSize: Tokens.fontCaption
                            font.weight: Font.DemiBold
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            elide: Text.ElideRight
                        }
                    }
                }
            }
            Text {
                visible: (root.snapshot.power_profiles ?? []).length === 0
                text: root.snapshot.busy ? "Reading power profiles…" : "Power profiles unavailable"
                color: Theme.fgDim
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.fontCaption
            }

            Text {
                width: parent.width
                visible: root.snapshot.error?.length > 0
                text: root.snapshot.error ?? ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: Theme.fg
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.fontBody
                onTextChanged: { if (text) Accessible.announce(text, Accessible.Polite); }
            }

            T.AbstractButton {
                id: powerButton
                focusPolicy: Qt.StrongFocus
                hoverEnabled: true
                width: parent.width
                height: Tokens.batteryPowerRow
                text: "Open power menu"
                Accessible.name: text
                onActiveFocusChanged: { if (activeFocus) root.keepVisible(powerButton); }
                onClicked: root.powerMenuRequested()
                background: Rectangle {
                    radius: Tokens.radiusMedium
                    color: powerButton.hovered || powerButton.visualFocus ? Theme.surfaceHighest : Theme.surface
                }
                contentItem: Text {
                    text: powerButton.text
                    color: Theme.fg
                    font.family: Tokens.fontFamily
                    font.pixelSize: Tokens.fontBody
                    font.weight: Font.DemiBold
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }
    }

    component InfoCard: Rectangle {
        id: card
        required property string label
        required property string value
        width: (parent.width - Tokens.controlGap) / 2
        height: Tokens.batteryPowerRow
        radius: Tokens.radiusMedium
        color: Theme.surface
        Column {
            anchors.centerIn: parent
            spacing: Tokens.grid / 2
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: card.value
                color: Theme.fg
                font.family: Tokens.fontDisplay
                font.pixelSize: Tokens.mediaTitle
                font.weight: Font.DemiBold
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: card.label
                color: Theme.fgDim
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.fontCaption
            }
        }
    }
}
