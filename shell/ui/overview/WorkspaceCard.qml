import QtQuick
import QtQuick.Controls.Basic as C
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import "../../core"

Rectangle {
    id: root
    required property var card
    required property var windows
    required property bool selected
    required property bool active
    required property bool dropTarget
    required property string liftedWindow
    required property bool revealed
    required property bool reducedMotion
    required property WorkspaceOverview controller

    radius: Tokens.radiusMedium
    color: pointer.containsMouse || dropTarget ? Theme.surfaceRaised : Theme.surface
    scale: dropTarget && !reducedMotion ? Motion.pickerSelectedScale : 1
    z: dropTarget ? 1 : 0
    Accessible.role: Accessible.Button
    Accessible.name: "Workspace " + card.label
    Accessible.onPressAction: controller.action("switch", [card.id])
    Behavior on color {
        enabled: !root.reducedMotion
        ColorAnimation { duration: Motion.controlFeedbackDuration }
    }
    Behavior on scale {
        enabled: !root.reducedMotion
        SpringAnimation { spring: Motion.launcherIconSpring; damping: Motion.launcherIconDamping; epsilon: Motion.launcherIconEpsilon }
    }

    MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.controller.action("switch", [root.card.id])
    }
    Text {
        visible: root.windows.length === 0
        anchors.centerIn: parent
        text: root.card.label
        textFormat: Text.PlainText
        color: Theme.fgFaint
        opacity: Tokens.overviewEmptyOpacity
        font.family: Tokens.overviewFont
        font.pixelSize: Math.min(Tokens.overviewNumberSize, root.height / 3)
        font.weight: Font.DemiBold
    }

    ClippingRectangle {
        anchors.fill: parent
        radius: root.radius
        color: "transparent"

        Item {
            anchors.fill: parent
            opacity: root.revealed ? 1 : 0
            Behavior on opacity {
                enabled: !root.reducedMotion
                NumberAnimation { duration: Motion.incomingDuration; easing.type: Motion.incomingEasing }
            }

            Repeater {
                model: root.windows
                delegate: Item {
                    id: tile
                    required property var modelData
                    readonly property bool lifted: modelData.address === root.liftedWindow
                    property bool draggedHere: false
                    property point pressedPoint: Qt.point(0, 0)
                    readonly property var captureSource: root.controller.opened && root.revealed
                        && !root.controller.attempted[modelData.address]
                        ? ToplevelManager.toplevels.values.find(top =>
                            top.HyprlandToplevel.address.replace(/^0x/, "") === modelData.address.slice(2)) ?? null : null
                    x: modelData.x * root.width
                    y: modelData.y * root.height
                    width: modelData.width * root.width
                    height: modelData.height * root.height

                    WindowPreview {
                        anchors.fill: parent
                        window: tile.modelData
                        frame: root.controller.frames[tile.modelData.address]
                        opacity: tile.lifted ? Tokens.overviewLiftedOpacity : 1
                        Behavior on opacity {
                            enabled: !root.reducedMotion
                            NumberAnimation { duration: Motion.controlFeedbackDuration }
                        }
                    }
                    Loader {
                        anchors.fill: parent
                        active: !!tile.captureSource
                        opacity: 0.001
                        sourceComponent: ScreencopyView {
                            id: copy
                            captureSource: tile.captureSource
                            live: false
                            paintCursor: false
                            onHasContentChanged: {
                                if (!hasContent) return;
                                Qt.callLater(() => {
                                    if (!copy.hasContent || !root.controller.opened) return;
                                    const window = tile.modelData;
                                    const size = Qt.size(Math.max(1, Math.min(Tokens.overviewCaptureLimit, Math.round(tile.width))),
                                        Math.max(1, Math.min(Tokens.overviewCaptureLimit, Math.round(tile.height))));
                                    copy.grabToImage(frame => {
                                        root.controller.rememberFrame(window, frame);
                                        root.controller.attempted[window.address] = true;
                                        root.controller.attemptedChanged();
                                    }, size);
                                });
                            }
                        }
                    }
                    MouseArea {
                        id: mouse
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                        hoverEnabled: true
                        cursorShape: tile.lifted ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                        preventStealing: true
                        function updateTooltip(): void {
                            root.controller.hoverWindow(mouse, containsMouse && !pressed && root.revealed
                                ? tile.modelData.title : "");
                        }
                        onContainsMouseChanged: updateTooltip()
                        onPressedChanged: updateTooltip()
                        onPressed: event => {
                            tile.draggedHere = false;
                            tile.pressedPoint = Qt.point(event.x, event.y);
                        }
                        onPositionChanged: event => {
                            if (!(pressedButtons & Qt.LeftButton)) return;
                            const point = mapToItem(root.controller, event.x, event.y);
                            if (!tile.draggedHere && Math.hypot(event.x - tile.pressedPoint.x,
                                    event.y - tile.pressedPoint.y) >= Tokens.overviewDragThreshold) {
                                root.controller.startDrag(tile.modelData, root.card.id, point,
                                    Qt.point(event.x, event.y), Qt.size(tile.width, tile.height));
                                tile.draggedHere = !!root.controller.dragged;
                            }
                            if (tile.draggedHere) root.controller.moveDrag(point);
                        }
                        onReleased: if (tile.draggedHere) root.controller.endDrag(true)
                        onCanceled: if (tile.draggedHere) root.controller.endDrag(false)
                        onClicked: event => {
                            if (!tile.draggedHere)
                                root.controller.action(event.button === Qt.MiddleButton ? "close-window" : "focus",
                                    [tile.modelData.address]);
                        }
                    }
                    C.AbstractButton {
                        id: close
                        visible: Tokens.overviewShowClose && !root.controller.dragged
                            && (mouse.containsMouse || hovered || activeFocus)
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: Tokens.hairline
                        width: Math.min(Tokens.controlIconButton, parent.width, parent.height)
                        height: width
                        hoverEnabled: true
                        text: "×"
                        Accessible.name: "Close " + tile.modelData.title
                        onClicked: root.controller.action("close-window", [tile.modelData.address])
                        background: Rectangle {
                            radius: width / 2
                            color: close.hovered ? Theme.surfaceHighest : Theme.bg
                        }
                        contentItem: Text {
                            text: close.text
                            color: Theme.fg
                            font.pixelSize: Tokens.fontBody
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                    }
                }
            }
        }
    }
    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: "transparent"
        border.width: root.active || root.selected || root.dropTarget ? Tokens.hairline : 0
        border.color: root.active || root.dropTarget ? Theme.accent : Theme.fgDim
    }
}
