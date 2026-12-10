import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io
import "../shell/core"
import "../shell/ui"

ShellRoot {
    property var priorThumbnails: []
    property var retarget: null
    property real strokeAtRise: 0
    property point scaleAtHandoff: Qt.point(0, 0)
    function thumbnails(item: Item): var {
        const result = [];
        function walk(node) {
            if (node.objectName === "wallpaperImage") result.push(node);
            for (const child of node.children) walk(child);
        }
        walk(item);
        return result;
    }
    function picker(item) {
        if (item.objectName === "wallpaperPicker") return item;
        for (const child of item.children || []) { const result = picker(child); if (result) return result; }
        return null;
    }
    Connections {
        target: Daemon
        function onWallpaperPicked(): void {
            const interrupted = gesture.active;
            const before = gesture.centerY;
            retarget = null;
            strokeAtRise = 0;
            scaleAtHandoff = Qt.point(0, 0);
            gesture.play(island.width, island.height, false);
            if (interrupted) retarget = { before, after: gesture.centerY };
        }
    }
    Window {
        id: testWindow
        width: 720; height: 540; visible: true; color: "transparent"
        flags: Qt.Tool | Qt.FramelessWindowHint
        Item {
            id: stage
            anchors.fill: parent
            WallpaperDesktopPreview {
                id: desktop
                property string mixedPreviewSource: ""
                onBlendChanged: {
                    if (incoming && blend > 0 && blend < 1) mixedPreviewSource = incoming.request;
                }
                anchors.fill: parent
                previewSource: island.wallpaperPreviewSource
                decodeSize: Qt.size(testWindow.width, testWindow.height)
                reducedMotion: island.reducedMotion
            }
            DynamicIsland {
                id: island
                anchors.horizontalCenter: parent.horizontalCenter
                y: Tokens.islandTopGap
                opacity: gesture.sourceOpacity
                wallpaperPickActive: gesture.active
                wallpaperPickHidesContent: gesture.sourceContentHidden
                wallpaperPickTimeScale: gesture.rate
                wallpaperPickHandoff: gesture.handoff
                wallpaper: Daemon.islandState === "wallpaper"
                launcher: Daemon.islandState === "launcher"
                wallpaperSnapshot: Daemon.wallpaper
                onWallpaperMoveRequested: direction => Daemon.call("wallpaper", "move", [direction])
                onWallpaperSelectRequested: offset => Daemon.call("wallpaper", "select", [offset])
                onWallpaperApplyRequested: Daemon.call("wallpaper", "apply", [])
                onCollapseRequested: Daemon.call("island", "set", ["collapsed"])
            }
            WallpaperPickMotion {
                id: gesture
                anchors.fill: parent
                reducedMotion: island.reducedMotion
                onRisingChanged: { if (rising) strokeAtRise = progress; }
                onSourceOpacityChanged: {
                    if (rising && sourceOpacity === 1)
                        scaleAtHandoff = Qt.point(scaleX, scaleY);
                }
            }
        }
    }
    IpcHandler {
        target: "probe"
        function state(): string {
            const view = picker(island);
            let images = 0, readyImages = 0, legacyControls = 0, retainedImages = 0;
            const cards = [];
            function walk(item) {
                if (item.Accessible.name === "Search wallpapers" || /^\d+ \/ \d+$/.test(item.text ?? "")) legacyControls++;
                if (item.objectName === "wallpaperImage") {
                    images++;
                    if (item.status === Image.Ready) {
                        readyImages++;
                        if (priorThumbnails.includes(item)) retainedImages++;
                    }
                }
                if (item.objectName === "wallpaperPreview") cards.push({x:item.x,y:item.y,width:item.width,height:item.height,opacity:item.opacity,visible:item.visible,distance:item.distance,enabled:item.enabled});
                for (const child of item.children || []) walk(child);
            }
            walk(island);
            return JSON.stringify({retainedImages,width:island.width,height:island.height,target:island.wallpaperTargetHeight,loaded:island.wallpaperLoaded,travel:view ? view.travel : null,position:Daemon.wallpaper.position,images,readyImages,focused:view ? view.activeFocus : false,canApply:view ? view.canApply : false,cards,moving:island.transitioning,motion:Motion.widthSpring,legacyControls,previewSource:island.wallpaperPreviewSource,
                desktopActive:desktop.active,desktopOpacity:desktop.opacity,desktopImage:desktop.front?.request,
                desktopIncoming:desktop.incoming?.request,mixedPreviewSource:desktop.mixedPreviewSource});
        }
        function gestureState(): string {
            return JSON.stringify({
                active: gesture.active, phase: gesture.state, elapsed: gesture.elapsed, center: gesture.centerY,
                targetCenter: gesture.height / 2, width: gesture.silhouette.width, height: gesture.silhouette.height,
                check: gesture.progress, diameter: Motion.pickDiameter,
                scaleX: gesture.scaleX, scaleY: gesture.scaleY, radius: gesture.silhouette.radius,
                ripple1: gesture.firstRipple, ripple2: gesture.secondRipple,
                fill: gesture.silhouette.color.toString(), islandFill: island.currentColor.toString(),
                displayedBg: Theme.bg.toString(), liveBg: Daemon.palette?.bg, liveFg: Daemon.palette?.fg,
                checkFill: gesture.silhouette.children[0]?.data[0]?.strokeColor?.toString(),
                duration: gesture.duration, rate: gesture.rate, effects: island.effectsActive,
                islandOpacity: island.opacity, sourceContentHidden: gesture.sourceContentHidden,
                strokeAtRise, retarget, handoffScaleX: scaleAtHandoff.x, handoffScaleY: scaleAtHandoff.y
            });
        }
        function captureGesture(name: string): void {
            stage.grabToImage(result => result.saveToFile(Quickshell.env("SONNET_CAPTURE_DIR") + "/" + name + ".png"));
        }
        function rememberThumbnails(): void { priorThumbnails = thumbnails(island); }
        function browse(direction: int): void { const view = picker(island); if (view) view.navigate(direction); }
        function select(offset: int): void { picker(island).selectCard(offset); }
        function preview(offset: int): void {
            const view = picker(island);
            const card = view.snapshot.items.find(item => item.offset === offset);
            view.previewRequested(card.url);
        }
        function apply(): void { const view = picker(island); if (view) view.activate(); }
        function focusPicker(): void { const view = picker(island); if (view) view.forceActiveFocus(); testWindow.requestActivate(); }
        function reduceMotion(value: bool): void { island.reducedMotion = value; }
        function capture(name: string): void { island.grabToImage(result => result.saveToFile(Quickshell.env("SONNET_CAPTURE_DIR") + "/" + name + ".png")); }
        function light(): void { Daemon.palette = {bg:"#f4f0e9",surface:"#eae5dc",surfaceRaised:"#dfd9ce",surfaceHighest:"#d4cbbb",fg:"#171820",fgDim:"#494953",fgFaint:"#61616a",accent:"#51456a",border:"#c5bcb0"}; }
    }
}
