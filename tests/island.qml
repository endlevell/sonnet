import QtQuick
import QtQuick.Window
import Quickshell
import "../shell/core"
import "../shell/ui"

// All readings and palettes here are explicit test fixtures, not live weather claims.
ShellRoot {
    property int elapsed: 0
    property int toggles: 0
    property real peakWidth: 0
    property real peakHeight: 0
    property real lastWidth: 0
    property bool reversal: false
    property bool momentumKept: false
    property var frameGaps: []
    property double lastFrame: 0
    property string output: Quickshell.env("SONNET_CAPTURE_DIR")
    function assertThat(condition: bool, message: string): void {
        if (!condition) throw new Error("SONNET_ISLAND_FAIL: " + message);
    }
    function capture(name: string): void {
        stage.grabToImage(result => result.saveToFile(output + "/" + name + ".png"));
    }
    function palette(light: bool): void {
        Daemon.palette = light ? {
            bg: "#f4f0e9", surface: "#eae5dc", surfaceRaised: "#dfd9ce",
            surfaceHighest: "#d4cbbb", fg: "#171820", fgDim: "#494953",
            fgFaint: "#61616a", accent: "#51456a", border: "#c5bcb0"
        } : {
            bg: "#15151b", surface: "#1e1e26", surfaceRaised: "#292931",
            surfaceHighest: "#34343d", fg: "#f4f1f7", fgDim: "#bfbcc7",
            fgFaint: "#93909c", accent: "#bdb4d4", border: "#45414e"
        };
    }
    Window {
        id: window
        width: 520
        height: 480
        visible: true
        color: "#77747e"
        onFrameSwapped: {
            const now = Date.now();
            if (island.transitioning && lastFrame !== 0)
                frameGaps.push(now - lastFrame);
            lastFrame = island.transitioning ? now : 0;
        }
        Item {
            id: stage
            width: Math.min(parent.width, 520)
            height: Math.min(parent.height, 480)
            anchors.horizontalCenter: parent.horizontalCenter
            DynamicIsland {
                id: island
                anchors.horizontalCenter: parent.horizontalCenter
                y: Tokens.islandTopGap
                timeText: "14:08"
                temperatureText: "28°"
                locationText: "Tangerang"
                batteryPercent: 73
                batteryAvailable: true
                batteryText: "73%"
                batteryDetail: "On battery"
                onControlToggleRequested: {
                    toggles++;
                    controlCenter = !controlCenter;
                }
                onWidthChanged: {
                    if (elapsed > 160 && elapsed < 1000) peakWidth = Math.max(peakWidth, width);
                    if (reversal) {
                        momentumKept = width > lastWidth;
                        reversal = false;
                    }
                }
                onHeightChanged: {
                    if (elapsed > 160 && elapsed < 1000) peakHeight = Math.max(peakHeight, height);
                }
            }
        }
    }
    Timer {
        id: sequence
        interval: 40
        repeat: true
        running: true
        onTriggered: {
            elapsed += interval;
            if (elapsed === 160) {
                assertThat(island.width === Tokens.islandCompactWidth, "compact width");
                assertThat(island.height === Tokens.islandCompactHeight, "compact height");
                assertThat(!island.controlLoaded, "closed Control Center must be unloaded");
                capture("compact");
                island.activate();
                assertThat(toggles === 1 && island.controlCenter, "activating opens Control Center");
            }
            if (elapsed === 280) {
                assertThat(island.width > Tokens.islandCompactWidth && island.width < Tokens.controlWidth,
                    "width moves through intermediate values");
                assertThat(island.effectsActive === island.effectsSupported, "effects only during movement");
                capture("opening");
            }
            if (elapsed === 1000) {
                const widthOvershoot = (peakWidth - Tokens.controlWidth) / (Tokens.controlWidth - Tokens.islandCompactWidth);
                const heightOvershoot = (peakHeight - island.controlTargetHeight) / (island.controlTargetHeight - Tokens.islandCompactHeight);
                console.log("SONNET_OVERSHOOT", widthOvershoot, heightOvershoot);
                assertThat(widthOvershoot > .025 && widthOvershoot < .06 && heightOvershoot > .025 && heightOvershoot < .06,
                    "width and height should overshoot by about 3–6 percent");
                assertThat(!island.transitioning && !island.effectsActive, "expansion and effects must settle");
                assertThat(island.currentRadius === Tokens.radiusLarge, "expanded radius");
                capture("expanded");
                island.controlCenter = false;
            }
            if (elapsed === 1080) {
                assertThat(island.width === Tokens.controlWidth && island.height === island.controlTargetHeight,
                    "outgoing content leads the resting card's retraction");
                capture("outgoing");
            }
            if (elapsed === 1240) {
                assertThat(island.height < island.controlTargetHeight, "shape retracts after outgoing content");
            }
            if (elapsed === 1920) {
                assertThat(!island.transitioning && !island.effectsActive, "retraction and effects must settle");
                assertThat(island.width === Tokens.islandCompactWidth && island.height === Tokens.islandCompactHeight,
                    "compact geometry");
                assertThat(island.currentRadius === island.height / 2, "pill radius");
                assertThat(!island.controlLoaded, "retracted Control Center must unload");
                island.controlCenter = true;
            }
            if (elapsed === 2000) {
                assertThat(island.shapeMoving, "reverse while in flight");
                lastWidth = island.width;
                reversal = true;
                island.controlCenter = false;
                assertThat(island.width === lastWidth, "retarget must not snap");
                capture("reversing");
            }
            if (elapsed === 2840) {
                assertThat(momentumKept && !island.transitioning, "reversal preserves the outgoing velocity at retarget");
                island.reducedMotion = true;
                island.controlCenter = true;
            }
            if (elapsed === 2880) {
                assertThat(island.width === Tokens.controlWidth, "reduced motion must be immediate");
                palette(true);
                capture("light-expanded");
            }
            if (elapsed === 2960) {
                island.widthLimit = 240;
                assertThat(island.width === 240, "narrow width constraint");
                island.batteryAvailable = false;
                island.batteryText = "No battery";
                island.batteryDetail = "Unavailable";
                island.temperatureText = "—°";
                capture("narrow-unavailable");
            }
            if (elapsed === 3040) {
                island.widthLimit = Tokens.controlWidth;
                island.controlCenter = false;
                island.batteryAvailable = true;
                island.charging = true;
                island.batteryText = "73%";
                island.batteryDetail = "Charging";
            }
            if (elapsed === 3160) {
                capture("charging");
            }
            if (elapsed === 3200) {
                island.charging = false;
                island.batteryPercent = 0;
                island.batteryText = "0%";
                island.batteryDetail = "On battery";
            }
            if (elapsed === 3320) {
                capture("battery-empty");
            }
            if (elapsed === 3360) {
                island.batteryPercent = 100;
                island.batteryText = "100%";
            }
            if (elapsed === 3480) {
                capture("battery-full");
            }
            if (elapsed === 3520) {
                sequence.stop();
                const gaps = frameGaps.sort((a, b) => a - b);
                const average = gaps.reduce((sum, gap) => sum + gap, 0) / gaps.length;
                console.log("SONNET_FRAMES", gaps.length, average, gaps[Math.floor(gaps.length * .95)]);
                console.log("SONNET_ISLAND_PASS");
            }
        }
    }
    Component.onCompleted: palette(false)
}
