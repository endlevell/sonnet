pragma Singleton
import QtQuick

QtObject {
    readonly property var palette: Daemon.palette
    readonly property bool ready: palette !== null
    readonly property color bg: ready ? palette.bg : "transparent"
    readonly property color surface: ready ? palette.surface : "transparent"
    readonly property color surfaceRaised: ready ? palette.surfaceRaised : "transparent"
    readonly property color surfaceHighest: ready ? palette.surfaceHighest : "transparent"
    readonly property color fg: ready ? palette.fg : "transparent"
    readonly property color fgDim: ready ? palette.fgDim : "transparent"
    readonly property color fgFaint: ready ? palette.fgFaint : "transparent"
    readonly property color accent: !ready ? "transparent"
        : Settings.value("appearance.wallpaperAccent", true) ? palette.accent
        : defaultAccent
    readonly property color defaultAccent: Qt.rgba(135 / 255, 175 / 255, 225 / 255, 1)
    readonly property color border: ready ? palette.border : "transparent"

    readonly property color powerLockHighlight: palette?.powerHighlights?.[0] ?? surfaceHighest
    readonly property color powerLogoutHighlight: palette?.powerHighlights?.[1] ?? surfaceHighest
    readonly property color powerRebootHighlight: palette?.powerHighlights?.[2] ?? surfaceHighest
    readonly property color powerShutdownHighlight: palette?.powerHighlights?.[3] ?? surfaceHighest
    readonly property color widgetWeather: palette?.wallpaperSwatches?.[0] ?? palette?.accent ?? surface
    readonly property color widgetCalendar: palette?.wallpaperSwatches?.[1] ?? palette?.accent ?? surface
    readonly property color widgetSystem: palette?.wallpaperSwatches?.[2] ?? palette?.accent ?? surface
    readonly property color widgetMedia: palette?.wallpaperSwatches?.[3] ?? palette?.accent ?? surface

    readonly property bool widgetLightTheme: widgetLuminance(fg) < widgetLuminance(bg)
    readonly property color widgetLight: widgetLightTheme ? bg : fg
    readonly property color widgetDark: widgetLightTheme ? fg : bg

    function widgetLuminance(color: color): real {
        function linear(channel) {
            return channel <= 0.04045 ? channel / 12.92 : Math.pow((channel + 0.055) / 1.055, 2.4);
        }
        return 0.2126 * linear(color.r) + 0.7152 * linear(color.g) + 0.0722 * linear(color.b);
    }

    function widgetInk(surface: color): color {
        const luminance = widgetLuminance(surface) + 0.05;
        const dark = widgetLuminance(widgetDark) + 0.05;
        const light = widgetLuminance(widgetLight) + 0.05;
        if (luminance / dark >= 4.5) return widgetDark;
        if (light / luminance >= 4.5) return widgetLight;
        return luminance >= Math.sqrt(0.05 * 1.05) ? Qt.darker(widgetDark, 3) : Qt.lighter(widgetLight, 2);
    }
}
