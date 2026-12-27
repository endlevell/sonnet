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

    readonly property int visibleApps: Math.min(apps.count, Tokens.trayVisibleApps)
    readonly property bool hasDescriptions: trayItems.values.some(app => root.appDescription(app).length > 0)
    readonly property real appHeight: Tokens.trayAppHeight + (hasDescriptions ? Tokens.trayDescriptionSpace : 0)
    readonly property real preferredWidth: menu.retained ? Tokens.trayMenuWidth : visibleApps === 0 ? Tokens.trayEmptyWidth
        : Tokens.controlInset * 2 + visibleApps * Tokens.trayAppWidth + (visibleApps - 1) * Tokens.trayAppGap
    readonly property real preferredHeight: menu.retained
        ? Math.min(Tokens.trayHeight, Tokens.trayHeaderSpace + Math.max(Tokens.trayAction, menu.actionsHeight))
        : Tokens.trayHeaderSpace + (visibleApps === 0 ? Tokens.trayAction : appHeight)

    function back(): bool { return menu.back(); }
    function appDescription(app: SystemTrayItem): string {
        const description = app?.tooltipDescription || "";
        if (description && description !== (app.title || app.tooltipTitle || app.id)) return description;
        return app?.status === Status.NeedsAttention ? "Needs attention" : "";
    }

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
            elide: Text.ElideRight
            Accessible.role: Accessible.Heading
        }

        Text {
            anchors.fill: apps
            visible: apps.count === 0
            text: "No tray apps are running"
            color: Theme.fgDim
            font.family: Tokens.fontFamily
            font.pixelSize: Tokens.controlLabelFont
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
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
            orientation: ListView.Horizontal
            spacing: Tokens.trayAppGap
            clip: true
            interactive: contentWidth > width
            keyNavigationEnabled: true
            snapMode: ListView.SnapToItem
            boundsBehavior: Flickable.StopAtBounds
            highlightMoveDuration: root.reducedMotion ? 0 : Math.round(Motion.incomingDuration / Motion.timeScale)
            Accessible.name: "Tray apps"
            C.ScrollBar.horizontal: C.ScrollBar { policy: C.ScrollBar.AsNeeded }

            function scrollBy(pixels: real): void {
                cancelFlick();
                contentX = Math.max(originX, Math.min(originX + contentWidth - width, contentX - pixels));
            }

            WheelHandler {
                target: null
                enabled: apps.interactive
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => {
                    const pixels = event.pixelDelta.x || event.pixelDelta.y;
                    const angle = event.angleDelta.x || event.angleDelta.y;
                    if (pixels) apps.scrollBy(pixels);
                    else if (angle && root.reducedMotion) apps.scrollBy(Math.sign(angle) * (Tokens.trayAppWidth + apps.spacing));
                    else if (angle) apps.flick(angle * Motion.carouselSpring, 0);
                    event.accepted = true;
                }
            }

            Keys.onPressed: event => {
                const tile = currentItem;
                if (!tile || event.isAutoRepeat) return;
                if (event.key === Qt.Key_Menu || event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier)) {
                    tile.contextMenu();
                    event.accepted = true;
                } else if ([Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space].includes(event.key)) {
                    tile.activate();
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
                    property: "x"
                    duration: Math.round(Motion.incomingDuration / Motion.timeScale)
                    easing.type: Motion.incomingEasing
                }
            }

            delegate: TrayButton {
                id: tile
                required property int index
                required property SystemTrayItem modelData
                readonly property bool attention: modelData?.status === Status.NeedsAttention
                readonly property bool indicated: hovered || highlighted || visualFocus
                readonly property string description: root.appDescription(modelData)

                width: Math.min(Tokens.trayAppWidth, apps.width)
                height: root.appHeight
                leftPadding: 0
                rightPadding: 0
                text: modelData?.title || modelData?.tooltipTitle || modelData?.id || "Tray app"
                reducedMotion: root.reducedMotion
                highlighted: apps.activeFocus && apps.currentIndex === index
                Accessible.name: text
                Accessible.description: description
                background: null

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

                onClicked: activate()
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Menu || event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier)) {
                        tile.contextMenu();
                        event.accepted = true;
                    }
                }

                contentItem: Column {
                    spacing: Tokens.grid

                    Rectangle {
                        id: iconWell
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Tokens.trayAppIconTile
                        height: width
                        radius: tile.indicated ? width / 2 : Tokens.radiusMedium
                        color: tile.indicated || tile.attention
                            ? Qt.tint(Theme.surfaceRaised, Qt.alpha(Theme.accent, tile.attention ? 0.3 : 0.21)) : "transparent"
                        border.width: tile.visualFocus ? Tokens.hairline : 0
                        border.color: Theme.accent
                        Behavior on color { ColorAnimation { duration: tile.feedback } }
                        Behavior on radius {
                            enabled: !root.reducedMotion
                            NumberAnimation { duration: tile.feedback; easing.type: Motion.incomingEasing }
                        }

                        Image {
                            id: icon
                            anchors.centerIn: parent
                            width: Tokens.trayAppIcon
                            height: width
                            fillMode: Image.PreserveAspectFit
                            source: tile.modelData?.icon || ""
                            sourceSize: Qt.size(width, height)
                        }
                        AssetIcon {
                            anchors.centerIn: parent
                            asset: "ui/application.svg"
                            tint: Theme.fg
                            visible: icon.status !== Image.Ready
                        }
                    }
                    Text {
                        width: parent.width
                        text: tile.text
                        color: tile.indicated ? Theme.fg : Theme.fgDim
                        font.family: Tokens.fontFamily
                        font.pixelSize: Tokens.fontBody
                        font.weight: Font.DemiBold
                        textFormat: Text.PlainText
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        Accessible.ignored: true
                    }
                    Text {
                        width: parent.width
                        visible: text.length > 0
                        text: tile.description
                        color: Theme.fgDim
                        font.family: Tokens.fontFamily
                        font.pixelSize: Tokens.fontCaption
                        textFormat: Text.PlainText
                        horizontalAlignment: Text.AlignHCenter
                        maximumLineCount: 1
                        elide: Text.ElideRight
                        Accessible.ignored: true
                    }
                }

                TapHandler { acceptedButtons: Qt.RightButton; onTapped: tile.contextMenu() }
                TapHandler {
                    acceptedButtons: Qt.MiddleButton
                    onTapped: {
                        tile.modelData?.secondaryActivate();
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
