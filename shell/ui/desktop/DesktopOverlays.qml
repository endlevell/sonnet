import QtQuick
import Quickshell
import Quickshell.Wayland
import "../../core"
import ".."

Scope {
    id: root
    required property ShellScreen screen
    required property bool blocked

    Loader {
        active: !!root.screen && !root.blocked && !!Daemon.notification
            && Settings.value("notification.banners", true)
            && Settings.value("notification.presentation", "island") === "standalone"
        sourceComponent: PanelWindow {
            screen: root.screen
            anchors { top: true; right: true }
            margins { top: Tokens.feedbackMargin; right: Tokens.feedbackMargin }
            implicitWidth: Tokens.notificationWidth
            implicitHeight: Tokens.notificationHeight
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "sonnet-notification"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            color: "transparent"
            mask: Region { item: notificationBody; radius: notificationBody.radius }
            IslandSurface {
                id: notificationBody
                anchors.fill: parent
                radius: Tokens.radiusLarge
                NotificationBanner {
                    anchors.fill: parent
                    title: Daemon.notification?.title ?? ""
                    message: Daemon.notification?.body ?? ""
                }
                TapHandler {
                    onTapped: if (Daemon.notification)
                        Daemon.call("notification", "dismiss", [Daemon.notification.id])
                }
            }
        }
    }

    Loader {
        active: !!root.screen && !root.blocked
        sourceComponent: FeedbackOsd { screen: root.screen }
    }
}
