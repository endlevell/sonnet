import QtQuick
import QtQuick.Templates as T
import "../core"

Item {
    id: root
    required property string label
    required property string asset
    required property int level
    property int minimum: 0
    property bool available: true
    property bool busy: false
    property bool muted: false
    property string iconActionLabel: ""
    property string advancedActionLabel: ""
    property bool reducedMotion: Motion.reducedMotion
    signal committed(int value)
    signal iconActivated()
    signal advancedRequested()

    function focusSlider(): void { slider.forceActiveFocus(); }

    Keys.onPressed: event => {
        if (advancedActionLabel && (event.key === Qt.Key_Menu
                || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier)))) {
            event.accepted = true;
            advancedRequested();
        }
    }

    TapHandler {
        enabled: root.advancedActionLabel.length > 0
        acceptedButtons: Qt.RightButton
        onTapped: root.advancedRequested()
    }

    onBusyChanged: {
        if (slider.pressed)
            slider.blockedGesture = true;
        else if (!busy)
            slider.restore();
    }

    Text {
        x: Tokens.controlGap
        y: Tokens.controlLabelTop
        width: Math.max(0, readout.x - x - Tokens.controlGap)
        text: root.label
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Theme.fg
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.controlLabelFont
        font.weight: Font.DemiBold
    }
    Text {
        id: readout
        anchors.right: parent.right
        anchors.rightMargin: Tokens.controlGap
        y: Tokens.controlLabelTop
        text: root.available ? Math.round(slider.blockedGesture ? root.level : slider.value) + "%" : "Unavailable"
        color: Theme.fgDim
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.fontBody
        font.features: { "tnum": 1 }
    }
    T.Slider {
        id: slider
        objectName: "controlLevelSlider"
        property bool blockedGesture: false
        x: Tokens.controlGap
        width: parent.width - x * 2
        y: Tokens.controlTrackTop
        height: Tokens.controlTrackHeight
        padding: 0
        from: root.minimum
        to: 100
        value: root.level
        stepSize: 1
        live: false
        snapMode: T.Slider.SnapAlways
        enabled: root.available
        focusPolicy: Qt.StrongFocus
        Accessible.name: root.label
        Accessible.description: root.busy ? "Updating controls" : root.advancedActionLabel
        function restore(): void { value = Qt.binding(() => root.level); }
        function commit(): void {
            if (!enabled || root.busy || blockedGesture)
                restore();
            else if (value !== root.level)
                root.committed(Math.round(value));
        }
        onMoved: { if (!pressed) commit(); }
        onPressedChanged: {
            // The provider can refresh during a drag. Keep focus, but discard a
            // gesture whose preview overlapped an in-flight desktop operation.
            if (pressed) {
                blockedGesture = root.busy;
            } else {
                commit();
                blockedGesture = false;
            }
        }
        background: Rectangle {
            radius: height / 2
            color: slider.visualFocus ? Theme.surfaceHighest : Theme.bg
            clip: true
            Rectangle {
                id: fill
                width: root.available ? parent.width * (slider.blockedGesture
                    ? (root.level - slider.from) / (slider.to - slider.from) : slider.visualPosition) : 0
                height: parent.height
                radius: height / 2
                color: slider.visualFocus ? Theme.fg : root.muted ? Theme.fgDim : Theme.accent
                Behavior on color {
                    ColorAnimation { duration: Math.round(Motion.controlFeedbackDuration / Motion.timeScale) }
                }
                Behavior on width {
                    enabled: !root.reducedMotion && !slider.pressed
                    SpringAnimation {
                        spring: Motion.controlLevelSpring
                        damping: Motion.controlLevelDamping
                        epsilon: Motion.epsilon
                    }
                }
            }
            T.AbstractButton {
                id: iconButton
                width: Tokens.controlTrackIcon + Tokens.controlGap
                height: parent.height
                enabled: slider.enabled && root.iconActionLabel.length > 0
                hoverEnabled: enabled
                focusPolicy: Qt.StrongFocus
                Accessible.name: root.iconActionLabel
                Accessible.ignored: !root.iconActionLabel
                onClicked: root.iconActivated()
                background: Rectangle {
                    radius: height / 2
                    color: iconButton.visualFocus || iconButton.hovered ? Theme.surfaceHighest : "transparent"
                }
                AssetIcon {
                    anchors.centerIn: parent
                    width: Tokens.controlTrackIcon
                    height: width
                    asset: root.asset
                    scale: iconButton.pressed && !root.reducedMotion ? Motion.outgoingScale : 1
                    Behavior on scale {
                        enabled: !root.reducedMotion
                        NumberAnimation {
                            duration: Math.round(Motion.controlFeedbackDuration / Motion.timeScale)
                            easing.type: Motion.incomingEasing
                        }
                    }
                    tint: fill.width >= x + width && !iconButton.visualFocus && !iconButton.hovered
                        ? Theme.bg : Theme.fgDim
                }
            }
        }
    }
}
