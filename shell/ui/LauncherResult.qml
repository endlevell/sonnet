import QtQuick
import "../core"

Item {
    id: root
    objectName: "launcherResult"
    required property string appId
    required property string appName
    required property string appDetail
    required property string appIconSource
    required property int index
    property bool selected: false
    property bool activating: false
    property bool holdEntrance: false
    property bool reducedMotion: Motion.reducedMotion
    property bool waitingToEnter: false
    readonly property bool entering: entrance.running || waitingToEnter
    signal launchRequested(string appId)

    height: Tokens.launcherRowHeight
    Accessible.role: Accessible.Button
    Accessible.selectable: true
    Accessible.selected: selected
    Accessible.ignored: index < 0
    Accessible.name: appName
    Accessible.description: appDetail
    Accessible.onPressAction: { if (enabled) launchRequested(appId); }

    Component.onCompleted: {
        if (reducedMotion) return;
        surface.opacity = 0;
        entranceOffset.y = Motion.launcherRowOffset;
        stagger.duration = Math.max(0, index) * Motion.launcherRowStagger;
        if (holdEntrance) waitingToEnter = true;
        else entrance.start();
    }
    onHoldEntranceChanged: {
        if (holdEntrance || !waitingToEnter || index < 0) return;
        waitingToEnter = false;
        entrance.start();
    }
    onIndexChanged: {
        if (index >= 0) return;
        waitingToEnter = false;
        entrance.stop();
    }
    onReducedMotionChanged: {
        if (!reducedMotion || !entering) return;
        waitingToEnter = false;
        entrance.stop();
        surface.opacity = 1;
        entranceOffset.y = 0;
    }

    Rectangle {
        id: surface
        objectName: "launcherResultSurface"
        anchors.fill: parent
        radius: Tokens.launcherRowRadius
        color: !root.selected && pointer.containsMouse ? Theme.surface : "transparent"
        transform: Translate { id: entranceOffset }
        scale: !root.reducedMotion && (root.activating || pointer.pressed) ? Motion.launcherPressedScale : 1
        Behavior on scale {
            enabled: !root.reducedMotion
            NumberAnimation { duration: Motion.launcherPressDuration; easing.type: Motion.incomingEasing }
        }
        Rectangle {
            id: iconTile
            objectName: "launcherIconTile"
            x: Tokens.launcherRowInset
            anchors.verticalCenter: parent.verticalCenter
            width: Tokens.launcherAppIcon
            height: width
            radius: Tokens.radiusSmall
            color: root.selected ? Theme.surfaceHighest : Theme.surface
            scale: !root.reducedMotion && root.selected ? Motion.launcherSelectedScale : 1
            Behavior on scale {
                enabled: !root.reducedMotion
                SpringAnimation {
                    spring: Motion.launcherIconSpring
                    damping: Motion.launcherIconDamping
                    mass: Motion.mass
                    epsilon: Motion.launcherIconEpsilon
                }
            }
            AppIcon {
                anchors.centerIn: parent
                width: Tokens.iconSize
                height: width
                icon: root.appIconSource
            }
        }
        Column {
            anchors.left: iconTile.right
            anchors.leftMargin: Tokens.launcherRowInset
            anchors.right: parent.right
            anchors.rightMargin: Tokens.launcherInset
            anchors.verticalCenter: parent.verticalCenter
            Text {
                width: parent.width
                text: root.appName
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Theme.fg
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.launcherAppFont
                font.weight: Font.Medium
            }
            Text {
                width: parent.width
                visible: text.length > 0
                text: root.appDetail
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Theme.fgDim
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.fontCaption
            }
        }
    }
    MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.launchRequested(root.appId)
    }
    SequentialAnimation {
        id: entrance
        PauseAnimation { id: stagger }
        ParallelAnimation {
            NumberAnimation { target: surface; property: "opacity"; to: 1; duration: Motion.launcherRowEnterDuration; easing.type: Motion.incomingEasing }
            NumberAnimation { target: entranceOffset; property: "y"; to: 0; duration: Motion.launcherRowEnterDuration; easing.type: Motion.incomingEasing }
        }
    }
}
