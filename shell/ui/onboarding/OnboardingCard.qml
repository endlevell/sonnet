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
    readonly property int displayedStep: foreground.stepIndex
    property Loader foreground: firstPage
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
    Component.onCompleted: {
        firstPage.stepIndex = session.step;
        if (interactive) forceActiveFocus();
    }
    HoverHandler { id: pointer; enabled: !Motion.reducedMotion }

    function changePage(): void {
        if (pageChange.running || session.step === displayedStep) return;
        const incoming = foreground === firstPage ? secondPage : firstPage;
        if (foreground.activeFocus) next.forceActiveFocus();
        pageDirection = session.step > displayedStep ? 1 : -1;
        pageProgress = 0;
        incoming.stepIndex = session.step;
        foreground = incoming;
        pageChange.start();
    }

    Connections {
        target: session
        function onStepChanged(): void { card.changePage(); }
    }
    NumberAnimation {
        id: pageChange
        target: card
        property: "pageProgress"
        from: 0
        to: 1
        duration: session.ms(card.motion.step)
        easing.type: Easing.InOutCubic
        onFinished: {
            const outgoing = card.foreground === firstPage ? secondPage : firstPage;
            outgoing.stepIndex = -1;
            if (card.displayedStep !== session.step) Qt.callLater(card.changePage);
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
            GradientStop {
                position: 0
                color: card.accentWash
                Behavior on color { ColorAnimation { duration: session.ms(card.motion.step) } }
            }
            GradientStop { position: 0.68; color: Theme.bg }
        }
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.grid * 6
        spacing: Tokens.grid * 4

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            PageSlot { id: firstPage }
            PageSlot { id: secondPage }
        }

        RowLayout {
            Layout.fillWidth: true
            opacity: card.displayedStep > 0 ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: session.ms(card.motion.step); easing.type: Easing.OutCubic } }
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
            Layout.fillWidth: true
            spacing: Tokens.grid * 2
            SettingsButton {
                visible: card.displayedStep > 0
                text: "Back"
                onClicked: if (!pageChange.running) session.navigate(session.step - 1)
            }
            Item { Layout.fillWidth: true }
            SettingsButton {
                visible: card.displayedStep < 5
                sharedSelection: card.displayedStep === 0
                text: card.displayedStep === 0 ? "Skip for now" : "Skip"
                onClicked: if (!pageChange.running)
                    session.step === 0 ? session.finish() : session.navigate(session.step + 1)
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
                onClicked: if (!pageChange.running)
                    session.step === 5 ? session.finish() : session.navigate(session.step + 1)
            }
        }
    }

    component PageSlot: Loader {
        id: slot
        anchors.fill: parent
        property int stepIndex: -1
        readonly property bool current: card.foreground === slot
        readonly property real position: current ? 1 - card.pageProgress : -card.pageProgress
        active: stepIndex >= 0
        enabled: current && !pageChange.running
        z: current ? 1 : 0
        opacity: current ? Math.min(1, card.pageProgress * 1.35)
            : Math.max(0, 1 - card.pageProgress * 1.35)
        transform: Translate {
            x: Motion.reducedMotion ? 0 : slot.position * card.pageDirection * card.motion.stepTravel
        }
        sourceComponent: Flickable {
            id: pages
            readonly property int stepIndex: slot.stepIndex
            readonly property bool current: slot.current
            readonly property bool bookend: stepIndex === 0 || stepIndex === 5
            readonly property real headingSize: Tokens.settingsTitleFont * (bookend ? 1.65 : 1.24)
            contentWidth: width
            contentHeight: Math.max(height, page.implicitHeight)
            boundsBehavior: Flickable.StopAtBounds
            Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }
            ColumnLayout {
                id: page
                width: parent.width
                y: pages.bookend ? Math.max(0, (parent.height - height) / 2) : 0
                spacing: Tokens.grid * 3

                Item {
                    id: badge
                    visible: pages.bookend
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
                            running: badge.visible && pages.current && card.interactive && !Motion.reducedMotion
                            loops: Animation.Infinite
                            PauseAnimation { duration: session.ms(card.motion.idleBlink) }
                            NumberAnimation { to: 1; duration: session.ms(card.motion.blink * 0.65); easing.type: Easing.InQuad }
                            NumberAnimation { to: 0; duration: session.ms(card.motion.blink * 1.35); easing.type: Easing.OutCubic }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.grid * 3
                    Loader {
                        active: !pages.bookend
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
                                asset: "settings/" + card.stepIcons[pages.stepIndex] + ".svg"
                                tint: Theme.accent
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: pages.bookend ? Text.AlignHCenter : Text.AlignLeft
                        text: card.titles[pages.stepIndex]
                        color: Theme.fg
                        font.family: Tokens.pickerFont
                        font.pixelSize: pages.headingSize
                        font.letterSpacing: -pages.headingSize * 0.028
                        font.weight: Font.DemiBold
                        wrapMode: Text.Wrap
                    }
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: pages.bookend ? Text.AlignHCenter : Text.AlignLeft
                    text: card.subtitles[pages.stepIndex]
                    color: Theme.fgDim
                    font.family: Tokens.fontFamily
                    font.pixelSize: Tokens.settingsLabelFont
                    wrapMode: Text.Wrap
                }
                Loader {
                    Layout.fillWidth: true
                    active: pages.stepIndex > 0 && pages.stepIndex < 5
                    sourceComponent: [null, wallpaperStep, lookStep, featuresStep, shortcutsStep][pages.stepIndex] ?? null
                }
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
