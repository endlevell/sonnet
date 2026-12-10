import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Controls.Basic as Controls
import "../../core"
import "../settings"
import ".."

FocusScope {
    id: card
    required property Onboarding session
    required property bool interactive
    readonly property var motion: Motion.onboarding
    readonly property bool bookend: displayedStep === 0 || displayedStep === 5
    readonly property var stepIcons: ["", "appearance", "island", "desktop", "keybinds", ""]
    readonly property color accentWash: Qt.tint(Theme.bg, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, bookend ? 0.24 : 0.15))
    readonly property color accentSurface: Qt.tint(Theme.surfaceRaised, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22))
    readonly property real headingSize: Tokens.settingsTitleFont * (bookend ? 1.65 : 1.24)
    property int displayedStep: session.step
    property real pageProgress: 1
    property int pageDirection: 1
    readonly property var titles: ["Welcome to Sonnet", "Make it yours", "Choose your look",
        "Pick your extras", "Find your shortcuts", "You’re all set"]
    readonly property var subtitles: ["Let’s set things up for you.",
        "Choose the backdrop and accent for your desktop.", "Adjust how the island and clock appear.",
        "Enable the desktop features you want to see.", "These shortcuts come from your current Hyprland bindings.",
        "Your desktop is ready. You can revisit these choices in Settings."]

    enabled: interactive
    focus: true
    Component.onCompleted: if (interactive) forceActiveFocus()
    HoverHandler { id: pointer; enabled: !Motion.reducedMotion }

    Connections {
        target: session
        function onStepChanged(): void {
            card.pageDirection = session.direction;
            pageChange.restart();
        }
    }
    SequentialAnimation {
        id: pageChange
        NumberAnimation {
            target: card; property: "pageProgress"; to: 0
            duration: session.ms(card.motion.step * 0.4); easing.type: Easing.InQuad
        }
        ScriptAction { script: card.displayedStep = session.step }
        NumberAnimation {
            target: card; property: "pageProgress"; to: 1
            duration: session.ms(card.motion.step * 0.6); easing.type: Easing.OutQuart
        }
    }
    RectangularShadow {
        anchors.fill: parent
        radius: Tokens.radiusLarge
        blur: Tokens.grid * 7
        offset: Qt.vector2d(0, Tokens.grid * 2)
        color: Qt.rgba(0, 0, 0, Tokens.pickerBadgeShadowOpacity)
    }
    Rectangle {
        anchors.fill: parent
        radius: Tokens.radiusLarge
        border.width: Tokens.hairline
        border.color: Qt.tint(Theme.surfaceHighest, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.28))
        gradient: Gradient {
            GradientStop { position: 0; color: card.accentWash }
            GradientStop { position: 0.68; color: Theme.bg }
        }
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.grid * 6
        spacing: Tokens.grid * 4

        Flickable {
            id: pages
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: Math.max(height, page.implicitHeight)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }
            Connections {
                target: card
                function onDisplayedStepChanged(): void { pages.contentY = 0; }
            }
            ColumnLayout {
                id: page
                width: parent.width
                y: card.bookend ? Math.max(0, (parent.height - height) / 2) : 0
                spacing: Tokens.grid * 3
                opacity: card.pageProgress
                transform: Translate {
                    x: Motion.reducedMotion ? 0 : (card.displayedStep === session.step ? 1 : -1)
                        * card.pageDirection * (1 - card.pageProgress) * card.motion.stepTravel
                }

                Item {
                    id: badge
                    visible: card.bookend
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: Math.min(page.width * 0.66, Tokens.grid * 52)
                    Layout.preferredHeight: Math.min(width * 0.67, card.height * 0.36)
                    Repeater {
                        model: 3
                        Rectangle {
                            required property int index
                            anchors.centerIn: parent
                            width: emblem.width + (badge.height - emblem.width) * (index + 1) / 3
                            height: width
                            radius: width / 2
                            color: "transparent"
                            border.width: Tokens.hairline
                            border.color: Theme.accent
                            opacity: (3 - index) * 0.13
                        }
                    }
                    Rectangle {
                        id: emblem
                        anchors.centerIn: parent
                        width: Math.min(badge.height * 0.78, Tokens.grid * 23)
                        height: width
                        radius: width / 2
                        gradient: Gradient {
                            GradientStop { position: 0; color: card.accentSurface }
                            GradientStop { position: 1; color: Theme.bg }
                        }
                        border.color: Theme.accent
                        border.width: Tokens.hairline
                    }
                    OnboardingFace {
                        id: smallFace
                        anchors.fill: emblem
                        gazeX: pointer.hovered ? (pointer.point.position.x / card.width - 0.5) * 2 : 0
                        gazeY: pointer.hovered ? (pointer.point.position.y / card.height - 0.5) * 2 : 0
                        smile: 0.9
                        Behavior on gazeX { NumberAnimation { duration: Motion.settingsFeedback; easing.type: Easing.OutCubic } }
                        Behavior on gazeY { NumberAnimation { duration: Motion.settingsFeedback; easing.type: Easing.OutCubic } }
                        SequentialAnimation on blink {
                            running: badge.visible && card.interactive && !Motion.reducedMotion
                            loops: Animation.Infinite
                            PauseAnimation { duration: session.ms(card.motion.idleBlink) }
                            NumberAnimation { to: 1; duration: session.ms(card.motion.blink) }
                            NumberAnimation { to: 0; duration: session.ms(card.motion.blink) }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.grid * 3
                    Loader {
                        active: !card.bookend
                        visible: active
                        Layout.preferredWidth: Tokens.grid * 10
                        Layout.preferredHeight: width
                        sourceComponent: Rectangle {
                            radius: Tokens.radiusMedium
                            color: card.accentSurface
                            AssetIcon {
                                anchors.centerIn: parent
                                width: Tokens.grid * 5
                                height: width
                                asset: "settings/" + card.stepIcons[card.displayedStep] + ".svg"
                                tint: Theme.accent
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: card.bookend ? Text.AlignHCenter : Text.AlignLeft
                        text: card.titles[card.displayedStep]
                        color: Theme.fg
                        font.family: Tokens.pickerFont
                        font.pixelSize: card.headingSize
                        font.letterSpacing: -card.headingSize * 0.028
                        font.weight: Font.DemiBold
                        wrapMode: Text.Wrap
                    }
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: card.bookend ? Text.AlignHCenter : Text.AlignLeft
                    text: card.subtitles[card.displayedStep]
                    color: Theme.fgDim
                    font.family: Tokens.fontFamily
                    font.pixelSize: Tokens.settingsLabelFont
                    wrapMode: Text.Wrap
                }
                Loader {
                    Layout.fillWidth: true
                    active: card.displayedStep > 0 && card.displayedStep < 5
                    sourceComponent: [null, wallpaperStep, lookStep, featuresStep, shortcutsStep][card.displayedStep] ?? null
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            visible: card.displayedStep > 0
            spacing: Tokens.grid * 1.5
            Item { Layout.fillWidth: true }
            Repeater {
                model: 5
                Rectangle {
                    required property int index
                    Layout.preferredWidth: Tokens.grid * 5
                    Layout.preferredHeight: Tokens.grid
                    radius: height / 2
                    color: Theme.surfaceHighest
                    Rectangle {
                        width: parent.width * (index < session.step ? 1 : 0)
                        height: parent.height
                        radius: parent.radius
                        color: Theme.accent
                        opacity: index === session.step - 1 ? 1 : 0.5
                        Behavior on width {
                            enabled: !Motion.reducedMotion
                            NumberAnimation { duration: session.ms(card.motion.step); easing.type: Easing.OutQuart }
                        }
                        Behavior on opacity { NumberAnimation { duration: Motion.settingsFeedback } }
                    }
                }
            }
            Item { Layout.fillWidth: true }
        }
        RowLayout {
            Layout.fillWidth: card.displayedStep > 0 && card.displayedStep < 5
            Layout.alignment: Qt.AlignHCenter
            spacing: Tokens.grid * 2
            enabled: !pageChange.running
            SettingsButton {
                visible: card.displayedStep > 0
                text: "Back"
                onClicked: session.navigate(session.step - 1)
            }
            Item { visible: card.displayedStep > 0 && card.displayedStep < 5; Layout.fillWidth: true }
            SettingsButton {
                visible: card.displayedStep < 5
                sharedSelection: card.displayedStep === 0
                text: card.displayedStep === 0 ? "Skip for now" : "Skip"
                onClicked: session.step === 0 ? session.finish() : session.navigate(session.step + 1)
            }
            SettingsButton {
                id: next
                text: card.displayedStep === 0 ? "Get started" : card.displayedStep === 5 ? "Start using Sonnet" : "Next"
                selected: true
                leftPadding: Tokens.grid * 4
                rightPadding: leftPadding
                background: Rectangle {
                    radius: height / 2
                    color: next.down ? Qt.darker(Theme.accent, 1.12) : next.hovered ? Qt.lighter(Theme.accent, 1.07) : Theme.accent
                    border.width: next.visualFocus ? Tokens.hairline * 2 : 0
                    border.color: Theme.fg
                    Behavior on color { ColorAnimation { duration: Motion.settingsFeedback } }
                }
                contentItem: Text {
                    text: next.text
                    color: Theme.widgetInk(next.background.color)
                    scale: next.down && !Motion.reducedMotion ? Motion.settingsPressScale : 1
                    Behavior on scale { NumberAnimation { duration: Motion.settingsFeedback; easing.type: Easing.OutQuart } }
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    font.family: Tokens.fontFamily
                    font.pixelSize: Tokens.settingsLabelFont
                    font.weight: Font.DemiBold
                }
                onClicked: session.step === 5 ? session.finish() : session.navigate(session.step + 1)
            }
        }
    }

    component Preference: SettingsRow {
        id: row
        required property string key
        required property bool fallback
        SettingsToggle {
            anchors.right: parent.right
            label: row.label
            checked: Settings.value(row.key, row.fallback)
            onToggled: Settings.setValue(row.key, checked)
        }
    }

    Component {
        id: wallpaperStep
        ColumnLayout {
            spacing: Tokens.grid * 2
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(Tokens.grid * 28, card.height * 0.19)
                clip: true
                radius: Tokens.radiusMedium
                color: card.accentSurface
                Image {
                    anchors.fill: parent
                    anchors.margins: Tokens.hairline
                    id: wallpaperImage
                    source: session.wallpaperUrl
                    sourceSize.width: width * 2
                    sourceSize.height: height * 2
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    visible: status === Image.Ready
                }
                Text {
                    anchors.centerIn: parent
                    visible: !session.wallpaperUrl || wallpaperImage.status !== Image.Ready
                    text: "Current wallpaper preview unavailable"
                    color: Theme.fgDim
                    font.family: Tokens.fontFamily
                    font.pixelSize: Tokens.settingsCaptionFont
                }
            }
            SettingsButton {
                Layout.alignment: Qt.AlignHCenter
                text: "Choose wallpaper"
                onClicked: session.chooseWallpaper()
            }
            Text {
                Layout.fillWidth: true
                visible: session.wallpaperError.length > 0
                text: session.wallpaperError
                textFormat: Text.PlainText
                color: Theme.fgDim
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.settingsCaptionFont
                wrapMode: Text.Wrap
            }
            Preference {
                Layout.fillWidth: true
                key: "appearance.wallpaperAccent"
                label: "Accent from the wallpaper"
                fallback: true
            }
        }
    }

    Component {
        id: lookStep
        ColumnLayout {
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: Tokens.grid * 18
                radius: Tokens.radiusMedium
                gradient: Gradient {
                    GradientStop { position: 0; color: card.accentSurface }
                    GradientStop { position: 1; color: Theme.surfaceRaised }
                }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: Settings.value("island.notch", false) ? 0 : Tokens.grid * 2
                    width: Math.min(parent.width * 0.64, Tokens.islandCompactWidth)
                    height: Tokens.islandCompactHeight
                    radius: height / 2
                    topLeftRadius: Settings.value("island.notch", false) ? 0 : radius
                    topRightRadius: topLeftRadius
                    color: Theme.bg
                    Text {
                        anchors.centerIn: parent
                        text: Daemon.clockTime
                        color: Theme.fg
                        font.family: Tokens.fontFamily
                        font.pixelSize: Tokens.settingsLabelFont
                        font.weight: Font.DemiBold
                    }
                }
            }
            Preference { Layout.fillWidth: true; key: "island.notch"; label: "Notch mode"; fallback: false; divider: true }
            Preference { Layout.fillWidth: true; key: "clock.use24Hour"; label: "24-hour clock"; fallback: true }
        }
    }
    Component {
        id: featuresStep
        ColumnLayout {
            Preference { Layout.fillWidth: true; key: "dock.enabled"; label: "App dock"; description: "Pin apps and return to open windows."; fallback: true; divider: true }
            Preference { Layout.fillWidth: true; key: "visualizer.enabled"; label: "Desktop visualizer"; description: "Let the wallpaper respond to your audio."; fallback: false }
        }
    }
    Component {
        id: shortcutsStep
        ColumnLayout {
            spacing: Tokens.grid
            Text {
                visible: !session.shortcutsLoaded || session.shortcutsFailed || !session.shortcuts.length
                text: !session.shortcutsLoaded ? "Loading shortcuts…"
                    : session.shortcutsFailed ? "Couldn’t read Hyprland shortcuts." : "No Sonnet shortcuts found."
                color: Theme.fgDim
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.settingsLabelFont
            }
            Repeater {
                model: session.shortcuts
                Rectangle {
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: shortcut.implicitHeight + Tokens.grid * 4
                    radius: Tokens.radiusSmall
                    color: Theme.surfaceRaised
                    RowLayout {
                        id: shortcut
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Tokens.grid * 2 }
                        spacing: Tokens.grid * 2
                        Text {
                            Layout.fillWidth: true
                            text: modelData.description === "Lua binding" && modelData.binding
                                ? modelData.binding.action : modelData.description
                            color: Theme.fg
                            font.family: Tokens.fontFamily
                            font.pixelSize: Tokens.settingsLabelFont
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                        }
                        Text {
                            text: modelData.display
                            color: Theme.accent
                            font.family: Tokens.fontFamily
                            font.pixelSize: Tokens.settingsCaptionFont
                            textFormat: Text.PlainText
                        }
                    }
                }
            }
        }
    }
}
