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
    component Heading: Label {
        font.family: Tokens.fontDisplay
        font.pixelSize: Tokens.widgetTitleSize
        font.weight: Font.Bold
    }
    component Reading: Value {
        displaySize: Tokens.widgetDisplaySize
        font.family: Tokens.fontDisplay
        font.weight: Font.ExtraBold
    }
    component StateReveal: Item {
        id: reveal
        required property string stateKey
        property bool ready: false
        property real progress: 1
        opacity: 0.72 + 0.28 * progress
        transform: Translate { y: Motion.reducedMotion ? 0 : (1 - reveal.progress) * Tokens.grid }

        Component.onCompleted: ready = true
        onStateKeyChanged: {
            if (!ready || !visible) return;
            arrival.restart();
        }
        NumberAnimation {
            id: arrival
            target: reveal
            property: "progress"
            from: 0
            to: 1
            duration: Math.round((Motion.reducedMotion ? Motion.controlFeedbackDuration : Motion.incomingDuration) / Motion.timeScale)
            easing.type: Motion.incomingEasing
        }
    }
    component Meter: Rectangle {
        id: track
        required property real fraction
        property real displayed: Math.max(0, Math.min(1, fraction))
        implicitHeight: Tokens.widgetMeterSize
        radius: height / 2
        color: card.deep
        Behavior on displayed {
            enabled: !Motion.reducedMotion && track.visible
            NumberAnimation {
                duration: Math.round(Motion.incomingDuration / Motion.timeScale)
                easing.type: Motion.incomingEasing
            }
        }
        Rectangle {
            width: track.width * track.displayed
            height: parent.height
            radius: Math.min(width, height) / 2
            color: card.tonal
        }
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
            readonly property string temperature: card.weather.temperature ?? "—"
            readonly property bool hasReading: !temperature.startsWith("—")
            readonly property bool sunny: card.weather.condition?.toLowerCase().startsWith("clear") ?? false
            readonly property bool hasRange: !!card.weather.high && !!card.weather.low

            Item {
                id: weatherMark
                width: Math.min(parent.height, card.portrait ? parent.width * 0.6 : parent.width * 0.4,
                    Tokens.widgetShapeSize + Tokens.widgetInset)
                height: width
                x: card.portrait ? (parent.width - width) / 2 : parent.width - width
                y: card.portrait ? (readings.y - height) / 2 : (parent.height - height) / 2

                Item {
                    id: petals
                    anchors.fill: parent
                    rotation: forecast.sunny ? 30 : 0
                    Behavior on rotation {
                        enabled: !Motion.reducedMotion && petals.visible
                        NumberAnimation {
                            duration: Math.round(Motion.incomingDuration / Motion.timeScale)
                            easing.type: Motion.incomingEasing
                        }
                    }
                    Repeater {
                        model: 3
                        delegate: Rectangle {
                            required property int index
                            anchors.centerIn: parent
                            width: parent.width
                            height: parent.height * 0.54
                            radius: height / 2
                            rotation: index * 60
                            color: forecast.hasReading ? card.tonal : card.deep
                        }
                    }
                }
                AssetIcon {
                    anchors.centerIn: parent
                    width: weatherMark.width * 0.46
                    height: width
                    asset: forecast.sunny ? "control/brightness.svg" : "ui/cloud.svg"
                    tint: forecast.hasReading ? card.tonalInk : card.deepInk
                }
            }

            Column {
                id: readings
                width: card.portrait ? parent.width : Math.max(0, weatherMark.x - Tokens.grid)
                y: card.portrait ? parent.height - height : (parent.height - height) / 2
                spacing: Tokens.grid / 2

                Heading { width: parent.width; text: card.weather.location || "Weather" }
                StateReveal {
                    width: parent.width
                    height: current.implicitHeight
                    stateKey: forecast.temperature
                    Reading {
                        id: current
                        width: parent.width
                        text: forecast.hasReading ? forecast.temperature : "—"
                    }
                }
                Label {
                    width: parent.width
                    color: Theme.fgDim
                    text: forecast.hasReading ? card.weather.condition : card.weather.condition === "Online weather is off"
                        ? "Online weather off" : "Unavailable"
                }
                Detail {
                    width: parent.width
                    visible: forecast.hasRange
                    color: Theme.fgDim
                    text: "H " + (card.weather.high ?? "") + "   L " + (card.weather.low ?? "")
                }
            }
        }
    }

    Component {
        id: calendar
        Inset {
            id: calendarFace
            readonly property date today: Daemon.glance?.clock ? new Date() : new Date(0)
            readonly property int dayIndex: (today.getDay() + 6) % 7
            readonly property bool ready: !!Daemon.glance?.clock

            StateReveal {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: week.top
                stateKey: calendarFace.today.toDateString()

                Rectangle {
                    id: dateTile
                    x: card.portrait ? (parent.width - width) / 2 : 0
                    y: card.portrait ? (parent.height - height - dateCopy.height - Tokens.grid * 2) / 2
                        : (parent.height - height) / 2
                    width: Math.min(parent.width * (card.portrait ? 0.72 : 0.42), height + Tokens.grid * 2)
                    height: card.portrait ? Math.min(parent.height * 0.6, Tokens.widgetShapeSize * 1.5)
                        : Math.min(parent.height - Tokens.grid, Tokens.widgetShapeSize)
                    radius: height / 2
                    bottomRightRadius: Tokens.grid * 2
                    color: card.deep
                    Reading {
                        anchors.fill: parent
                        anchors.margins: Tokens.grid
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        displaySize: card.portrait ? Math.min(width * 0.74, height * 0.8) : Tokens.widgetDisplaySize
                        color: card.deepInk
                        text: calendarFace.ready ? Qt.formatDate(calendarFace.today, "d") : "—"
                    }
                }
                Column {
                    id: dateCopy
                    x: card.portrait ? 0 : dateTile.width + Tokens.grid * 2
                    y: card.portrait ? dateTile.y + dateTile.height + Tokens.grid * 2 : (parent.height - height) / 2
                    width: parent.width - x
                    spacing: Tokens.grid / 2
                    Heading {
                        width: parent.width
                        text: calendarFace.ready ? Qt.formatDate(calendarFace.today, "MMMM") : "Calendar"
                        horizontalAlignment: card.portrait ? Text.AlignHCenter : Text.AlignLeft
                    }
                    Label {
                        width: parent.width
                        text: calendarFace.ready ? Qt.formatDate(calendarFace.today, "dddd") : ""
                        horizontalAlignment: card.portrait ? Text.AlignHCenter : Text.AlignLeft
                        color: Theme.fgDim
                    }
                }
            }

            Row {
                id: week
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(parent.width, Tokens.widgetWidth + Tokens.widgetInset)
                height: Tokens.widgetWeekCellHeight
                spacing: Tokens.grid / 2
                Repeater {
                    model: 7
                    delegate: Rectangle {
                        id: weekday
                        required property int index
                        readonly property bool active: calendarFace.ready && index === calendarFace.dayIndex
                        readonly property date date: new Date(calendarFace.today.getFullYear(), calendarFace.today.getMonth(),
                            calendarFace.today.getDate() - calendarFace.dayIndex + index)
                        width: (week.width - week.spacing * 6) / 7
                        height: week.height
                        radius: active ? width / 2 : Tokens.grid * 1.5
                        color: active ? card.tonal : card.deep
                        Behavior on radius {
                            enabled: !Motion.reducedMotion
                            NumberAnimation { duration: Math.round(Motion.controlFeedbackDuration / Motion.timeScale); easing.type: Motion.incomingEasing }
                        }
                        Behavior on color { ColorAnimation { duration: Math.round(Motion.controlFeedbackDuration / Motion.timeScale) } }

                        Column {
                            anchors.centerIn: parent
                            width: parent.width
                            Detail {
                                width: parent.width
                                text: Qt.formatDate(weekday.date, "ddd").slice(0, 1)
                                horizontalAlignment: Text.AlignHCenter
                                color: weekday.active ? card.tonalInk : card.deepInk
                            }
                            Label {
                                width: parent.width
                                text: calendarFace.ready ? Qt.formatDate(weekday.date, "d") : "—"
                                font.weight: weekday.active ? Font.Bold : Font.Medium
                                horizontalAlignment: Text.AlignHCenter
                                color: weekday.active ? card.tonalInk : card.deepInk
                            }
                        }
                        Accessible.name: Qt.formatDate(date, "ddd, d MMM")
                    }
                }
            }
        }
    }

    Component {
        id: system
        Inset {
            Column {
                id: systemSummary
                width: card.portrait ? parent.width : parent.width - averages.width - Tokens.widgetInset
                y: card.portrait ? 0 : (parent.height - height) / 2
                spacing: Tokens.grid / 2
                Heading { width: parent.width; text: "Load" }
                Reading {
                    width: parent.width
                    text: card.load ? card.load[0].toFixed(2) : "—"
                }
                Detail {
                    width: parent.width
                    text: card.statistics?.cpus ? card.statistics.cpus + " logical CPUs" : "Unavailable"
                    color: Theme.fgDim
                }
            }

            Column {
                id: averages
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                width: card.portrait ? parent.width : parent.width * 0.48
                height: card.portrait ? Math.max(0, parent.height - systemSummary.height - Tokens.grid) : parent.height
                spacing: Tokens.grid
                Repeater {
                    model: ["1 min", "5 min", "15 min"]
                    delegate: Item {
                        id: sample
                        required property int index
                        required property string modelData
                        readonly property real value: card.load?.[index] ?? 0
                        width: averages.width
                        height: (averages.height - averages.spacing * 2) / 3

                        Detail {
                            id: interval
                            anchors.top: parent.top
                            anchors.left: parent.left
                            text: sample.modelData
                            color: Theme.fgDim
                        }
                        Detail {
                            anchors.baseline: interval.baseline
                            anchors.right: parent.right
                            text: card.load ? sample.value.toFixed(2) : "—"
                            font.weight: Font.DemiBold
                            font.features: { "tnum": 1 }
                        }
                        Meter {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: Math.max(Tokens.hairline, (parent.height - interval.height) * 0.65)
                            fraction: sample.value / Math.max(1, card.statistics?.cpus ?? 1)
                        }
                    }
                }
            }
        }
    }

    Component {
        id: memoryView
        Inset {
            id: memoryFace
            Heading {
                id: memoryTitle
                anchors.left: parent.left
                anchors.top: parent.top
                width: parent.width
                text: "Memory"
            }
            Rectangle {
                id: memoryCapsule
                visible: card.portrait
                anchors.centerIn: usage
                width: Math.min(memoryFace.width, usage.height) * 0.86
                height: width
                radius: width / 2
                topRightRadius: radius * 0.6
                color: card.deep
            }
            Reading {
                id: usage
                anchors.left: parent.left
                anchors.top: card.portrait ? memoryTitle.bottom : undefined
                anchors.bottom: card.portrait ? memoryDetail.top : meter.top
                anchors.bottomMargin: Tokens.grid
                width: card.portrait ? parent.width : parent.width * 0.56
                displaySize: card.portrait ? Math.max(Tokens.fontBody, Math.min(memoryCapsule.width * 0.4, Tokens.widgetDisplaySize * 1.4))
                    : Tokens.widgetDisplaySize + Tokens.grid
                horizontalAlignment: card.portrait ? Text.AlignHCenter : Text.AlignLeft
                verticalAlignment: Text.AlignVCenter
                color: card.portrait ? card.deepInk : card.ink
                text: card.memory ? card.memory.percent + "%" : "—"
            }
            Column {
                id: memoryDetail
                anchors.right: parent.right
                anchors.bottom: card.portrait ? meter.top : undefined
                anchors.bottomMargin: Tokens.grid * 2
                anchors.verticalCenter: card.portrait ? undefined : usage.verticalCenter
                width: card.portrait ? parent.width : parent.width - usage.width - Tokens.grid
                spacing: Tokens.grid / 2
                Label {
                    width: parent.width
                    text: card.memory ? card.memory.used.toFixed(1) + " GiB" : "Unavailable"
                    horizontalAlignment: card.portrait ? Text.AlignHCenter : Text.AlignLeft
                    font.weight: Font.DemiBold
                    font.features: { "tnum": 1 }
                }
                Detail {
                    width: parent.width
                    visible: !!card.memory
                    text: "of " + (card.memory?.total?.toFixed(1) ?? "") + " GiB"
                    horizontalAlignment: card.portrait ? Text.AlignHCenter : Text.AlignLeft
                    color: Theme.fgDim
                }
            }
            Meter {
                id: meter
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                fraction: (card.memory?.percent ?? 0) / 100
            }
        }
    }

    Component {
        id: music
        Inset {
            id: playerFace
            readonly property bool playing: !!card.player?.isPlaying
            readonly property string title: card.player?.trackTitle || card.player?.identity || "No media"
            readonly property string artist: card.player?.trackArtist || (card.player ? "" : "Play something to start")

            Rectangle {
                id: artworkFrame
                readonly property bool roundedArtwork: GraphicsInfo.api !== GraphicsInfo.Software
                    && GraphicsInfo.api !== GraphicsInfo.Unknown
                x: card.portrait ? (parent.width - width) / 2 : 0
                y: card.portrait ? (textAndControls.y - height) / 2 : (parent.height - height) / 2
                width: card.portrait ? Math.max(0, Math.min(textAndControls.y - Tokens.grid, parent.width * 0.77))
                    : Math.min(parent.height, parent.width * 0.37)
                height: width
                radius: width * (playerFace.playing ? 0.28 : 0.42)
                color: card.tonal
                Behavior on radius {
                    enabled: !Motion.reducedMotion && artworkFrame.visible
                    NumberAnimation {
                        duration: Math.round(Motion.incomingDuration / Motion.timeScale)
                        easing.type: Motion.incomingEasing
                    }
                }
                AssetIcon {
                    anchors.centerIn: parent
                    width: parent.width * 0.45
                    height: width
                    asset: "settings/media.svg"
                    tint: card.tonalInk
                    visible: artwork.status !== Image.Ready
                }
                ClippingRectangle {
                    id: roundedCover
                    anchors.fill: parent
                    visible: artworkFrame.roundedArtwork && artwork.opacity > 0
                    color: "transparent"
                    radius: artworkFrame.radius
                }
                Image {
                    id: artwork
                    parent: artworkFrame.roundedArtwork ? roundedCover.contentItem : artworkFrame
                    anchors.fill: parent
                    opacity: status === Image.Ready ? 1 : 0
                    source: card.player?.trackArtUrl ?? ""
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: Qt.size(Math.ceil(width * card.contentScale), Math.ceil(height * card.contentScale))
                    asynchronous: true
                    Behavior on opacity {
                        NumberAnimation { duration: Math.round(Motion.controlFeedbackDuration / Motion.timeScale) }
                    }
                }
            }
            Column {
                id: textAndControls
                x: card.portrait ? 0 : artworkFrame.width + Tokens.widgetInset * 0.75
                y: card.portrait ? parent.height - height : (parent.height - height) / 2
                width: parent.width - x
                spacing: Tokens.grid * 1.5

                StateReveal {
                    width: parent.width
                    height: metadata.implicitHeight
                    stateKey: playerFace.title + "\n" + playerFace.artist
                    Column {
                        id: metadata
                        width: parent.width
                        spacing: Tokens.grid / 2
                        Heading {
                            width: parent.width
                            text: playerFace.title
                            wrapMode: Text.Wrap
                            maximumLineCount: Tokens.fontBody <= Tokens.grid * 3 ? 2 : 1
                        }
                        Label {
                            width: parent.width
                            text: playerFace.artist
                            visible: text.length > 0
                            color: Theme.fgDim
                        }
                    }
                }
                Row {
                    id: controls
                    width: Math.min(Tokens.widgetTransportSize * 4, parent.width)
                    height: Tokens.widgetTransportSize
                    spacing: Tokens.grid / 2
                    Repeater {
                        model: ["previous", "play", "next"]
                        delegate: T.AbstractButton {
                            id: transport
                            required property string modelData
                            readonly property bool primary: modelData === "play"
                            readonly property bool previous: modelData === "previous"
                            readonly property bool focused: visualFocus || hovered
                            text: primary ? (playerFace.playing ? "Pause" : "Play")
                                : (previous ? "Previous track" : "Next track")
                            width: (controls.width - controls.spacing * 2) * (primary ? 0.42 : 0.29)
                            height: controls.height
                            focusPolicy: card.interactive ? Qt.StrongFocus : Qt.NoFocus
                            hoverEnabled: card.interactive
                            enabled: (primary ? card.player?.canTogglePlaying
                                : previous ? card.player?.canGoPrevious : card.player?.canGoNext) === true
                            opacity: enabled ? 1 : 0.54
                            scale: down && !Motion.reducedMotion ? Motion.controlPressScale : 1
                            Behavior on scale {
                                NumberAnimation { duration: Math.round(Motion.controlFeedbackDuration / Motion.timeScale); easing.type: Motion.incomingEasing }
                            }
                            background: Rectangle {
                                radius: transport.primary && (playerFace.playing || transport.down) ? Tokens.grid * 2 : height / 2
                                color: transport.primary || transport.focused ? card.tonal : card.deep
                                border.width: transport.visualFocus ? Tokens.hairline : 0
                                border.color: card.tonalInk
                                Behavior on radius {
                                    enabled: !Motion.reducedMotion
                                    NumberAnimation { duration: Math.round(Motion.controlFeedbackDuration / Motion.timeScale); easing.type: Motion.incomingEasing }
                                }
                            }
                            contentItem: Item {
                                AssetIcon {
                                    anchors.centerIn: parent
                                    width: Tokens.grid * 4
                                    height: width
                                    asset: "media/" + (transport.primary && playerFace.playing ? "pause" : transport.modelData) + ".svg"
                                    tint: transport.primary || transport.focused ? card.tonalInk : card.deepInk
                                }
                            }
                            onClicked: {
                                if (!card.interactive) return;
                                if (primary) card.player?.togglePlaying();
                                else if (previous) card.player?.previous();
                                else card.player?.next();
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
            id: spectrumView
            readonly property var levels: card.spectrum?.levels ?? []
            readonly property bool available: Daemon.connected && card.spectrum !== null && !card.spectrum.failed
            readonly property string status: !available ? "Unavailable"
                : !(card.player?.isPlaying ?? false) ? "No audio"
                : levels.length ? "System output" : "Listening…"

            Heading {
                id: spectrumTitle
                anchors.left: parent.left
                anchors.top: parent.top
                width: parent.width
                text: "Visualizer"
            }
            Detail {
                id: spectrumStatus
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                width: parent.width
                text: spectrumView.status
                color: Theme.fgDim
            }
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: spectrumTitle.bottom
                anchors.bottom: spectrumStatus.top
                anchors.topMargin: Tokens.grid
                anchors.bottomMargin: Tokens.grid
                color: card.deep
                radius: Tokens.widgetRadius

                Row {
                    id: chart
                    anchors.fill: parent
                    anchors.margins: Tokens.grid * 2
                    spacing: Tokens.mediaSpectrumGap
                    Accessible.ignored: true
                    Repeater {
                        model: Tokens.mediaSpectrumBands
                        delegate: Item {
                            id: band
                            required property int index
                            readonly property real level: (spectrumView.levels[index] ?? 0) / 100
                            width: Math.max(0, (chart.width - chart.spacing * (Tokens.mediaSpectrumBands - 1)) / Tokens.mediaSpectrumBands)
                            height: chart.height

                            Rectangle {
                                id: amplitude
                                anchors.centerIn: parent
                                width: parent.width
                                height: Math.max(width, parent.height * band.level)
                                radius: width / 2
                                color: card.tonal
                                opacity: spectrumView.levels.length ? 1 : 0.52
                                Behavior on height {
                                    id: response
                                    enabled: !Motion.reducedMotion && card.visible
                                    NumberAnimation {
                                        duration: Math.round((response.targetValue > amplitude.height
                                            ? Motion.mediaSpectrumAttack : Motion.mediaSpectrumDecay) / Motion.timeScale)
                                        easing.type: Motion.incomingEasing
                                    }
                                }
                                Behavior on opacity {
                                    NumberAnimation { duration: Math.round(Motion.controlFeedbackDuration / Motion.timeScale) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
