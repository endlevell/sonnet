import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io
import "../shell/core"
import "../shell/ui"

ShellRoot {
    id: root
    property int lockRequests: 0
    Connections {
        target: Daemon
        function onEventReceived(name: string, _data: var): void {
            if (name === "lock.requested") root.lockRequests++;
        }
    }
    function findButton(item: Item, label: string): Item {
        if (item.visible && item.Accessible.name === label && item.click) return item;
        for (const child of item.children) {
            const match = findButton(child, label);
            if (match) return match;
        }
        return null;
    }
    function findPart(item: Item, name: string): Item {
        if (item.objectName === name) return item;
        for (const child of item.children) {
            const match = findPart(child, name);
            if (match) return match;
        }
        return null;
    }
    Window {
        width: 400
        height: 180
        visible: true
        color: "transparent"
        Item {
            id: stage
            anchors.fill: parent
            DynamicIsland {
                id: island
                anchors.horizontalCenter: parent.horizontalCenter
                y: Tokens.islandTopGap
                powerMenu: Daemon.islandState === "power-menu"
                powerSnapshot: Daemon.power
                onPowerActionRequested: action => Daemon.call("power", "select", [action])
                onPowerConfirmationRequested: action => Daemon.call("power", "confirm", [action])
                onPowerCancelRequested: Daemon.call("power", "cancel", [])
            }
        }
    }
    IpcHandler {
        target: "probe"
        function state(): string {
            const cancel = findButton(island, "Cancel");
            const tiles = findPart(island, "powerActions");
            const title = findPart(island, "powerPromptTitle");
            const buttons = findPart(island, "powerPromptButtons");
            const confirm = findPart(island, "powerConfirm");
            return JSON.stringify({
                width: island.width, height: island.height, moving: island.transitioning,
                loaded: island.powerLoaded, power: Daemon.power, lockRequests: root.lockRequests,
                cancelFocused: cancel ? cancel.activeFocus : false,
                tilesOpacity: tiles?.opacity, titleOpacity: title?.opacity, buttonsOpacity: buttons?.opacity,
                tilesEnabled: tiles?.enabled, confirmEnabled: confirm?.enabled
            });
        }
        function choose(label: string): void {
            const button = findButton(island, label);
            if (!button || !button.enabled) throw new Error("Power control unavailable: " + label);
            button.click();
        }
        function capture(name: string): void {
            stage.grabToImage(result => result.saveToFile(Quickshell.env("SONNET_CAPTURE_DIRECTORY") + "/" + name + ".png"));
        }
        function reduce(): void { island.reducedMotion = true; }
    }
}
