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
                width: face.width * 0.087
                height: face.width * 0.122
                x: (face.width - width) / 2 + modelData * face.width * 0.132
                y: face.height * 0.36 - face.smile * face.height * 0.018
                radius: width / 2
                color: Theme.fg
                scale: 1 - Math.max(0, face.gazeX * modelData) * 0.16
                transform: Scale {
                    origin.y: height / 2
                    yScale: Math.max(0.09, 1 - face.blink - face.smile * Motion.onboarding.eyeSquint)
                }
            }
        }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: Theme.fg
                strokeWidth: face.width * 0.027
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                startX: face.width * 0.41
                startY: face.height * 0.61
                PathQuad {
                    x: face.width * 0.59
                    y: face.height * 0.61
                    controlX: face.width / 2
                    controlY: y + Motion.onboarding.smileDepth * face.unit * face.smile * 2
                }
            }
        }
    }
}
