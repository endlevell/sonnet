import QtQuick
import QtQuick.Controls.Basic as Controls
import "../../core"

Controls.TextField {
    id: root
    required property string label
    required property string current
    signal edited(string value)
    text: current
    onCurrentChanged: { if (text !== current) text = current; }
    onAccepted: {
        if (text.trim() !== current) edited(text.trim());
    }
    implicitHeight: Tokens.settingsControlHeight
    color: Theme.fg
    selectionColor: Theme.accent
    selectedTextColor: Theme.bg
    selectByMouse: true
    maximumLength: 120
    font.family: Tokens.fontFamily
    font.pixelSize: Tokens.settingsCaptionFont
    Accessible.name: label
    hoverEnabled: true
    background: SettingsFieldSurface {
        focused: root.activeFocus
        hovered: root.hovered
    }
}
