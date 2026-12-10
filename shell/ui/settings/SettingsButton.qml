import QtQuick
import QtQuick.Controls.Basic as Controls
import "../../core"
import ".."

Controls.Button {
    id: root
    property bool selected: false
    property bool sharedSelection: false
    property bool iconOnly: false
    property string iconAsset: ""
    property string marker: ""
    property int alignment: Text.AlignHCenter
    Accessible.name: text
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    leftPadding: Tokens.grid * 2
    rightPadding: leftPadding
    topPadding: Tokens.grid
    bottomPadding: topPadding
    implicitHeight: Math.max(Tokens.settingsControlHeight, implicitContentHeight + topPadding + bottomPadding)
    implicitWidth: Math.max(implicitHeight, implicitContentWidth + leftPadding + rightPadding)
    ShellTooltip {
        parent: root
        text: root.text
        visible: root.enabled && root.hovered && !root.down && (root.iconOnly || root.marker.length > 0)
    }
    background: Rectangle {
        radius: Tokens.radiusMedium
        color: root.down ? Theme.surfaceHighest
            : root.sharedSelection && root.selected ? "transparent"
            : root.selected || root.hovered ? Theme.surfaceHighest
            : root.sharedSelection || root.iconAsset.length ? "transparent" : Theme.surfaceRaised
        Behavior on color {
            ColorAnimation { duration: Motion.settingsFeedback }
        }
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: "transparent"
            border.width: Tokens.hairline
            border.color: Theme.accent
            opacity: root.visualFocus ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Motion.settingsFeedback } }
        }
    }
    contentItem: Item {
        implicitWidth: (label.visible ? label.implicitWidth : 0) + (badge.visible ? badge.width : 0)
            + (badge.visible && label.visible ? Tokens.grid * 2 : 0)
        implicitHeight: Math.max(label.implicitHeight, badge.visible ? badge.height : 0)
        opacity: root.enabled ? 1 : 0.45
        scale: root.down && !Motion.reducedMotion ? Motion.settingsPressScale : 1
        Behavior on scale {
            enabled: !Motion.reducedMotion
            SpringAnimation {
                spring: Motion.launcherIconSpring
                damping: Motion.launcherIconDamping
                epsilon: Motion.launcherIconEpsilon
            }
        }
        Behavior on opacity {
            NumberAnimation { duration: Motion.settingsFeedback }
        }
        Rectangle {
            id: badge
            visible: root.iconAsset.length > 0
            width: Tokens.settingsIconBadge
            height: width
            anchors.verticalCenter: parent.verticalCenter
            x: root.iconOnly ? (parent.width - width) / 2 : 0
            radius: width / 2
            color: root.selected ? Theme.accent : Qt.tint(Theme.surfaceRaised,
                Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.13))
            scale: !Motion.reducedMotion && !root.down && (root.hovered || root.selected) ? Motion.settingsHoverScale : 1
            Behavior on scale {
                enabled: !Motion.reducedMotion
                SpringAnimation {
                    spring: Motion.launcherIconSpring
                    damping: Motion.launcherIconDamping
                    epsilon: Motion.launcherIconEpsilon
                }
            }
            Behavior on color {
                ColorAnimation { duration: Motion.settingsFeedback }
            }
            Loader {
                anchors.centerIn: parent
                active: root.iconAsset.length > 0
                sourceComponent: AssetIcon {
                    asset: root.iconAsset
                    tint: root.selected ? Theme.bg : Theme.accent
                }
            }
        }
        Text {
            id: label
            visible: !root.iconOnly
            anchors.verticalCenter: parent.verticalCenter
            x: badge.visible ? badge.width + Tokens.grid * 2 : 0
            width: parent.width - x
            horizontalAlignment: root.alignment
            text: root.marker || root.text
            textFormat: Text.PlainText
            color: Theme.fg
            elide: Text.ElideRight
            font.family: Tokens.fontFamily
            font.pixelSize: root.marker ? Tokens.settingsTitleFont : Tokens.settingsLabelFont
            font.weight: root.selected ? Font.DemiBold : Font.Medium
            transform: Translate {
                x: root.sharedSelection && (root.hovered || root.selected) && !Motion.reducedMotion
                    ? Motion.settingsRailNudge : 0
                Behavior on x {
                    NumberAnimation { duration: Motion.settingsFeedback; easing.type: Motion.settingsEaseOut }
                }
            }
            Accessible.ignored: true
        }
    }
}
