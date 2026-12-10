import QtQuick
import "../../core"

Item {
    id: root
    required property string value
    required property string fontFamily
    required property int fontSize
    required property color ink
    required property color accent
    required property bool useGlass
    required property Item backdrop
    required property size sceneSize
    required property point sceneOrigin
    readonly property bool useFallback: !useGlass || shader.item?.status === ShaderEffect.Error

    // Align every digit by the same ink bounds so minute changes keep a common baseline.
    TextMetrics {
        id: digitMetrics
        text: "0"
        font.family: root.fontFamily
        font.pixelSize: root.fontSize
        font.weight: Font.Black
        font.features: { "tnum": 1 }
    }

    Item {
        id: glyph
        visible: !root.useFallback
        anchors.fill: parent
        Text {
            width: parent.width
            y: (parent.height - digitMetrics.tightBoundingRect.height) / 2
                - digitMetrics.tightBoundingRect.y - baselineOffset
            text: root.value
            horizontalAlignment: Text.AlignHCenter
            font: digitMetrics.font
            renderType: Text.NativeRendering
            color: "white"
        }
    }

    ShaderEffectSource {
        id: glyphMask
        sourceItem: root.useFallback ? null : glyph
        hideSource: true
        visible: false
    }

    Loader {
        id: shader
        anchors.fill: parent
        active: root.useGlass
        visible: !root.useFallback
        sourceComponent: ShaderEffect {
            fragmentShader: Qt.resolvedUrl("glass.frag.qsb")
            // Layer output is retained as the parent animates opacity, scale and transition blur.
            layer.enabled: true
            property var mask: glyphMask
            property var backgroundImage: root.backdrop
            property vector2d sceneStep: Qt.vector2d(1 / Math.max(1, root.sceneSize.width),
                1 / Math.max(1, root.sceneSize.height))
            property vector4d sceneRect: Qt.vector4d(root.sceneOrigin.x * sceneStep.x,
                root.sceneOrigin.y * sceneStep.y, width * sceneStep.x, height * sceneStep.y)
            property vector2d maskStep: Qt.vector2d(1 / Math.max(1, width), 1 / Math.max(1, height))
            property color accent: root.accent
            property real accentTint: Motion.lockGlassAccentTint
            property real refractionStrength: Motion.refractionStrength
            property real glassThickness: Motion.glassThickness
            property real highlightStrength: Motion.highlightStrength
            property real rimWidth: Motion.rimWidth
            property real tintAlpha: Motion.tintAlpha
            property real saturationBoost: Motion.saturationBoost
            property real brightnessBoost: Motion.brightnessBoost
            property real shadowStrength: Motion.shadowStrength
            property real innerShade: Motion.lockGlassInnerShade
            property real backdropDim: Motion.backdropDim
        }
    }

    Canvas {
        id: fallback
        anchors.fill: parent
        visible: root.useFallback
        onVisibleChanged: if (visible) requestPaint()
        onWidthChanged: if (visible) requestPaint()
        onHeightChanged: if (visible) requestPaint()
        onPaint: {
            const ctx = getContext("2d");
            if (!ctx) return;
            ctx.reset();
            ctx.clearRect(0, 0, width, height);
            ctx.font = '900 ' + root.fontSize + 'px "' + root.fontFamily + '"';
            ctx.textAlign = "center";
            ctx.textBaseline = "alphabetic";
            const bounds = digitMetrics.tightBoundingRect;
            const top = (height - bounds.height) / 2;
            const gradient = ctx.createLinearGradient(0, top, 0, top + bounds.height);
            gradient.addColorStop(0, Qt.alpha(root.ink, Motion.lockGlassFallbackOpacity * 0.8));
            gradient.addColorStop(1, Qt.alpha(root.accent, Motion.lockGlassFallbackOpacity * 0.38));
            ctx.fillStyle = gradient;
            ctx.strokeStyle = Qt.alpha(root.ink, Motion.lockGlassFallbackRim);
            ctx.lineWidth = Tokens.hairline;
            const baseline = top - bounds.y;
            ctx.fillText(root.value, width / 2, baseline);
            ctx.strokeText(root.value, width / 2, baseline);
        }
        Connections {
            target: root
            function onValueChanged(): void { if (fallback.visible) fallback.requestPaint(); }
            function onFontSizeChanged(): void { if (fallback.visible) fallback.requestPaint(); }
            function onFontFamilyChanged(): void { if (fallback.visible) fallback.requestPaint(); }
            function onInkChanged(): void { if (fallback.visible) fallback.requestPaint(); }
            function onAccentChanged(): void { if (fallback.visible) fallback.requestPaint(); }
        }
        Connections {
            target: Motion
            function onLockGlassFallbackOpacityChanged(): void { if (fallback.visible) fallback.requestPaint(); }
            function onLockGlassFallbackRimChanged(): void { if (fallback.visible) fallback.requestPaint(); }
        }
    }
}
