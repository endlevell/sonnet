import QtQuick
import QtQuick.Controls.Basic as Controls
import "../../core"

Controls.ComboBox {
    id: root
    required property string label
    required property string current
    required property var choices
    property bool fontField: false
    signal edited(string value)
    model: choices
    editable: fontField
    currentIndex: choices.indexOf(current)
    implicitHeight: Tokens.settingsControlHeight
    leftPadding: 0
    rightPadding: Tokens.grid * 7
    font.family: Tokens.fontFamily
    font.pixelSize: Tokens.settingsCaptionFont
    hoverEnabled: true
    palette.text: Theme.fg
    palette.buttonText: Theme.fg
    palette.highlight: Theme.accent
    palette.highlightedText: Theme.bg
    palette.base: Theme.surfaceRaised
    Accessible.name: label
    onActivated: index => edited(textAt(index))
    onAccepted: {
        if (editText.trim().length > 0 && editText !== current)
            edited(editText.trim());
    }
    Component.onCompleted: { if (fontField) editText = current; }
    onCurrentChanged: { if (fontField && editText !== current) editText = current; }
    background: SettingsFieldSurface {
        focused: root.activeFocus || root.popup.visible
        hovered: root.hovered
        pressed: root.down
    }
    contentItem: Controls.TextField {
        text: root.editable ? root.editText : root.displayText
        font: root.font
        color: Theme.fg
        selectionColor: Theme.accent
        selectedTextColor: Theme.bg
        enabled: root.editable
        autoScroll: root.editable
        selectByMouse: true
        verticalAlignment: Text.AlignVCenter
        leftPadding: Tokens.grid * 2
        rightPadding: Tokens.grid
        background: null
        Keys.onDownPressed: event => {
            if (event.modifiers & Qt.AltModifier) {
                root.popup.open();
                event.accepted = true;
            } else {
                event.accepted = false;
            }
        }
    }
    indicator: Item {
        x: parent.width - width
        width: Tokens.grid * 7
        height: parent.height
        Text {
            anchors.centerIn: parent
            text: "⌄"
            color: root.popup.visible ? Theme.accent : Theme.fgDim
            rotation: root.popup.visible ? 180 : 0
            Behavior on rotation {
                enabled: !Motion.reducedMotion
                NumberAnimation { duration: Motion.settingsMenuIn; easing.type: Motion.settingsEaseOut }
            }
            Behavior on color { ColorAnimation { duration: Motion.settingsFeedback } }
            font.pixelSize: Tokens.settingsLabelFont
        }
        TapHandler {
            onTapped: {
                if (root.popup.visible) root.popup.close();
                else root.popup.open();
            }
        }
    }

    delegate: Controls.ItemDelegate {
        id: option
        required property int index
        required property string modelData
        width: root.width
        text: modelData
        highlighted: root.highlightedIndex === index
        font.family: root.fontField ? modelData : Tokens.fontFamily
        font.pixelSize: Tokens.settingsCaptionFont
        palette.text: Theme.fg
        palette.buttonText: Theme.fg
        palette.highlightedText: Theme.fg
        background: Rectangle {
            radius: Tokens.radiusSmall
            color: option.highlighted || option.hovered ? Theme.surfaceHighest : "transparent"
            Behavior on color { ColorAnimation { duration: Motion.settingsFeedback } }
        }
    }
    popup: Controls.Popup {
        transformOrigin: Item.Top
        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.settingsMenuIn; easing.type: Motion.settingsEaseOut }
                NumberAnimation {
                    property: "scale"
                    from: Motion.reducedMotion ? 1 : Motion.settingsMenuScale
                    to: 1
                    duration: Motion.settingsMenuIn
                    easing.type: Motion.settingsEaseOut
                }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; to: 0; duration: Motion.settingsMenuOut }
                NumberAnimation {
                    property: "scale"
                    to: Motion.reducedMotion ? 1 : Motion.settingsMenuScale
                    duration: Motion.settingsMenuOut
                    easing.type: Motion.settingsEaseIn
                }
            }
        }
        y: root.height + Tokens.grid
        width: root.width
        padding: Tokens.grid
        height: Math.min(implicitHeight, Tokens.settingsFieldWidth)
        background: Rectangle {
            radius: Tokens.radiusMedium
            color: Theme.surfaceRaised
            border.width: Tokens.hairline
            border.color: Theme.border
        }
        contentItem: ListView {
            clip: true
            implicitHeight: contentHeight
            model: root.popup.visible ? root.delegateModel : null
            currentIndex: root.highlightedIndex
            Controls.ScrollBar.vertical: Controls.ScrollBar {}
        }
    }
}
