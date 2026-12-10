import QtQuick
import QtQuick.Controls.Basic as Controls
import "../core"

Controls.ToolTip {
    id: tip
    property real maximumTextWidth: Tokens.tooltipMaximumTextWidth
    objectName: "sonnetTooltip"
    delay: Motion.settingsTooltipDelay
    padding: Tokens.grid * 2
    horizontalPadding: Tokens.grid * 3
    margins: Tokens.grid
    x: ((parent?.width ?? 0) - width) / 2
    y: -height - Tokens.grid
    font.family: Tokens.fontFamily
    font.pixelSize: Tokens.settingsCaptionFont
    contentWidth: Math.min(maximumTextWidth, measure.advanceWidth)

    TextMetrics {
        id: measure
        text: tip.text
        font: tip.font
    }
    contentItem: Text {
        text: tip.text
        font: tip.font
        color: Theme.fg
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
    }
    background: Rectangle {
        radius: Tokens.radiusMedium
        color: Theme.surfaceHighest
    }
    enter: Transition {
        NumberAnimation {
            property: "opacity"
            from: 0
            to: 1
            duration: Motion.reducedMotion ? 0 : Motion.settingsMenuOut
        }
    }
    exit: Transition {
        NumberAnimation {
            property: "opacity"
            to: 0
            duration: Motion.reducedMotion ? 0 : Motion.settingsMenuOut
        }
    }
}
