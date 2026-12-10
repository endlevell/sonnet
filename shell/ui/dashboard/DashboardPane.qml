import QtQuick
import QtQuick.Layouts
import "../../core"
import ".."

Item {
    id: root
    objectName: "personalDashboard"
    required property bool opened
    required property bool reducedMotion
    required property string timeText
    required property var weather
    // Refresh the calendar from the same minute event as the island clock.
    property date today: new Date()
    onTimeTextChanged: today = new Date()
    onOpenedChanged: if (opened) today = new Date()

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.dashboardInset
        spacing: Tokens.dashboardGap

        Entrance {
            Layout.fillWidth: true
            Layout.preferredHeight: Tokens.dashboardGlanceHeight
            RowLayout {
                anchors.fill: parent
                spacing: Tokens.dashboardGap
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: Tokens.dashboardGlanceHeight * 1.3
                    radius: Tokens.radiusLarge
                    gradient: Gradient {
                        GradientStop {
                            position: 0
                            color: Qt.tint(Theme.surfaceRaised, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, Tokens.dashboardTileTint))
                        }
                        GradientStop { position: 1; color: Theme.surface }
                    }
                    Column {
                        anchors.fill: parent
                        anchors.margins: Tokens.dashboardInset
                        spacing: Tokens.grid / 2
                        Detail {
                            text: root.today.getHours() < 12 ? "Good morning"
                                : root.today.getHours() < 18 ? "Good afternoon" : "Good evening"
                        }
                        Text {
                            width: parent.width
                            text: root.timeText
                            color: Theme.fg
                            font.family: Tokens.fontDisplay
                            font.pixelSize: Tokens.dashboardClockSize
                            fontSizeMode: Text.HorizontalFit
                            minimumPixelSize: Tokens.fontBody
                            font.weight: Font.Bold
                            font.features: { "tnum": 1 }
                        }
                        Detail { text: root.today.toLocaleDateString(Qt.locale(), "dddd, d MMMM") }
                    }
                }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: Tokens.dashboardGlanceHeight
                    radius: Tokens.radiusLarge
                    gradient: Gradient {
                        GradientStop {
                            position: 0
                            color: Qt.tint(Theme.surfaceHighest, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, Tokens.dashboardTileTint))
                        }
                        GradientStop { position: 1; color: Theme.surface }
                    }
                    Item {
                        id: glyph
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.margins: Tokens.dashboardInset
                        width: Tokens.dashboardWeatherGlyph
                        height: width
                        visible: !!root.weather?.temperature && root.weather.temperature !== "—°"
                        readonly property bool sunny: ["Clear", "Mostly clear", "Partly cloudy"].includes(root.weather?.condition)
                        Rectangle {
                            anchors.right: parent.right
                            width: parent.width * 0.62
                            height: width
                            radius: width / 2
                            color: Theme.accent
                            visible: glyph.sunny
                        }
                        AssetIcon {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.topMargin: glyph.sunny ? Tokens.dashboardGap : 0
                            width: parent.width * 0.82
                            height: width
                            asset: "ui/cloud.svg"
                            tint: Theme.fg
                            visible: root.weather?.condition !== "Clear"
                        }
                    }
                    Column {
                        anchors.fill: parent
                        anchors.margins: Tokens.dashboardInset
                        spacing: 0
                        Detail { width: parent.width - (glyph.visible ? glyph.width : 0); text: root.weather?.location ?? "" }
                        Text {
                            text: root.weather?.temperature ?? "—°"
                            color: Theme.fg
                            font.family: Tokens.fontDisplay
                            font.pixelSize: Tokens.dashboardWeatherSize
                            font.weight: Font.DemiBold
                        }
                        Detail { text: root.weather?.condition || "Weather unavailable" }
                        Detail {
                            visible: !!root.weather?.high && !!root.weather?.low
                            text: visible ? "H: " + root.weather.high + "  L: " + root.weather.low : ""
                        }
                    }
                }
            }
        }
        Entrance {
            Layout.fillWidth: true
            Layout.fillHeight: true
            delay: Motion.dashboardStagger
            DashboardCalendar {
                anchors.fill: parent
                today: root.today
                reducedMotion: root.reducedMotion
            }
        }
        Entrance {
            Layout.fillWidth: true
            Layout.preferredHeight: Tokens.dashboardFocusHeight
            delay: Motion.dashboardStagger * 2
            DashboardFocus {
                anchors.fill: parent
                opened: root.opened
                reducedMotion: root.reducedMotion
            }
        }
    }

    component Detail: Text {
        width: parent.width
        color: Theme.fgDim
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.fontCaption
        elide: Text.ElideRight
        textFormat: Text.PlainText
    }

    component Entrance: Item {
        id: entry
        property int delay: 0
        property real progress: 0
        opacity: root.reducedMotion ? 1 : progress
        transform: Translate { y: root.reducedMotion ? 0 : Tokens.dashboardGap * (1 - entry.progress) }
        function enter(): void { if (root.opened && !root.reducedMotion) enterMotion.restart(); }
        Component.onCompleted: enter()
        Connections {
            target: root
            function onOpenedChanged(): void { entry.enter(); }
        }
        SequentialAnimation {
            id: enterMotion
            PauseAnimation { duration: Math.round(entry.delay / Motion.timeScale) }
            NumberAnimation {
                target: entry
                property: "progress"
                from: 0
                to: 1
                duration: Math.round(Motion.incomingDuration / Motion.timeScale)
                easing.type: Motion.incomingEasing
            }
        }
    }
}
