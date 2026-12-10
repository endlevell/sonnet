import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Layouts
import "../../core"

ColumnLayout {
    id: root
    required property var spec
    required property real currentValue
    signal edited(real value)
    signal resetRequested()
    spacing: Tokens.grid
    readonly property string formattedValue: spec.key === "motion.lockClockSize" && currentValue === 0
        ? "Auto" : Number(currentValue.toFixed(4)) + (spec.unit ? " " + spec.unit : "")

    RowLayout {
        Layout.fillWidth: true
        Text {
            Layout.fillWidth: true
            text: root.spec.label
            color: Theme.fg
            font.family: Tokens.fontFamily
            font.pixelSize: Tokens.settingsLabelFont
            font.weight: Font.Medium
            elide: Text.ElideRight
        }
        Text {
            text: root.formattedValue
            color: slider.pressed || slider.activeFocus ? Theme.accent : Theme.fgDim
            Behavior on color { ColorAnimation { duration: Motion.settingsFeedback } }
            font.family: Tokens.fontDisplay
            font.pixelSize: Tokens.settingsCaptionFont
        }
    }

    Controls.Slider {
        id: slider
        objectName: root.spec.key
        Layout.fillWidth: true
        implicitHeight: Tokens.settingsControlHeight
        from: root.spec.min
        to: root.spec.max
        stepSize: root.spec.step
        value: root.currentValue
        live: true
        snapMode: Controls.Slider.SnapAlways
        hoverEnabled: true
        property real displayedPosition: visualPosition
        readonly property real thumbTravel: Math.max(0, availableWidth - Tokens.settingsSliderThumb)
        readonly property real thumbInset: (availableWidth - thumbTravel) / 2
        readonly property real thumbCenter: thumbInset + displayedPosition * thumbTravel
        Behavior on displayedPosition {
            enabled: !slider.pressed && !Motion.reducedMotion
            NumberAnimation { duration: Motion.settingsFeedback; easing.type: Motion.settingsEaseOut }
        }
        Accessible.name: root.spec.label
        Accessible.description: "Double-click to reset to the default value"
        onMoved: root.edited(Number(value.toFixed(4)))
        TapHandler {
            enabled: slider.enabled
            onDoubleTapped: root.resetRequested()
        }
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Home || event.key === Qt.Key_End) {
                root.edited(event.key === Qt.Key_Home ? slider.from : slider.to);
                event.accepted = true;
            }
        }

        background: Rectangle {
            x: slider.leftPadding
            y: (slider.height - height) / 2
            width: slider.availableWidth
            height: Tokens.settingsSliderTrack
            radius: height / 2
            color: Theme.bg
            border.width: slider.activeFocus ? Tokens.hairline : 0
            border.color: Theme.accent

            Rectangle {
                width: slider.thumbCenter
                height: parent.height
                radius: parent.radius
                color: slider.pressed || slider.hovered || slider.activeFocus ? Theme.accent
                    : Qt.tint(Theme.surfaceHighest, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.65))
                Behavior on color {
                    ColorAnimation { duration: Motion.settingsFeedback }
                }
            }
            Repeater {
                model: root.spec.ticks ? Math.round((slider.to - slider.from) / slider.stepSize) + 1 : 0
                Rectangle {
                    required property int index
                    x: slider.thumbInset - width / 2
                        + index / Math.max(1, Math.round((slider.to - slider.from) / slider.stepSize))
                            * slider.thumbTravel
                    anchors.verticalCenter: parent.verticalCenter
                    width: Tokens.grid * 0.65
                    height: width
                    radius: width / 2
                    color: x + width / 2 <= slider.thumbCenter ? Theme.bg : Theme.fgDim
                }
            }
        }
        handle: Rectangle {
            x: slider.leftPadding + slider.thumbCenter - width / 2
            y: (slider.height - height) / 2
            width: Tokens.settingsSliderThumb
            height: width
            radius: width / 2
            color: Theme.accent
            scale: Motion.reducedMotion ? 1 : slider.pressed ? Motion.settingsThumbScale
                : slider.hovered || slider.activeFocus ? Motion.settingsHoverScale : 1
            Behavior on scale {
                enabled: !Motion.reducedMotion
                SpringAnimation {
                    spring: Motion.launcherIconSpring
                    damping: Motion.launcherIconDamping
                    epsilon: Motion.launcherIconEpsilon
                }
            }
        }
    }
}
