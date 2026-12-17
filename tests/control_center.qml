import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io
import "../shell/core"
import "../shell/ui"

ShellRoot {
    function find(item: Item, name: string): Item {
        if (item.objectName === name) return item;
        for (const child of item.children) {
            const match = find(child, name);
            if (match) return match;
        }
        return null;
    }
    function findSoundSlider(item: Item): Item {
        if (item.objectName === "controlLevelSlider" && item.from === 0) return item;
        for (const child of item.children) {
            const match = findSoundSlider(child);
            if (match) return match;
        }
        return null;
    }
    Window {
        width: 460
        height: Tokens.controlPageHeight + Tokens.islandPageFooter + Tokens.islandTopGap * 2
        visible: true
        color: "transparent"
        Item {
            id: stage
            anchors.fill: parent
            DynamicIsland {
                id: island
                anchors.horizontalCenter: parent.horizontalCenter
                y: Tokens.islandTopGap
                controlCenter: Daemon.islandState === "control-center"
                controlSnapshot: Daemon.control
                notificationSnapshot: Daemon.notification
                timeText: "10:42"
                batteryText: "80%"
                batteryDetail: "On battery"
                batteryHealth: 89
                batteryCycles: 215
                batteryEstimate: "4h 20m"
                batteryAvailable: true
                batteryPercent: 80
                onControlSettingRequested: (key, value) => Daemon.call("control", "set", [key, value])
                onControlRadioRequested: args => Daemon.call("control", "radio", args)
                onNotificationDismissRequested: id => Daemon.call("control", "dismiss", [id])
            }
        }
    }
    IpcHandler {
        target: "probe"
        function openHistory(): void { find(island, "controlNotificationHistoryButton").click(); }
        function historyActionReady(id: string, key: string): bool {
            return find(island, "notificationHistoryAction-" + id + "-" + key)?.enabled ?? false;
        }
        function invokeHistoryAction(id: string, key: string): void {
            find(island, "notificationHistoryAction-" + id + "-" + key).click();
        }
        function historyActionFits(id: string, key: string): bool {
            const button = find(island, "notificationHistoryAction-" + id + "-" + key);
            const card = button?.parent.parent.parent;
            return card ? button.mapToItem(card, 0, button.height).y <= card.height : false;
        }
        function historyOpacity(): real { return find(island, "controlNotificationHistoryPane")?.opacity ?? 0; }
        function historyRows(): int { return find(island, "notificationHistoryList")?.count ?? -1; }
        function clearHistory(): void { find(island, "notificationHistoryClear").click(); }
        function confirmClearHistory(): void { find(island, "notificationHistoryConfirmClear").click(); }
        function closeHistory(): void { island.dismiss(); }
        function openRadio(kind: string): void {
            find(island, kind === "wifi" ? "controlNetworkTile" : "controlBluetoothTile").advancedRequested();
        }
        function radioConnect(id: string): void {
            find(island, "radioConnection-" + id).click();
        }
        function radioForget(id: string): void { find(island, "radioForget-" + id).click(); }
        function radioConfirmForget(): void { find(island, "radioForgetConfirm").click(); }
        function radioForgetPrompt(): bool { return find(island, "radioForgetConfirm")?.visible ?? false; }
        function radioBack(): void { island.dismiss(); }
        function radioOpacity(): real { return find(island, "controlRadioPane")?.opacity ?? 0; }
        function captureRadio(name: string): void {
            stage.grabToImage(result => result.saveToFile(Quickshell.env("SONNET_CAPTURE_FILE") + "." + name + ".png"));
        }
        function closeRadio(): void { find(island, "controlCenter").closeRadio(); }
        function captureBattery(name: string): void {
            stage.grabToImage(result => result.saveToFile(Quickshell.env("SONNET_CAPTURE_FILE") + "." + name + ".png"));
        }
        function openBattery(): void { find(island, "controlBatteryButton").click(); }
        function closeBattery(): void { island.dismiss(); }
        function selectPowerSaver(): void { find(island, "batteryProfile-power-saver").click(); }
        function batteryPane(): string {
            const detail = find(island, "controlBatteryPowerTransition");
            const menu = find(detail, "batteryPowerMenuButton");
            const viewport = menu?.parent.parent.parent;
            const menuFits = menu && viewport
                && menu.mapToItem(viewport, 0, menu.height).y <= viewport.height;
            return JSON.stringify({ loaded: detail.active, opacity: detail.opacity,
                menuFits: menuFits ?? false,
                base: find(island, "controlMainPage").opacity,
                reading: find(detail, "batteryPowerReading") !== null,
                saver: find(detail, "batteryProfile-power-saver")?.Accessible.checked ?? false,
                performance: find(detail, "batteryProfile-performance") !== null });
        }
        function openMixer(): void { find(island, "controlSoundLevel").advancedRequested(); }
        function closeMixer(): void { island.dismiss(); }
        function mixerMotion(): string {
            const control = find(island, "controlCenter");
            const base = find(control, "controlMainPage");
            const mixer = find(control, "controlMixerTransition");
            const stream = find(mixer, "mixerStream");
            return JSON.stringify({ base: base.opacity, mixer: mixer.opacity, x: mixer.mapToItem(control, 0, 0).x,
                stream: stream?.opacity ?? null, active: mixer.active });
        }
        function mixerHeadphones(mixer: Item): Item {
            return find(mixer, "mixerOutput")?.parent.children.find(item =>
                item.objectName === "mixerOutput" && item.port === "headphone") ?? null;
        }
        function mixerState(): string {
            const mixer = find(island, "controlAudioMixer");
            if (!mixer) return "null";
            const stream = find(mixer, "mixerStream");
            const headphones = mixerHeadphones(mixer);
            return JSON.stringify([stream?.level, stream?.muted, headphones?.current]);
        }
        function setAppVolume(level: int): void {
            const stream = find(island, "mixerStream");
            const slider = find(stream, "controlLevelSlider");
            slider.value = level;
            slider.moved();
        }
        function muteApp(): void {
            const stream = find(island, "mixerStream");
            const slider = find(stream, "controlLevelSlider");
            slider.background.children.find(item => item.Accessible.name === "Mute Fixture Music").click();
        }
        function selectHeadphones(): void { mixerHeadphones(find(island, "controlAudioMixer")).click(); }
        function captureMixer(): void {
            stage.grabToImage(result => result.saveToFile(Quickshell.env("SONNET_CAPTURE_FILE") + ".mixer.png"));
        }
        function passwordPrompt(): bool { return find(island, "controlWifiPassword")?.visible ?? false; }
        function tiles(): string {
            const network = find(island, "controlNetworkTile");
            const gameMode = find(island, "controlGameModeTile");
            const body = find(island, "controlNotificationBody");
            const battery = find(island, "batteryIcon");
            return JSON.stringify({ network_label: network?.label, network_asset: network?.asset,
                gamemode_label: gameMode?.label, gamemode_asset: gameMode?.asset,
                body: body?.text, battery: battery?.asset });
        }
        function batteryVariant(percent: int, available: bool, charging: bool, pluggedIn: bool): string {
            const prior = [island.batteryPercent, island.batteryAvailable, island.charging, island.batteryPluggedIn];
            island.batteryPercent = percent;
            island.batteryAvailable = available;
            island.charging = charging;
            island.batteryPluggedIn = pluggedIn;
            const asset = find(island, "batteryIcon").asset;
            island.batteryPercent = prior[0];
            island.batteryAvailable = prior[1];
            island.charging = prior[2];
            island.batteryPluggedIn = prior[3];
            return asset;
        }
        function state(): string {
            const notifications = find(island, "controlNotifications");
            const list = find(island, "controlNotificationList");
            const cards = list?.contentItem.children.filter(item => item.objectName === "controlNotificationCard") ?? [];
            return JSON.stringify({
                width: island.width, height: island.height, controlHeight: island.controlTargetHeight, mode: island.mode,
                gap: notifications?.parent.spacing, notificationHeight: notifications?.height,
                notificationRows: cards.length,
                notificationRowsFit: cards.every(item => item.y + item.height <= list.height),
                notification: island.notificationSnapshot,
                loaded: island.controlLoaded, moving: island.transitioning,
                busy: Daemon.control.busy, wifi: Daemon.control.wifi,
                focus: Daemon.control.focus, volume: Daemon.control.volume
            });
        }
        function notificationMotion(): string {
            const list = find(island, "controlNotificationList");
            return JSON.stringify({
                empty: find(island, "controlNotificationsEmpty").opacity,
                cards: list.contentItem.children.filter(item => item.objectName === "controlNotificationCard")
                    .map(item => ({ id: item.notificationId, index: item.index, y: item.y,
                        opacity: item.opacity, scale: item.scale, summary: item.summary, enabled: item.enabled }))
            });
        }
        function dismissNotification(id: real): void {
            const list = find(island, "controlNotificationList");
            const card = list.contentItem.children.find(item => item.objectName === "controlNotificationCard"
                && item.notificationId === id && item.index >= 0);
            find(card, "controlNotificationDismiss").click();
        }
        function capture(): void {
            stage.grabToImage(result => result.saveToFile(Quickshell.env("SONNET_CAPTURE_FILE")));
        }
        function captureNotification(): void {
            island.grabToImage(result => result.saveToFile(Quickshell.env("SONNET_CAPTURE_FILE") + ".notification.png"));
        }
        function captureBusy(): void {
            stage.grabToImage(result => result.saveToFile(Quickshell.env("SONNET_CAPTURE_FILE") + ".busy.png"));
        }
        function reduce(): void { island.reducedMotion = true; }
        function pressSound(): void { findSoundSlider(island).pressed = true; }
        function releaseSound(level: int): void {
            const slider = findSoundSlider(island);
            slider.value = level;
            slider.moved();
            slider.pressed = false;
        }
        function soundValue(): int { return findSoundSlider(island).value; }
        function clickVolumeIcon(): void {
            const slider = findSoundSlider(island);
            for (const item of slider.background.children) {
                if (item.Accessible.name === "Mute sound") {
                    item.click();
                    return;
                }
            }
            throw new Error("volume icon has no mute action");
        }
    }
}
