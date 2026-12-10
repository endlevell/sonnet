import QtQuick
import Quickshell
import Quickshell.Services.Mpris

Scope {
    id: root
    required property MprisPlayer player
    required property bool opened

    readonly property bool playing: player?.isPlaying ?? false
    readonly property real length: player?.lengthSupported && player.positionSupported ? Math.max(0, player.length) : 0
    readonly property var track: player ? {
        title: player.trackTitle,
        artist: player.trackArtist,
        duration: Math.round(length),
        text: String(player.metadata["xesam:asText"] ?? "").slice(0, 8192)
    } : null
    property real elapsed: 0

    function refreshPosition(): void {
        positionMotion.stop();
        elapsed = length > 0 ? Math.max(0, Math.min(length, player.position)) : 0;
        if (opened && playing && length > elapsed && player.rate > 0) {
            positionMotion.duration = Math.max(1, Math.min(2147483647, Math.round((length - elapsed) * 1000 / player.rate)));
            positionMotion.restart();
        }
    }

    onOpenedChanged: refreshPosition()
    onPlayerChanged: refreshPosition()
    onPlayingChanged: refreshPosition()
    onLengthChanged: refreshPosition()
    Component.onCompleted: refreshPosition()
    Connections {
        target: root.player
        function onPositionChanged(): void { root.refreshPosition(); }
        function onPostTrackChanged(): void { root.refreshPosition(); }
        function onRateChanged(): void { root.refreshPosition(); }
    }
    NumberAnimation {
        id: positionMotion
        target: root
        property: "elapsed"
        to: root.length
    }
}
