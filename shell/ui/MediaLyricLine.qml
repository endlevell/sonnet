import QtQuick
import QtQuick.Effects
import "../core"

Item {
    id: root
    required property string text
    required property bool timed
    required property int distance
    required property real elapsed
    required property real duration
    required property bool reducedMotion
    required property bool scrolling
    required property int fontSize
    property bool desktopStyle: false
    property string lyricStyle: "karaoke"
    property bool alternatePalette: false
    property real viewportOpacity: 1
    property string displayFont: Tokens.fontDisplay

    readonly property bool current: timed && distance === 0
    readonly property bool spotlight: desktopStyle && lyricStyle === "spotlight"
    readonly property bool cascade: desktopStyle && lyricStyle === "cascade"
    readonly property real leadingInset: spotlight ? Tokens.widgetLyricsMarkerInset
        : cascade && alternatePalette ? Tokens.widgetLyricsCascadeInset : 0
    readonly property color lineInk: spotlight || alternatePalette ? Theme.fg : Theme.accent
    readonly property bool effects: GraphicsInfo.api !== GraphicsInfo.Software && GraphicsInfo.api !== GraphicsInfo.Unknown
    readonly property bool rtl: /[\u0590-\u08ff\ufb1d-\ufeff]/.test(text)
    // Keep mixed-direction paragraphs in Qt's native text layout.
    readonly property bool wordReveal: timed && !reducedMotion && (!rtl || !/[a-z]/i.test(text))
    readonly property var words: wordReveal ? text.match(/\S+/g) ?? [] : []
    readonly property real wordTime: duration > 0 ? Math.min(duration / Math.max(1, words.length), Motion.mediaLyricsWordMaxSeconds)
        : Motion.mediaLyricsWordTailSeconds
    readonly property real wordsPlayed: current && wordReveal ? Math.min(words.length, Math.max(0, elapsed / wordTime)) : 0
    readonly property int currentWord: Math.floor(wordsPlayed)
    readonly property real wordProgress: wordsPlayed - currentWord
    property real dim: !timed || current || scrolling ? 1
        : Math.abs(distance) === 1
            ? (spotlight ? Motion.widgetLyricsSpotlightDim : Motion.mediaLyricsNearOpacity)
            : Motion.mediaLyricsFarOpacity
    property real blur: desktopStyle || !timed || scrolling || !effects || reducedMotion || Math.abs(distance) !== 1 ? 0
        : distance < 0 ? Motion.mediaLyricsBeforeBlur : Motion.mediaLyricsAfterBlur

    height: body.implicitHeight
    opacity: dim * viewportOpacity
    Accessible.role: Accessible.StaticText
    Accessible.name: text
    Behavior on dim {
        enabled: !root.reducedMotion
        NumberAnimation { duration: Math.round(Motion.mediaLyricsLineFade / Motion.timeScale); easing.type: Motion.incomingEasing }
    }
    Behavior on blur {
        enabled: !root.reducedMotion && root.effects
        NumberAnimation { duration: Math.round(Motion.mediaLyricsLineFade / Motion.timeScale); easing.type: Motion.incomingEasing }
    }

    Loader {
        id: body
        x: root.rtl ? 0 : root.leadingInset
        width: Math.max(0, parent.width - root.leadingInset)
        transformOrigin: root.rtl ? Item.Right : Item.Left
        scale: root.spotlight && root.timed && !root.current && !root.scrolling && !root.reducedMotion
            ? Motion.widgetLyricsSpotlightRest : 1
        Behavior on scale {
            enabled: root.spotlight && !root.reducedMotion
            NumberAnimation { duration: Math.round(Motion.mediaLyricsLineFade / Motion.timeScale); easing.type: Motion.incomingEasing }
        }
        // Only adjacent lines use a layer. Manual scrolling restores sharp text for reading.
        layer.enabled: root.effects && !root.reducedMotion && root.blur > 0
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: Tokens.mediaLyricsBlurMax
            blur: root.blur
        }
        sourceComponent: root.wordReveal && root.words.length ? wordsLayout : plainLayout
    }

    Loader {
        active: root.spotlight && root.timed
        x: root.rtl ? root.width - width : 0
        y: (root.fontSize - height) / 2 + Tokens.grid
        opacity: root.current ? 1 : 0
        Behavior on opacity {
            enabled: !root.reducedMotion
            NumberAnimation { duration: Math.round(Motion.mediaLyricsLineFade / Motion.timeScale); easing.type: Motion.incomingEasing }
        }
        sourceComponent: Rectangle {
            width: Tokens.widgetLyricsMarker
            height: width
            radius: width / 2
            color: Theme.accent
        }
    }

    Component {
        id: plainLayout
        LyricText {
            text: root.text
            wrapMode: Text.Wrap
            color: root.desktopStyle ? root.lineInk
                : !root.timed || root.current || root.scrolling ? Theme.fg : Theme.fgDim
        }
    }
    Component {
        id: wordsLayout
        Flow {
            id: flow
            spacing: root.desktopStyle ? Tokens.widgetLyricsWordGap : Tokens.mediaLyricsWordGap
            layoutDirection: root.rtl ? Qt.RightToLeft : Qt.LeftToRight
            Repeater {
                model: root.words
                delegate: Item {
                    id: word
                    required property int index
                    required property string modelData
                    readonly property bool complete: root.distance < 0 || (root.current && index < root.currentWord)
                    readonly property bool revealing: root.current && index === root.currentWord
                    readonly property real progress: revealing ? root.wordProgress : 0
                    readonly property real arc: 4 * progress * (1 - progress)
                    readonly property real lift: root.desktopStyle ? arc * arc : arc
                    readonly property bool filled: complete || root.scrolling
                    readonly property color ink: !root.desktopStyle ? Theme.fg
                        : root.spotlight || root.cascade ? root.lineInk
                        : (index % 2 === 0) !== root.alternatePalette ? Theme.accent : Theme.fg
                    readonly property real desktopLift: root.cascade ? lift * Motion.widgetLyricsCascadeLift : lift
                    width: Math.min(flow.width, base.implicitWidth)
                    height: base.implicitHeight
                    scale: root.desktopStyle ? 1 + Motion.widgetLyricsWordScale * desktopLift : 1
                    transform: Translate {
                        y: root.desktopStyle ? -Motion.widgetLyricsWordLift * word.desktopLift : -Motion.mediaLyricsWordLift * word.lift
                    }
                    LyricText {
                        id: base
                        width: parent.width
                        text: word.modelData
                        wrapMode: Text.Wrap
                        color: word.filled ? word.ink : Theme.fgDim
                        opacity: root.desktopStyle && !word.filled ? Tokens.widgetLyricsPendingOpacity : 1
                    }
                    Loader {
                        active: word.revealing && (!root.desktopStyle || !word.filled)
                        sourceComponent: Item {
                            x: root.rtl ? word.width - width : 0
                            width: word.width * word.progress
                            height: word.height
                            opacity: root.desktopStyle ? 1 : Math.min(1, word.progress * 2)
                            clip: true
                            LyricText {
                                x: root.rtl ? parent.width - width : 0
                                width: word.width
                                text: word.modelData
                                wrapMode: Text.Wrap
                                color: word.ink
                            }
                            Rectangle {
                                visible: root.spotlight
                                anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                                height: Tokens.hairline * 2
                                radius: height / 2
                                color: Theme.accent
                                opacity: word.lift
                            }
                        }
                    }
                }
            }
        }
    }

    component LyricText: Text {
        textFormat: Text.PlainText
        font.family: root.displayFont
        font.pixelSize: root.fontSize
        font.weight: root.desktopStyle ? Font.Black : Font.Bold
        Accessible.ignored: true
    }
}
