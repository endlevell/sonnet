import QtQuick
import Quickshell
import Quickshell.Wayland
import "../../core"

PanelWindow {
    id: window
    required property WidgetDesktop editor
    readonly property bool acceptsEditorInput: editor.editing && !editor.inputSuspended

    anchors.bottom: true
    implicitWidth: Math.min(screen.width, Tokens.widgetWidth + Tokens.controlInset * 4 + Motion.horizontalHeadroom * 2)
    implicitHeight: Tokens.widgetToolbarHeight + Motion.verticalHeadroom + Tokens.widgetGrid
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "sonnet-widgets"
    WlrLayershell.keyboardFocus: acceptsEditorInput ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    mask: Region {
        item: window.acceptsEditorInput ? toolbar : null
        radius: Tokens.radiusLarge
    }

    Shortcut {
        sequence: "Esc"
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: window.acceptsEditorInput
        onActivated: window.editor.dismiss()
    }

    WidgetToolbar {
        id: toolbar
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Tokens.widgetGrid
        opened: window.editor.editing
        snap: window.editor.snap
        canUndo: window.editor.undoLayout !== null && !window.editor.editRequest
        canClear: !window.editor.editRequest && window.editor.layout.some(widget => widget.output === window.screen.name)
        error: window.editor.error
        onUndo: window.editor.undo()
        onToggleSnap: window.editor.toggleSnap()
        onClear: window.editor.clear(window.screen.name)
        onClosed: window.editor.toolbarClosed(window.screen.name)
    }
}
