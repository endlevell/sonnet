import QtQuick
import QtQuick.Effects
import QtQuick.Templates as T
import Quickshell.Services.Mpris
import Quickshell.Widgets
import "../../core"
import ".."

Rectangle {
    id: card
    required property string kind
    property bool interactive: false
    property var statistics: ({})
    property MprisPlayer player: null
    property SpectrumFeed spectrum: null
    property MediaLyricsSource lyricsSource: null
    property real lyricsPosition: -1

    readonly property real contentScale: Math.min(width / Tokens.widgetWidth, height / Tokens.widgetHeight)
    readonly property bool portrait: height > width
    readonly property bool wide: width > height * Tokens.widgetWideRatio
    readonly property var weather: Daemon.glance?.weather ?? ({})
    readonly property var memory: statistics?.memory
    readonly property var load: statistics?.load
    readonly property color swatch: {
        switch (kind) {
        case "weather": return Theme.widgetWeather;
        case "calendar": return Theme.widgetCalendar;
        case "system": case "memory": return Theme.widgetSystem;
        case "music": case "visualizer": return Theme.widgetMedia;
        default: return Theme.accent;
        }
    }
    readonly property color tonal: Qt.tint(Theme.widgetLight, Qt.alpha(swatch, 0.58))
    readonly property color deep: Qt.tint(Theme.widgetDark, Qt.alpha(swatch, 0.24))
    readonly property color ink: Theme.fg
    readonly property color tonalInk: Theme.widgetInk(tonal)
    readonly property color deepInk: Theme.widgetInk(deep)
    radius: Tokens.widgetRadius
    color: kind === "clock" || kind === "lyrics" ? "transparent" : Theme.bg
    clip: true

    Loader {
        readonly property real layoutScale: card.kind === "clock" || card.kind === "lyrics" ? 1 : card.contentScale
        // Keep the default widget as the minimum layout canvas. Additional space
        // on the longer axis stays available. The clock and lyrics size their
        // own viewports at the final card size.
        width: layoutScale > 0 ? card.width / layoutScale : 0
        height: layoutScale > 0 ? card.height / layoutScale : 0
        scale: layoutScale
        transformOrigin: Item.TopLeft
        sourceComponent: {
            switch (card.kind) {
            case "clock": return clock;
            case "weather": return weatherView;
            case "calendar": return calendar;
            case "system": return system;
            case "memory": return memoryView;
            case "music": return music;
            case "lyrics": return lyricView;
            case "visualizer": return visualizer;
            default: return null;
            }
        }
    }

    component Label: Text {
        color: card.ink
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.fontBody
        font.weight: Font.Medium
        elide: Text.ElideRight
        textFormat: Text.PlainText
    }
    component Detail: Label { font.pixelSize: Tokens.fontCaption }
    component WidgetTypeface: FontLoader {
        source: Qt.resolvedUrl("fonts/Nunito-Black.ttf")
    }
    component Value: Label {
        property real displaySize: Tokens.widgetValueSize
        font.family: Tokens.widgetNumberFont
        font.pixelSize: displaySize
        font.weight: Font.Black
        font.features: { "tnum": 1 }
        font.letterSpacing: -displaySize * 0.035
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: Tokens.fontBody
    }
    component Inset: Item {
        anchors.fill: parent
        anchors.margins: Tokens.widgetInset
    }

    Component {
        id: clock
        Inset {
            id: clockFace
            readonly property string time: Daemon.clockTime
            readonly property var parts: time.split(/[ :]/)
            readonly property string period: parts[parts.length - 1] === "AM" || parts[parts.length - 1] === "PM"
                ? parts[parts.length - 1] : ""
            readonly property string seconds: parts.length >= (period ? 4 : 3) ? parts[2] : ""
            readonly property string hour: parts[0] ?? ""
            readonly property string minute: parts[1] ?? ""
            readonly property string clockDetail: [seconds ? ":" + seconds : "", period].filter(Boolean).join(" ")
            Accessible.name: time

            WidgetTypeface {
                id: roundedClockFont
            }

            Item {
                id: digits
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: clockDetail.visible ? clockDetail.top : parent.bottom
                readonly property real digitSize: Math.floor(Math.min(height / 2 * Tokens.widgetClockScale,
                    width / (2 * (Tokens.widgetClockDigitAdvance + Tokens.widgetClockRowOffset))))
                readonly property real rowHeight: Math.min(height / 2, Math.ceil(digitSize / Tokens.widgetClockScale))
                readonly property real advance: digitSize * Tokens.widgetClockDigitAdvance
                // Blur the shadow of the four digits as a group so it has one silhouette.
                layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software && GraphicsInfo.api !== GraphicsInfo.Unknown
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowColor: Theme.widgetDark
                    shadowOpacity: Tokens.widgetClockShadowOpacity
                    shadowVerticalOffset: Tokens.widgetClockShadowOffset
                    shadowBlur: Tokens.widgetClockShadowSoftness
                    blurMax: Tokens.widgetClockShadowRadius
                }

                Repeater {
                    model: [clockFace.hour, clockFace.minute]
                    delegate: Row {
                        id: numberRow
                        required property int index
                        required property string modelData
                        readonly property bool minutes: index === 1
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.horizontalCenterOffset: digits.digitSize * Tokens.widgetClockRowOffset * (minutes ? -1 : 1)
                        y: (digits.height - digits.rowHeight * 2) / 2 + index * digits.rowHeight
                        height: digits.rowHeight

                        Repeater {
                            model: 2
                            delegate: Value {
                                required property int index
                                width: digits.advance
                                height: numberRow.height
                                displaySize: digits.digitSize
                                font.family: roundedClockFont.status === FontLoader.Ready
                                    ? roundedClockFont.name : Tokens.widgetNumberFont
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                elide: Text.ElideNone
                                color: (index === 0) !== numberRow.minutes ? Theme.accent : Theme.fg
                                text: numberRow.modelData.charAt(index)
                                Accessible.ignored: true
                            }
                        }
                    }
                }
            }

            Detail {
                id: clockDetail
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                text: clockFace.clockDetail
                visible: text.length > 0
                font.pixelSize: Math.max(Tokens.fontCaption, Math.round(Tokens.fontCaption * card.contentScale))
                Accessible.ignored: true
            }
        }
    }

    Component {
        id: weatherView
        Inset {
            id: forecast
            Rectangle {
                id: weatherMark
                anchors.left: parent.left
                y: card.portrait ? (forecast.height - height) / 3 : card.wide ? (forecast.height - height) / 2 : 0
                width: Tokens.grid * 9
                height: width
                radius: width / 2
                bottomRightRadius: Tokens.grid * 3
                color: card.deep
                AssetIcon {
                    anchors.centerIn: parent
                    width: Tokens.grid * 6
                    height: width
                    asset: card.weather.condition?.toLowerCase().includes("clear") ? "control/brightness.svg" : "ui/cloud.svg"
                    tint: card.deepInk
                }
            }
            Column {
                anchors.left: weatherMark.right
                anchors.leftMargin: Tokens.grid * 2
                width: (card.wide ? parent.width / 2 : parent.width) - x
                y: card.wide ? (parent.height - height) / 2 : weatherMark.y
                spacing: Tokens.grid
                Label { width: parent.width; text: card.weather.location || "Weather"; font.weight: Font.Bold }
                Detail {
                    width: parent.width
                    text: card.weather.condition || "Unavailable"
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                }
            }
            Value {
                id: temperature
                x: card.wide ? parent.width / 2 : 0
                y: card.wide ? (parent.height - height) / 2
                    : card.portrait ? weatherMark.y + weatherMark.height + Tokens.widgetInset : parent.height - height
                width: parent.width - x - (range.visible ? range.width + Tokens.grid * 2 : 0)
                displaySize: Tokens.grid * 10
                text: Daemon.temperature.startsWith("—") ? "—" : Daemon.temperature
            }
            Detail {
                id: range
                anchors.right: parent.right
                anchors.baseline: temperature.baseline
                visible: !!card.weather.high && !!card.weather.low
                text: (card.weather.low ?? "") + "  /  " + (card.weather.high ?? "")
            }
        }
    }

    Component {
        id: calendar
        Inset {
            id: calendarFace
            readonly property date today: Daemon.glance?.clock ? new Date() : new Date(0)
            Value {
                id: day
                anchors.left: parent.left
                anchors.verticalCenter: parent.top
                anchors.verticalCenterOffset: week.y / 2
                width: parent.width / 2
                text: Qt.formatDate(calendarFace.today, "dd")
            }
            Column {
                anchors.left: day.right
                anchors.right: parent.right
                anchors.verticalCenter: day.verticalCenter
                spacing: Tokens.grid
                Label { width: parent.width; text: Qt.formatDate(calendarFace.today, "MMMM"); font.weight: Font.Bold }
                Detail { width: parent.width; text: Qt.formatDate(calendarFace.today, "dddd") }
            }
            Row {
                id: week
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(parent.width, Tokens.widgetWidth - Tokens.widgetInset * 2)
                spacing: Tokens.grid
                Repeater {
                    model: 7
                    delegate: Rectangle {
                        id: weekday
                        required property int index
                        readonly property bool active: index === (calendarFace.today.getDay() + 6) % 7
                        width: (week.width - week.spacing * 6) / 7
                        height: Tokens.grid * 7
                        radius: width / 2
                        color: active ? card.deep : "transparent"
                        Label {
                            anchors.centerIn: parent
                            text: Qt.formatDate(new Date(2024, 0, weekday.index + 1), "ddd").slice(0, 1)
                            color: weekday.active ? card.deepInk : card.ink
                            font.weight: weekday.active ? Font.Bold : Font.Medium
                        }
                    }
                }
            }
        }
    }

    Component {
        id: system
        Inset {
            id: systemFace
            Column {
                id: loadSummary
                y: card.portrait ? 0 : (parent.height - height) / 2
                width: card.portrait ? parent.width : parent.width - averages.width - Tokens.grid * 2
                spacing: Tokens.grid
                Label {
                    width: parent.width
                    text: "System load"
                    font.weight: Font.Bold
                    horizontalAlignment: card.portrait ? Text.AlignHCenter : Text.AlignLeft
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                }
                Value {
                    width: parent.width
                    horizontalAlignment: card.portrait ? Text.AlignHCenter : Text.AlignLeft
                    text: card.load ? card.load[0].toFixed(2) : "—"
                }
            }
            Row {
                id: averages
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                width: card.portrait ? systemFace.width : systemFace.width / 2
                height: card.portrait ? systemFace.height - loadSummary.height - Tokens.widgetInset : systemFace.height
                spacing: Tokens.grid
                Repeater {
                    model: ["1m", "5m", "15m"]
                    delegate: Item {
                        id: sample
                        required property int index
                        required property string modelData
                        readonly property real fraction: Math.min(1, (card.load?.[index] ?? 0) / Math.max(1, card.statistics.cpus ?? 1))
                        width: (averages.width - averages.spacing * 2) / 3
                        height: averages.height
                        Rectangle {
                            anchors.top: parent.top
                            anchors.bottom: interval.top
                            anchors.bottomMargin: Tokens.grid
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: parent.width
                            radius: width / 2
                            color: Qt.tint(card.deep, Qt.alpha(card.tonal, 0.22))
                            Rectangle {
                                anchors.bottom: parent.bottom
                                width: parent.width
                                height: Math.min(parent.height, Math.max(Tokens.grid, parent.height * sample.fraction))
                                radius: width / 2
                                color: card.tonal
                                visible: !!card.load
                            }
                        }
                        Detail {
                            id: interval
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            text: sample.modelData
                        }
                    }
                }
            }
        }
    }

    Component {
        id: memoryView
        Inset {
            Label {
                y: card.portrait ? usage.y - height - Tokens.grid : 0
                anchors.left: parent.left
                text: "Memory"
                font.weight: Font.Bold
            }
            Detail {
                id: memoryDetail
                anchors.right: parent.right
                anchors.verticalCenter: usage.verticalCenter
                width: Math.min(implicitWidth, parent.width / 2)
                horizontalAlignment: Text.AlignRight
                text: card.memory ? card.memory.used.toFixed(1) + " / " + card.memory.total.toFixed(1) + " GiB" : ""
            }
            Value {
                id: usage
                anchors.left: parent.left
                width: parent.width - memoryDetail.width - Tokens.grid * 2
                y: card.portrait ? (meter.y - height) / 2 : meter.y - height - Tokens.grid
                displaySize: Tokens.grid * 9
                text: card.memory ? card.memory.percent + "%" : "—"
            }
            Rectangle {
                id: meter
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Tokens.grid * 4
                radius: height / 2
                color: Theme.surfaceHighest
                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, (card.memory?.percent ?? 0) / 100))
                    height: parent.height
                    radius: parent.radius
                    color: card.tonal
                    Behavior on width {
                        enabled: !Motion.reducedMotion
                        NumberAnimation { duration: Motion.incomingDuration; easing.type: Motion.incomingEasing }
                    }
                }
            }
        }
    }

    Component {
        id: music
        Inset {
            Rectangle {
                id: artworkFrame
                x: card.portrait ? (parent.width - width) / 2 : 0
                y: card.portrait ? (parent.height - height - Tokens.widgetInset - textAndControls.height) / 2
                    : (parent.height - height) / 2
                width: card.portrait ? Math.min(parent.height - textAndControls.height - Tokens.widgetInset, parent.width * 0.62)
                    : Math.min(parent.height, parent.width / 3)
                height: width
                radius: width / 3
                color: card.tonal
                AssetIcon {
                    anchors.centerIn: parent
                    width: Tokens.grid * 5
                    height: width
                    asset: "settings/media.svg"
                    tint: card.tonalInk
                    visible: artwork.status !== Image.Ready
                }
                ClippingRectangle {
                    anchors.fill: parent
                    visible: artwork.status === Image.Ready
                    color: "transparent"
                    radius: artworkFrame.radius
                    Image {
                        id: artwork
                        anchors.fill: parent
                        source: card.player?.trackArtUrl ?? ""
                        fillMode: Image.PreserveAspectCrop
                        sourceSize: Qt.size(Math.ceil(width * card.contentScale), Math.ceil(height * card.contentScale))
                        asynchronous: true
                    }
                }
            }
            Column {
                id: textAndControls
                x: card.portrait ? 0 : artworkFrame.width + Tokens.grid * 2
                y: card.portrait ? artworkFrame.y + artworkFrame.height + Tokens.widgetInset : (parent.height - height) / 2
                width: parent.width - x
                spacing: Tokens.grid
                Label {
                    width: parent.width
                    text: card.player?.trackTitle || card.player?.identity || "No media"
                    font.weight: Font.Bold
                    horizontalAlignment: card.portrait ? Text.AlignHCenter : Text.AlignLeft
                }
                Detail {
                    width: parent.width
                    text: card.player?.trackArtist ?? ""
                    visible: text.length > 0
                    horizontalAlignment: card.portrait ? Text.AlignHCenter : Text.AlignLeft
                }
                Row {
                    x: card.portrait ? (parent.width - width) / 2 : 0
                    width: Math.min(Tokens.grid * 25, parent.width)
                    spacing: Tokens.grid
                    Repeater {
                        model: ["previous", "play", "next"]
                        delegate: T.AbstractButton {
                            id: transport
                            required property string modelData
                            readonly property bool previous: modelData === "previous"
                            readonly property bool next: modelData === "next"
                            readonly property bool primary: !previous && !next
                            readonly property bool playing: !!card.player?.isPlaying
                            text: previous ? "Previous track" : next ? "Next track" : playing ? "Pause" : "Play"
                            width: Math.max(0, Math.min(Tokens.grid * (primary ? 9 : 7),
                                (parent.width - parent.spacing * 2) / 3 + (primary ? Tokens.grid : -Tokens.grid / 2)))
                            height: Tokens.grid * 7
                            focusPolicy: card.interactive ? Qt.StrongFocus : Qt.NoFocus
                            hoverEnabled: card.interactive
                            enabled: (previous ? card.player?.canGoPrevious
                                : next ? card.player?.canGoNext : card.player?.canTogglePlaying) === true
                            opacity: enabled ? 1 : 0.52
                            background: Rectangle {
                                radius: transport.primary && !transport.down ? Tokens.grid * 2 : height / 2
                                color: transport.primary || transport.hovered || transport.visualFocus
                                    ? card.tonal : Qt.tint(card.tonal, Qt.alpha(card.deep, 0.24))
                                Behavior on radius {
                                    enabled: !Motion.reducedMotion
                                    NumberAnimation { duration: Motion.controlFeedbackDuration }
                                }
                            }
                            contentItem: Item {
                                AssetIcon {
                                    anchors.centerIn: parent
                                    width: Tokens.grid * 4
                                    height: width
                                    asset: "media/" + (transport.primary && transport.playing ? "pause" : transport.modelData) + ".svg"
                                    tint: card.tonalInk
                                }
                            }
                            onClicked: {
                                if (!card.interactive) return;
                                if (previous) card.player?.previous();
                                else if (next) card.player?.next();
                                else card.player?.togglePlaying();
                            }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: lyricView
        MediaLyrics {
            lyricsSource: card.lyricsSource
            position: card.lyricsPosition
            reducedMotion: Motion.reducedMotion
            desktopStyle: true
            lyricStyle: Settings.value("widgets.lyricsStyle", "karaoke")
            displayFont: lyricFont.status === FontLoader.Ready ? lyricFont.name : Tokens.widgetNumberFont
            enabled: card.interactive
            WidgetTypeface { id: lyricFont }
        }
    }

    Component {
        id: visualizer
        Inset {
            MediaVisualizer {
                anchors.fill: parent
                opened: card.spectrum !== null
                playing: !!card.player?.isPlaying
                reducedMotion: Motion.reducedMotion
                sharedFeed: card.spectrum
                color: "transparent"
                compactStatus: true
                contentInset: Tokens.grid * 2
                barAccent: card.tonal
                flatBars: true
            }
        }
    }
}
