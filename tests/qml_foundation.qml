import QtQuick
import Quickshell
import "../shell/core"

// Standalone parser/binding proof for hosts without a PanelWindow backend.
ShellRoot {
    readonly property color accent: Theme.accent
    readonly property bool transport: Daemon.connected
    Component.onCompleted: {
        const palette = {
            bg: "#111111", surface: "#222222", surfaceRaised: "#333333",
            surfaceHighest: "#444444", fg: "#ffffff", fgDim: "#cccccc",
            fgFaint: "#aaaaaa", accent: "#88aaff", border: "#555555"
        };
        Daemon.subscriptionId = 99;
        Daemon.receive(JSON.stringify({ version: 1, id: 99, result: { island: "collapsed", theme: palette } }));
        if (!Theme.ready || Theme.accent.toString() !== palette.accent || Tokens.grid !== 4)
            throw new Error("Sonnet theme/token binding failed");
        Daemon.receive(JSON.stringify({ version: 1, event: "island.changed", data: "control-center" }));
        if (Daemon.islandState !== "control-center")
            throw new Error("Sonnet event dispatch failed");
        const glance = {
            clock: { time: "14:08", date: "Sun, 29 November" },
            battery: { percent: 73, charging: false, label: "73%", detail: "On battery" },
            weather: { temperature: "28°", location: "Tangerang", condition: "Partly cloudy", attribution: "Open-Meteo" }
        };
        Daemon.receive(JSON.stringify({version: 1, event: "island.glance", data: glance}));
        if (Daemon.clockTime !== "14:08" || Daemon.temperature !== "28°" || !Daemon.batteryAvailable || Daemon.batteryPercent !== 73)
            throw new Error("Sonnet glance binding failed");
        console.log("SONNET_QML_FOUNDATION_PASS");
    }
}
