import QtQuick
import "../../core"

SettingsButton {
    required property string label
    text: "Choose…  →"
    Accessible.name: label + ", choose"
}
