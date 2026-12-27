import QtQuick
import QtQuick.Effects
import QtQuick.Templates as T
import Quickshell
import Quickshell.Services.Mpris
import Quickshell.Services.SystemTray
import "../core"
import "capture"
import "clipboard"
import "desktop"
import "dashboard"
import "picker"
import "overview"
import "widgets"

T.Control {
    id: root
    property bool launcher: false
    property bool wallpaper: false
    property bool controlCenter: false
    readonly property var islandPages: ["Personal", "Control Center", "Media"]
    readonly property int defaultIslandPage: 1
    property int islandPage: defaultIslandPage
    property bool desktopTools: false
    property bool tray: false
    readonly property ObjectModel trayItems: SystemTray.items
    property bool overview: false
    property bool widgets: false
    property var widgetSession: null
    property point widgetOrigin
    property real overviewWidth: 0
    property real overviewHeight: 0
    readonly property bool overviewTransition: overviewContent.loaded || shapeMode === "overview"
    property bool picker: false
    property var pickerSnapshot: null
    property var retainedPicker: null
    property real pickerHeightLimit: Motion.pickerHeight
    signal pickerReady(real id)
    signal pickerChoice(real id, string target, bool remember)
    signal pickerCancel(real id)

    readonly property real pickerWidth: Math.min(Motion.pickerWidth, widthLimit)
    readonly property real pickerHeight: Math.min(Motion.pickerHeight, pickerHeightLimit)
    property string outputName: ""
    property bool workspaceFeedback: false
    property int workspaceMarkerCount: 0
    property int workspaceSelectedIndex: -1
    property int workspacePreviousIndex: -1
    property bool screenshot: false
    property bool captureFrame: false
    property bool clipboard: false
    property var clipboardItems: []
    property var clipboardPreviews: ({})
    property bool clipboardLoading: false
    property bool clipboardCopying: false
    property string clipboardError: ""
    property string captureError: ""
    property bool powerMenu: false
    property bool wallpaperPickActive: false
    property bool wallpaperPickHidesContent: false
    property real wallpaperPickTimeScale: 1
    property real wallpaperPickHandoff: 0
    readonly property int wallpaperPickExitDuration: Math.round(Motion.pickContentOut / wallpaperPickTimeScale)
    readonly property alias currentColor: body.color
    property var notificationSnapshot: null
    property var retainedNotification: notificationSnapshot
    property var powerSnapshot: ({})
    property var controlSnapshot: ({})
    property var weatherSnapshot: ({})
    property var wallpaperSnapshot: ({session:0,position:0,selected:null,total:0,name:"",directory:"~/Pictures/Wallpaper",items:[],applying:false,error:null})
    readonly property string centeredWallpaperSource: wallpaper
        ? (wallpaperSnapshot.items.find(item => item.offset === 0)?.url ?? "") : ""
    // Reveal the compositor's wallpaper once a pick starts its native transition.
    readonly property string wallpaperPreviewSource: centeredWallpaperSource
        ? hoveredWallpaperSource || centeredWallpaperSource : ""
    property string hoveredWallpaperSource: ""
    property var launcherSnapshot: ({ session: 0, query: "", items: [], selected: null, total: 0, error: null, launching: false })
    readonly property bool launchPending: launcher && launcherSnapshot.launching === true
    readonly property bool launchFeedback: !launcherSnapshot.error && (launchPending || launchHold.running)
    property bool reducedMotion: Motion.reducedMotion
    property real widthLimit: Tokens.islandMaxWidth
    property string timeText: "—:—"
    property string temperatureText: "—°"
    property string locationText: "Tangerang"
    property int batteryPercent: 0
    property bool batteryAvailable: false
    property bool charging: false
    property bool batteryPluggedIn: false
    property int batteryHealth: -1
    property int batteryCycles: -1
    property string batteryEstimate: ""
    property string batteryText: "No battery"
    property string batteryDetail: "Unavailable"
    property bool mediaGlanceEnabled: true
    readonly property MprisPlayer playingPlayer: Mpris.players.values.find(entry => entry.isPlaying) ?? null
    readonly property real mediaGlanceWidth: Math.min(widthLimit, Tokens.mediaGlanceWidth)
    property bool onboardingCompact: false
    readonly property string mode: onboardingCompact || captureFrame ? "compact" : widgets ? "widgets" : overview ? "overview" : picker ? "picker" : powerMenu ? "power-menu" : controlCenter ? "control-center"
        : tray ? "tray" : desktopTools ? "desktop" : wallpaper ? "wallpaper" : clipboard ? "clipboard" : screenshot ? "screenshot" : launchFeedback ? "launch-progress" : launcher ? "launcher"
        : notificationSnapshot ? "notification" : workspaceFeedback ? "workspaces"
        : mediaGlanceEnabled && playingPlayer && !wallpaperPickActive ? "media-glance" : "compact"
    readonly property bool interactivePane: !onboardingCompact && (mode === "launcher" || wallpaper || controlCenter || powerMenu || screenshot || clipboard || desktopTools || tray || picker || overview || widgets)
    readonly property alias currentRadius: body.radius
    readonly property bool shapeMoving: widthSpring.moving || heightSpring.moving || radiusSpring.moving
    readonly property bool transitioning: shapeMoving || retract.running
        || compact.transitioning || playbackContent.transitioning || launcherContent.transitioning || wallpaperContent.transitioning
        || launchProgress.transitioning || desktopContent.transitioning || pickerContent.transitioning || overviewContent.transitioning || workspaceContent.transitioning || mediaContent.transitioning || dashboardContent.transitioning || pageFooter.transitioning
        || clipboardContent.transitioning || trayContent.transitioning || captureContent.transitioning || controlContent.transitioning || powerContent.transitioning || notificationContent.transitioning || widgetsContent.transitioning
    readonly property bool effectsActive: contentPlane.layer.enabled
    readonly property bool launcherLoaded: launcherContent.loaded
    readonly property bool launchProgressLoaded: launchProgress.loaded
    readonly property bool wallpaperLoaded: wallpaperContent.loaded
    readonly property bool controlLoaded: controlContent.loaded
    readonly property bool powerLoaded: powerContent.loaded
    readonly property real powerTargetHeight: Tokens.powerBaseHeight + (powerSnapshot.error ? Tokens.powerStatusHeight : 0)
    readonly property real controlTargetHeight: Tokens.islandPageFooter + (islandPage === 2 ? mediaContent.height
        : islandPage === defaultIslandPage ? (controlContent.loadedItem?.preferredPageHeight ?? Tokens.controlPageHeight)
        : Tokens.controlPageHeight)
    readonly property real trayTargetWidth: trayContent.loadedItem?.preferredWidth ?? Tokens.trayEmptyWidth
    readonly property real trayTargetHeight: trayContent.loadedItem?.preferredHeight ?? Tokens.trayCarouselHeight
    readonly property real wallpaperTargetHeight: (wallpaperSnapshot.total ? Tokens.wallpaperBaseHeight : Tokens.wallpaperEmptyHeight)
        + (wallpaperSnapshot.error ? Tokens.wallpaperStatusHeight : 0)
    readonly property real launcherTargetHeight: Tokens.launcherSearchHeight + Tokens.launcherRowInset * 2
        + Math.max(1, launcherSnapshot.items.length) * Tokens.launcherRowHeight
        + (launcherSnapshot.error ? Tokens.launcherStatusHeight : 0)
    readonly property bool effectsSupported: GraphicsInfo.api !== GraphicsInfo.Software && GraphicsInfo.api !== GraphicsInfo.Unknown
    readonly property bool paneEffects: effectsSupported && !wallpaperPickActive
    property string shapeMode: "compact"
    property bool ready: false
    signal clipboardCategoryRequested(string category)
    signal clipboardPreviewRequested(string id)
    signal clipboardPreviewReleased(string id)
    signal clipboardCopyRequested(string id)
    signal captureRequested(string mode)
    signal controlToggleRequested()
    signal collapseRequested()
    signal queryEdited(string query)
    signal moveRequested(int direction)
    signal launchRequested(string appId)
    signal wallpaperMoveRequested(int direction)
    signal wallpaperSelectRequested(int offset)
    signal wallpaperApplyRequested()
    signal controlSettingRequested(string key, var value)
    signal powerMenuRequested()
    signal controlRadioRequested(var args)
    signal notificationDismissRequested(real notificationId)
    signal bannerDismissRequested(real notificationId)
    signal powerActionRequested(string action)
    signal powerConfirmationRequested(string action)
    signal powerCancelRequested()

    readonly property real restingWidth: shapeMode === "overview" ? overviewWidth : Math.min(widthLimit, shapeMode === "picker" ? pickerWidth
        : shapeMode === "widgets" ? Tokens.widgetEditorWidth
        : shapeMode === "power-menu" ? Tokens.powerWidth
        : shapeMode === "control-center" ? Tokens.controlWidth
        : shapeMode === "desktop" ? Tokens.desktopWidth
        : shapeMode === "tray" ? trayTargetWidth
        : shapeMode === "clipboard" ? Tokens.clipboardWidth
        : shapeMode === "screenshot" ? Tokens.captureWidth
        : shapeMode === "wallpaper" ? Tokens.wallpaperWidth
        : shapeMode === "launcher" ? Tokens.launcherWidth
        : shapeMode === "launch-progress" ? Tokens.launcherProgressWidth
        : shapeMode === "notification" ? Tokens.notificationWidth
        : shapeMode === "media-glance" ? mediaGlanceWidth
        : Tokens.islandCompactWidth)
    readonly property real restingHeight: shapeMode === "overview" ? overviewHeight
        : shapeMode === "widgets" ? Tokens.widgetEditorHeight
        : shapeMode === "picker" ? pickerHeight
        : shapeMode === "power-menu" ? powerTargetHeight
        : shapeMode === "control-center" ? controlTargetHeight
        : shapeMode === "desktop" ? Tokens.desktopHeight
        : shapeMode === "tray" ? trayTargetHeight
        : shapeMode === "clipboard" ? Tokens.clipboardHeight
        : shapeMode === "screenshot" ? Tokens.captureTileHeight + Tokens.captureInset * 2
            + (captureError ? Tokens.captureStatusHeight : 0)
        : shapeMode === "wallpaper" ? wallpaperTargetHeight
        : shapeMode === "launcher" ? launcherTargetHeight
        : shapeMode === "launch-progress" ? Tokens.launcherProgressHeight
        : shapeMode === "notification" ? Tokens.notificationHeight
        : shapeMode === "media-glance" ? Tokens.mediaGlanceHeight
        : Tokens.islandCompactHeight
    width: restingWidth
    height: restingHeight
    implicitWidth: Tokens.islandCompactWidth
    implicitHeight: Tokens.islandCompactHeight
    clip: true
    activeFocusOnTab: mode !== "launch-progress"
    focus: true
    Accessible.role: interactivePane || mode === "launch-progress" ? Accessible.Pane : Accessible.Button
    Accessible.name: mode === "launch-progress" ? "Opening app" : powerMenu ? "Power menu" : controlCenter ? islandPages[islandPage]
        : widgets ? "Widget library" : overview ? "Workspace overview" : tray ? "System tray" : desktopTools ? "Desktop tools" : wallpaper ? "Wallpaper picker" : clipboard ? "Clipboard history" : launcher ? "Application launcher"
        : mode === "notification" ? "Dismiss notification"
        : "Open Sonnet island"
    Accessible.description: mode === "notification" ? notificationSnapshot.title + ". " + notificationSnapshot.body
        : mode === "media-glance" ? (playingPlayer?.trackTitle || playingPlayer?.identity || "Now playing")
        : timeText + ", " + locationText + " " + temperatureText + ", " + batteryText + " " + batteryDetail
    Accessible.onPressAction: { if (!interactivePane) activate(); }
    Keys.onSpacePressed: event => { if (!interactivePane && !event.isAutoRepeat) { activate(); event.accepted = true; } }
    Keys.onReturnPressed: event => { if (!interactivePane && !event.isAutoRepeat) { activate(); event.accepted = true; } }
    Keys.onEnterPressed: event => { if (!interactivePane && !event.isAutoRepeat) { activate(); event.accepted = true; } }
    Keys.onLeftPressed: event => { event.accepted = switchIslandPage(-1); }
    Keys.onRightPressed: event => { event.accepted = switchIslandPage(1); }
    Keys.onEscapePressed: event => { dismiss(); event.accepted = true; }

    function switchIslandPage(direction: int): bool {
        if (mode !== "control-center") return false;
        const next = Math.max(0, Math.min(islandPages.length - 1, islandPage + direction));
        if (next !== islandPage) {
            if (controlContent.loadedItem?.detailOpen) controlContent.loadedItem.closeDetail();
            islandPage = next;
            forceActiveFocus();
        }
        return true;
    }

    onControlCenterChanged: if (controlCenter) {
        islandPage = defaultIslandPage;
        forceActiveFocus();
    }

    function activate(): void {
        if (mode === "launch-progress") return;
        if (mode === "notification") bannerDismissRequested(notificationSnapshot.id);
        else controlToggleRequested();
    }

    function dismiss(): void {
        if (widgets && widgetSession) {
            widgetSession.dismiss();
            return;
        }
        if (picker) {
            pickerCancel(retainedPicker.id);
            return;
        }
        if (mode === "notification") {
            bannerDismissRequested(notificationSnapshot.id);
            return;
        }
        if (tray && trayContent.loadedItem?.back()) return;
        if (desktopTools && desktopContent.loadedItem?.back()) return;
        if (controlCenter && islandPage === defaultIslandPage && controlContent.loadedItem?.detailOpen) controlContent.loadedItem.back();
        else if (powerMenu) powerCancelRequested();
        else collapseRequested();
    }

    onNotificationSnapshotChanged: {
        if (notificationSnapshot || !notificationContent.loaded) retainedNotification = notificationSnapshot;
        Qt.callLater(announceNotification);
    }

    function announceNotification(): void {
        if (notificationSnapshot && mode === "notification")
            Accessible.announce(notificationSnapshot.title + ". " + notificationSnapshot.body, Accessible.Polite);
    }

    onWallpaperChanged: hoveredWallpaperSource = "";
    onWallpaperSnapshotChanged: hoveredWallpaperSource = "";
    onLaunchPendingChanged: { if (launchPending) launchHold.restart(); }
    onLauncherChanged: { if (launcher && !launchPending) launchHold.stop(); }

    Shortcut {
        sequence: "Space"
        context: Qt.WindowShortcut
        enabled: root.mode === "control-center" && root.islandPage === 2
            && (mediaContent.loadedItem?.player?.canTogglePlaying ?? false)
        autoRepeat: false
        onActivated: mediaContent.loadedItem?.togglePlayback()
    }

    Shortcut {
        sequence: "Esc"
        context: Qt.WindowShortcut
        enabled: root.controlCenter || root.powerMenu || root.screenshot
        autoRepeat: false
        onActivated: root.dismiss()
    }

    onPickerSnapshotChanged: {
        if (pickerSnapshot || !pickerContent.loaded) retainedPicker = pickerSnapshot;
    }

    onModeChanged: {
        if (!ready) return;
        if (mode !== "launch-progress") launchHold.stop();
        if (mode === "notification") Qt.callLater(announceNotification);
        const returningToMedia = mode === "media-glance" && restingHeight > Tokens.mediaGlanceHeight;
        if (!retract.defer((mode === "compact" && shapeMode !== "compact") || returningToMedia, shapeMoving, reducedMotion))
            shapeMode = mode;
    }
    onReducedMotionChanged: {
        if (ready && reducedMotion) {
            retract.stop();
            shapeMode = mode;
        }
    }
    Component.onCompleted: {
        shapeMode = overview && !reducedMotion ? "compact" : mode;
        ready = true;
        if (overview && !reducedMotion) Qt.callLater(function () { root.shapeMode = root.mode; });
    }

    Timer {
        id: launchHold
        interval: Motion.launcherProgressMinimum
    }

    IslandRetraction {
        id: retract
        interval: root.wallpaperPickActive ? root.wallpaperPickExitDuration : Motion.outgoingDuration
        onTriggered: root.shapeMode = root.mode
    }
    IslandBehavior on width {
        id: widthSpring
        enabled: root.ready && !root.reducedMotion
    }
    IslandBehavior on height {
        id: heightSpring
        vertical: true
        enabled: root.ready && !root.reducedMotion
    }
    IslandSurface {
        id: body
        anchors.fill: parent
        readonly property real restingRadius: root.shapeMode === "compact" || root.shapeMode === "workspaces" ? Tokens.islandCompactHeight / 2
            : root.shapeMode === "launch-progress" ? Tokens.launcherProgressHeight / 2
            : root.shapeMode === "media-glance" ? Tokens.mediaGlanceHeight / 2 : Tokens.radiusLarge
        radius: restingRadius
        topLeftRadius: Tokens.islandNotch ? 0 : radius
        topRightRadius: topLeftRadius
        color: !root.captureFrame && !root.wallpaperPickActive && (pointer.pressed || (!root.interactivePane && root.visualFocus))
            ? Theme.surfaceRaised : Theme.bg
        IslandBehavior on radius {
            id: radiusSpring
            vertical: true
            enabled: root.ready && !root.reducedMotion
        }
    }

    // Fixed render targets avoid reallocating effect textures as the silhouette changes.
    // Only the small content plane and its rounded mask are composited during the morph.
    Item {
        id: maskPlane
        anchors.horizontalCenter: parent.horizontalCenter
        width: contentPlane.width
        height: contentPlane.height
        visible: false
        layer.enabled: contentPlane.layer.enabled
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: root.width
            height: root.height
            radius: root.currentRadius
            topLeftRadius: body.topLeftRadius
            topRightRadius: body.topRightRadius
            color: Theme.fg
        }
    }
    Item {
        id: contentPlane
        anchors.horizontalCenter: parent.horizontalCenter
        width: (root.overviewTransition ? root.overviewWidth : root.widthLimit) + Motion.horizontalHeadroom * 2
        height: Math.max(root.overviewTransition ? root.overviewHeight : 0, Tokens.islandMaxHeight, pickerContent.loaded || root.shapeMode === "picker"
            ? root.pickerHeight : 0) + Motion.verticalHeadroom
        layer.enabled: root.paneEffects && !root.reducedMotion && root.transitioning && !root.overviewTransition
        layer.effect: MultiEffect {
            autoPaddingEnabled: false
            maskEnabled: true
            maskSource: maskPlane
        }
        IslandContent {
            id: widgetsContent
            showPane: root.mode === "widgets" && root.widgetSession !== null
            width: root.width
            height: Tokens.widgetEditorHeight
            anchors.horizontalCenter: parent.horizontalCenter
            sourceComponent: WidgetShelf {
                editor: root.widgetSession
                windowOrigin: root.widgetOrigin
                outputName: root.outputName
                onDone: root.collapseRequested()
            }
        }
        IslandContent {
            id: overviewContent
            showPane: root.mode === "overview"
            fadeOnly: true
            anchors.horizontalCenter: parent.horizontalCenter
            width: root.overviewWidth
            height: root.overviewHeight
            sourceComponent: WorkspaceOverview {
                outputName: root.outputName
                opened: overviewContent.selected
                revealed: root.reducedMotion || (!root.shapeMoving && root.shapeMode === "overview"
                    && overviewContent.opacity > 0)
                reducedMotion: root.reducedMotion
            }
        }
        IslandContent {
            id: pickerContent
            showPane: root.mode === "picker"
            effects: root.paneEffects
            anchors.horizontalCenter: parent.horizontalCenter
            width: root.pickerWidth
            textureWidth: root.pickerWidth
            height: root.pickerHeight
            onLoadedChanged: if (!loaded && !root.pickerSnapshot) root.retainedPicker = null
            sourceComponent: SharePicker {
                snapshot: root.retainedPicker
                opened: pickerContent.selected
                reducedMotion: root.reducedMotion
                showThumbnails: pickerContent.selected && root.shapeMode === "picker" && !root.shapeMoving
                onReadyForRequest: requestId => root.pickerReady(requestId)
                onChoice: (requestId, target, remember) => root.pickerChoice(requestId, target, remember)
                onCancelled: requestId => root.pickerCancel(requestId)
            }
        }
        IslandContent {
            id: compact
            objectName: "islandCompactPane"
            showPane: root.mode === "compact" && root.shapeMode === "compact"
            effects: root.paneEffects
            width: root.width
            textureWidth: Tokens.islandCompactWidth
            height: Tokens.islandCompactHeight
            anchors.horizontalCenter: parent.horizontalCenter
            sourceComponent: StatusHeader {}
        }
        IslandContent {
            id: playbackContent
            objectName: "islandPlaybackContent"
            showPane: root.mode === "media-glance" && root.shapeMode === "media-glance"
            effects: root.paneEffects
            width: root.mediaGlanceWidth
            textureWidth: Math.ceil(width)
            height: Tokens.mediaGlanceHeight
            anchors.horizontalCenter: parent.horizontalCenter
            sourceComponent: MediaPane {
                objectName: "islandMediaGlance"
                playingPlayer: root.playingPlayer
                glance: true
                opened: playbackContent.selected && root.opacity > 0
                reducedMotion: root.reducedMotion
                onOpenRequested: root.activate()
            }
        }
        IslandContent {
            id: workspaceContent
            showPane: root.mode === "workspaces"
            effects: root.paneEffects
            width: root.width
            textureWidth: Tokens.islandCompactWidth
            height: Tokens.islandCompactHeight
            anchors.horizontalCenter: parent.horizontalCenter
            sourceComponent: WorkspaceIndicators {
                count: root.workspaceMarkerCount
                selectedIndex: root.workspaceSelectedIndex
                previousIndex: root.workspacePreviousIndex
                reducedMotion: root.reducedMotion
            }
        }
        IslandContent {
            id: notificationContent
            showPane: root.mode === "notification"
            effects: root.paneEffects
            width: root.width
            textureWidth: Tokens.notificationWidth
            height: Tokens.notificationHeight
            anchors.horizontalCenter: parent.horizontalCenter
            onLoadedChanged: {
                if (!loaded && !root.notificationSnapshot) root.retainedNotification = null;
            }
            sourceComponent: NotificationBanner {
                title: root.retainedNotification?.title ?? ""
                message: root.retainedNotification?.body ?? ""
            }
        }
        IslandContent {
            id: launcherContent
            showPane: root.mode === "launcher"
            effects: root.paneEffects
            width: root.width
            textureWidth: Tokens.launcherWidth
            height: root.launcherTargetHeight
            anchors.horizontalCenter: parent.horizontalCenter
            sourceComponent: Launcher {
                snapshot: root.launcherSnapshot
                reducedMotion: root.reducedMotion
                onQueryEdited: query => root.queryEdited(query)
                onMoveRequested: direction => root.moveRequested(direction)
                onLaunchRequested: appId => root.launchRequested(appId)
                onCloseRequested: root.collapseRequested()
            }
        }
        IslandContent {
            id: launchProgress
            showPane: root.mode === "launch-progress"
            width: root.width
            height: Tokens.launcherProgressHeight
            anchors.horizontalCenter: parent.horizontalCenter
            sourceComponent: LaunchProgress {
                running: launchProgress.selected
                reducedMotion: root.reducedMotion
            }
        }
        IslandContent {
            id: wallpaperContent
            showPane: root.mode === "wallpaper"
            effects: root.paneEffects
            width: root.width
            textureWidth: Tokens.wallpaperWidth
            height: root.wallpaperTargetHeight
            anchors.horizontalCenter: parent.horizontalCenter
            sourceComponent: WallpaperPicker {
                snapshot: root.wallpaperSnapshot
                reducedMotion: root.reducedMotion
                onMoveRequested: direction => root.wallpaperMoveRequested(direction)
                onSelectRequested: offset => root.wallpaperSelectRequested(offset)
                onPreviewRequested: source => { if (root.wallpaper) root.hoveredWallpaperSource = source; }
                onApplyRequested: root.wallpaperApplyRequested()
                onCloseRequested: root.collapseRequested()
            }
        }
        IslandContent {
            id: controlContent
            showPane: root.mode === "control-center" && root.islandPage === root.defaultIslandPage
            effects: root.paneEffects
            width: root.width
            textureWidth: Tokens.controlWidth
            height: Tokens.controlPageHeight
            anchors.horizontalCenter: parent.horizontalCenter
            sourceComponent: ControlCenter {
                snapshot: root.controlSnapshot
                opened: controlContent.showPane
                timeText: root.timeText
                batteryText: root.batteryText
                batteryDetail: root.batteryDetail
                batteryPercent: root.batteryPercent
                batteryAvailable: root.batteryAvailable
                charging: root.charging
                batteryPluggedIn: root.batteryPluggedIn
                batteryHealth: root.batteryHealth
                batteryCycles: root.batteryCycles
                batteryEstimate: root.batteryEstimate
                reducedMotion: root.reducedMotion
                onSettingRequested: (key, value) => root.controlSettingRequested(key, value)
                onRadioRequested: args => root.controlRadioRequested(args)
                onNotificationDismissRequested: notificationId => root.notificationDismissRequested(notificationId)
                onPowerMenuRequested: root.powerMenuRequested()
            }
        }
        IslandContent {
            id: dashboardContent
            showPane: root.mode === "control-center" && root.islandPage === 0
            width: root.width
            height: Tokens.controlPageHeight
            anchors.horizontalCenter: parent.horizontalCenter
            sourceComponent: DashboardPane {
                opened: dashboardContent.selected
                reducedMotion: root.reducedMotion
                timeText: root.timeText
                weather: root.weatherSnapshot
            }
        }
        IslandContent {
            id: mediaContent
            showPane: root.mode === "control-center" && root.islandPage === 2
            width: root.width
            height: loadedItem?.preferredPageHeight ?? Tokens.controlPageHeight
            anchors.horizontalCenter: parent.horizontalCenter
            sourceComponent: MediaPane {
                playingPlayer: root.playingPlayer
                opened: mediaContent.selected
                reducedMotion: root.reducedMotion
                visiblePageHeight: Math.max(0, root.height - Tokens.islandPageFooter)
            }
        }
        IslandContent {
            id: pageFooter
            objectName: "islandPageFooter"
            showPane: root.mode === "control-center"
            fadeOnly: true
            width: root.width
            height: Tokens.islandPageFooter
            y: Math.max(0, root.height - height)
            anchors.horizontalCenter: parent.horizontalCenter
            sourceComponent: WorkspaceIndicators {
                count: root.islandPages.length
                selectedIndex: root.islandPage
                previousIndex: root.defaultIslandPage
                reducedMotion: root.reducedMotion
                Accessible.role: Accessible.Indicator
                Accessible.name: root.islandPages[root.islandPage] + ", page " + (root.islandPage + 1)
                    + " of " + root.islandPages.length
            }
        }
        IslandContent {
            id: desktopContent
            showPane: root.mode === "desktop"
            effects: root.paneEffects
            width: root.width
            textureWidth: Tokens.desktopWidth
            height: Tokens.desktopHeight
            anchors.horizontalCenter: parent.horizontalCenter
            sourceComponent: Item {
                function back(): bool { return desktopTrayMenu.back(); }
                DesktopPane {
                    anchors.fill: parent
                    anchors.margins: Tokens.islandInset
                    outputName: root.outputName
                    trayItems: root.trayItems
                    opacity: 1 - desktopTrayMenu.opacity
                    visible: opacity > 0
                    enabled: !desktopTrayMenu.selected
                    onTrayMenuRequested: (app, origin) => desktopTrayMenu.showFor(app, origin)
                }
                TrayMenu {
                    id: desktopTrayMenu
                    anchors.fill: parent
                    anchors.margins: Tokens.islandInset
                    reducedMotion: root.reducedMotion
                    onActionInvoked: root.collapseRequested()
                }
            }
        }
        IslandContent {
            id: trayContent
            showPane: root.mode === "tray"
            effects: root.paneEffects
            width: root.width
            textureWidth: Tokens.trayWidth
            height: root.trayTargetHeight
            anchors.horizontalCenter: parent.horizontalCenter
            sourceComponent: TrayPane {
                reducedMotion: root.reducedMotion
                trayItems: root.trayItems
                onDone: root.collapseRequested()
            }
        }
        IslandContent {
            id: clipboardContent
            showPane: root.mode === "clipboard"
            effects: root.paneEffects
            width: root.width
            textureWidth: Tokens.clipboardWidth
            height: Tokens.clipboardHeight
            anchors.horizontalCenter: parent.horizontalCenter
            sourceComponent: ClipboardPane {
                opened: clipboardContent.showPane
                entries: root.clipboardItems
                previews: root.clipboardPreviews
                loading: root.clipboardLoading
                copying: root.clipboardCopying
                error: root.clipboardError
                reducedMotion: root.reducedMotion
                onCategoryRequested: category => root.clipboardCategoryRequested(category)
                onPreviewRequested: id => root.clipboardPreviewRequested(id)
                onPreviewReleased: id => root.clipboardPreviewReleased(id)
                onCopyRequested: id => root.clipboardCopyRequested(id)
                onDismissed: root.collapseRequested()
            }
        }
        IslandContent {
            id: captureContent
            showPane: root.mode === "screenshot"
            effects: root.paneEffects
            width: root.width
            textureWidth: Tokens.captureWidth
            height: Tokens.captureTileHeight + Tokens.captureInset * 2
                + (root.captureError ? Tokens.captureStatusHeight : 0)
            anchors.horizontalCenter: parent.horizontalCenter
            sourceComponent: CapturePane {
                error: root.captureError
                onChosen: mode => root.captureRequested(mode)
                onDismissed: root.collapseRequested()
            }
        }
        IslandContent {
            id: powerContent
            showPane: root.mode === "power-menu"
            effects: root.paneEffects
            width: root.width
            textureWidth: Tokens.powerWidth
            height: root.powerTargetHeight
            anchors.horizontalCenter: parent.horizontalCenter
            sourceComponent: PowerMenu {
                snapshot: root.powerSnapshot
                reducedMotion: root.reducedMotion
                onActionRequested: action => root.powerActionRequested(action)
                onConfirmationRequested: action => root.powerConfirmationRequested(action)
                onCancelRequested: root.powerCancelRequested()
            }
        }
    }
    MouseArea {
        id: pointer
        anchors.fill: parent
        enabled: !root.interactivePane && root.mode !== "launch-progress" && root.mode !== "media-glance"
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: { root.forceActiveFocus(); root.activate(); }
    }

    component IslandContent: IslandPane {
        property bool showPane: false
        reducedMotion: root.reducedMotion
        selected: showPane && !root.wallpaperPickHidesContent
        enterDelay: root.wallpaperPickActive ? 0 : Motion.incomingDelay
        enterDuration: root.wallpaperPickActive
            ? Math.round(root.wallpaperPickHandoff / root.wallpaperPickTimeScale) : Motion.incomingDuration
        exitDuration: root.wallpaperPickHidesContent ? root.wallpaperPickExitDuration : Motion.outgoingDuration
        exitScale: root.wallpaperPickHidesContent ? Motion.pickContentScale : Motion.outgoingScale
        exitBlur: root.wallpaperPickActive ? 0 : Motion.outgoingBlur
    }

    component StatusHeader: IslandStatusHeader {
        temperatureText: root.temperatureText
        timeText: root.timeText
        batteryPercent: root.batteryPercent
        batteryAvailable: root.batteryAvailable
        charging: root.charging
        batteryPluggedIn: root.batteryPluggedIn
    }
}
