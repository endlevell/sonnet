import QtQuick
import QtQuick.Shapes
import QtQml.Models
import "../../core"

Item {
    id: root
    required property string style
    required property var values
    required property var peaks
    required property int count
    required property real bandWidth
    required property real gap
    required property bool rounded
    required property bool mirror
    required property real radialRadius
    required property real radialRotation
    required property bool waveFill
    required property color accent
    required property color secondary
    required property real glow
    property bool fullWidth: false
    property real bottomPadding: 0

    readonly property bool radial: style === "radial"
    readonly property real inset: Tokens.grid * 2
    readonly property real sideInset: fullWidth && !radial
        ? Math.max(inset, Math.round(width * Tokens.desktopSpectrumSideInsetRatio)) : inset
    readonly property real bottomInset: radial ? inset : Math.max(inset, bottomPadding)
    readonly property real usableWidth: Math.max(0, width - sideInset * 2)
    readonly property real usableHeight: Math.max(0, height - inset - bottomInset)
    readonly property real circleLimit: Math.min(usableWidth, usableHeight) / 2
    readonly property real radius: Math.min(radialRadius, Math.max(0, circleLimit - inset))
    readonly property real bandScale: fullWidth && !radial ? width / Tokens.desktopSpectrumReferenceWidth : 1
    readonly property real spacing: Math.min(gap * bandScale, usableWidth / (count * 2))
    readonly property real barWidth: radial
        ? Math.min(bandWidth, Math.max(Tokens.hairline, (radius + inset) * Math.PI * 2 / count - spacing))
        : Math.min(bandWidth * bandScale, Math.max(0, (usableWidth - (count - 1) * spacing) / count))
    readonly property real chartWidth: count * barWidth + (count - 1) * spacing

    Loader {
        anchors.fill: parent
        sourceComponent: root.style === "wave" ? wave : bars
    }

    Component {
        id: bars
        Item {
            Repeater {
                model: root.count
                delegate: Item {
                    id: band
                    required property int index
                    readonly property bool centered: root.mirror && !root.radial
                    readonly property real length: Math.max(Tokens.mediaSpectrumFloor,
                        (height - Tokens.mediaSpectrumFloor) * (root.values[index] ?? 0))
                    readonly property real peak: Math.max(Tokens.mediaSpectrumFloor,
                        (height - Tokens.mediaSpectrumFloor) * (root.peaks[index] ?? 0))
                    readonly property color tint: Qt.tint(root.accent, Qt.alpha(root.secondary, index / Math.max(1, root.count - 1)))
                    width: root.barWidth
                    height: root.radial ? Math.max(0, root.circleLimit - root.radius) : root.usableHeight
                    x: root.radial ? (root.width - width) / 2
                        : (root.width - root.chartWidth) / 2 + index * (width + root.spacing)
                    y: root.radial ? root.height / 2 - root.radius - height : root.inset
                    transform: Rotation {
                        origin.x: band.width / 2
                        origin.y: band.height + root.radius
                        angle: root.radial ? root.radialRotation + 360 * band.index / root.count : 0
                    }

                    Loader {
                        active: root.glow > 0
                        anchors.fill: filament
                        sourceComponent: Item {
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: -Tokens.grid
                                radius: root.rounded ? width / 2 : Tokens.grid
                                color: Qt.alpha(band.tint, root.glow * 0.13)
                            }
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: -Tokens.grid / 2
                                radius: root.rounded ? width / 2 : Tokens.grid / 2
                                color: Qt.alpha(band.tint, root.glow * 0.24)
                            }
                        }
                    }
                    Rectangle {
                        id: filament
                        width: parent.width
                        height: Math.min(parent.height, band.length)
                        y: band.centered ? (parent.height - height) / 2 : parent.height - height
                        radius: root.rounded ? Math.min(width, height) / 2 : 0
                        color: band.tint
                    }
                    Rectangle {
                        width: parent.width
                        height: Tokens.hairline * 2
                        y: Math.max(0, parent.height - (band.centered ? (parent.height + band.peak) / 2 : band.peak) - height)
                        radius: root.rounded ? height / 2 : 0
                        color: band.tint
                        visible: root.peaks.length > 0 && band.peak > band.length + height
                    }
                }
            }
        }
    }

    Component {
        id: wave
        Shape {
            id: curve
            readonly property real stroke: Tokens.grid * 1.5
            readonly property real waveFloor: height - root.bottomInset - stroke / 2
            readonly property real startEdge: root.sideInset + stroke / 2
            readonly property real endEdge: width - startEdge
            readonly property real span: Math.max(0, waveFloor - root.inset - stroke / 2)
            readonly property real step: (endEdge - startEdge) / Math.max(1, root.count - 1)

            function heightAt(band: int): real {
                return waveFloor - Tokens.mediaSpectrumFloor - (root.values[band] ?? 0) * span;
            }

            WavePath {
                plot: curve
                drawing: root.glow > 0
                fillColor: "transparent"
                strokeWidth: curve.stroke + Tokens.grid * 2
                strokeColor: Qt.alpha(root.accent, root.glow * 0.22)
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
            }
            WavePath {
                plot: curve
                drawing: root.waveFill
                fillBelow: true
                strokeWidth: -1
                fillGradient: LinearGradient {
                    x1: curve.startEdge; x2: curve.endEdge
                    GradientStop { position: 0; color: Qt.alpha(root.accent, 0.22) }
                    GradientStop { position: 1; color: Qt.alpha(root.secondary, 0.22) }
                }
            }
            WavePath {
                plot: curve
                ribbon: true
                strokeWidth: -1
                fillGradient: LinearGradient {
                    x1: curve.startEdge; x2: curve.endEdge
                    GradientStop { position: 0; color: root.accent }
                    GradientStop { position: 1; color: root.secondary }
                }
            }
        }
    }

    component WavePath: ShapePath {
        id: path
        required property Item plot
        property bool drawing: true
        property bool ribbon: false
        property bool fillBelow: false
        readonly property int segmentCount: Math.max(0, root.count - 1)

        startX: plot.startEdge
        startY: plot.heightAt(0) - (ribbon ? plot.stroke / 2 : 0)

        function updateElements(): void {
            const elements = [];
            for (let i = 0; i < segments.count; ++i) {
                if (ribbon && i === segmentCount) elements.push(edge);
                elements.push(segments.objectAt(i));
            }
            if (drawing && fillBelow) elements.push(edge, floor);
            if (drawing && ribbon) elements.push(startClosure);
            pathElements = elements;
        }
        onDrawingChanged: Qt.callLater(updateElements)
        Component.onCompleted: Qt.callLater(updateElements)

        property PathLine edge: PathLine {
            x: path.plot.endEdge
            y: path.fillBelow ? path.plot.waveFloor : path.plot.heightAt(root.count - 1) + path.plot.stroke / 2
        }
        property PathLine floor: PathLine { x: path.plot.startEdge; y: path.plot.waveFloor }
        property PathLine startClosure: PathLine { x: path.startX; y: path.startY }

        property Instantiator segments: Instantiator {
            model: path.drawing ? path.segmentCount * (path.ribbon ? 2 : 1) : 0
            onObjectAdded: Qt.callLater(path.updateElements)
            onObjectRemoved: Qt.callLater(path.updateElements)

            delegate: PathCubic {
                required property int index
                readonly property bool reverse: index >= path.segmentCount
                readonly property int endBand: reverse ? path.segmentCount * 2 - index - 1 : index + 1
                readonly property int startBand: endBand + (reverse ? 1 : -1)
                readonly property real offset: !path.ribbon ? 0 : path.plot.stroke * (reverse ? 0.5 : -0.5)
                control1X: path.plot.startEdge + (startBand + endBand) / 2 * path.plot.step
                control2X: control1X
                control1Y: path.plot.heightAt(startBand) + offset
                control2Y: y
                x: path.plot.startEdge + endBand * path.plot.step
                y: path.plot.heightAt(endBand) + offset
            }
        }
    }
}
