import QtQuick
import "../../core"

Item {
    id: root
    required property string value
    required property color ink
    required property color accent
    required property bool useGlass
    required property Item backdrop
    required property size sceneSize
    required property point sceneOrigin
    readonly property string clockFontFamily: clockFont.status === FontLoader.Ready ? clockFont.name : Tokens.fontFamily
    readonly property real referenceInkHeight: Math.max(1, digitReference.tightBoundingRect.height)
    readonly property real digitAdvance: digitReference.advanceWidth
        - digitReference.font.pixelSize * Tokens.lockClockTracking
    readonly property real referenceWidth: Math.max(1, 4 * digitAdvance + colonReference.advanceWidth)
    readonly property real desiredSize: Motion.lockClockSize > 0 ? Motion.lockClockSize
        : sceneSize.height * Tokens.lockClockScreenShare * digitReference.font.pixelSize / referenceInkHeight
    readonly property int glyphSize: Math.max(1, Math.floor(Math.min(desiredSize,
        (sceneSize.width - Tokens.lockSidePadding * 2) * digitReference.font.pixelSize / referenceWidth)))
    readonly property real fontRatio: glyphSize / digitReference.font.pixelSize
    readonly property real digitWidth: digitAdvance * fontRatio
    readonly property real colonWidth: colonReference.advanceWidth * fontRatio

    width: 4 * digitWidth + colonWidth
    height: referenceInkHeight * fontRatio
    Accessible.role: Accessible.StaticText
    Accessible.name: value

    FontLoader { id: clockFont; source: Qt.resolvedUrl("fonts/Nunito-Black-Clock.ttf") }

    TextMetrics {
        id: digitReference
        text: "0"
        font.family: root.clockFontFamily
        font.weight: Font.Black
        font.pixelSize: 100
        font.features: { "tnum": 1 }
    }

    TextMetrics {
        id: colonReference
        text: ":"
        font: digitReference.font
    }

    Row {
        anchors.fill: parent
        Repeater {
            model: 5
            Item {
                id: slot
                required property int index
                property string current: ""
                property string previous: ""
                property real mix: 1
                readonly property string next: root.value.charAt(index)
                width: index === 2 ? root.colonWidth : root.digitWidth
                height: root.height

                onNextChanged: {
                    if (next === current) return;
                    previous = current;
                    current = next;
                    if (previous.length && visible) change.restart();
                }

                NumberAnimation {
                    id: change
                    target: slot
                    property: "mix"
                    from: 0
                    to: 1
                    duration: Math.round(Motion.lockMinuteFade / Motion.timeScale)
                    easing.type: Easing.InOutSine
                    onFinished: slot.previous = ""
                }

                ClockGlyph {
                    slotX: slot.x
                    anchors.fill: parent
                    anchors.margins: -Tokens.lockGlyphPadding
                    value: slot.current
                    opacity: slot.mix
                }
                Loader {
                    anchors.fill: parent
                    anchors.margins: -Tokens.lockGlyphPadding
                    active: slot.previous.length > 0 && slot.mix < 1
                    opacity: 1 - slot.mix
                    sourceComponent: ClockGlyph {
                        value: slot.previous
                        slotX: slot.x
                    }
                }
            }
        }
    }

    component ClockGlyph: GlassGlyph {
        required property real slotX
        fontFamily: root.clockFontFamily
        fontSize: root.glyphSize
        ink: root.ink
        accent: root.accent
        useGlass: root.useGlass
        backdrop: root.backdrop
        sceneSize: root.sceneSize
        sceneOrigin: Qt.point(root.sceneOrigin.x + slotX - Tokens.lockGlyphPadding,
            root.sceneOrigin.y - Tokens.lockGlyphPadding)
    }
}
