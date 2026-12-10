import QtQuick
import "../core"

QtObject {
    id: root
    required property bool listening
    readonly property var levels: listening ? AudioSpectrum.levels : []
    readonly property bool failed: listening && AudioSpectrum.failed

    onListeningChanged: AudioSpectrum.subscribe(root, listening)
    Component.onCompleted: AudioSpectrum.subscribe(root, listening)
    Component.onDestruction: AudioSpectrum.subscribe(root, false)
}
