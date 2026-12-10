import QtQuick
import QtQuick.Layouts
import "../../core"

ColumnLayout {
    id: root
    required property string title
    property string description: ""
    property bool resettable: false
    default property alias rows: stack.data
    signal resetRequested()
    spacing: Tokens.grid * 2

    RowLayout {
        visible: root.title.length > 0 || root.description.length > 0 || root.resettable
        Layout.fillWidth: true
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.grid
            Text {
                Layout.fillWidth: true
                visible: root.title.length > 0
                text: root.title
                color: Theme.fgDim
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.settingsCaptionFont
                font.weight: Font.DemiBold
                Accessible.role: Accessible.Heading
            }
            Text {
                Layout.fillWidth: true
                visible: root.description.length > 0
                text: root.description
                color: Theme.fgDim
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.settingsCaptionFont
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
            }
        }
        SettingsButton {
            visible: root.resettable
            text: "Reset"
            Accessible.name: "Reset " + root.title.toLowerCase() + " motion"
            onClicked: root.resetRequested()
        }
    }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: stack.implicitHeight
        radius: Tokens.radiusMedium
        color: Theme.surface
        ColumnLayout {
            id: stack
            width: parent.width
            spacing: 0
        }
    }
}
