import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Layouts
import QtQuick.Templates as T
import "../core"

FocusScope {
    id: root
    required property bool reducedMotion
    signal backRequested()
    signal dismissRequested(real notificationId)

    property int snapshotId: 0
    property bool ready: false
    property bool confirming: false
    property string errorText: ""
    readonly property int feedbackDuration: Math.round(Motion.controlFeedbackDuration / Motion.timeScale)

    function refresh(): void {
        snapshotId = Daemon.call("notification", "history", []);
    }

    function focusBack(): void {
        back.forceActiveFocus(Qt.OtherFocusReason);
    }

    function cancelPrompt(): bool {
        if (!confirming) return false;
        confirming = false;
        clearButton.forceActiveFocus();
        return true;
    }

    function sync(groups: var): void {
        const next = [];
        for (const group of groups) {
            next.push({ rowKey: (group.desktop_entry ? "entry:" : "app:") + group.key,
                heading: true, title: group.app, note: String(group.items.length),
                notificationId: 0, receivedAt: 0, actionsJson: "[]" });
            for (const item of group.items) {
                next.push({ rowKey: "id:" + item.id, heading: false, title: item.summary,
                    note: item.body, notificationId: item.id, receivedAt: item.received_at,
                    actionsJson: JSON.stringify(item.actions) });
            }
        }

        const keys = new Set(next.map(row => row.rowKey));
        for (let i = rows.count - 1; i >= 0; --i) {
            if (!keys.has(rows.get(i).rowKey)) rows.remove(i);
        }
        for (let i = 0; i < next.length; ++i) {
            const row = next[i];
            let from = i;
            while (from < rows.count && rows.get(from).rowKey !== row.rowKey) ++from;
            if (from === rows.count) {
                rows.insert(i, row);
            } else {
                if (from !== i) rows.move(from, i, 1);
                const previous = rows.get(i);
                if (previous.title !== row.title || previous.note !== row.note
                    || previous.receivedAt !== row.receivedAt || previous.actionsJson !== row.actionsJson)
                    rows.set(i, row);
            }
        }
        if (next.length === 0 && confirming) {
            confirming = false;
            focusBack();
        }
    }

    Component.onCompleted: refresh()
    Connections {
        target: Daemon
        function onEventReceived(event: string, data: var): void {
            if (event === "notification.changed" && root.enabled) Qt.callLater(root.refresh);
        }
        function onResponseReceived(id: int, result: var, error: var): void {
            if (id !== root.snapshotId) return;
            root.errorText = error ? "Notification history is unavailable" : "";
            if (Array.isArray(result)) root.sync(result);
            root.ready = true;
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.controlInset
        spacing: Tokens.controlGap

        Item {
            Layout.fillWidth: true
            implicitHeight: Tokens.notificationHistoryHeader

            HistoryButton {
                id: back
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: height
                height: parent.height
                text: "‹"
                labelSize: Tokens.controlTimeFont
                Accessible.name: "Back to Control Center"
                onClicked: root.backRequested()
            }

            Label {
                anchors.centerIn: parent
                width: Math.max(0, parent.width - (Math.max(back.width, clearButton.width) + Tokens.grid) * 2)
                horizontalAlignment: Text.AlignHCenter
                text: "Notification History"
                font.pixelSize: Tokens.controlTimeFont
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }

            HistoryButton {
                id: clearButton
                objectName: "notificationHistoryClear"
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: "Clear all"
                enabled: rows.count > 0 && !root.confirming
                onClicked: {
                    root.confirming = true;
                    keepButton.forceActiveFocus();
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: confirmRow.implicitHeight + Tokens.controlGap * 2
            visible: root.confirming
            radius: Tokens.radiusMedium
            color: Theme.surfaceRaised
            border.width: Tokens.hairline
            border.color: Theme.border

            RowLayout {
                id: confirmRow
                anchors.fill: parent
                anchors.margins: Tokens.controlGap
                spacing: Tokens.grid

                Label {
                    Layout.fillWidth: true
                    text: "Clear all notifications?"
                    wrapMode: Text.WordWrap
                }
                HistoryButton {
                    id: keepButton
                    text: "Keep"
                    onClicked: root.cancelPrompt()
                }
                HistoryButton {
                    objectName: "notificationHistoryConfirmClear"
                    text: "Clear"
                    highlighted: true
                    onClicked: {
                        Daemon.call("notification", "clear", []);
                        root.confirming = false;
                        root.focusBack();
                    }
                }
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Column {
                anchors.centerIn: parent
                width: parent.width
                spacing: Tokens.controlGap
                visible: rows.count === 0

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Tokens.controlBadge
                    height: width
                    radius: width / 2
                    color: Theme.surfaceRaised
                    AssetIcon {
                        anchors.centerIn: parent
                        asset: "control/bell.svg"
                        tint: Theme.accent
                    }
                }
                Label {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    color: Theme.fgDim
                    wrapMode: Text.WordWrap
                    text: root.errorText || (root.ready ? "You're all caught up" : "Loading notifications…")
                }
            }

            ListView {
                id: history
                objectName: "notificationHistoryList"
                anchors.fill: parent
                spacing: Tokens.grid
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                keyNavigationEnabled: false
                model: ListModel { id: rows }
                C.ScrollBar.vertical: C.ScrollBar { policy: C.ScrollBar.AsNeeded }

                add: Transition {
                    NumberAnimation {
                        property: "opacity"; from: 0; to: 1
                        duration: Math.round(Motion.incomingDuration / Motion.timeScale)
                        easing.type: Motion.incomingEasing
                    }
                }
                remove: Transition {
                    NumberAnimation {
                        property: "opacity"; to: 0
                        duration: Math.round(Motion.outgoingDuration / Motion.timeScale)
                        easing.type: Motion.outgoingEasing
                    }
                }
                displaced: Transition {
                    enabled: !root.reducedMotion
                    NumberAnimation {
                        property: "y"
                        duration: Math.round(Motion.incomingDuration / Motion.timeScale)
                        easing.type: Motion.incomingEasing
                    }
                }

                delegate: Loader {
                    id: row
                    required property bool heading
                    required property string title
                    required property string note
                    required property real notificationId
                    required property real receivedAt
                    required property string actionsJson

                    width: history.width - Tokens.grid
                    height: item?.implicitHeight ?? 0
                    sourceComponent: heading ? groupLabel : card

                    Component {
                        id: groupLabel
                        Item {
                            implicitHeight: Tokens.notificationHistoryAction
                            Label {
                                anchors.left: parent.left
                                anchors.leftMargin: Tokens.grid
                                anchors.right: countLabel.left
                                anchors.rightMargin: Tokens.controlGap
                                anchors.verticalCenter: parent.verticalCenter
                                text: row.title
                                color: Theme.accent
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Label {
                                id: countLabel
                                anchors.right: parent.right
                                anchors.rightMargin: Tokens.grid
                                anchors.verticalCenter: parent.verticalCenter
                                text: row.note
                                color: Theme.fgDim
                            }
                        }
                    }

                    Component {
                        id: card
                        Rectangle {
                            implicitHeight: details.implicitHeight + Tokens.controlGap * 2
                            radius: Tokens.radiusMedium
                            color: Theme.surface
                            border.width: Tokens.hairline
                            border.color: Theme.border

                            ColumnLayout {
                                id: details
                                anchors.fill: parent
                                anchors.margins: Tokens.controlGap
                                spacing: Tokens.grid

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Tokens.grid
                                    Label {
                                        Layout.fillWidth: true
                                        text: row.title
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                    }
                                    Label {
                                        text: row.receivedAt > 0 ? Qt.formatDateTime(new Date(row.receivedAt * 1000), "hh:mm") : ""
                                        color: Theme.fgDim
                                    }
                                    HistoryButton {
                                        objectName: "notificationHistoryDismiss-" + row.notificationId
                                        Layout.preferredWidth: height
                                        text: "×"
                                        Accessible.name: "Dismiss " + row.title
                                        onClicked: root.dismissRequested(row.notificationId)
                                    }
                                }
                                Label {
                                    Layout.fillWidth: true
                                    visible: text.length > 0
                                    text: row.note
                                    color: Theme.fgDim
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 4
                                    elide: Text.ElideRight
                                }
                                Flow {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: childrenRect.height
                                    visible: actionRows.count > 0
                                    spacing: Tokens.grid
                                    Repeater {
                                        id: actionRows
                                        model: JSON.parse(row.actionsJson)
                                        delegate: HistoryButton {
                                            required property var modelData
                                            objectName: "notificationHistoryAction-" + row.notificationId + "-" + modelData.key
                                            width: Math.min(implicitWidth, parent.width)
                                            text: modelData.label
                                            highlighted: modelData.key === "default"
                                            onClicked: Daemon.call("notification", "invoke", [row.notificationId, modelData.key])
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    component Label: Text {
        textFormat: Text.PlainText
        color: Theme.fg
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.fontBody
    }

    component HistoryButton: T.AbstractButton {
        id: button
        property bool highlighted: false
        property int labelSize: Tokens.fontBody
        implicitWidth: implicitContentWidth + Tokens.controlGap * 2
        implicitHeight: Tokens.notificationHistoryAction
        hoverEnabled: true
        focusPolicy: Qt.StrongFocus
        opacity: enabled ? 1 : 0.45
        scale: pressed && !root.reducedMotion ? Motion.controlPressScale : 1
        Behavior on scale {
            NumberAnimation { duration: root.feedbackDuration; easing.type: Motion.outgoingEasing }
        }
        background: Rectangle {
            radius: height / 2
            color: button.pressed || button.visualFocus ? Theme.surfaceHighest
                : button.hovered ? Theme.surfaceRaised
                : button.highlighted ? Theme.surfaceHighest : Theme.surface
            border.color: button.visualFocus || button.highlighted ? Theme.accent : Theme.border
            border.width: Tokens.hairline
            Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : root.feedbackDuration } }
        }
        contentItem: Label {
            text: button.text
            font.pixelSize: button.labelSize
            color: button.highlighted ? Theme.accent : Theme.fg
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
    }
}
