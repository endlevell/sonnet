import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Layouts
import Quickshell
import "../../core"
import ".."

Flickable {
    id: root
    required property var page
    required property var groups
    required property string query
    required property string islandOutput
    required property var hyprlandDefaults
    required property bool hyprlandAvailable
    signal edited(string key, var value)
    signal resetGroup(var keys)
    signal action(string key)
    property string confirmReset: ""
    readonly property var fontFamilies: Qt.fontFamilies().sort((a, b) => a.localeCompare(b))
    contentWidth: width
    contentHeight: stack.implicitHeight
    boundsBehavior: Flickable.StopAtBounds
    clip: true
    onPageChanged: {
        contentY = 0;
        confirmReset = "";
    }
    onQueryChanged: {
        contentY = 0;
        confirmReset = "";
    }
    Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }

    function reveal(item: Item): void {
        const point = item.mapToItem(contentItem, 0, 0);
        if (point.y < contentY) contentY = point.y;
        else if (point.y + item.height > contentY + height)
            contentY = point.y + item.height - height;
    }

    function valueFor(spec: var): var {
        return Settings.value(spec.key, hyprlandDefaults[spec.key] ?? spec.default);
    }

    ColumnLayout {
        id: stack
        width: root.width - Tokens.grid * 3
        spacing: Tokens.grid * 3

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: Tokens.settingsHeroHeight
            visible: !root.query && !root.page.hideHero
            radius: Tokens.radiusLarge
            color: Theme.surface
            Column {
                anchors.centerIn: parent
                width: parent.width - Tokens.grid * 8
                spacing: Tokens.grid * 2
                Rectangle {
                    visible: !!root.page.icon
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Tokens.settingsHeroBadge
                    height: width
                    radius: width / 2
                    color: Qt.tint(Theme.surfaceRaised, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.18))
                    Loader {
                        anchors.centerIn: parent
                        active: !!root.page.icon
                        sourceComponent: AssetIcon {
                            width: Tokens.grid * 6
                            height: width
                            asset: "settings/" + root.page.icon + ".svg"
                            tint: Theme.accent
                        }
                    }
                }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: root.page.title
                    color: Theme.fg
                    font.family: Tokens.fontDisplay
                    font.pixelSize: Tokens.settingsTitleFont
                    font.weight: Font.DemiBold
                    Accessible.role: Accessible.Heading
                }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: root.page.detail
                    color: Theme.fgDim
                    font.family: Tokens.fontFamily
                    font.pixelSize: Tokens.settingsCaptionFont
                    wrapMode: Text.Wrap
                }
            }
        }
        Text {
            Layout.fillWidth: true
            visible: root.query.length > 0
            text: root.groups.length ? "Search results" : "No matching settings"
            color: Theme.fg
            font.family: Tokens.fontDisplay
            font.pixelSize: Tokens.settingsTitleFont
            font.weight: Font.DemiBold
            Accessible.role: Accessible.Heading
        }
        Loader {
            Layout.fillWidth: true
            active: root.page.id === "system" && !root.query
            visible: active
            sourceComponent: SettingsHealth {}
        }
        Loader {
            id: keybindsLoader
            Layout.fillWidth: true
            active: root.page.id === "keybinds" && !root.query
            visible: active
            sourceComponent: SettingsKeybinds {
                available: root.hyprlandAvailable
                onEditorOpened: Qt.callLater(() => root.contentY = keybindsLoader.y)
                onRowFocused: item => root.reveal(item)
            }
        }
        Repeater {
            model: root.groups
            delegate: SettingsSection {
                id: section
                required property var modelData
                Layout.fillWidth: true
                title: modelData.title
                description: modelData.description
                resettable: modelData.resettable
                onResetRequested: root.resetGroup(modelData.rows.map(spec => spec.key))
                Repeater {
                    model: section.modelData.rows
                    delegate: SettingsRow {
                        id: row
                        required property var modelData
                        required property int index
                        readonly property var spec: modelData
                        readonly property var current: root.valueFor(spec)
                        Layout.fillWidth: true
                        enabled: Daemon.connected && (!spec.key.startsWith("hyprland.") || root.hyprlandAvailable)
                        opacity: enabled ? 1 : 0.52
                        label: spec.label
                        description: spec.description
                        stacked: spec.kind === "number" || spec.kind === "output"
                        divider: index < section.modelData.rows.length - 1
                        onFocused: root.reveal(row)

                        Loader {
                            width: row.stacked ? row.controlWidth
                                : Math.min(row.controlWidth, item?.implicitWidth ?? row.controlWidth)
                            anchors.right: parent.right
                            focus: true
                            sourceComponent: {
                                switch (row.spec.kind) {
                                case "number": return slider;
                                case "output": return row.spec.key === "visualizer.output" ? outputSelect : displayPicker;
                                case "toggle": return toggle;
                                case "select":
                                case "font": return select;
                                case "text": return textField;
                                case "link": return link;
                                case "button": return button;
                                case "version": return version;
                                }
                                return null;
                            }
                        }
                        Component {
                            id: slider
                            SettingsSlider {
                                width: row.controlWidth
                                spec: row.spec
                                currentValue: row.current
                                onEdited: value => root.edited(row.spec.key, value)
                                onResetRequested: root.edited(row.spec.key, null)
                            }
                        }
                        Component {
                            id: displayPicker
                            SettingsDisplayPicker {
                                width: row.controlWidth
                                currentOutput: root.islandOutput
                                preferredOutput: row.current
                                onSelected: output => root.edited(row.spec.key, output)
                            }
                        }
                        Component {
                            id: outputSelect
                            SettingsSelect {
                                readonly property string automatic: "Same as Dynamic Island"
                                objectName: row.spec.key
                                implicitWidth: row.controlWidth
                                label: row.spec.label
                                current: row.current || automatic
                                choices: [automatic, ...Quickshell.screens.map(screen => screen.name)]
                                onEdited: output => root.edited(row.spec.key, output === automatic ? "" : output)
                            }
                        }
                        Component {
                            id: toggle
                            SettingsToggle {
                                objectName: row.spec.key
                                label: row.spec.label
                                checked: row.current
                                onToggled: root.edited(row.spec.key, checked)
                            }
                        }
                        Component {
                            id: select
                            SettingsSelect {
                                objectName: row.spec.key
                                implicitWidth: row.controlWidth
                                label: row.spec.label
                                current: row.current
                                choices: fontField ? root.fontFamilies : row.spec.choices
                                fontField: row.spec.kind === "font"
                                onEdited: value => root.edited(row.spec.key, value)
                            }
                        }
                        Component {
                            id: textField
                            SettingsTextField {
                                objectName: row.spec.key
                                implicitWidth: row.controlWidth
                                label: row.spec.label
                                current: row.current
                                onEdited: value => root.edited(row.spec.key, value)
                            }
                        }
                        Component {
                            id: link
                            SettingsLink {
                                objectName: row.spec.key
                                label: row.spec.label
                                onClicked: root.action(row.spec.key)
                            }
                        }
                        Component {
                            id: button
                            SettingsButton {
                                objectName: row.spec.key
                                readonly property bool requiresConfirmation: ["system.reset", "dock.resetPinned"].includes(row.spec.key)
                                text: root.confirmReset === row.spec.key ? "Confirm reset" : row.spec.button
                                onClicked: {
                                    if (requiresConfirmation && root.confirmReset !== row.spec.key) {
                                        root.confirmReset = row.spec.key;
                                        return;
                                    }
                                    root.confirmReset = "";
                                    root.action(row.spec.key);
                                }
                            }
                        }
                        Component {
                            id: version
                            Text {
                                text: Settings.schema.version
                                color: Theme.fgDim
                                font.family: Tokens.fontFamily
                                font.pixelSize: Tokens.settingsCaptionFont
                                horizontalAlignment: Text.AlignRight
                            }
                        }
                    }
                }
            }
        }
    }
}
