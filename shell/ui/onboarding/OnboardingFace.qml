import QtQuick
import QtQuick.Shapes
import "../../core"

Item {
    id: face
    property real gazeX: 0
    property real gazeY: 0
    property real smile: 0
    property real blink: 0

    readonly property real unit: width / Motion.onboarding.diameter
    readonly property real gaze: Motion.onboarding.gaze * unit
    Item {
        anchors.fill: parent
        transform: Translate { x: face.gazeX * face.gaze; y: face.gazeY * face.gaze }
        Repeater {
            model: [-1, 1]
            Rectangle {
                required property int modelData
                readonly property real turn: face.gazeX * modelData
                readonly property real smileLift: face.smile * (modelData < 0 ? 0.82 : 1)
                width: face.width * (0.087 + 0.012 * face.blink)
                    * (1 - Math.max(0, turn) * 0.17)
                height: face.width * 0.122
                x: (face.width - width) / 2 + modelData * face.width * 0.132
                y: face.height * 0.36 - smileLift * face.height * 0.028
                    - turn * face.gaze * 0.24
                radius: width / 2
                color: Theme.fg
                transform: Scale {
                    origin.y: height * 0.67
                    yScale: Math.max(0.09, (1 - face.blink)
                        * (1 - smileLift * Motion.onboarding.eyeSquint + Math.max(0, -face.gazeY) * 0.12))
                }
            }
        }
        Shape {
            id: mouth
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            readonly property real depth: Motion.onboarding.smileDepth * face.unit * face.smile
            readonly property real mouthY: face.height * 0.61
            ShapePath {
                strokeColor: Theme.fg
                strokeWidth: face.width * 0.027
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                startX: face.width * (0.41 - face.smile * 0.02)
                startY: mouth.mouthY - mouth.depth * 0.22
                PathQuad {
                    x: face.width * (0.59 + face.smile * 0.02)
                    y: mouth.mouthY - mouth.depth * 0.39
                    controlX: face.width * (0.50 + face.smile * 0.012)
                    controlY: mouth.mouthY + mouth.depth * 2
                }
            }
        }
    }
}
