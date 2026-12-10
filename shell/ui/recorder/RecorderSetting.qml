import QtQuick
import "../../core"

Item {
    id: root
    required property string label
    required property string keyName
    required property var choices
    required property var fallback
    readonly property var selected: Settings.value("recorder." + keyName, fallback)
    readonly property int selectedIndex: choices.findIndex(choice => choice.id === selected)
    readonly property string display: choices[selectedIndex]?.label ?? (String(selected) || "Unavailable")
    signal changed(string key, var value)
    implicitHeight: Tokens.recorderRow

    function step(direction: int): void {
        if (choices.length < 1)
            return;
        const next = selectedIndex < 0 ? 0 : (selectedIndex + direction + choices.length) % choices.length;
        changed(keyName, choices[next].id);
    }

    Text {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width * 0.38
        elide: Text.ElideRight
        text: root.label
        color: Theme.fg
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.fontBody
    }

    Rectangle {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width * 0.61
        height: Math.min(width, root.height - Tokens.spacing)
        radius: Tokens.radiusMedium
        color: Theme.surface

        RecorderButton {
            id: back
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(Tokens.recorderButton, parent.height)
            glyph: "back"
            label: "Previous " + root.label
            enabled: root.choices.length > 1 || (root.selectedIndex < 0 && root.choices.length)
            opacity: enabled ? 1 : 0.22
            onClicked: root.step(-1)
        }
        Text {
            anchors.left: back.right
            anchors.right: forward.left
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideMiddle
            text: root.display
            color: Theme.fgDim
            font.family: Tokens.fontFamily
            font.pixelSize: Tokens.fontCaption
            Accessible.description: root.display
        }
        RecorderButton {
            id: forward
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: back.width
            glyph: "forward"
            label: "Next " + root.label
            enabled: back.enabled
            opacity: back.opacity
            onClicked: root.step(1)
        }
    }
}
