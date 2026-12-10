import QtQuick
import QtQuick.Templates as T
import Quickshell
import Quickshell.Wayland
import "../../core"
import ".."

PanelWindow {
    id: window
    required property WidgetDesktop editor
    readonly property bool editing: editor.editing
    readonly property bool acceptsEditorInput: editing && !editor.inputSuspended
    readonly property bool carrying: editor.dragScreen === screen && editor.carried !== null
    property var interactiveRegions: []

    anchors { top: true; right: true; bottom: true; left: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "sonnet-widgets"
    WlrLayershell.keyboardFocus: acceptsEditorInput ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    mask: Region {
        regions: !window.editing || window.acceptsEditorInput ? window.interactiveRegions : []
    }
    onEditingChanged: Qt.callLater(rebuildMask)

    Shortcut {
        sequence: "Esc"
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: window.acceptsEditorInput
        onActivated: window.editor.dismiss()
    }

    function rebuildMask(): void {
        const regions = [];
        for (let i = 0; i < cards.count; ++i) {
            const card = cards.itemAt(i);
            if (card && (editing || card.modelData.kind === "music" || card.modelData.kind === "lyrics"))
                regions.push(card.inputRegion);
        }
        interactiveRegions = regions;
    }

    Item {
        id: desktop
        anchors.fill: parent
        clip: true

        IslandPane {
            anchors.fill: parent
            selected: window.editing
            fadeOnly: true
            reducedMotion: Motion.reducedMotion
            sourceComponent: Canvas {
                readonly property rect shelf: window.editor.libraryBox(window.screen)
                onShelfChanged: requestPaint()
                readonly property color dot: Qt.alpha(Theme.fg, 0.24)
                onDotChanged: requestPaint()
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onPaint: {
                    const context = getContext("2d");
                    context.clearRect(0, 0, width, height);
                    context.fillStyle = dot;
                    const step = Tokens.widgetGrid;
                    for (let y = step; y < height; y += step) {
                        for (let x = step; x < width; x += step)
                            if (y >= shelf.bottom || x < shelf.x || x >= shelf.right)
                                context.fillRect(x, y, Tokens.hairline, Tokens.hairline);
                    }
                }
            }
        }

        Repeater {
            id: cards
            model: ScriptModel {
                values: window.editor.layout.filter(widget => widget.output === window.screen.name)
                objectProp: "key"
            }
            onItemAdded: Qt.callLater(window.rebuildMask)
            onItemRemoved: Qt.callLater(window.rebuildMask)
            delegate: Item {
                id: placed
                required property var modelData
                readonly property rect savedBox: window.editor.bounds(modelData, window.screen)
                readonly property rect box: window.editing ? window.editor.editBox(savedBox, window.screen) : savedBox
                readonly property bool carried: window.editor.carried?.key === modelData.key
                property Region inputRegion: Region { item: placed; radius: Tokens.widgetRadius }
                objectName: "placedDesktopWidget"
                x: box.x
                y: box.y
                width: box.width
                height: box.height

                // Keep the grab owner mounted even while its proxy is drawn elsewhere.
                WidgetCard {
                    anchors.fill: parent
                    visible: !placed.carried
                    kind: placed.modelData.kind
                    player: window.editor.player
                    statistics: window.editor.statistics
                    spectrum: window.editor.spectrum
                    lyricsSource: window.editor.lyricsSource
                    lyricsPosition: window.editor.lyricsPosition
                    interactive: !window.editing
                }
                Rectangle {
                    anchors.fill: parent
                    visible: window.editing && !placed.carried
                    color: "transparent"
                    radius: Tokens.widgetRadius
                    border.color: Qt.alpha(Theme.accent, 0.65)
                    border.width: Tokens.hairline
                }
                DragArea {
                    anchors.fill: parent
                    enabled: window.editing
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    onDragStarted: point => window.editor.beginPlaced(placed.modelData, window.screen, point, false)
                }
                T.AbstractButton {
                    visible: window.editing && !placed.carried
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Tokens.grid
                    width: Tokens.controlIconButton
                    height: width
                    text: "Remove widget"
                    Accessible.name: text
                    hoverEnabled: true
                    onClicked: window.editor.remove(placed.modelData.key)
                    background: Rectangle {
                        radius: width / 2
                        color: parent.hovered ? Theme.accent : Theme.surfaceHighest
                    }
                    contentItem: AssetIcon { asset: "ui/dismiss.svg"; tint: parent.hovered ? Theme.bg : Theme.fg }
                }
                Rectangle {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: Tokens.grid
                    visible: window.editing && (!placed.carried || window.editor.resizing)
                    width: Tokens.grid * 3
                    height: width
                    radius: Tokens.grid
                    color: Theme.accent
                    DragArea {
                        anchors.fill: parent
                        cursorShape: Qt.SizeFDiagCursor
                        onDragStarted: point => window.editor.beginPlaced(placed.modelData, window.screen, point, true)
                    }
                }
            }
        }

        Rectangle {
            id: dropGuide
            readonly property rect box: window.editor.targetBox
            readonly property bool tracking: window.carrying && !window.editor.settling
            visible: opacity > 0
            opacity: tracking ? 1 : 0
            x: box.x
            y: box.y
            width: box.width
            height: box.height
            radius: Tokens.widgetRadius
            border.width: Tokens.hairline
            border.color: Theme.accent
            color: Qt.alpha(Theme.accent, 0.12)
            Behavior on opacity {
                enabled: !Motion.reducedMotion
                NumberAnimation { duration: Motion.controlFeedbackDuration; easing.type: Motion.incomingEasing }
            }
            Behavior on x {
                enabled: dropGuide.tracking && dropGuide.opacity === 1 && !Motion.reducedMotion
                NumberAnimation { duration: Motion.controlFeedbackDuration; easing.type: Motion.incomingEasing }
            }
            Behavior on y {
                enabled: dropGuide.tracking && dropGuide.opacity === 1 && !Motion.reducedMotion
                NumberAnimation { duration: Motion.controlFeedbackDuration; easing.type: Motion.incomingEasing }
            }
        }
    }

    component DragArea: MouseArea {
        id: handle
        property point start
        property bool moved: false
        signal dragStarted(point point)
        preventStealing: true

        function globalPoint(x: real, y: real): point {
            const local = mapToItem(desktop, x, y);
            return Qt.point(window.screen.x + local.x, window.screen.y + local.y);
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
                dragStarted(start);
            }
            if (moved) window.editor.move(point);
        }
        onReleased: mouse => { if (moved) window.editor.release(globalPoint(mouse.x, mouse.y)); }
        onCanceled: if (moved) window.editor.cancel()
    }
}
