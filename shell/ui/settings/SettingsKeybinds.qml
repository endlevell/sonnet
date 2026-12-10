import QtQuick
import QtQuick.Layouts
import "../../core"

ColumnLayout {
    id: root
    required property bool available
    signal editorOpened()
    signal rowFocused(Item item)
    property var bindings: []
    property var actions: []
    property var draft: null
    property var confirmDelete: null
    property int listRequest: 0
    property int editRequest: 0
    property bool applying: false
    property string message: ""
    readonly property bool busy: applying || editRequest !== 0
    readonly property var filtered: {
        const query = filter.text.trim().toLowerCase();
        return bindings.filter(row => !query || [row.display, row.description, row.actionDetail, row.submap]
            .some(value => String(value ?? "").toLowerCase().includes(query)));
    }
    spacing: Tokens.grid * 3

    function refresh(): void {
        if (Daemon.connected && !listRequest)
            listRequest = Daemon.call("settings", "keybinds", []);
    }

    function edit(row: var): void {
        confirmDelete = null;
        message = "";
        draft = {
            original: row?.chord ?? "",
            chord: row?.chord ?? "",
            description: row?.description ?? "",
            action: row?.binding?.action ?? "command",
            argument: row?.binding?.argument ?? "",
            canRestore: !!row?.binding?.inherited
        };
        if (draft.action === "disabled") draft.action = "command";
        chord.text = draft.chord;
        description.text = draft.description;
        argument.text = draft.argument;
        action.currentIndex = actions.findIndex(entry => entry.id === draft.action);
        Qt.callLater(() => chord.forceActiveFocus());
        editorOpened();
    }

    function send(change: var): void {
        if (busy) return;
        message = "";
        editRequest = Daemon.call("settings", "keybind-edit", [change]);
        applying = editRequest !== 0;
        if (!applying) message = "Couldn’t reach Sonnet.";
    }

    Component.onCompleted: refresh()
    Connections {
        target: Daemon
        function onConnectedChanged(): void {
            root.listRequest = 0;
            root.editRequest = 0;
            root.applying = false;
            if (Daemon.connected) root.refresh();
        }
        function onResponseReceived(id: int, result: var, error: var): void {
            if (id === root.listRequest) {
                root.listRequest = 0;
                if (error) root.message = error.message;
                else {
                    root.bindings = result.rows;
                    root.actions = result.actions;
                }
            } else if (id === root.editRequest) {
                root.editRequest = 0;
                if (error) {
                    root.applying = false;
                    root.message = error.message;
                } else if (!result) {
                    root.applied();
                }
            }
        }
        function onEventReceived(name: string, data: var): void {
            if (name !== "settings.hyprland") return;
            if (root.applying && !root.editRequest) {
                if (data.error) {
                    root.applying = false;
                    root.message = data.error;
                    root.refresh();
                } else {
                    root.applied();
                }
            } else {
                root.refresh();
            }
        }
    }

    function applied(): void {
        applying = false;
        draft = null;
        confirmDelete = null;
        message = "";
        refresh();
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.grid * 2
        SettingsTextField {
            id: filter
            Layout.fillWidth: true
            current: ""
            label: "Filter shortcuts"
            placeholderText: label
        }
        SettingsButton {
            text: "Refresh"
            enabled: Daemon.connected && !root.listRequest && !root.busy
            onClicked: {
                root.message = "";
                root.refresh();
            }
        }
        SettingsButton {
            text: "Add shortcut"
            enabled: root.available && !root.busy
            onClicked: root.edit(null)
        }
    }

    SettingsSection {
        Layout.fillWidth: true
        title: root.draft?.original ? "Edit shortcut" : "New shortcut"
        visible: root.draft !== null

        ColumnLayout {
            Layout.fillWidth: true
            Layout.margins: Tokens.grid * 3
            spacing: Tokens.grid * 2
            SettingsTextField {
                id: chord
                Layout.fillWidth: true
                label: "Shortcut"
                current: root.draft?.chord ?? ""
                placeholderText: "SUPER + SHIFT + K"
            }
            SettingsTextField {
                id: description
                Layout.fillWidth: true
                label: "Description"
                current: root.draft?.description ?? ""
                placeholderText: "Description (optional)"
            }
            SettingsSelect {
                id: action
                Layout.fillWidth: true
                label: "Shortcut action"
                choices: root.actions.map(entry => entry.label)
                current: root.actions.find(entry => entry.id === root.draft?.action)?.label ?? ""
                readonly property string selected: root.actions[currentIndex]?.id ?? ""
            }
            SettingsTextField {
                id: argument
                Layout.fillWidth: true
                visible: action.selected === "command" || action.selected === "workspace"
                label: action.selected === "workspace" ? "Workspace number" : "Command"
                current: root.draft?.argument ?? ""
                placeholderText: label
                maximumLength: 2048
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                SettingsButton {
                    visible: root.draft?.canRestore ?? false
                    text: "Restore original"
                    enabled: !root.busy && root.available
                    onClicked: root.send({operation: "restore", original: root.draft.original})
                }
                SettingsButton {
                    text: "Cancel"
                    enabled: !root.busy
                    onClicked: { root.draft = null; root.message = ""; }
                }
                SettingsButton {
                    text: "Save shortcut"
                    enabled: root.available && !root.busy && chord.text.trim().length > 0
                        && action.selected.length > 0 && (!argument.visible || argument.text.trim().length > 0)
                    onClicked: root.send({operation: "save", original: root.draft.original, chord: chord.text,
                        description: description.text, action: action.selected, argument: argument.text})
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        visible: root.confirmDelete !== null
        Text {
            Layout.fillWidth: true
            text: "Remove " + (root.confirmDelete?.display ?? "") + "?"
            color: Theme.fg
            font.family: Tokens.fontFamily
            font.pixelSize: Tokens.settingsCaptionFont
            wrapMode: Text.Wrap
        }
        SettingsButton {
            text: "Cancel"
            enabled: !root.busy
            onClicked: root.confirmDelete = null
        }
        SettingsButton {
            text: "Remove"
            enabled: !root.busy && root.available
            onClicked: root.send({operation: "delete", original: root.confirmDelete.chord})
        }
    }

    Text {
        Layout.fillWidth: true
        visible: text.length > 0
        text: root.message || (root.busy ? "Applying shortcut…" : root.listRequest ? "Loading shortcuts…"
            : !root.available ? "Editing requires Sonnet’s generated Hyprland config."
            : root.filtered.length === 0 ? "No matching shortcuts." : "")
        color: Theme.fgDim
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.settingsCaptionFont
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
    }

    SettingsSection {
        Layout.fillWidth: true
        title: "Shortcuts"
        description: "Bindings for submaps, switches, and mouse buttons are shown for reference."
        visible: root.filtered.length > 0
        Repeater {
            model: root.filtered
            delegate: SettingsRow {
                id: row
                required property var modelData
                required property int index
                Layout.fillWidth: true
                label: modelData.display + (modelData.disabled ? " · Disabled" : modelData.submap ? " · " + modelData.submap : "")
                description: [modelData.description, modelData.binding?.argument || modelData.actionDetail]
                    .filter(Boolean).join(" · ")
                divider: index + 1 < root.filtered.length
                onFocused: root.rowFocused(row)
                RowLayout {
                    anchors.right: parent.right
                    visible: row.modelData.editable
                    enabled: root.available && !root.busy
                    spacing: Tokens.grid
                    SettingsButton {
                        visible: !row.modelData.disabled
                        text: "Edit"
                        onClicked: root.edit(row.modelData)
                    }
                    SettingsButton {
                        text: row.modelData.disabled ? "Restore" : "Remove"
                        onClicked: {
                            root.draft = null;
                            root.message = "";
                            if (row.modelData.disabled) root.send({operation: "restore", original: row.modelData.chord});
                            else {
                                root.confirmDelete = row.modelData;
                                root.editorOpened();
                            }
                        }
                    }
                }
            }
        }
    }
}
