import QtQuick
import Quickshell
import Quickshell.Wayland
import "../../core"
import ".."

PanelWindow {
    id: overlay
    required property Onboarding session
    readonly property bool destination: screen === session.targetScreen
    readonly property bool primary: screen === (session.cardVisible ? session.cardScreen : session.originScreen)
    readonly property var motion: Motion.onboarding
    readonly property var frame: session.frame
    readonly property real handoffFraction: 0.28

    anchors { top: true; bottom: true; left: true; right: true }
    // Setting exclusiveZone explicitly switches the panel back to Normal.
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "sonnet-onboarding"
    WlrLayershell.keyboardFocus: primary ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Item {
        id: scene
        anchors.fill: parent
        focus: overlay.primary
        Component.onCompleted: if (overlay.primary) forceActiveFocus()
        Connections {
            target: overlay
            function onPrimaryChanged(): void { if (overlay.primary) scene.forceActiveFocus(); }
        }
        Keys.onEscapePressed: event => {
            session.finish();
            event.accepted = true;
        }
        Keys.onPressed: event => {
            if (session.intro && !session.cardVisible
                && [Qt.Key_Space, Qt.Key_Return, Qt.Key_Enter].includes(event.key)) {
                session.welcome();
                event.accepted = true;
            }
        }

        Loader {
            anchors.fill: parent
            active: (session.awaitingIslandFrame || session.phase === "reveal")
                && overlay.destination && overlay.frame.width > 0
            sourceComponent: ShaderEffect {
                readonly property vector2d viewport: Qt.vector2d(width, height)
                readonly property vector2d center: Qt.vector2d(overlay.frame.x - overlay.screen.x, overlay.frame.y - overlay.screen.y)
                readonly property vector2d halfSize: Qt.vector2d(overlay.frame.width / 2, overlay.frame.height / 2)
                readonly property real radius: overlay.frame.radius
                readonly property real topRadius: overlay.frame.topRadius
                readonly property real travelProgress: session.awaitingIslandFrame ? 0 : session.progress
                readonly property real extent: session.distance
                readonly property real echoDelay: session.echoFraction
                readonly property real ringWidth: overlay.motion.ringWidth
                readonly property real feather: overlay.motion.feather
                readonly property real glow: overlay.motion.ringGlow
                readonly property real echoStrength: overlay.motion.echoStrength
                readonly property color accent: Theme.accent
                fragmentShader: "reveal.frag.qsb"
                onStatusChanged: if (status === ShaderEffect.Error) Qt.callLater(session.welcome)
            }
        }

        Rectangle {
            anchors.fill: parent
            color: "black"
            visible: session.character || session.awaitingIslandFrame || session.phase === "fade" || (session.phase === "reveal" && !overlay.destination)
            opacity: session.character || session.awaitingIslandFrame ? 1 : 1 - session.progress
        }

        Loader {
            active: session.awaitingIslandFrame || session.phase === "rise"
                || (overlay.destination && session.phase === "reveal" && session.progress < overlay.handoffFraction)
                || (session.character && overlay.screen === session.originScreen)
            sourceComponent: Item {
                id: actor
                readonly property bool landed: session.awaitingIslandFrame || session.phase === "reveal"
                readonly property real t: landed ? 1 : session.phase === "rise" ? session.progress : 0
                readonly property real lift: Math.max(0, Math.min(1, (t - 0.10) / 0.75))
                readonly property real path: ease(lift)
                readonly property real shape: ease((t - 0.20) / 0.65)
                readonly property real anticipation: pulse(t / 0.20) * overlay.motion.anticipation
                readonly property real stretch: pulse(lift) * overlay.motion.stretch
                readonly property real settleTime: Math.max(0, (t - 0.72) / 0.28)
                readonly property real settle: Math.pow(1 - settleTime, 2) * Math.exp(-3 * Motion.heightDamping * settleTime)
                    * Math.sin(Motion.heightSpring * 2 * settleTime) * overlay.motion.anticipation
                readonly property real ambient: (1 - ease(t / 0.18)) * session.breath * overlay.motion.breatheAmount
                readonly property real emergence: session.phase === "appear" ? session.progress : 1
                readonly property real lighting: 1 - ease((t - 0.25) / 0.53)

                function ease(value: real): real {
                    const x = Math.max(0, Math.min(1, value));
                    return x * x * x * (x * (x * 6 - 15) + 10);
                }

                function pulse(value: real): real {
                    return Math.pow(Math.sin(Math.PI * Math.max(0, Math.min(1, value))), 2);
                }

                readonly property real hostX: session.originScreen.x + session.originScreen.width / 2
                readonly property real hostY: session.originScreen.y + session.originScreen.height / 2
                readonly property real diameter: overlay.motion.diameter
                readonly property real endWidth: overlay.frame.width ?? diameter
                readonly property real endHeight: overlay.frame.height ?? diameter
                readonly property real endRadius: overlay.frame.radius ?? diameter / 2

                x: hostX + ((overlay.frame.x ?? hostX) - hostX) * path - overlay.screen.x - width / 2
                y: hostY + ((overlay.frame.y ?? hostY) - hostY) * path - overlay.screen.y - height / 2
                width: diameter + (endWidth - diameter) * shape
                height: diameter + (endHeight - diameter) * shape
                opacity: session.phase === "reveal" ? 1 - ease(session.progress / overlay.handoffFraction) : emergence
                scale: overlay.motion.startScale + (1 - overlay.motion.startScale) * emergence + ambient
                transform: Scale {
                    origin.x: actor.width / 2
                    origin.y: actor.height / 2
                    xScale: 1 + actor.anticipation - actor.stretch * 0.65 + actor.settle
                    yScale: 1 - actor.anticipation + actor.stretch - actor.settle
                }

                Loader {
                    anchors.fill: parent
                    active: actor.lighting > 0
                    sourceComponent: Repeater {
                        model: 10
                        Rectangle {
                            required property int index
                            anchors.fill: parent
                            anchors.margins: -(10 - index) * Tokens.grid * 0.5
                            radius: actor.height / 2 - anchors.margins
                            color: "transparent"
                            border.width: Tokens.grid * 0.5
                            border.color: Theme.accent
                            opacity: overlay.motion.bodyGlow * (index + 1) / 20 * actor.lighting
                        }
                    }
                }
                IslandSurface {
                    anchors.fill: parent
                    readonly property real initialRadius: actor.diameter / 2
                    readonly property real targetTopRadius: overlay.frame.topRadius ?? actor.endRadius
                    radius: initialRadius + (actor.endRadius - initialRadius) * actor.shape
                    topLeftRadius: initialRadius + (targetTopRadius - initialRadius) * actor.shape
                    topRightRadius: topLeftRadius
                    color: overlay.frame.color ?? Theme.bg
                    Rectangle {
                        anchors.fill: parent
                        radius: parent.radius
                        topLeftRadius: parent.topLeftRadius
                        topRightRadius: parent.topRightRadius
                        opacity: actor.lighting
                        visible: opacity > 0
                        color: "transparent"
                        border.width: Tokens.hairline
                        border.color: Theme.accent
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: parent.radius
                        visible: opacity > 0
                        opacity: overlay.motion.rimLight * actor.lighting
                        gradient: Gradient {
                            GradientStop { position: 0; color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.65) }
                            GradientStop { position: 0.6; color: "transparent" }
                        }
                    }
                }
                OnboardingFace {
                    anchors.centerIn: parent
                    width: actor.diameter
                    height: width
                    gazeX: session.gazeX
                    gazeY: session.gazeY
                    blink: session.blink
                    smile: session.smile
                    opacity: 1 - actor.ease((actor.t - 0.14) / 0.48)
                    visible: opacity > 0
                    scale: 1 - actor.shape * 0.5
                }
            }
        }

        Rectangle {
            anchors.fill: parent
            color: "black"
            opacity: overlay.motion.scrim * cardLayer.opacity
        }
        TapHandler {
            enabled: session.intro && !cardLayer.item?.interactive
            onTapped: session.welcome()
        }
        Loader {
            id: cardLayer
            anchors.centerIn: parent
            width: Math.min(scene.width * 0.88, Tokens.grid * 114)
            height: Math.min(scene.height * 0.86, Tokens.grid * 96)
            active: session.cardVisible && overlay.screen === session.cardScreen
            opacity: active && session.phase !== "closing" ? 1 : 0
            focus: active
            Behavior on opacity {
                NumberAnimation {
                    duration: session.ms(session.phase === "closing" ? overlay.motion.cardOut : overlay.motion.cardIn)
                    easing.type: Easing.OutCubic
                }
            }
            scale: Motion.reducedMotion ? 1 : overlay.motion.cardScale + (1 - overlay.motion.cardScale) * opacity
            transform: Translate { y: Motion.reducedMotion ? 0 : overlay.motion.cardTravel * (1 - cardLayer.opacity) }
            onStatusChanged: if (status === Loader.Error) Qt.callLater(session.finish)
            sourceComponent: OnboardingCard {
                session: overlay.session
                interactive: session.phase !== "closing"
            }
        }
    }
}
