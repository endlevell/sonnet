import QtQuick
import QtQuick.Controls.Basic as C
import Quickshell
import Quickshell.Services.SystemTray
import "../../core"
import ".."

FocusScope {
    id: root
    objectName: "systemTrayPane"
    required property bool reducedMotion
    required property ObjectModel trayItems
    signal done()
    readonly property real preferredHeight: Math.min(Tokens.trayHeight, Math.max(Tokens.trayMinHeight,
        Tokens.trayHeaderSpace + (menu.retained ? menu.actionsHeight
            : apps.count * Tokens.trayRow + Math.max(0, apps.count - 1) * apps.spacing)))

    function back(): bool { return menu.back(); }

    Component.onCompleted: apps.forceActiveFocus()

    Item {
        anchors.fill: parent
        anchors.margins: Tokens.controlInset
        opacity: 1 - menu.opacity
        visible: opacity > 0
        enabled: !menu.selected

        Text {
            id: heading
            width: parent.width
            height: Tokens.trayAction
            text: "System tray"
            textFormat: Text.PlainText
            color: Theme.fg
            font.family: Tokens.fontDisplay
            font.pixelSize: Tokens.controlTimeFont
            font.weight: Font.DemiBold
            verticalAlignment: Text.AlignVCenter
        }

        Column {
            anchors.centerIn: apps
            width: apps.width
            visible: apps.count === 0
            spacing: Tokens.controlGap
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Tokens.controlBadge
                height: width
                radius: width / 2
                color: Theme.surfaceRaised
                AssetIcon { anchors.centerIn: parent; asset: "ui/application.svg"; tint: Theme.accent }
            }
            Text {
                width: parent.width
                text: "No tray apps are running"
                color: Theme.fgDim
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.controlLabelFont
                horizontalAlignment: Text.AlignHCenter
            }
        }

        ListView {
            id: apps
            objectName: "systemTrayApps"
            anchors.top: heading.bottom
            anchors.topMargin: Tokens.controlGap
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            model: root.trayItems
            spacing: Tokens.spacing
            clip: true
            keyNavigationEnabled: true
            boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: C.ScrollBar { policy: C.ScrollBar.AsNeeded }

            Keys.onPressed: event => {
                const row = currentItem;
                if (!row || event.isAutoRepeat) return;
                if (event.key === Qt.Key_Menu || event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier)) {
                    row.contextMenu();
                    event.accepted = true;
                } else if ([Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space].includes(event.key)) {
                    row.activate();
                    event.accepted = true;
                }
            }

            add: Transition {
                NumberAnimation {
                    property: "opacity"; from: 0; to: 1
                    duration: Math.round(Motion.incomingDuration / Motion.timeScale)
                    easing.type: Motion.incomingEasing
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

            delegate: Item {
                id: row
                required property int index
                required property SystemTrayItem modelData
                readonly property string appTitle: modelData?.title || modelData?.tooltipTitle || modelData?.id || "Tray app"
                readonly property string description: modelData?.tooltipDescription || ""

                width: apps.width - Tokens.grid
                height: Tokens.trayRow

                function contextMenu(): void {
                    if (!modelData) return;
                    apps.currentIndex = index;
                    menu.showFor(modelData, apps);
                }
                function activate(): void {
                    if (!modelData) return;
                    if (modelData.onlyMenu) contextMenu();
                    else {
                        modelData.activate();
                        root.done();
                    }
                }

                TrayButton {
                    id: primary
                    anchors.fill: parent
                    rightPadding: more.width + Tokens.controlGap * 2
                    text: row.appTitle
                    highlighted: apps.activeFocus && apps.currentIndex === row.index
                    reducedMotion: root.reducedMotion
                    Accessible.name: text
                    Accessible.description: row.description
                    onClicked: row.activate()

                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Menu || event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier)) {
                            row.contextMenu();
                            event.accepted = true;
                        }
                    }
                    contentItem: Item {
                        Rectangle {
                            id: iconTile
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            width: Tokens.trayIconTile
                            height: width
                            radius: Tokens.radiusMedium
                            color: Theme.surfaceHighest
                            Image {
                                id: icon
                                anchors.centerIn: parent
                                width: Tokens.iconSize + Tokens.grid
                                height: width
                                fillMode: Image.PreserveAspectFit
                                source: row.modelData?.icon || ""
                                sourceSize: Qt.size(width, height)
                            }
                            AssetIcon {
                                anchors.centerIn: parent
                                asset: "ui/application.svg"
                                visible: icon.status !== Image.Ready
                            }
                            Rectangle {
                                anchors.right: parent.right
                                anchors.top: parent.top
                                width: Tokens.grid * 1.5
                                height: width
                                radius: width / 2
                                color: Theme.accent
                                visible: row.modelData?.status === Status.NeedsAttention
                            }
                        }
                        Column {
                            anchors.left: iconTile.right
                            anchors.leftMargin: Tokens.controlGap
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Tokens.grid / 2
                            Text {
                                width: parent.width
                                text: row.appTitle
                                color: Theme.fg
                                font.family: Tokens.fontFamily
                                font.pixelSize: Tokens.controlLabelFont
                                font.weight: Font.DemiBold
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                            }
                            Text {
                                width: parent.width
                                visible: text.length > 0 && text !== row.appTitle
                                text: row.description
                                color: Theme.fgDim
                                font.family: Tokens.fontFamily
                                font.pixelSize: Tokens.fontCaption
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
                TrayButton {
                    id: more
                    objectName: "trayAppMenuButton"
                    anchors.right: parent.right
                    anchors.rightMargin: Tokens.grid
                    anchors.verticalCenter: parent.verticalCenter
                    width: Tokens.trayAction
                    height: width
                    text: "⋯"
                    reducedMotion: root.reducedMotion
                    Accessible.name: "Options for " + row.appTitle
                    onClicked: row.contextMenu()
                }
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: row.contextMenu() }
                TapHandler {
                    acceptedButtons: Qt.MiddleButton
                    onTapped: {
                        row.modelData?.secondaryActivate();
                        root.done();
                    }
                }
            }
        }
    }

    TrayMenu {
        id: menu
        anchors.fill: parent
        anchors.margins: Tokens.controlInset
        reducedMotion: root.reducedMotion
        onActionInvoked: root.done()
    }
}
