import QtQuick
import QtQuick.Layouts
import "../../core"

Item {
    id: root
    property string label: ""
    property string description: ""
    property bool divider: false
    property bool stacked: false
    default property alias controls: control.data
    readonly property alias controlWidth: control.width
    readonly property bool containsFocus: control.activeFocus
    implicitHeight: Math.max(root.stacked ? Tokens.settingsSliderHeight : Tokens.settingsRowHeight,
        layout.implicitHeight + Tokens.grid * 4)
    signal focused()
    onContainsFocusChanged: { if (containsFocus) focused(); }

    GridLayout {
        id: layout
        anchors { fill: parent; leftMargin: Tokens.grid * 3; rightMargin: Tokens.grid * 3 }
        columns: root.stacked ? 1 : 2
        columnSpacing: Tokens.grid * 3
        rowSpacing: 0
        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: root.stacked ? parent.width : parent.width / 2
            Layout.alignment: Qt.AlignVCenter
            spacing: Tokens.grid
            Text {
                Layout.fillWidth: true
                visible: !root.stacked
                text: root.label
                color: Theme.fg
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.settingsLabelFont
                font.weight: Font.Medium
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
            }
            Text {
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.description
                color: Theme.fgDim
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.settingsCaptionFont
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
            }
        }
        FocusScope {
            id: control
            Layout.fillWidth: root.stacked
            Layout.preferredWidth: root.stacked ? parent.width : Math.min(Tokens.settingsFieldWidth, parent.width * 0.45)
            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
            implicitHeight: childrenRect.height
            focus: true
        }
    }
    Rectangle {
        visible: root.divider
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Tokens.grid * 3 }
        anchors.bottomMargin: 0
        height: Tokens.hairline
        color: Theme.surfaceHighest
    }
}
