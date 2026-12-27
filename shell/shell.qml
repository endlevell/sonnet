// Keep animation timing consistent as recorder and other layer surfaces appear.
//@ pragma DefaultEnv QSG_USE_SIMPLE_ANIMATION_DRIVER = 1

import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import "core"
import "services"
import "ui"
import "ui/lock"
import "ui/capture"
import "ui/settings"
import "ui/recorder"
import "ui/desktop"
import "ui/dock"
import "ui/widgets"
import "ui/onboarding"

ShellRoot {
    id: shell
    readonly property string preferredOutput: Settings.value("island.output", "")
    property string overviewOutput: ""
    readonly property ShellScreen islandScreen: Quickshell.screens.find(output => output.name === (overviewOutput || preferredOutput))
        ?? Quickshell.screens.find(output => output.name === preferredOutput)
        ?? Quickshell.screens[0] ?? null
    readonly property PanelWindow islandWindow: islandWindows.instances[0] ?? null
    readonly property DynamicIsland islandItem: islandWindow?.pill ?? null
    Onboarding {
        id: onboarding
        ready: Daemon.connected && Theme.ready && !!Daemon.islandState && !!shell.islandScreen
        blocked: sessionLock.active
        islandScreen: shell.islandScreen
        onIslandFrameRequested: shell.islandItem?.Window.window?.update()
        onOpening: {
            shell.settingsOpen = false;
            pickLayer.active = false;
            if (Daemon.picker) Daemon.call("picker", "cancel", [Daemon.picker.id]);
            if (Daemon.dockExpanded) Daemon.call("dock", "collapse", []);
        }
    }
    Connections {
        target: onboarding.awaitingIslandFrame ? (shell.islandItem?.Window.window ?? null) : null
        function onFrameSwapped(): void { onboarding.islandFramePresented(); }
    }
    DesktopVisualizer {
        available: Daemon.connected && Theme.ready && !sessionLock.active && !onboarding.intro
        islandScreen: shell.islandScreen
    }
    WidgetDesktop {
        id: widgetDesktop
        libraryOutput: shell.islandScreen?.name ?? ""
        available: Daemon.connected && Theme.ready && !sessionLock.active && !onboarding.intro
        editing: available && Daemon.islandState === "widgets"
        inputSuspended: capture.selecting
    }
    GlobalShortcut {
        appid: "sonnet"
        name: "widget-editor"
        description: "Toggle Sonnet widget editor"
        onPressed: {
            if (!sessionLock.active && !capture.selecting)
                Daemon.call("island", "widgets", []);
        }
    }
    Variants {
        model: Daemon.connected && Theme.ready && !sessionLock.active && !onboarding.intro
            && Settings.value("dock.enabled", true) && shell.dockScreen ? [shell.dockScreen] : []
        delegate: DockWindow {
            required property ShellScreen modelData
            screen: modelData
        }
    }
    readonly property ShellScreen dockScreen: Quickshell.screens.find(output => output.name === shell.preferredOutput)
        ?? Quickshell.screens[0] ?? null
    onDockScreenChanged: if (!dockScreen && Daemon.dockExpanded) Daemon.call("dock", "collapse", [])
    Connections {
        target: Settings
        function onValuesChanged(): void {
            if (!Settings.value("dock.enabled", true) && Daemon.dockExpanded)
                Daemon.call("dock", "collapse", []);
        }
    }
    Connections {
        target: sessionLock
        function onActiveChanged(): void {
            if (sessionLock.active && Daemon.dockExpanded)
                Daemon.call("dock", "collapse", []);
        }
    }
    function releaseOverviewOutput(): void {
        if (Daemon.islandState !== "overview" && !islandItem?.transitioning && !islandItem?.overviewTransition)
            overviewOutput = "";
    }

    Connections {
        target: Daemon
        function onIslandStateChanged(): void {
            if (Daemon.islandState === "overview") {
                if (sessionLock.active || onboarding.active) {
                    Daemon.call("overview", "close", []);
                    return;
                }
                shell.overviewOutput = Hyprland.focusedMonitor?.name ?? shell.preferredOutput;
            } else {
                Qt.callLater(shell.releaseOverviewOutput);
            }
        }
    }

    WorkspaceFeedback {
        id: workspaceGlance
        enabled: Settings.value("island.workspaceIndicator", true)
            && !!islandWindow?.visible && !sessionLock.active && !onboarding.active && !capture.selecting && !capture.pending
            && (islandItem?.mode === "compact" || islandItem?.mode === "workspaces" || islandItem?.mode === "media-glance")
    }
    readonly property double visibleNotificationId: Daemon.notification && shell.islandScreen
        && !sessionLock.active && !onboarding.active && !capture.selecting && !capture.pending && Settings.value("notification.banners", true)
        && (Settings.value("notification.presentation", "island") === "standalone"
            || (islandWindow?.visible && islandItem?.mode === "notification"))
        ? Daemon.notification.id : 0
    property double soundedNotificationId: 0

    function playSound(fileName: string, latency: string): void {
        Quickshell.execDetached(["pw-play", "--latency=" + latency, Quickshell.shellPath("../assets/sounds/" + fileName)]);
    }

    onVisibleNotificationIdChanged: {
        if (visibleNotificationId && visibleNotificationId !== soundedNotificationId) {
            soundedNotificationId = visibleNotificationId;
            playSound("notification.mp3", "10ms");
        }
    }
    onIslandScreenChanged: { if (pickLayer?.active) pickLayer.active = false; }

    LockSession {
        id: sessionLock
        onActiveChanged: if (active) {
            shell.settingsOpen = false;
            if (Daemon.picker) Daemon.call("picker", "cancel", [Daemon.picker.id]);
            if (Daemon.islandState === "overview") Daemon.call("overview", "close", []);
        }
        islandGeometry: IslandGeometry.frame
    }

    Binding {
        target: IslandGeometry
        property: "frame"
        value: recorderAnchor.geometry
    }

    QtObject {
        id: recorderAnchor
        readonly property var geometry: {
            const window = shell.islandWindow;
            const island = shell.islandItem;
            if (!window?.visible || !window.screen || !island) return ({});
            return {
                screen: window.screen.name,
                x: window.screen.x + Math.round((window.screen.width - window.width) / 2)
                    + island.x + island.width / 2,
                y: window.screen.y + window.margins.top + island.y + island.height / 2,
                width: island.width,
                height: island.height,
                radius: island.currentRadius,
                topRadius: Tokens.islandNotch ? 0 : island.currentRadius,
                color: island.currentColor,
                compact: island.mode === "compact" && island.shapeMode === "compact"
            };
        }
    }

    RecorderController {
        id: recorder
        screenName: shell.islandScreen?.name ?? ""
        blocked: sessionLock.active || onboarding.active || !shell.islandScreen
    }

    Loader {
        active: recorder.surfaceMounted && !recorder.blocked
        sourceComponent: RecorderIsland {
            controller: recorder
            screen: shell.islandScreen
        }
    }
    GlobalShortcut {
        appid: "sonnet"
        name: "desktop-tools"
        description: "Toggle Sonnet desktop tools"
        onPressed: if (!sessionLock.active) Daemon.call("island", "set",
            [Daemon.islandState === "desktop" ? "collapsed" : "desktop"])
    }

    DesktopOverlays {
        screen: shell.islandScreen
        blocked: sessionLock.active || onboarding.active || capture.selecting || capture.pending
    }

    GlobalShortcut {
        appid: "sonnet"
        name: "tray"
        description: "Toggle Sonnet system tray"
        onPressed: if (!sessionLock.active && !onboarding.active) Daemon.call("island", "tray", [])
    }

    GlobalShortcut {
        appid: "sonnet"
        name: "launcher"
        description: "Toggle Sonnet application launcher"
        onPressed: Daemon.call("launcher", "toggle", [])
    }
    GlobalShortcut {
        appid: "sonnet"
        name: "wallpaper"
        description: "Toggle Sonnet wallpaper picker"
        onPressed: Daemon.call("wallpaper", "toggle", [])
    }
    GlobalShortcut {
        appid: "sonnet"
        name: "control-center"
        description: "Toggle the expanded Sonnet island"
        onPressed: Daemon.call("control", "toggle", [])
    }
    GlobalShortcut {
        appid: "sonnet"
        name: "lock"
        description: "Lock the screen with Sonnet"
        onPressed: sessionLock.start(false, false)
    }
    GlobalShortcut {
        appid: "sonnet"
        name: "power-menu"
        description: "Toggle Sonnet power menu"
        onPressed: Daemon.call("power", "toggle", [])
    }
    property bool settingsOpen: false
    property ShellScreen settingsScreen: null
    readonly property bool settingsScreenAvailable: Quickshell.screens.some(screen => screen === settingsScreen)
    onSettingsScreenAvailableChanged: { if (!settingsScreenAvailable) settingsOpen = false; }
    function toggleSettings(): void {
        if (sessionLock.active || onboarding.active || capture.selecting) return;
        if (settingsOpen) {
            settingsOpen = false;
            return;
        }
        const name = Hyprland.focusedMonitor?.name;
        settingsScreen = Quickshell.screens.find(screen => screen.name === name) ?? shell.islandScreen;
        if (Daemon.islandState !== "collapsed")
            Daemon.call("island", "set", ["collapsed"]);
        settingsOpen = true;
    }
    GlobalShortcut {
        appid: "sonnet"
        name: "settings"
        description: "Open Sonnet settings"
        onPressed: shell.toggleSettings()
    }
    Connections {
        target: Daemon
        function onEventReceived(name: string, data: var): void {
            if (name === "settings.toggle") shell.toggleSettings();
            else if (name === "picker.changed" && data) {
                if (sessionLock.active || onboarding.active) Daemon.call("picker", "cancel", [data.id]);
                else {
                    shell.settingsOpen = false;
                    pickLayer.active = false;
                }
            }
        }
    }
    Loader {
        id: settingsLayer
        property bool retained: false
        active: (shell.settingsOpen || retained) && shell.settingsScreenAvailable
            && !sessionLock.active && !onboarding.active && !capture.selecting && Daemon.connected
        onLoaded: retained = true
        onActiveChanged: { if (!active) retained = false; }
        sourceComponent: SettingsWindow {
            screen: shell.settingsScreen
            opened: shell.settingsOpen
            islandOutput: shell.islandScreen?.name ?? ""
            onDismissed: settingsLayer.retained = false
            onCloseRequested: shell.settingsOpen = false
            onActionRequested: action => {
                if (action === "wallpaper.choose") {
                    shell.settingsOpen = false;
                    Daemon.call("wallpaper", "toggle", []);
                } else if (action === "system.onboarding") {
                    Daemon.call("onboarding", "start", []);
                } else if (action === "system.openConfig") {
                    if (Settings.schema.directory)
                        Quickshell.execDetached(["xdg-open", Settings.schema.directory]);
                } else if (action === "system.reload") {
                    recorder.beforeShellReload(() => Quickshell.reload(false));
                } else if (action === "system.restart") {
                    recorder.beforeShellReload(() => Quickshell.execDetached([
                        Quickshell.shellPath("../integrations/hyprland/desktop"),
                        "session", "restart-shell", String(Quickshell.processId)
                    ]));
                }
            }
        }
    }
    CaptureSession {
        id: capture
        open: Daemon.islandState === "screenshot"
        blocked: sessionLock.active || onboarding.active
        islandMapped: shell.islandWindow?.backingWindowVisible ?? false
        onCompactFrameRequested: {
            pickLayer.active = false;
            shell.islandItem?.Window.window?.update();
        }
        onSelectingChanged: {
            if (selecting) {
                pickLayer.active = false;
                shell.settingsOpen = false;
            }
        }
    }
    Connections {
        target: capture.awaitingFrame ? (shell.islandItem?.Window.window ?? null) : null
        function onFrameSwapped(): void {
            const island = shell.islandItem;
            if (island?.mode === "compact" && island.shapeMode === "compact" && !island.transitioning)
                capture.framePresented();
        }
    }
    GlobalShortcut {
        appid: "sonnet"
        name: "capture"
        description: "Open Sonnet screenshot tools"
        onPressed: capture.toggle()
    }
    GlobalShortcut {
        appid: "sonnet"
        name: "capture-area"
        description: "Capture a screen area with Sonnet"
        onPressed: capture.beginArea()
    }
    ClipboardSession {
        id: clipboardSession
        active: Daemon.islandState === "clipboard" && !sessionLock.active
    }
    GlobalShortcut {
        appid: "sonnet"
        name: "clipboard"
        description: "Toggle Sonnet clipboard history"
        onPressed: { if (!sessionLock.active && !capture.selecting) Daemon.call("clipboard", "toggle", []); }
    }
    readonly property var pickMotion: pickLayer.item?.motion ?? null
    Connections {
        target: Daemon
        property var previousWallpaper: null
        function onWallpaperChanged(): void {
            const current = Daemon.wallpaper;
            const previous = previousWallpaper;
            previousWallpaper = current;
            if (!sessionLock.active && shell.islandItem?.mode === "wallpaper"
                && previous?.session === current.session && previous.position !== current.position
                && previous.selected !== current.selected)
                // The PCM clip leaves room for an isolated stream to start and drain.
                shell.playSound("navigate.wav", "100ms");
        }
        function onWallpaperPicked(): void {
            const island = shell.islandItem;
            if (sessionLock.active || onboarding.active || capture.open || !shell.islandWindow?.visible || !island) return;
            pickLayer.active = true;
            shell.pickMotion.play(island.width, island.height, Daemon.wallpaper.applying && !Daemon.wallpaper.error);
        }
        function onConnectedChanged(): void {
            if (!Daemon.connected) {
                pickLayer.active = false;
                shell.settingsOpen = false;
                shell.soundedNotificationId = 0;
            }
        }
    }
    Loader {
        id: pickLayer
        active: false
        sourceComponent: PanelWindow {
            property alias motion: gesture
            screen: shell.islandScreen
            anchors { left: true; right: true; top: true; bottom: true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            WlrLayershell.namespace: "sonnet-wallpaper-pick"
            mask: Region {
                x: (gesture.width - gesture.hitWidth) / 2
                y: gesture.centerY - gesture.hitHeight / 2
                width: gesture.coverage > 0.5 ? gesture.hitWidth : 0
                height: gesture.coverage > 0.5 ? gesture.hitHeight : 0
                radius: Math.min(width, height) / 2
            }
            WallpaperPickMotion {
                id: gesture
                anchors.fill: parent
                onCheckAppeared: if (!sessionLock.active) shell.playSound("wallpaper_applied.mp3", "10ms")
                onFinished: pickLayer.active = false
            }
        }
    }
    readonly property color currentAccent: Theme.accent
    readonly property string previewSource: Daemon.connected && !sessionLock.active
        ? (shell.islandItem?.wallpaperPreviewSource ?? "") : ""
    // Hyprland appends a layer surface when it changes levels. Raise the island
    // after its output's preview is mapped so they stack in the correct order.
    readonly property bool raiseIsland: previews.instances.some(panel =>
        panel.screen === shell.islandScreen && panel.backingWindowVisible)

    Variants {
        id: previews
        model: Quickshell.screens
        delegate: PanelWindow {
            required property var modelData
            screen: modelData
            anchors { left: true; right: true; top: true; bottom: true }
            visible: outputPreview.active
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            mask: Region {}
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            WlrLayershell.namespace: "sonnet-wallpaper-preview"
            WallpaperDesktopPreview {
                id: outputPreview
                anchors.fill: parent
                previewSource: shell.previewSource
                canReveal: modelData !== shell.islandScreen || shell.raiseIsland
                decodeSize: Qt.size(modelData.width, modelData.height)
            }
        }
    }
    onCurrentAccentChanged: {
        if (Daemon.trace && Theme.ready)
            console.log("sonnet theme accent", currentAccent.toString());
    }
    Variants {
        id: islandWindows
        // A fresh layer surface is needed when the compositor removes its output.
        model: Daemon.connected && Theme.ready && Daemon.islandState && shell.islandScreen
            ? [shell.islandScreen] : []
        delegate: PanelWindow {
            id: islandSurface
            required property ShellScreen modelData
            property alias pill: island
            screen: modelData
            visible: onboarding.intro || Daemon.islandState !== "hidden"
            anchors.top: true
            margins.top: Tokens.islandTopGap - Tokens.windowPadding
            readonly property real overviewWidth: Math.min(Tokens.overviewMaxWidth, screen.width * Tokens.overviewScreenFraction)
            readonly property real overviewHeight: Math.min(screen.height - Tokens.windowPadding * 2 - Motion.verticalHeadroom,
                Math.ceil(Tokens.overviewCount / Tokens.overviewColumns) * ((overviewWidth - Tokens.overviewInset * 2
                    - Tokens.overviewGap * (Tokens.overviewColumns - 1)) / Tokens.overviewColumns) * screen.height / screen.width
                + Tokens.overviewGap * (Math.ceil(Tokens.overviewCount / Tokens.overviewColumns) - 1) + Tokens.overviewInset * 2)
            implicitWidth: Math.min(screen.width, Math.max(Tokens.islandMaxWidth, Motion.pickerWidth, overviewWidth)
                + (Tokens.windowPadding + Motion.horizontalHeadroom) * 2)
            implicitHeight: Math.min(screen.height, Math.max(Tokens.islandMaxHeight, Motion.pickerHeight, overviewHeight)
                + Tokens.windowPadding * 2 + Motion.verticalHeadroom)
            color: "transparent"
            exclusionMode: ExclusionMode.Normal
            // Layer shell adds the top margin. Include the padding above the pill in the zone.
            exclusiveZone: Tokens.islandRespectZone ? Tokens.islandCompactHeight + Tokens.windowPadding : 0
            WlrLayershell.layer: shell.raiseIsland || island.overviewTransition || widgetDesktop.editing
                ? WlrLayer.Overlay : WlrLayer.Top
            WlrLayershell.namespace: "sonnet-island"
            WlrLayershell.keyboardFocus: capture.selecting || onboarding.modal ? WlrKeyboardFocus.None
                : island.interactivePane && !widgetDesktop.editing ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand
            mask: Region { item: !onboarding.modal && !capture.selecting && !capture.pending && island.opacity > 0.5 ? island : null; radius: island.currentRadius }
            DynamicIsland {
                id: island
                anchors.horizontalCenter: parent.horizontalCenter
                y: Tokens.windowPadding
                onboardingCompact: onboarding.modal
                opacity: sessionLock.hideIsland || onboarding.hideIsland ? 0
                    : pickLayer.item?.backingWindowVisible ? shell.pickMotion.sourceOpacity : 1
                wallpaperPickActive: shell.pickMotion?.active ?? false
                wallpaperPickHidesContent: shell.pickMotion?.sourceContentHidden ?? false
                wallpaperPickTimeScale: shell.pickMotion?.rate ?? 1
                wallpaperPickHandoff: shell.pickMotion?.handoff ?? 0
                widthLimit: Math.min(Math.max(Tokens.islandMaxWidth, Motion.pickerWidth),
                    islandSurface.width - (Tokens.windowPadding + Motion.horizontalHeadroom) * 2)
                overview: Daemon.islandState === "overview" && !sessionLock.active
                widgets: widgetDesktop.editing
                widgetSession: widgetDesktop
                widgetOrigin: Qt.point(islandSurface.screen.x + Math.round((islandSurface.screen.width - islandSurface.width) / 2),
                    islandSurface.screen.y + islandSurface.margins.top)
                overviewWidth: Math.min(islandSurface.overviewWidth,
                    islandSurface.width - (Tokens.windowPadding + Motion.horizontalHeadroom) * 2)
                overviewHeight: islandSurface.overviewHeight
                onTransitioningChanged: {
                    if (transitioning) return;
                    Qt.callLater(shell.releaseOverviewOutput);
                    if (capture.awaitingFrame) island.Window.window?.update();
                }
                onOverviewTransitionChanged: if (!overviewTransition) Qt.callLater(shell.releaseOverviewOutput)
                desktopTools: Daemon.islandState === "desktop"
                tray: Daemon.islandState === "tray"
                picker: Daemon.islandState === "picker" && !!Daemon.picker && !sessionLock.active
                pickerSnapshot: Daemon.picker
                pickerHeightLimit: islandSurface.height - Tokens.windowPadding * 2
                onPickerReady: requestId => Daemon.call("picker", "ready", [requestId])
                onPickerChoice: (requestId, target, remember) => Daemon.call("picker", "choose", [requestId, target, remember])
                onPickerCancel: requestId => Daemon.call("picker", "cancel", [requestId])
                outputName: islandSurface.screen?.name ?? ""
                workspaceFeedback: workspaceGlance.active
                workspaceMarkerCount: workspaceGlance.count
                workspaceSelectedIndex: workspaceGlance.selectedIndex
                workspacePreviousIndex: workspaceGlance.previousIndex
                launcher: Daemon.islandState === "launcher"
                launcherSnapshot: Daemon.launcher
                wallpaper: Daemon.islandState === "wallpaper"
                wallpaperSnapshot: Daemon.wallpaper
                controlCenter: Daemon.islandState === "control-center"
                controlSnapshot: Daemon.control
                weatherSnapshot: Daemon.glance?.weather ?? ({})
                mediaGlanceEnabled: islandSurface.visible
                notificationSnapshot: !onboarding.active && Settings.value("notification.banners", true)
                    && Settings.value("notification.presentation", "island") === "island" ? Daemon.notification : null
                screenshot: capture.open && !capture.direct
                captureFrame: capture.compactFrame
                clipboard: clipboardSession.active
                clipboardItems: clipboardSession.items
                clipboardPreviews: clipboardSession.previews
                clipboardLoading: clipboardSession.loading
                clipboardCopying: clipboardSession.copying
                clipboardError: clipboardSession.error
                onClipboardCategoryRequested: category => clipboardSession.load(category)
                onClipboardPreviewRequested: id => clipboardSession.requestPreview(id)
                onClipboardPreviewReleased: id => clipboardSession.releasePreview(id)
                onClipboardCopyRequested: id => clipboardSession.copy(id)
                captureError: capture.error
                onCaptureRequested: mode => capture.choose(mode)
                powerMenu: Daemon.islandState === "power-menu"
                powerSnapshot: Daemon.power
                reducedMotion: Motion.reducedMotion || !islandSurface.visible
                timeText: Daemon.clockTime
                temperatureText: Daemon.temperature
                locationText: Daemon.weatherLocation
                batteryPercent: Daemon.batteryPercent
                batteryAvailable: Daemon.batteryAvailable
                charging: Daemon.batteryCharging
                batteryPluggedIn: Daemon.batteryPluggedIn
                batteryHealth: Daemon.batteryHealth
                batteryCycles: Daemon.batteryCycles
                batteryEstimate: Daemon.batteryEstimate
                batteryText: Daemon.batteryLabel
                batteryDetail: Daemon.batteryDetail
                onControlToggleRequested: Daemon.call("control", "toggle", [])
                onCollapseRequested: Daemon.call("island", "set", ["collapsed"])
                onQueryEdited: query => Daemon.call("launcher", "search", [query])
                onMoveRequested: direction => Daemon.call("launcher", "move", [direction])
                onLaunchRequested: appId => Daemon.call("launcher", "launch", [appId])
                onWallpaperMoveRequested: direction => Daemon.call("wallpaper", "move", [direction])
                onWallpaperSelectRequested: offset => Daemon.call("wallpaper", "select", [offset])
                onWallpaperApplyRequested: Daemon.call("wallpaper", "apply", [])
                onControlSettingRequested: (key, value) => Daemon.call("control", "set", [key, value])
                onPowerMenuRequested: Daemon.call("power", "toggle", [])
                onControlRadioRequested: args => Daemon.call("control", "radio", args)
                onBannerDismissRequested: notificationId => Daemon.call("notification", "dismiss", [notificationId])
                onNotificationDismissRequested: notificationId => Daemon.call("control", "dismiss", [notificationId])
                onPowerActionRequested: action => Daemon.call("power", "select", [action])
                onPowerConfirmationRequested: action => Daemon.call("power", "confirm", [action])
                onPowerCancelRequested: Daemon.call("power", "cancel", [])
            }
        }
    }
}
