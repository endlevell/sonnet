import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import "../../core"
import ".."

Item {
    id: root
    required property var source
    required property real requestId
    required property bool selected
    required property bool reducedMotion
    required property bool captureEnabled
    required property bool preview
    required property bool showThumbnail
    property var cachedFrame: null
    readonly property bool display: source.target.startsWith("screen:")
    readonly property var captureSource: {
        if (!captureEnabled || preview || cachedFrame) return null;
        if (display) return Quickshell.screens.find(screen => "screen:" + screen.name === source.target) ?? null;
        if (!source.address) return null;
        return ToplevelManager.toplevels.values.find(toplevel =>
            toplevel.HyprlandToplevel.address.replace(/^0x/, "") === source.address.slice(2)) ?? null;
    }
    readonly property url iconSource: source.icon ? (source.icon.startsWith("/")
        ? "file://" + source.icon : Quickshell.iconPath(source.icon, true)) : ""

    signal frameReady(real id, string target, var grab)
    signal picked()
    signal shared()

    Accessible.role: Accessible.ListItem
    Accessible.name: source.title || "Untitled window"
    Accessible.description: source.detail
    Accessible.selectable: true
    Accessible.selected: selected
    Accessible.onPressAction: root.picked()

    Rectangle {
        anchors.fill: parent
        radius: Tokens.radiusMedium
        color: mouse.containsMouse ? Theme.surfaceRaised : Theme.surface
    }

    Rectangle {
        id: thumbnail
        anchors { top: parent.top; left: parent.left; right: parent.right; margins: Tokens.grid }
        height: Math.max(0, parent.height - Tokens.pickerMetadataHeight)
        radius: Tokens.radiusSmall
        color: Theme.surfaceHighest
        clip: true

        Item {
            anchors.fill: parent
            scale: root.selected && !root.reducedMotion ? Motion.pickerSelectedScale : 1
            Behavior on scale {
                enabled: !root.reducedMotion
                SpringAnimation {
                    spring: Motion.launcherIconSpring * Motion.timeScale * Motion.timeScale
                    damping: Motion.launcherIconDamping * Motion.timeScale
                    mass: Motion.mass
                    epsilon: Motion.launcherIconEpsilon
                }
            }
            Image {
                id: picture
                anchors.fill: parent
                opacity: root.showThumbnail && status === Image.Ready ? 1 : 0
                Behavior on opacity {
                    enabled: !root.reducedMotion && root.captureEnabled
                    NumberAnimation {
                        duration: Motion.pickerCardFade / Motion.timeScale
                        easing.type: Motion.incomingEasing
                    }
                }
                source: root.cachedFrame?.url ?? ""
                fillMode: Image.PreserveAspectFit
                smooth: true
                cache: false
            }

            SourceIcon {
                anchors.centerIn: parent
                width: Tokens.pickerPlaceholderIcon
                height: width
                opacity: 1 - picture.opacity
            }
        }

        Loader {
            anchors.fill: parent
            // Keep the source renderable for grabToImage while the static image takes over.
            opacity: 0.001
            active: !!root.captureSource
            sourceComponent: ScreencopyView {
                id: copy
                captureSource: root.captureSource
                live: false
                paintCursor: false
                onHasContentChanged: {
                    if (!hasContent) return;
                    const id = root.requestId;
                    const target = root.source.target;
                    Qt.callLater(() => {
                        if (hasContent && root.requestId === id && root.source.target === target)
                            grabToImage(grab => root.frameReady(id, target, grab), Qt.size(
                                Math.ceil(copy.width), Math.ceil(copy.height)));
                    });
                }
            }
        }
    }

    Rectangle {
        id: badge
        visible: !root.display
        anchors.left: thumbnail.left
        anchors.leftMargin: Tokens.pickerGap
        y: thumbnail.y + thumbnail.height - height / 2 + Tokens.pickerOutline
        width: Tokens.pickerBadgeSize
        height: width
        radius: Tokens.radiusSmall
        color: Theme.bg
        opacity: Tokens.pickerBadgeShadowOpacity
    }
    Rectangle {
        visible: badge.visible
        x: badge.x
        y: badge.y - Tokens.pickerOutline
        width: badge.width
        height: badge.height
        radius: badge.radius
        color: Theme.surfaceRaised
        SourceIcon {
            anchors.centerIn: parent
            width: Tokens.pickerBadgeIcon
            height: width
        }
    }
    Column {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        anchors.leftMargin: Tokens.pickerGap
        anchors.rightMargin: Tokens.pickerGap
        anchors.bottomMargin: Tokens.grid
        spacing: Tokens.pickerOutline
        Text {
            width: parent.width
            text: root.source.title || "Untitled window"
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Theme.fg
            font.family: Tokens.pickerFont
            font.pixelSize: Tokens.fontBody
            font.weight: Font.DemiBold
        }
        Text {
            width: parent.width
            text: root.source.detail || "Application"
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Theme.fgDim
            font.family: Tokens.pickerFont
            font.pixelSize: Tokens.fontCaption
        }
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.picked()
        onDoubleClicked: root.shared()
    }

    component SourceIcon: Item {
        IconImage {
            id: nativeIcon
            anchors.fill: parent
            visible: status === Image.Ready
            source: root.iconSource
        }
        AssetIcon {
            anchors.fill: parent
            visible: nativeIcon.status !== Image.Ready
            asset: "ui/application.svg"
            tint: Theme.fgDim
        }
    }
}
