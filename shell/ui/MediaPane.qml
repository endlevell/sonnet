import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Templates as T
import Quickshell.Services.Mpris
import Quickshell.Widgets
import "../core"

Item {
    id: root
    objectName: "islandMediaPane"
    required property bool opened
    required property bool reducedMotion
    required property MprisPlayer playingPlayer
    property bool glance: false
    property real visiblePageHeight: height
    property string detailPane: ""
    readonly property bool lyricsShown: detailPane === "lyrics"
    readonly property bool queueShown: detailPane === "queue"
    readonly property bool visualizerShown: detailPane === "visualizer"
    property real lyricsReveal: lyricsShown ? 1 : 0
    property real queueReveal: queueShown ? 1 : 0
    property real visualizerReveal: visualizerShown ? 1 : 0
    readonly property real compactPageHeight: Tokens.mediaPlayerInset * 2 + controls.implicitHeight
        + Tokens.mediaBackdropInset + Tokens.controlGap + actions.implicitHeight
    readonly property real preferredPageHeight: detailPane ? Tokens.controlPageHeight : compactPageHeight
    signal openRequested()
    property MprisPlayer lastPlaying: null
    readonly property MprisPlayer player: playingPlayer
        ?? (Mpris.players.values.includes(lastPlaying) ? lastPlaying : Mpris.players.values[0]) ?? null
    readonly property bool playing: player?.isPlaying ?? false
    readonly property string artworkUrl: player?.trackArtUrl ?? ""
    readonly property bool effectsAvailable: GraphicsInfo.api !== GraphicsInfo.Software && GraphicsInfo.api !== GraphicsInfo.Unknown
    readonly property real length: playback.length
    readonly property real elapsed: playback.elapsed
    property MprisPlayer seekPlayer: null
    property int seekTrack: -1

    function timestamp(seconds: int): string {
        const minutes = Math.floor(seconds / 60);
        return minutes + ":" + String(seconds % 60).padStart(2, "0");
    }

    function singleLine(text: string): string {
        return text.replace(/\s+/g, " ").trim();
    }

    function seek(seconds: real): void {
        if (player?.canSeek && length > 0) player.position = Math.max(0, Math.min(length, seconds));
    }

    function togglePlayback(): void {
        if (player?.canTogglePlaying) player.togglePlaying();
    }

    onPlayingPlayerChanged: if (playingPlayer) lastPlaying = playingPlayer
    Component.onCompleted: if (playingPlayer) lastPlaying = playingPlayer

    MediaPlayback {
        id: playback
        player: root.player
        opened: root.opened
    }

    DetailTransition on lyricsReveal {}
    DetailTransition on queueReveal {}
    DetailTransition on visualizerReveal {}

    component DetailTransition: Behavior {
        enabled: !root.reducedMotion
        NumberAnimation {
            duration: Math.round(Motion.mediaDetailTransition / Motion.timeScale)
            easing.type: Motion.incomingEasing
        }
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.glance
        cursorShape: Qt.PointingHandCursor
        onClicked: root.openRequested()
    }

    Loader {
        id: backdrop
        objectName: "mediaBackdrop"
        anchors.fill: controls
        anchors.margins: -Tokens.mediaBackdropInset
        active: !root.glance
        opacity: 1 - (1 - Tokens.mediaBackdropLyricsOpacity) * Math.max(root.lyricsReveal, root.queueReveal, root.visualizerReveal)
        sourceComponent: root.effectsAvailable ? blurredBackdrop : flatBackdrop
    }

    Item {
        id: detailViewport
        anchors.top: parent.top
        anchors.topMargin: Tokens.mediaPlayerInset - Tokens.mediaBackdropInset
        anchors.left: backdrop.left
        anchors.right: backdrop.right
        height: Math.max(0, backdrop.y - y - Tokens.controlGap)
        clip: true
        readonly property real detailHeight: Math.max(0, Tokens.controlPageHeight - root.compactPageHeight - Tokens.controlGap)
        DetailLoader {
            selected: root.lyricsShown
            reveal: root.lyricsReveal
            sourceComponent: MediaLyrics {
                lyricsSource: MediaLyricsSource { track: playback.track }
                position: root.length > 0 ? root.elapsed : -1
                reducedMotion: root.reducedMotion
            }
        }
        DetailLoader {
            selected: root.queueShown
            reveal: root.queueReveal
            sourceComponent: MediaQueue {
                opened: root.opened && root.queueShown
                reducedMotion: root.reducedMotion
                playerName: root.player?.dbusName ?? ""
                trackId: root.player?.uniqueId ?? -1
                canControl: root.player?.canControl ?? false
            }
        }
        DetailLoader {
            selected: root.visualizerShown
            reveal: root.visualizerReveal
            sourceComponent: MediaVisualizer {
                opened: root.opened && root.visualizerShown
                playing: root.playing
                reducedMotion: root.reducedMotion
            }
        }
    }

    component DetailLoader: Loader {
        id: detail
        required property bool selected
        required property real reveal
        width: parent.width
        // Keep content at its final size while the island reveals the viewport.
        height: detailViewport.detailHeight
        active: selected || reveal > 0
        enabled: selected
        opacity: reveal
        transform: Translate { y: root.reducedMotion ? 0 : Tokens.mediaEntranceTravel * (1 - detail.reveal) }
    }

    GridLayout {
        id: controls
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: root.glance ? parent.top : undefined
        anchors.bottom: root.glance ? parent.bottom : undefined
        y: root.glance ? 0 : actions.y - height - Tokens.mediaBackdropInset - Tokens.controlGap
        anchors.margins: root.glance ? Tokens.mediaGlanceInset : Tokens.mediaPlayerInset
        anchors.leftMargin: root.glance ? Tokens.mediaGlanceSideInset : Tokens.mediaPlayerInset
        anchors.rightMargin: anchors.leftMargin
        rowSpacing: root.glance ? 0 : Tokens.controlGap
        columnSpacing: root.glance ? Tokens.mediaGlanceGap : Tokens.controlGap

        Loader {
            objectName: "mediaCoverThumbnail"
            Layout.row: 0
            Layout.column: 0
            Layout.rowSpan: root.glance ? 2 : 1
            Layout.preferredWidth: root.glance ? Math.min(parent.height, Tokens.mediaGlanceTransport + Tokens.mediaGlanceSideInset)
                : Tokens.mediaCoverSize
            Layout.preferredHeight: Layout.preferredWidth
            opacity: artworkEntrance.opacity
            scale: root.reducedMotion ? 1 : Motion.mediaArtworkScale + (1 - Motion.mediaArtworkScale) * opacity
            SectionEntrance { id: artworkEntrance }
            sourceComponent: root.effectsAvailable ? roundedArtwork : plainArtwork
        }

        ColumnLayout {
            Layout.row: 0
            Layout.column: 1
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: root.glance ? 0 : Tokens.grid / 2
            opacity: metadataEntrance.opacity
            transform: Translate { y: metadataEntrance.offset }
            SectionEntrance { id: metadataEntrance; delay: Motion.mediaEntranceStagger }
            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.singleLine(root.player?.trackTitle ?? "") || root.singleLine(root.player?.identity ?? "No media playing")
                textFormat: Text.PlainText
                maximumLineCount: 1
                elide: Text.ElideRight
                color: Theme.fg
                font.family: Tokens.fontFamily
                font.pixelSize: root.glance ? Tokens.fontBody : Tokens.mediaTitle
                font.weight: Font.Bold
            }
            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: !root.player ? "Start playback in a media app."
                    : root.glance ? root.singleLine(root.player.trackArtist || root.player.identity)
                    : [root.singleLine(root.player.trackArtist || root.player.identity), root.singleLine(root.player.trackAlbum)]
                        .filter(Boolean).join(" · ")
                textFormat: Text.PlainText
                maximumLineCount: 1
                elide: Text.ElideRight
                color: Theme.fgDim
                font.family: Tokens.fontFamily
                font.pixelSize: root.glance ? Tokens.fontCaption : Tokens.fontBody
            }
        }

        ColumnLayout {
            Layout.row: 1
            Layout.column: root.glance ? 1 : 0
            Layout.columnSpan: root.glance ? 1 : 2
            Layout.fillWidth: true
            spacing: 0
            opacity: timelineEntrance.opacity
            transform: Translate { y: timelineEntrance.offset }
            SectionEntrance { id: timelineEntrance; delay: Motion.mediaEntranceStagger * 2 }
            T.Slider {
                id: timeline
                objectName: "mediaSeek"
                Layout.fillWidth: true
                Layout.preferredHeight: root.glance ? Tokens.mediaGlanceSeekTouch : Tokens.mediaSeekTouch
                enabled: !!root.player?.canSeek && root.length > 0
                hoverEnabled: true
                live: false
                to: Math.max(1, root.length)
                value: root.elapsed
                Accessible.name: "Playback position"
                function restore(): void { value = Qt.binding(() => root.elapsed); }
                onMoved: if (!pressed) { root.seek(value); restore(); }
                onPressedChanged: {
                    if (pressed) {
                        root.seekPlayer = root.player;
                        root.seekTrack = root.player?.uniqueId ?? -1;
                    } else {
                        if (root.seekPlayer === root.player && root.seekTrack === root.player?.uniqueId)
                            root.seek(value);
                        root.seekPlayer = null;
                        restore();
                    }
                }
                background: Item {
                    id: track
                    readonly property real stroke: root.glance ? Tokens.mediaGlanceSeekTrack : Tokens.mediaSeekTrack
                    readonly property real amplitude: root.glance ? Tokens.mediaSeekWaveAmplitude / 2 : Tokens.mediaSeekWaveAmplitude
                    readonly property real playedWidth: width * timeline.visualPosition
                    readonly property bool flowing: root.opened && root.playing && !root.reducedMotion
                        && playedWidth > stroke

                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: stroke + amplitude * 2

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        x: Math.max(0, track.playedWidth - height / 2)
                        width: track.width - x
                        height: track.stroke
                        radius: Math.min(width, height) / 2
                        color: Theme.surfaceHighest
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: track.playedWidth
                        height: track.stroke
                        radius: Math.min(width, height) / 2
                        color: Theme.accent
                        opacity: 1 - wave.opacity
                    }
                    Loader {
                        id: wave
                        objectName: "mediaSeekWave"
                        width: track.playedWidth
                        height: track.height
                        active: track.flowing || opacity > 0
                        opacity: track.flowing ? 1 : 0
                        Behavior on opacity {
                            enabled: root.opened && !root.reducedMotion
                            NumberAnimation {
                                duration: Math.round(Motion.controlFeedbackDuration / Motion.timeScale)
                                easing.type: Motion.incomingEasing
                            }
                        }
                        sourceComponent: Item {
                            Shape {
                                id: waveStrip
                                readonly property real wavelength: root.glance ? Tokens.mediaSeekWaveLength / 2 : Tokens.mediaSeekWaveLength
                                readonly property real span: Math.ceil(track.width / wavelength + 1) * wavelength
                                readonly property real capRadius: track.stroke / 2
                                property real phase: wavelength
                                x: -phase
                                width: span
                                height: track.height
                                preferredRendererType: Shape.CurveRenderer
                                ShapePath {
                                    strokeColor: Theme.accent
                                    strokeWidth: track.stroke
                                    fillColor: "transparent"
                                    capStyle: ShapePath.RoundCap
                                    // Trim the stroke itself so the moving ends keep their caps.
                                    trim.start: (waveStrip.phase + waveStrip.capRadius) / waveStrip.span
                                    trim.end: (waveStrip.phase + Math.max(waveStrip.capRadius, track.playedWidth - waveStrip.capRadius)) / waveStrip.span
                                    PathSvg {
                                        path: {
                                            const sixth = waveStrip.wavelength / 6;
                                            const peak = track.amplitude * 4 / 3;
                                            const period = ` c ${sixth} ${-peak} ${sixth * 2} ${-peak} ${sixth * 3} 0`
                                                + ` c ${sixth} ${peak} ${sixth * 2} ${peak} ${sixth * 3} 0`;
                                            return `M 0 ${waveStrip.height / 2}` + period.repeat(Math.ceil(waveStrip.width / waveStrip.wavelength));
                                        }
                                    }
                                }
                                NumberAnimation on phase {
                                    from: waveStrip.wavelength
                                    to: 0
                                    loops: Animation.Infinite
                                    duration: Math.round(Motion.mediaSeekWavePeriod / Motion.timeScale)
                                    running: root.opened && !root.reducedMotion
                                }
                            }
                        }
                    }
                }
                handle: Rectangle {
                    x: timeline.visualPosition * (timeline.width - width)
                    anchors.verticalCenter: parent.verticalCenter
                    width: root.glance ? Tokens.mediaSeekHandle / 2 : Tokens.mediaSeekHandle
                    height: width
                    radius: width / 2
                    visible: timeline.enabled
                    color: timeline.visualFocus ? Theme.accent : Theme.fg
                    scale: timeline.pressed || timeline.visualFocus ? Motion.mediaSeekFocusScale : 1
                    Behavior on scale {
                        enabled: !root.reducedMotion
                        NumberAnimation { duration: Motion.controlFeedbackDuration; easing.type: Motion.incomingEasing }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                visible: !root.glance
                TimeLabel {
                    Layout.fillWidth: true
                    text: !root.glance && root.length > 0 ? root.timestamp(Math.floor(timeline.pressed ? timeline.value : root.elapsed)) : "—"
                }
                TimeLabel { text: !root.glance && root.length > 0 ? root.timestamp(Math.floor(root.length)) : "—" }
            }
        }

        RowLayout {
            Layout.row: root.glance ? 0 : 2
            Layout.column: root.glance ? 2 : 0
            Layout.columnSpan: root.glance ? 1 : 2
            Layout.rowSpan: root.glance ? 2 : 1
            Layout.alignment: Qt.AlignHCenter
            spacing: root.glance ? Tokens.grid / 2 : Tokens.grid
            opacity: transportEntrance.opacity
            transform: Translate { y: transportEntrance.offset }
            SectionEntrance { id: transportEntrance; delay: Motion.mediaEntranceStagger * 3 }
            Transport {
                visible: !root.glance
                text: "Shuffle"
                marked: root.player?.shuffle ?? false
                enabled: !!root.player?.shuffleSupported && root.player.canControl
                iconAsset: "media/shuffle.svg"
                onClicked: root.player.shuffle = !root.player.shuffle
            }
            Transport {
                text: "Previous track"
                enabled: root.player?.canGoPrevious ?? false
                iconAsset: "media/previous.svg"
                onClicked: root.player.previous()
            }
            Transport {
                text: root.playing ? "Pause" : "Play"
                prominent: true
                enabled: root.player?.canTogglePlaying ?? false
                iconAsset: root.playing ? "media/pause.svg" : "media/play.svg"
                onClicked: root.togglePlayback()
            }
            Transport {
                text: "Next track"
                enabled: root.player?.canGoNext ?? false
                iconAsset: "media/next.svg"
                onClicked: root.player.next()
            }
            Transport {
                visible: !root.glance
                text: !(root.player?.loopSupported ?? false) ? "Repeat"
                    : root.player.loopState === MprisLoopState.Track ? "Repeat track"
                    : root.player.loopState === MprisLoopState.Playlist ? "Repeat playlist" : "Repeat off"
                marked: !!root.player && root.player.loopState !== MprisLoopState.None
                enabled: !!root.player?.loopSupported && root.player.canControl
                iconAsset: "media/repeat.svg"
                onClicked: root.player.loopState = root.player.loopState === MprisLoopState.None ? MprisLoopState.Playlist
                    : root.player.loopState === MprisLoopState.Playlist ? MprisLoopState.Track : MprisLoopState.None
            }
        }
    }

    RowLayout {
        id: actions
        objectName: "mediaActions"
        anchors.left: controls.left
        anchors.right: controls.right
        y: Math.max(root.compactPageHeight, root.visiblePageHeight) - Tokens.mediaPlayerInset - height
        visible: !root.glance
        spacing: Tokens.grid
        opacity: actionsEntrance.opacity
        transform: Translate { y: actionsEntrance.offset }
        SectionEntrance { id: actionsEntrance; delay: Motion.mediaEntranceStagger * 4 }

        ActionButton {
            text: "Lyrics"
            iconAsset: "media/lyrics.svg"
            checkable: true
            checked: root.lyricsShown
            marked: checked
            onToggled: root.detailPane = checked ? "lyrics" : ""
        }
        ActionButton {
            text: "Queue"
            iconAsset: "media/queue.svg"
            checkable: true
            checked: root.queueShown
            marked: checked
            onToggled: root.detailPane = checked ? "queue" : ""
        }
        ActionButton {
            text: "Visualizer"
            iconAsset: "media/visualizer.svg"
            checkable: true
            checked: root.visualizerShown
            marked: checked
            onToggled: root.detailPane = checked ? "visualizer" : ""
        }
    }

    Component {
        id: blurredBackdrop
        ClippingRectangle {
            radius: Tokens.radiusLarge
            color: Theme.surface
            Image {
                anchors.fill: parent
                source: root.artworkUrl
                asynchronous: true
                sourceSize: Qt.size(Tokens.mediaBackdropResolution, Tokens.mediaBackdropResolution)
                fillMode: Image.PreserveAspectCrop
                opacity: status === Image.Ready ? Tokens.mediaBackdropOpacity : 0
                layer.enabled: status === Image.Ready
                layer.textureSize: Qt.size(Tokens.mediaBackdropResolution, Tokens.mediaBackdropResolution)
                layer.effect: MultiEffect {
                    autoPaddingEnabled: false
                    blurEnabled: true
                    blurMax: Tokens.mediaBackdropBlurMax
                    blur: 1
                }
                Behavior on opacity {
                    enabled: !root.reducedMotion
                    NumberAnimation { duration: Motion.incomingDuration; easing.type: Motion.incomingEasing }
                }
            }
        }
    }

    Component {
        id: flatBackdrop
        Rectangle {
            radius: Tokens.radiusLarge
            color: Theme.surface
        }
    }

    Component {
        id: roundedArtwork
        ClippingRectangle {
            radius: Tokens.radiusMedium
            color: Theme.surface
            Artwork { anchors.fill: parent }
        }
    }

    Component {
        id: plainArtwork
        Rectangle {
            color: Theme.surface
            clip: true
            Artwork { anchors.fill: parent }
        }
    }

    component Artwork: Item {
        AssetIcon {
            anchors.centerIn: parent
            width: root.glance ? parent.width / 2 : Tokens.mediaFallback
            height: width
            asset: "settings/media.svg"
            tint: Theme.fgDim
            visible: image.status !== Image.Ready
        }
        Image {
            id: image
            anchors.fill: parent
            source: root.artworkUrl
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(Tokens.mediaCoverSize * 2, Tokens.mediaCoverSize * 2)
            opacity: status === Image.Ready ? 1 : 0
            visible: opacity > 0
            Behavior on opacity {
                enabled: !root.reducedMotion
                NumberAnimation { duration: Motion.incomingDuration; easing.type: Motion.incomingEasing }
            }
        }
    }

    component TimeLabel: Text {
        color: Theme.fgDim
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.fontCaption
        font.features: { "tnum": 1 }
    }

    component SectionEntrance: QtObject {
        id: section
        property int delay: 0
        property real progress: 0
        readonly property real offset: root.reducedMotion ? 0 : Tokens.mediaEntranceTravel * (1 - progress)
        readonly property real opacity: root.reducedMotion ? 1 : progress

        property Connections lifecycle: Connections {
            target: root
            function onOpenedChanged(): void {
                entrance.stop();
                if (root.opened && !root.reducedMotion) {
                    section.progress = 0;
                    entrance.start();
                }
            }
            function onReducedMotionChanged(): void {
                if (root.reducedMotion) {
                    entrance.stop();
                    section.progress = 1;
                }
            }
        }
        Component.onCompleted: {
            if (root.opened && !root.reducedMotion) entrance.start();
            else if (root.reducedMotion) progress = 1;
        }
        property SequentialAnimation animation: SequentialAnimation {
            id: entrance
            PauseAnimation { duration: section.delay }
            NumberAnimation {
                target: section
                property: "progress"
                from: 0
                to: 1
                duration: Motion.incomingDuration
                easing.type: Motion.incomingEasing
            }
        }
    }

    component MediaButton: T.Button {
        id: button
        required property string iconAsset
        property bool marked: false
        property bool prominent: false
        property color foreground: !enabled ? Theme.fgFaint : prominent && !root.glance ? Theme.bg
            : marked || hovered ? Theme.accent : Theme.fg

        hoverEnabled: true
        Accessible.name: text
        scale: down && !root.reducedMotion ? Motion.controlPressScale : 1
        Behavior on scale {
            enabled: !root.reducedMotion
            NumberAnimation { duration: Motion.controlFeedbackDuration; easing.type: Motion.incomingEasing }
        }
        background: Rectangle {
            radius: height / 2
            color: button.prominent && button.enabled && !root.glance ? Theme.accent
                : button.down || button.hovered || button.marked || button.visualFocus ? Theme.surfaceHighest
                : root.glance ? "transparent" : Theme.surface
            border.width: button.visualFocus ? Tokens.hairline : 0
            border.color: button.prominent && !root.glance ? Theme.fg : Theme.accent
            Behavior on color {
                enabled: !root.reducedMotion
                ColorAnimation { duration: Motion.controlFeedbackDuration }
            }
        }
    }

    component Transport: MediaButton {
        id: transport
        implicitWidth: root.glance ? Tokens.mediaGlanceTransport
            : prominent ? Tokens.mediaTransportPrimary : Tokens.mediaTransport
        implicitHeight: implicitWidth
        contentItem: Item {
            AssetIcon {
                anchors.centerIn: parent
                width: root.glance ? Tokens.mediaActionIcon : Tokens.captureGlyphSize
                height: width
                asset: transport.iconAsset
                tint: transport.foreground
            }
        }
    }

    component ActionButton: MediaButton {
        id: preview
        Layout.fillWidth: true
        implicitHeight: Tokens.mediaActionHeight
        contentItem: Item {
            implicitWidth: actionLabel.implicitWidth + Tokens.mediaActionIcon + Tokens.grid * 3
            Row {
                anchors.centerIn: parent
                width: Math.min(parent.width, actionLabel.implicitWidth + Tokens.mediaActionIcon + spacing)
                spacing: Tokens.grid
                AssetIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Tokens.mediaActionIcon
                    height: width
                    asset: preview.iconAsset
                    tint: preview.foreground
                }
                Text {
                    id: actionLabel
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, Math.max(0, parent.width - Tokens.mediaActionIcon - Tokens.grid))
                    text: preview.text
                    color: preview.foreground
                    font.family: Tokens.fontFamily
                    font.pixelSize: Tokens.fontCaption
                    elide: Text.ElideRight
                }
            }
        }
    }
}
