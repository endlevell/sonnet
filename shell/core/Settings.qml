pragma Singleton
import QtQuick

QtObject {
    readonly property var values: Daemon.settings.values
    readonly property string error: Daemon.settings.error ?? ""
    property var schema: ({ controls: [], version: "", directory: "" })

    function value(key: string, fallback: var): var {
        return values[key] ?? fallback;
    }

    function setValue(key: string, next: var): int {
        const patch = {};
        patch[key] = next;
        return Daemon.call("settings", "set", [patch]);
    }

    function resetGroup(keys: var): int {
        const patch = {};
        for (const key of keys)
            patch[key] = null;
        return Daemon.call("settings", "set", [patch]);
    }
}
