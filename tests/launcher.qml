import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io
import "../shell/core"
import "../shell/ui"

ShellRoot {
    id: fixture
    property var rememberedRow: null
    property var reversal: null
    function find(item: Item, name: string): Item {
        if (item.objectName === name) return item;
        for (const child of item.children) {
            const match = find(child, name);
            if (match) return match;
        }
        return null;
    }
    Window {
        width: 520; height: 260; visible: true
        color: "transparent"
        Item {
            id: stage
            anchors.fill: parent
            DynamicIsland {
                id: island
                anchors.horizontalCenter: parent.horizontalCenter
                y: Tokens.islandTopGap
                launcher: Daemon.islandState === "launcher"
                launcherSnapshot: Daemon.launcher
                onHeightChanged: {
                    if (height > Tokens.launcherHeight + Motion.verticalHeadroom) throw new Error("launcher exceeds fixed native window capacity");
                }
                onQueryEdited: query => Daemon.call("launcher", "search", [query])
                onMoveRequested: direction => Daemon.call("launcher", "move", [direction])
                onLaunchRequested: appId => Daemon.call("launcher", "launch", [appId])
                onCollapseRequested: Daemon.call("island", "set", ["collapsed"])
            }
        }
    }
    IpcHandler {
        target: "probe"
        function capture(name: string): void {
            if (island.launcher && (Math.abs(island.width - Tokens.launcherWidth) > 1 || Math.abs(island.height - island.launcherTargetHeight) > 0.5)) throw new Error("launcher did not settle");
            stage.grabToImage(result => result.saveToFile(Quickshell.env("SONNET_CAPTURE_DIR") + "/" + name + ".png"));
        }
        function progressCorners(): string {
            const segment = find(island, "launcherProgressSegment");
            const track = segment?.parent;
            return JSON.stringify({
                fullyInside: !!track && segment.x >= 0 && segment.x <= track.width - segment.width,
                segmentRound: !!segment && segment.radius === Math.min(segment.width, segment.height) / 2,
                trackRound: !!track && track.radius === Math.min(track.width, track.height) / 2
            });
        }
        function captureProgress(): void {
            if (island.mode !== "launch-progress") throw new Error("launch progress is no longer visible");
            stage.grabToImage(result => result.saveToFile(Quickshell.env("SONNET_CAPTURE_DIR") + "/progress.png"));
        }
        function light(): void {
            Daemon.palette = {bg:"#f4f0e9",surface:"#eae5dc",surfaceRaised:"#dfd9ce",surfaceHighest:"#d4cbbb",fg:"#171820",fgDim:"#494953",fgFaint:"#61616a",accent:"#51456a",border:"#c5bcb0"};
        }
        function typeQuery(query: string): void {
            function find(item) {
                if (item.objectName === "launcherSearch") return item;
                for (const child of item.children || []) { const found = find(child); if (found) return found; }
                return null;
            }
            const input = find(island);
            if (!input || !input.activeFocus) throw new Error("launcher search has no focus");
            input.text = query;
            input.textEdited();
        }
        function inputState(): string {
            let state = {text:null,focused:false,selectedRows:0};
            function walk(item) {
                if (item.objectName === "launcherSearch") { state.text=item.text; state.focused=item.activeFocus; }
                if (item.objectName === "launcherResult" && item.selected && item.Accessible.selected) state.selectedRows++;
                for (const child of item.children || []) walk(child);
            }
            walk(island);
            return JSON.stringify(state);
        }
        function remember(index: int): void {
            rememberedRow = find(island, "launcherResults").itemAtIndex(index);
        }
        function retained(index: int): bool {
            return rememberedRow !== null && rememberedRow === find(island, "launcherResults").itemAtIndex(index);
        }
        function rows(): string {
            const results = find(island, "launcherResults");
            const items = [];
            for (let i = 0; i < results.count; ++i) {
                const row = results.itemAtIndex(i);
                if (row) items.push({ id: row.appId, entering: row.entering, y: row.mapToItem(results, 0, 0).y,
                    scale: find(row, "launcherResultSurface").scale, iconScale: find(row, "launcherIconTile").scale });
            }
            const leaving = [];
            for (const row of results.contentItem.children) {
                if (row.objectName === "launcherResult" && row.index < 0)
                    leaving.push({ opacity: row.opacity, enabled: row.enabled });
            }
            return JSON.stringify({ count: results.count, items, leaving });
        }
        function highlight(): string {
            const item = find(island, "launcherHighlight");
            return JSON.stringify({ y: item.y, height: item.height, spring: Motion.launcherHighlightSpring });
        }
        function reverseHighlight(): void {
            const item = find(island, "launcherHighlight");
            let queued = false;
            function sample() {
                if (!queued && item.y >= Tokens.launcherRowHeight / 2) {
                    queued = true;
                    Qt.callLater(() => {
                        fixture.reversal = { at: item.y, peak: item.y, settled: false };
                        Daemon.launcher = Object.assign({}, Daemon.launcher, {selected: 0});
                    });
                } else if (fixture.reversal) {
                    fixture.reversal.peak = Math.max(fixture.reversal.peak, item.y);
                    if (item.y === 0) {
                        fixture.reversal.settled = true;
                        item.yChanged.disconnect(sample);
                    }
                }
            }
            fixture.reversal = null;
            item.yChanged.connect(sample);
            Daemon.launcher = Object.assign({}, Daemon.launcher, {selected: 2});
        }
        function highlightReversal(): string { return JSON.stringify(fixture.reversal); }
        function accept(cancel: bool): void {
            const launcher = find(island, "launcher");
            launcher.acceptSelection();
            if (cancel) launcher.closeRequested();
        }
        function selectQuery(): void {
            function walk(item) {
                if (item.objectName === "launcherSearch") item.selectAll();
                for (const child of item.children || []) walk(child);
            }
            walk(island);
        }
        function state(): string { return JSON.stringify({open:island.launcher,loaded:island.launcherLoaded,width:island.width,height:island.height,targetHeight:island.launcherTargetHeight,moving:island.transitioning,
            mode:island.mode, progressLoaded:island.launchProgressLoaded, phase:find(island, "launcherProgress")?.phase}); }
        function reduceMotion(value: bool): void { island.reducedMotion = value; }
        function status(message: string): void {
            Daemon.launcher = Object.assign({}, Daemon.launcher, {error:message || null});
        }
        function fallbackCount(): int {
            let count = 0;
            function walk(item) {
                if (item.asset === "ui/application.svg" && item.visible) count++;
                for (const child of item.children || []) walk(child);
            }
            walk(island);
            return count;
        }
    }
}
