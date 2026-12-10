import QtQuick
import QtQuick.Controls.Basic as Controls
import "../core"

Item {
    id: root
    objectName: "mediaLyrics"
    required property MediaLyricsSource lyricsSource
    required property real position
    required property bool reducedMotion

    property bool desktopStyle: false
    property string lyricStyle: "karaoke"
    property string displayFont: Tokens.fontDisplay
    readonly property real desktopScale: Math.min(width / Tokens.widgetLyricsWidth, height / Tokens.widgetLyricsHeight)
    readonly property int lyricFontSize: desktopStyle
        ? Math.max(Tokens.fontBody, Math.round(Tokens.widgetLyricsFont * Math.min(1, desktopScale)
            * (lyricStyle === "cascade" ? Tokens.widgetLyricsCascadeSize : 1)))
        : Tokens.mediaLyricsFont
    readonly property var track: lyricsSource?.track ?? null
    readonly property var lyrics: lyricsSource?.lyrics ?? null
    readonly property var lines: lyrics?.lines ?? []
    readonly property color verseTint: Qt.tint(Theme.surface,
        Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, Tokens.mediaLyricsTintAlpha))
    readonly property bool tracking: lyrics?.synced === true && position >= 0
    readonly property int positionStep: tracking ? Math.floor(position * 10) : -1
    readonly property int activeLine: {
        if (positionStep < 0) return -1;
        let first = 0;
        let end = lines.length;
        while (first < end) {
            const middle = (first + end) >> 1;
            if (Math.ceil(lines[middle].time * 10) <= positionStep) first = middle + 1;
            else end = middle;
        }
        return first - 1;
    }

    onActiveLineChanged: Qt.callLater(verse.followLine)

    Rectangle {
        anchors.fill: parent
        visible: !root.desktopStyle
        radius: Tokens.radiusLarge
        gradient: Gradient {
            GradientStop { position: 0; color: root.verseTint }
            GradientStop { position: 1; color: Theme.surface }
        }
    }

    ListView {
        id: verse
        objectName: "mediaLyricsLines"
        anchors.fill: parent
        anchors.leftMargin: Tokens.mediaLyricsInset
        anchors.rightMargin: Tokens.mediaLyricsInset
        visible: count > 0
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        keyNavigationEnabled: false
        activeFocusOnTab: visible
        Accessible.name: "Song lyrics"
        spacing: root.desktopStyle && root.lyricStyle === "cascade" ? Tokens.widgetLyricsCascadeGap : Tokens.mediaLyricsGap
        model: root.lines
        header: Item { height: root.tracking ? verse.height / 2 : Tokens.mediaLyricsInset }
        footer: Item { height: root.tracking ? verse.height / 2 : Tokens.mediaLyricsInset }
        onCountChanged: Qt.callLater(followLine)
        onDraggingChanged: if (dragging) follow.stop()
        Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }
        Keys.onUpPressed: contentY = Math.max(originY, contentY - root.lyricFontSize)
        Keys.onDownPressed: contentY = Math.min(Math.max(originY, originY + contentHeight - height), contentY + root.lyricFontSize)
        onWidthChanged: if (root.desktopStyle) Qt.callLater(followLine)
        onHeightChanged: if (root.desktopStyle) Qt.callLater(followLine)

        function followLine(): void {
            const index = root.activeLine;
            if (index < 0 || index >= count || dragging || flicking) return;
            follow.stop();
            const item = itemAtIndex(index);
            if (root.reducedMotion || !item) {
                positionViewAtIndex(index, ListView.Center);
                return;
            }
            follow.from = contentY;
            follow.to = Math.max(originY, Math.min(originY + contentHeight - height, item.y + (item.height - height) / 2));
            follow.start();
        }
        NumberAnimation {
            id: follow
            target: verse
            property: "contentY"
            duration: Math.round((root.desktopStyle ? Motion.widgetLyricsFollow : Motion.mediaLyricsFollow) / Motion.timeScale)
            easing.type: root.desktopStyle ? Motion.widgetLyricsFollowEasing : Motion.incomingEasing
        }

        delegate: MediaLyricLine {
            required property int index
            required property var modelData
            width: verse.width - Tokens.grid
            text: modelData.text
            timed: root.tracking
            distance: index - root.activeLine
            elapsed: current && wordReveal ? root.position - modelData.time : 0
            duration: timed ? (root.lines[index + 1]?.time ?? root.track?.duration ?? 0) - modelData.time : 0
            reducedMotion: root.reducedMotion
            scrolling: verse.moving
            desktopStyle: root.desktopStyle
            lyricStyle: root.lyricStyle
            alternatePalette: root.desktopStyle && index % 2 !== 0
            viewportOpacity: {
                if (!desktopStyle || current || height <= 0) return 1;
                const visibleHeight = Math.min(y + height, verse.contentY + verse.height) - Math.max(y, verse.contentY);
                const fraction = Math.max(0, Math.min(1, visibleHeight / Math.min(height, Math.max(1, verse.height))));
                // Fade clipped neighbors against the wallpaper without painting an edge.
                return fraction * fraction;
            }
            displayFont: root.displayFont
            fontSize: root.lyricFontSize
        }
    }

    LyricEdge { anchors.top: verse.top; edgeColor: root.verseTint }
    LyricEdge { anchors.bottom: verse.bottom; edgeColor: Theme.surface; rotation: 180 }

    component LyricEdge: Rectangle {
        id: edge
        required property color edgeColor
        anchors.left: verse.left
        anchors.right: verse.right
        height: Tokens.mediaLyricsFade
        visible: verse.visible && !root.desktopStyle
        gradient: Gradient {
            GradientStop { position: 0; color: edge.edgeColor }
            GradientStop { position: 1; color: "transparent" }
        }
    }

    Column {
        anchors.centerIn: parent
        width: parent.width - Tokens.mediaLyricsInset * 2
        visible: !verse.visible
        spacing: Tokens.grid * 2
        Text {
            width: parent.width
            text: root.lyricsSource?.loading ? "Finding lyrics…" : root.lyricsSource?.failed ? "Couldn’t load lyrics"
                : root.lyrics?.instrumental ? "Instrumental track"
                : root.track?.title ? "No lyrics found for this track" : "Play a track to see its lyrics"
            color: root.desktopStyle ? Theme.accent : Theme.fgDim
            font.family: root.desktopStyle ? root.displayFont : Tokens.fontFamily
            font.weight: root.desktopStyle ? Font.Black : Font.Normal
            font.pixelSize: root.desktopStyle ? Tokens.widgetLyricsStatusFont : Tokens.fontBody
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
        }
        Controls.Button {
            id: retry
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.lyricsSource?.failed ?? false
            text: "Try again"
            font.family: Tokens.fontFamily
            font.pixelSize: Tokens.fontBody
            onClicked: root.lyricsSource?.load()
            background: Rectangle {
                radius: height / 2
                color: retry.down || retry.hovered || retry.visualFocus ? Theme.surfaceHighest : Theme.surfaceRaised
                border.width: retry.visualFocus ? Tokens.hairline : 0
                border.color: Theme.accent
            }
            contentItem: Text {
                text: retry.text
                font: retry.font
                color: Theme.fg
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
        }
    }
}
