import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Layouts
import "../../core"
import "../settings"

FocusScope {
    id: shelf
    required property WidgetDesktop editor
    required property string outputName
    required property point windowOrigin
    signal done()
    property string category: "All"
    readonly property var categories: ["All", "Essentials", "System", "Media"]
    readonly property var cards: editor.catalog.filter(widget => category === "All" || widget.category === category)

    objectName: "widgetShelf"
    focus: true

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.controlInset
        spacing: Tokens.controlGap

        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: "Widget library"
                color: Theme.fg
                font.family: Tokens.fontDisplay
                font.pixelSize: Tokens.controlTimeFont
                font.weight: Font.DemiBold
            }
            SettingsButton {
                text: "Done"
                implicitHeight: Tokens.widgetShelfControlHeight
                selected: true
                onClicked: shelf.done()
            }
        }

        RowLayout {
            spacing: Tokens.grid
            Repeater {
                model: shelf.categories
                delegate: SettingsButton {
                    required property string modelData
                    text: modelData
                    implicitHeight: Tokens.widgetShelfControlHeight
                    selected: modelData === shelf.category
                    Accessible.checkable: true
                    Accessible.checked: selected
                    onClicked: {
                        shelf.category = modelData;
                        rail.contentX = 0;
                    }
                }
            }
        }

        Flickable {
            id: rail
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: previewRow.width
            contentHeight: height
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            interactive: !shelf.editor.dragging
            C.ScrollBar.horizontal: C.ScrollBar { policy: C.ScrollBar.AsNeeded }
            WheelHandler {
                target: null
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: wheel => {
                    const pixels = wheel.pixelDelta.x || wheel.pixelDelta.y;
                    if (pixels) {
                        rail.cancelFlick();
                        rail.contentX = Math.max(0, Math.min(rail.contentWidth - rail.width, rail.contentX - pixels));
                    } else {
                        const angle = wheel.angleDelta.x || wheel.angleDelta.y;
                        rail.flick(angle * Motion.carouselSpring, 0);
                    }
                    wheel.accepted = true;
                }
            }
            Row {
                id: previewRow
                spacing: Tokens.controlGap
                Repeater {
                    model: shelf.cards
                    delegate: Item {
                        id: tile
                        required property var modelData
                        readonly property real cardWidth: modelData.width ?? Tokens.widgetWidth
                        readonly property real cardHeight: modelData.height ?? Tokens.widgetHeight
                        width: Tokens.widgetPreviewWidth
                        height: caption.y + caption.height
                        readonly property bool lifted: shelf.editor.dragging
                            && shelf.editor.carried?.kind === modelData.kind && !shelf.editor.carried?.output

                        Item {
                            id: thumbnail
                            width: parent.width
                            height: width * tile.cardHeight / tile.cardWidth

                            WidgetCard {
                                anchors.centerIn: parent
                                width: tile.cardWidth
                                height: tile.cardHeight
                                kind: tile.modelData.kind
                                player: shelf.editor.player
                                statistics: shelf.editor.statistics
                                spectrum: shelf.editor.spectrum
                                lyricsSource: shelf.editor.lyricsSource
                                lyricsPosition: shelf.editor.lyricsPosition
                                opacity: tile.lifted ? 0.45 : 1
                                scale: thumbnail.width / width * (pointer.pressed && !Motion.reducedMotion ? Motion.controlPressScale : 1)
                                Behavior on opacity { NumberAnimation { duration: Motion.controlFeedbackDuration } }
                                Behavior on scale {
                                    NumberAnimation { duration: Motion.controlFeedbackDuration; easing.type: Motion.incomingEasing }
                                }
                            }
                        }

                        MouseArea {
                            id: pointer
                            anchors.fill: thumbnail
                            preventStealing: true
                            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                            property point start
                            property bool moved: false
                            function globalPoint(x: real, y: real): point {
                                const local = mapToItem(null, x, y);
                                return Qt.point(shelf.windowOrigin.x + local.x, shelf.windowOrigin.y + local.y);
                            }
                            onPressed: mouse => {
                                start = globalPoint(mouse.x, mouse.y);
                                moved = false;
                            }
                            onPositionChanged: mouse => {
                                if (!pressed) return;
                                const point = globalPoint(mouse.x, mouse.y);
                                if (!moved && Math.hypot(point.x - start.x, point.y - start.y) >= Tokens.widgetGrid / 3) {
                                    moved = true;
                                    shelf.editor.beginLibrary(tile.modelData.kind, start);
                                }
                                if (moved) shelf.editor.move(point);
                            }
                            onReleased: mouse => {
                                if (moved) shelf.editor.release(globalPoint(mouse.x, mouse.y));
                            }
                            onCanceled: if (moved) shelf.editor.cancel()
                        }

                        SettingsButton {
                            id: caption
                            y: thumbnail.height + Tokens.grid
                            width: tile.width
                            height: Tokens.widgetShelfControlHeight
                            alignment: Text.AlignLeft
                            sharedSelection: true
                            text: tile.modelData.title
                            Accessible.name: "Add " + text
                            onClicked: shelf.editor.add(tile.modelData.kind, shelf.outputName)
                            onActiveFocusChanged: {
                                if (!activeFocus) return;
                                if (tile.x < rail.contentX) rail.contentX = tile.x;
                                else if (tile.x + tile.width > rail.contentX + rail.width)
                                    rail.contentX = tile.x + tile.width - rail.width;
                            }
                        }
                    }
                }
            }
        }
        Text {
            Layout.fillWidth: true
            text: "Drag a widget onto the desktop, or select its name to add it"
            horizontalAlignment: Text.AlignHCenter
            color: Theme.fgDim
            font.family: Tokens.fontFamily
            font.pixelSize: Tokens.fontCaption
            elide: Text.ElideRight
        }
    }
}
