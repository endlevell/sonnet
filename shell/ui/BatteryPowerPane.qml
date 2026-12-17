import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Layouts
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

    readonly property var profiles: snapshot.power_profiles ?? []
    readonly property int selectedProfile: profiles.indexOf(snapshot.power_profile)
    readonly property bool busy: snapshot.busy === true
    readonly property int feedbackDuration: Math.round(Motion.controlFeedbackDuration / Motion.timeScale)

    function profileLabel(value: string): string {
        if (value === "power-saver") return "Power saver";
        if (value === "balanced") return "Balanced";
        return "Performance";
    }

    function focusBack(): void {
        back.forceActiveFocus(Qt.OtherFocusReason);
    }

    function keepVisible(item: Item): void {
        const top = item.mapToItem(content, 0, 0).y;
        const bottom = top + item.height;
        if (top < scroll.contentY)
            scroll.contentY = top;
        else if (bottom > scroll.contentY + scroll.height)
            scroll.contentY = bottom - scroll.height;
    }

    Flickable {
        id: scroll
        anchors.fill: parent
        anchors.margins: Tokens.controlInset
        clip: true
        contentWidth: width
        contentHeight: content.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        C.ScrollBar.vertical: C.ScrollBar { policy: C.ScrollBar.AsNeeded }

        ColumnLayout {
            id: content
            width: scroll.width
            spacing: Tokens.batteryPowerGap

            Item {
                Layout.fillWidth: true
                implicitHeight: Tokens.batteryPowerRow

                PaneButton {
                    id: back
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: height
                    height: parent.height
                    text: "Back"
                    Accessible.name: "Back to Control Center"
                    onClicked: root.backRequested()
                    contentItem: Label {
                        text: "‹"
                        font.pixelSize: Tokens.mediaTitle
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }

                Label {
                    anchors.centerIn: parent
                    width: Math.max(0, parent.width - (back.width + Tokens.controlGap) * 2)
                    text: "Battery & Power"
                    font.pixelSize: Tokens.controlTimeFont
                    font.weight: Font.DemiBold
                    horizontalAlignment: Text.AlignHCenter
                }
            }

            Rectangle {
                objectName: "batteryPowerReading"
                Layout.fillWidth: true
                implicitHeight: batteryContent.implicitHeight + Tokens.batteryPowerInset * 2
                radius: Tokens.radiusMedium
                color: Theme.surface
                border.width: Tokens.hairline
                border.color: Theme.border

                ColumnLayout {
                    id: batteryContent
                    anchors.fill: parent
                    anchors.margins: Tokens.batteryPowerInset
                    spacing: Tokens.controlGap

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.controlGap

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0

                            Label {
                                Layout.fillWidth: true
                                text: root.batteryAvailable ? root.batteryText : "No battery detected"
                                font.family: Tokens.fontDisplay
                                font.features: { "tnum": 1 }
                                font.pixelSize: root.batteryAvailable ? Tokens.batteryPowerChargeFont : Tokens.mediaTitle
                                font.weight: Font.Bold
                            }

                            Label {
                                Layout.fillWidth: true
                                visible: root.batteryAvailable
                                color: Theme.fgDim
                                text: root.batteryEstimate.length ? root.batteryEstimate
                                    + (root.charging ? " until full" : " remaining") : root.batteryDetail
                            }
                        }

                        Rectangle {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: Tokens.batteryPowerBadge
                            Layout.preferredHeight: width
                            radius: width / 2
                            color: Theme.surfaceHighest

                            BatteryIcon {
                                anchors.centerIn: parent
                                width: Tokens.batteryPowerIcon
                                height: Tokens.batteryHeight
                                available: root.batteryAvailable
                                percent: root.batteryPercent
                                charging: root.charging
                                pluggedIn: root.batteryPluggedIn
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        visible: root.batteryAvailable
                        implicitHeight: Tokens.batteryPowerMeter
                        radius: height / 2
                        color: Theme.surfaceHighest

                        Rectangle {
                            width: parent.width * root.batteryPercent / 100
                            height: parent.height
                            radius: Math.min(width, height) / 2
                            color: Theme.accent

                            Behavior on width {
                                enabled: !root.reducedMotion
                                NumberAnimation {
                                    duration: Math.round(Motion.incomingDuration / Motion.timeScale)
                                    easing.type: Motion.incomingEasing
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        visible: root.batteryAvailable
                        spacing: Tokens.controlGap

                        Metric {
                            label: "Health"
                            value: root.batteryHealth >= 0 ? root.batteryHealth + "%" : "—"
                        }

                        Rectangle {
                            Layout.preferredWidth: Tokens.hairline
                            Layout.preferredHeight: Tokens.batteryPowerDivider
                            color: Theme.border
                        }

                        Metric {
                            label: "Cycles"
                            value: root.batteryCycles >= 0 ? String(root.batteryCycles) : "—"
                        }
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.controlGap

                Label {
                    Layout.fillWidth: true
                    text: "Power mode"
                    font.pixelSize: Tokens.controlLabelFont
                    font.weight: Font.DemiBold
                }

                Rectangle {
                    id: profileTrack
                    Layout.fillWidth: true
                    visible: profileList.count > 0
                    implicitHeight: Tokens.batteryPowerRow + Tokens.grid
                    radius: Tokens.radiusMedium
                    color: Theme.surface
                    readonly property real inset: Tokens.grid / 2
                    readonly property real segmentWidth: (width - 2 * inset) / Math.max(1, profileList.count)

                    Rectangle {
                        x: profileTrack.inset + Math.max(0, root.selectedProfile) * profileTrack.segmentWidth
                        y: profileTrack.inset
                        width: profileTrack.segmentWidth
                        height: parent.height - 2 * y
                        opacity: root.selectedProfile >= 0 ? 1 : 0
                        radius: Tokens.radiusMedium
                        color: Theme.accent

                        Behavior on x {
                            enabled: !root.reducedMotion
                            NumberAnimation {
                                duration: Math.round(Motion.incomingDuration / Motion.timeScale)
                                easing.type: Motion.incomingEasing
                            }
                        }
                        Behavior on opacity {
                            NumberAnimation { duration: root.feedbackDuration }
                        }
                    }

                    Row {
                        anchors.fill: parent
                        anchors.margins: profileTrack.inset

                        Repeater {
                            id: profileList
                            model: root.profiles

                            delegate: PaneButton {
                                id: profileButton
                                required property int index
                                required property string modelData
                                objectName: "batteryProfile-" + modelData
                                width: profileTrack.segmentWidth
                                height: parent.height
                                text: root.profileLabel(modelData)
                                enabled: !root.busy
                                flat: true
                                Accessible.checkable: true
                                Accessible.checked: index === root.selectedProfile
                                onClicked: {
                                    if (!Accessible.checked) root.settingRequested("power_profile", modelData);
                                }

                                contentItem: Label {
                                    text: profileButton.text
                                    color: profileButton.Accessible.checked ? Theme.widgetInk(Theme.accent) : Theme.fg
                                    font.weight: Font.DemiBold
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    visible: !profileTrack.visible
                    implicitHeight: notice.implicitHeight + Tokens.batteryPowerInset * 2
                    radius: Tokens.radiusMedium
                    color: Theme.surface

                    Label {
                        id: notice
                        x: Tokens.batteryPowerInset
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 2 * x
                        text: root.busy ? "Reading power modes…" : "No system power profile service is available."
                        color: Theme.fgDim
                        wrapMode: Text.WordWrap
                        elide: Text.ElideNone
                    }
                }

                Label {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: root.snapshot.error ?? ""
                    color: Theme.fgDim
                    wrapMode: Text.WordWrap
                    elide: Text.ElideNone
                    onTextChanged: { if (text) Accessible.announce(text, Accessible.Polite); }
                }
            }

            PaneButton {
                objectName: "batteryPowerMenuButton"
                Layout.fillWidth: true
                implicitHeight: Tokens.batteryPowerRow
                text: "Power menu"
                onClicked: root.powerMenuRequested()

                contentItem: RowLayout {
                    spacing: Tokens.controlGap

                    AssetIcon {
                        Layout.alignment: Qt.AlignVCenter
                        asset: "powermenu/shutdown.svg"
                        tint: Theme.accent
                    }
                    Label {
                        Layout.fillWidth: true
                        text: "Power menu"
                        font.weight: Font.DemiBold
                    }
                    Label {
                        text: "›"
                        color: Theme.fgDim
                        font.pixelSize: Tokens.mediaTitle
                    }
                }
            }
        }
    }

    component Label: Text {
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Theme.fg
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.fontBody
    }

    component Metric: RowLayout {
        id: metric
        required property string label
        required property string value
        Layout.fillWidth: true
        Layout.preferredWidth: 0
        spacing: Tokens.grid

        Label {
            Layout.fillWidth: true
            text: metric.label
            color: Theme.fgDim
        }

        Label {
            text: metric.value
            font.weight: Font.DemiBold
            font.features: { "tnum": 1 }
        }
    }

    component PaneButton: T.AbstractButton {
        id: button
        property bool flat: false
        hoverEnabled: true
        focusPolicy: Qt.StrongFocus
        leftPadding: flat ? Tokens.grid : Tokens.controlGap
        rightPadding: leftPadding
        Accessible.name: text
        onActiveFocusChanged: { if (activeFocus) root.keepVisible(button); }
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
            color: button.flat && button.Accessible.checked ? "transparent"
                : button.down ? Theme.surfaceHighest
                : button.hovered ? Theme.surfaceRaised
                : button.flat ? "transparent" : Theme.surface
            border.width: button.visualFocus ? Tokens.hairline : 0
            border.color: button.Accessible.checked ? Theme.widgetInk(Theme.accent) : Theme.accent

            Behavior on color {
                enabled: !root.reducedMotion
                ColorAnimation { duration: root.feedbackDuration }
            }
        }

        transform: Scale {
            origin.x: button.width / 2
            origin.y: button.height / 2
            xScale: button.down && !root.reducedMotion ? Motion.controlPressScale : 1
            yScale: xScale
            Behavior on xScale {
                enabled: !root.reducedMotion
                NumberAnimation { duration: root.feedbackDuration; easing.type: Motion.incomingEasing }
            }
        }
    }
}
