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
    readonly property real listHeight: Math.max(1, apps.count) * Tokens.trayRow + Math.max(0, apps.count - 1) * apps.spacing
    readonly property real preferredHeight: Math.min(Tokens.trayHeight, Tokens.trayHeaderSpace
        + (menu.retained ? Math.max(Tokens.trayAction, menu.actionsHeight) : listHeight))

    function appAccent(identity: string): color {
        const swatches = Theme.palette?.wallpaperSwatches ?? [];
        if (!identity || !swatches.length || !Settings.value("appearance.wallpaperAccent", true)) return Theme.accent;
        let hash = 0;
        for (let i = 0; i < identity.length; ++i) hash = (31 * hash + identity.charCodeAt(i)) >>> 0;
        return swatches[hash % swatches.length];
    }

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
            font.weight: Font.Bold
            verticalAlignment: Text.AlignVCenter
        }

        Rectangle {
            anchors.fill: apps
            visible: apps.count === 0
            radius: Tokens.radiusMedium
            color: Theme.surface

            Rectangle {
                id: emptyIcon
                anchors.left: parent.left
                anchors.leftMargin: Tokens.controlGap
                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.controlBadge
                height: width
                radius: Tokens.radiusMedium
                color: Theme.surfaceRaised
                AssetIcon { anchors.centerIn: parent; asset: "ui/application.svg"; tint: Theme.accent }
            }
            Text {
                anchors.left: emptyIcon.right
                anchors.leftMargin: Tokens.controlGap
                anchors.right: parent.right
                anchors.rightMargin: Tokens.controlGap
                anchors.verticalCenter: parent.verticalCenter
                text: "No tray apps are running"
                color: Theme.fgDim
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.controlLabelFont
                elide: Text.ElideRight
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
                readonly property bool attention: modelData?.status === Status.NeedsAttention
                readonly property bool emphasized: primary.hovered || primary.highlighted || primary.visualFocus || more.hovered || more.visualFocus
                readonly property string description: modelData?.tooltipDescription || (attention ? "Needs attention" : "")
                readonly property color accent: root.appAccent(modelData?.id || appTitle)

                width: Math.max(0, apps.width - (root.listHeight > apps.height ? Tokens.grid : 0))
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

                    background: Rectangle {
                        radius: Tokens.radiusSmall
                        topLeftRadius: row.index === 0 ? Tokens.radiusLarge : radius
                        topRightRadius: topLeftRadius
                        bottomLeftRadius: row.index === apps.count - 1 ? Tokens.radiusLarge : radius
                        bottomRightRadius: bottomLeftRadius
                        color: Qt.tint(row.emphasized || primary.down ? Theme.surfaceRaised : Theme.surface,
                            Qt.alpha(row.accent, row.emphasized || row.attention ? 0.17 : 0.08))
                        border.width: Tokens.hairline
                        border.color: primary.visualFocus ? row.accent : Qt.alpha(row.accent, row.emphasized ? 0.4 : 0.16)
                        Behavior on color { ColorAnimation { duration: primary.feedback } }
                        Behavior on border.color { ColorAnimation { duration: primary.feedback } }
                    }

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
                            width: Tokens.trayAppIconTile
                            height: width
                            radius: row.emphasized ? width / 2 : Tokens.radiusMedium
                            color: Qt.tint(Theme.surfaceHighest, Qt.alpha(row.accent, row.attention ? 0.42 : 0.28))
                            Behavior on radius {
                                enabled: !root.reducedMotion
                                NumberAnimation { duration: primary.feedback; easing.type: Motion.incomingEasing }
                            }
                            Image {
                                id: icon
                                anchors.centerIn: parent
                                width: Tokens.trayAppIcon
                                height: width
                                fillMode: Image.PreserveAspectFit
                                source: row.modelData?.icon || ""
                                sourceSize: Qt.size(width, height)
                            }
                            AssetIcon {
                                anchors.centerIn: parent
                                asset: "ui/application.svg"
                                tint: Theme.widgetInk(iconTile.color)
                                visible: icon.status !== Image.Ready
                            }
                            Rectangle {
                                anchors.right: parent.right
                                anchors.top: parent.top
                                width: Tokens.grid * 1.5
                                height: width
                                radius: width / 2
                                color: row.accent
                                border.width: Tokens.hairline
                                border.color: Theme.bg
                                visible: row.attention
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
                                font.family: Tokens.fontDisplay
                                font.pixelSize: Tokens.controlLabelFont + Tokens.grid / 2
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
                    anchors.rightMargin: Tokens.controlGap
                    anchors.verticalCenter: parent.verticalCenter
                    width: Tokens.trayAction
                    height: width
                    leftPadding: 0
                    rightPadding: 0
                    text: "⋯"
                    reducedMotion: root.reducedMotion
                    Accessible.name: "Options for " + row.appTitle
                    onClicked: row.contextMenu()
                    background: Rectangle {
                        radius: width / 2
                        color: Qt.tint(Theme.surfaceHighest, Qt.alpha(row.accent, more.hovered || more.down ? 0.39 : 0.16))
                        border.width: Tokens.hairline
                        border.color: more.visualFocus ? row.accent : Qt.alpha(row.accent, 0.26)
                        Behavior on color { ColorAnimation { duration: more.feedback } }
                    }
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
