import QtQuick
import Quickshell
import Quickshell.Hyprland
import "../../core"

Item {
    id: root
    required property ShellScreen islandScreen
    required property bool ready
    required property bool blocked
    signal opening()
    signal islandFrameRequested()

    property string phase: "off"
    readonly property bool active: phase !== "off"
    readonly property bool character: ["appear", "look", "rise"].includes(phase)
    readonly property bool awaitingIslandFrame: phase === "handoff"
    readonly property bool intro: character || awaitingIslandFrame || phase === "reveal" || phase === "fade"
    readonly property bool modal: active && phase !== "wallpaper"
    readonly property bool cardVisible: phase === "setup" || phase === "closing"
        || (phase === "reveal" && progress >= welcomeThreshold)
        || (phase === "fade" && progress >= 0.55)
    readonly property bool hideIsland: character || (phase === "fade" && progress < 0.5)
    property string originName: ""
    readonly property ShellScreen targetScreen: islandScreen ?? Quickshell.screens[0] ?? null
    readonly property ShellScreen originScreen: Quickshell.screens.find(screen => screen.name === originName) ?? targetScreen
    readonly property ShellScreen cardScreen: targetScreen
    readonly property var frame: IslandGeometry.frame
    readonly property real distance: targetScreen && frame.width ? Math.hypot(
        Math.max(frame.x - targetScreen.x, targetScreen.x + targetScreen.width - frame.x),
        Math.max(frame.y - targetScreen.y, targetScreen.y + targetScreen.height - frame.y))
        + Motion.onboarding.feather + Motion.onboarding.ringGlow + Motion.onboarding.ringWidth : 1
    readonly property real centerDistance: targetScreen && frame.width
        ? Math.hypot(targetScreen.x + targetScreen.width * 0.5 - frame.x,
                     targetScreen.y + targetScreen.height * 0.5 - frame.y) - frame.height * 0.5 : 0
    readonly property real echoFraction: Math.min(0.5, Motion.onboarding.echoDelay / Motion.onboarding.reveal)
    readonly property real welcomeThreshold: {
        const x = Math.min(0.86, Math.max(0.35, centerDistance / distance));
        const linear = x < 0.5 ? Math.cbrt(x / 4) : 1 - Math.cbrt((1 - x) / 4);
        return linear * (1 - echoFraction);
    }

    property real progress: 0
    property real gazeX: 0
    property real gazeY: 0
    property real blink: 0
    property real smile: 0
    property real breath: 0
    property int step: 0
    property int direction: 1
    property int firstRequest: 0
    property bool checkedFirstRun: false
    property int wallpaperRequest: 0
    property int shortcutRequest: 0
    property bool pickerEntered: false
    property string wallpaperUrl: ""
    property string wallpaperError: ""
    property var shortcuts: []
    property bool shortcutsLoaded: false
    property bool shortcutsFailed: false

    function ms(value: real): int {
        return Math.round(value / Motion.timeScale);
    }

    function checkFirstRun(): void {
        if (ready && !blocked && !checkedFirstRun) {
            checkedFirstRun = true;
            firstRequest = Daemon.call("onboarding", "first-run", []);
        }
    }

    function start(): void {
        if (!ready || blocked || active || !targetScreen) return;
        opening();
        Daemon.call("island", "set", ["collapsed"]);
        originName = Hyprland.focusedMonitor?.name ?? targetScreen.name;
        step = 0;
        direction = 1;
        gazeX = 0;
        gazeY = 0;
        blink = 0;
        smile = 0;
        progress = 0;
        if (Motion.reducedMotion) fadeToWelcome();
        else {
            phase = "appear";
            watchdog.restart();
            stage.restart();
        }
    }

    function fadeToWelcome(): void {
        stage.stop();
        look.stop();
        progress = 0;
        phase = "fade";
        watchdog.restart();
        stage.restart();
    }

    function islandFramePresented(): void {
        if (!awaitingIslandFrame) return;
        progress = 0;
        phase = "reveal";
        stage.restart();
    }

    function welcome(): void {
        stage.stop();
        look.stop();
        watchdog.stop();
        phase = "setup";
    }

    function finish(): void {
        firstRequest = 0;
        if (!active || phase === "closing") return;
        Daemon.call("onboarding", "complete", []);
        if (!cardVisible) {
            interrupt();
            return;
        }
        look.stop();
        stage.stop();
        pickerTimeout.stop();
        watchdog.stop();
        progress = 0;
        phase = "closing";
        stage.restart();
    }

    function interrupt(): void {
        if (phase === "wallpaper" && Daemon.islandState === "wallpaper")
            Daemon.call("wallpaper", "toggle", []);
        stage.stop();
        look.stop();
        watchdog.stop();
        pickerTimeout.stop();
        firstRequest = 0;
        phase = "off";
    }

    function navigate(index: int): void {
        if (phase !== "setup" || index === step || index < 0 || index > 5) return;
        direction = index > step ? 1 : -1;
        step = index;
        if (step === 1) wallpaperRequest = Daemon.call("wallpaper", "current", []);
        if (step === 4) {
            shortcutsLoaded = false;
            shortcutsFailed = false;
            shortcutRequest = Daemon.call("settings", "keybinds", []);
        }
    }

    function chooseWallpaper(): void {
        if (phase !== "setup") return;
        wallpaperError = "";
        pickerEntered = Daemon.islandState === "wallpaper";
        phase = "wallpaper";
        if (!pickerEntered) Daemon.call("wallpaper", "toggle", []);
        pickerTimeout.restart();
    }

    function resumeSetup(): void {
        pickerTimeout.stop();
        wallpaperRequest = Daemon.call("wallpaper", "current", []);
        phase = "setup";
    }

    onReadyChanged: {
        if (ready) checkFirstRun();
        else {
            checkedFirstRun = false;
            interrupt();
        }
    }
    onBlockedChanged: {
        if (blocked) interrupt();
        else checkFirstRun();
    }
    onTargetScreenChanged: {
        if (!targetScreen) interrupt();
        else if (phase === "rise" || awaitingIslandFrame || phase === "reveal") welcome();
    }
    Component.onCompleted: checkFirstRun()

    Connections {
        target: Daemon
        function onEventReceived(name, data): void {
            if (name === "onboarding.requested") {
                if (data) root.start();
                else root.finish();
            }
        }
        function onResponseReceived(id, result, error): void {
            if (id === root.firstRequest) {
                root.firstRequest = 0;
                if (result === true && !Settings.value("onboarding.completed", false)) root.start();
            } else if (id === root.wallpaperRequest) {
                root.wallpaperRequest = 0;
                root.wallpaperUrl = result ?? "";
            } else if (id === root.shortcutRequest) {
                root.shortcutRequest = 0;
                root.shortcuts = (result?.rows ?? []).filter(row => !row.disabled
                    && ((row.actionDetail ?? "").includes("sonnet ipc ")
                        || /\bSonnet\b/.test(row.description ?? "")
                        || (row.custom && row.binding?.action !== "command" && row.binding?.action !== "disabled")));
                root.shortcutsFailed = !!error;
                root.shortcutsLoaded = true;
            }
        }
        function onWallpaperChanged(): void {
            if (root.phase === "setup" && root.step === 1 && !Daemon.wallpaper.applying) {
                root.wallpaperError = Daemon.wallpaper.error ?? "";
                root.wallpaperRequest = Daemon.call("wallpaper", "current", []);
            }
        }
        function onIslandStateChanged(): void {
            if (root.phase !== "wallpaper") return;
            if (Daemon.islandState === "wallpaper") {
                root.pickerEntered = true;
                pickerTimeout.stop();
            } else if (root.pickerEntered) {
                root.resumeSetup();
            }
        }
    }

    Timer {
        id: watchdog
        interval: root.ms(Motion.onboarding.appear + Motion.onboarding.glance * 4
            + Motion.onboarding.hold * 2 + Motion.onboarding.blink * 2 + Motion.onboarding.smile
            + Motion.onboarding.smileHold + Motion.onboarding.rise + Motion.onboarding.reveal) + 1800
        onTriggered: root.welcome()
    }
    Timer {
        running: root.awaitingIslandFrame
        interval: 250
        onTriggered: root.islandFramePresented()
    }
    Timer {
        id: pickerTimeout
        interval: 1500
        onTriggered: { if (root.phase === "wallpaper" && !root.pickerEntered) root.resumeSetup(); }
    }
    NumberAnimation {
        id: stage
        target: root
        property: "progress"
        from: 0
        to: 1
        easing.type: root.phase === "reveal" || root.phase === "rise" ? Easing.Linear : Easing.OutCubic
        duration: root.ms(root.phase === "appear" ? Motion.onboarding.appear
            : root.phase === "rise" ? Motion.onboarding.rise
            : root.phase === "reveal" ? Motion.onboarding.reveal
            : root.phase === "closing" ? Motion.onboarding.cardOut : Motion.onboarding.cardIn)
        onFinished: {
            if (root.phase === "appear") {
                root.phase = "look";
                look.restart();
            } else if (root.phase === "rise") {
                root.phase = "handoff";
                root.islandFrameRequested();
            } else if (root.phase === "reveal" || root.phase === "fade") {
                root.welcome();
            } else if (root.phase === "closing") {
                root.phase = "off";
            }
        }
    }
    SequentialAnimation {
        id: look
        NumberAnimation { target: root; property: "gazeX"; to: -1; duration: root.ms(Motion.onboarding.glance); easing.type: Easing.OutCubic }
        PauseAnimation { duration: root.ms(Motion.onboarding.hold) }
        ParallelAnimation {
            NumberAnimation { target: root; property: "gazeX"; to: 1; duration: root.ms(Motion.onboarding.glance); easing.type: Easing.InOutCubic }
            SequentialAnimation {
                PauseAnimation { duration: root.ms(Motion.onboarding.glance * 0.23) }
                NumberAnimation { target: root; property: "blink"; to: 1; duration: root.ms(Motion.onboarding.blink * 0.65); easing.type: Easing.InQuad }
                NumberAnimation { target: root; property: "blink"; to: 0; duration: root.ms(Motion.onboarding.blink * 1.35); easing.type: Easing.OutCubic }
            }
        }
        PauseAnimation { duration: root.ms(Motion.onboarding.hold) }
        ParallelAnimation {
            NumberAnimation { target: root; property: "gazeX"; to: 0.18; duration: root.ms(Motion.onboarding.glance); easing.type: Easing.OutCubic }
            NumberAnimation { target: root; property: "gazeY"; to: -1; duration: root.ms(Motion.onboarding.glance); easing.type: Easing.OutCubic }
        }
        ParallelAnimation {
            NumberAnimation { target: root; property: "gazeX"; to: 0; duration: root.ms(Motion.onboarding.glance); easing.type: Easing.OutCubic }
            NumberAnimation { target: root; property: "gazeY"; to: 0; duration: root.ms(Motion.onboarding.glance); easing.type: Easing.InOutSine }
            SequentialAnimation {
                PauseAnimation { duration: root.ms(Motion.onboarding.glance * 0.45) }
                NumberAnimation { target: root; property: "smile"; to: 1; duration: root.ms(Motion.onboarding.smile); easing.type: Easing.InOutSine }
            }
        }
        PauseAnimation { duration: root.ms(Motion.onboarding.smileHold) }
        onFinished: {
            if (root.frame.width > 0 && root.frame.screen === root.targetScreen?.name && root.frame.compact) {
                root.progress = 0;
                root.phase = "rise";
                stage.restart();
            } else root.fadeToWelcome();
        }
    }
    SequentialAnimation {
        running: root.phase === "appear" || root.phase === "look"
        loops: Animation.Infinite
        NumberAnimation { target: root; property: "breath"; to: 1; duration: root.ms(Motion.onboarding.breathe); easing.type: Easing.InOutSine }
        NumberAnimation { target: root; property: "breath"; to: -1; duration: root.ms(Motion.onboarding.breathe); easing.type: Easing.InOutSine }
    }
    Connections {
        target: Motion
        function onReducedMotionChanged(): void {
            if (Motion.reducedMotion && root.intro) root.fadeToWelcome();
        }
    }
    Variants {
        model: root.modal ? Quickshell.screens : []
        delegate: OnboardingOverlay {
            required property ShellScreen modelData
            screen: modelData
            session: root
        }
    }
}
