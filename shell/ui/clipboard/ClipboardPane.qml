import QtQuick
import QtQuick.Templates as T
import "../../core"

FocusScope {
    id: root
    required property bool opened
    required property var entries
    required property var previews
    required property bool loading
    required property bool copying
    required property string error
    required property bool reducedMotion
    property int category: 0
    readonly property var currentEntry: entries[list.currentIndex] ?? null
    signal categoryRequested(string category)
    signal previewRequested(string id)
    signal previewReleased(string id)
    signal copyRequested(string id)
    signal dismissed()

    onOpenedChanged: { if (opened) forceActiveFocus(); }
    Component.onCompleted: { if (opened) forceActiveFocus(); }
    onEntriesChanged: list.currentIndex = entries.length ? 0 : -1

    function chooseCategory(index: int): void {
        if (index === category || copying) return;
        category = index;
        categoryRequested(["all", "text", "image"][index]);
    }

    function copy(): void {
        if (currentEntry && !copying) copyRequested(currentEntry.id);
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
            dismissed();
        } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
            chooseCategory((category + (event.key === Qt.Key_Left ? 2 : 1)) % 3);
        } else if (event.key === Qt.Key_Down) {
            if (!copying && list.currentIndex < entries.length - 1) list.incrementCurrentIndex();
        } else if (event.key === Qt.Key_Up) {
            if (!copying && list.currentIndex > 0) list.decrementCurrentIndex();
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (!event.isAutoRepeat) copy();
        } else {
            return;
        }
        event.accepted = true;
    }

    Rectangle {
        id: tabs
        anchors.top: parent.top
        anchors.topMargin: Tokens.clipboardInset
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 2 * Tokens.clipboardInset, Tokens.clipboardTabsWidth)
        height: Tokens.clipboardTabsHeight
        radius: height / 2
        color: Theme.surface

        Rectangle {
            x: Tokens.hairline * 2 + root.category * tabRow.width / categories.count
            y: Tokens.hairline * 2
            width: tabRow.width / categories.count
            height: tabRow.height
            radius: height / 2
            color: Theme.surfaceHighest
            Behavior on x {
                enabled: !root.reducedMotion
                SpringAnimation {
                    spring: Motion.clipboardTabSpring
                    damping: Motion.clipboardTabDamping
                    epsilon: Motion.carouselEpsilon
                }
            }
        }

        Row {
            id: tabRow
            anchors.fill: parent
            anchors.margins: Tokens.hairline * 2

            Repeater {
                id: categories
                model: ["All", "Text", "Images"]
                T.Button {
                    id: tab
                    required property string modelData
                    required property int index
                    width: tabRow.width / categories.count
                    height: tabRow.height
                    hoverEnabled: true
                    text: modelData
                    Accessible.checkable: true
                    Accessible.checked: root.category === index
                    onClicked: root.chooseCategory(index)
                    contentItem: Text {
                        text: tab.text
                        color: root.category === tab.index || tab.hovered || tab.activeFocus ? Theme.fg : Theme.fgDim
                        font.family: Tokens.fontFamily
                        font.pixelSize: Tokens.fontBody
                        font.weight: root.category === tab.index ? Font.DemiBold : Font.Medium
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }
        }
    }

    ListView {
        id: list
        objectName: "clipboardHistory"
        anchors.top: tabs.bottom
        anchors.topMargin: Tokens.clipboardGap
        anchors.left: parent.left
        anchors.leftMargin: Tokens.clipboardInset
        anchors.right: parent.right
        anchors.rightMargin: Tokens.clipboardInset
        anchors.bottom: root.error && root.entries.length ? errorLine.top : parent.bottom
        anchors.bottomMargin: Tokens.clipboardInset
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        reuseItems: true
        cacheBuffer: 0
        model: root.entries
        spacing: Tokens.clipboardRowGap
        snapMode: root.reducedMotion ? ListView.NoSnap : ListView.SnapToItem
        highlightMoveDuration: root.reducedMotion ? 0 : Motion.clipboardScrollDuration
        highlightResizeDuration: highlightMoveDuration
        highlightMoveVelocity: -1
        T.ScrollBar.vertical: T.ScrollBar {
            id: historyScroll
            width: Tokens.hairline * 2
            policy: T.ScrollBar.AsNeeded
            interactive: false
            contentItem: Rectangle {
                radius: width / 2
                color: Theme.fgFaint
                opacity: historyScroll.active ? 1 : 0
                Behavior on opacity {
                    enabled: !root.reducedMotion
                    NumberAnimation { duration: Motion.clipboardFeedbackDuration }
                }
            }
        }
        highlight: Rectangle {
            color: Theme.surfaceHighest
            radius: Tokens.radiusMedium
        }

        delegate: T.Button {
            id: row
            required property var modelData
            required property int index
            readonly property bool selected: ListView.isCurrentItem
            readonly property bool image: modelData.kind === "image"
            property bool pooled: false
            property string leasedId: ""
            readonly property string wantedId: root.opened && image && !pooled ? modelData.id : ""
            readonly property var preview: root.previews[leasedId]

            width: list.width
            height: image ? Tokens.clipboardImageRowHeight : Tokens.clipboardRowHeight
            hoverEnabled: true
            enabled: !root.copying
            text: image ? "Image, " + modelData.detail : modelData.label
            Accessible.selected: selected
            onClicked: {
                list.currentIndex = index;
                root.copyRequested(modelData.id);
            }

            function syncPreview(): void {
                if (wantedId === leasedId) return;
                if (leasedId) root.previewReleased(leasedId);
                leasedId = wantedId;
                if (leasedId) previewDelay.restart();
                else previewDelay.stop();
            }

            onWantedIdChanged: syncPreview()
            Component.onCompleted: syncPreview()
            Component.onDestruction: { if (leasedId) root.previewReleased(leasedId); }
            ListView.onPooled: pooled = true
            ListView.onReused: pooled = false

            Timer {
                id: previewDelay
                interval: Motion.clipboardPreviewDelay
                onTriggered: root.previewRequested(row.leasedId)
            }

            background: Rectangle {
                radius: Tokens.radiusMedium
                color: row.hovered || row.activeFocus ? Theme.surfaceRaised : Theme.surface
                opacity: row.selected ? 0 : 1
                Behavior on color {
                    enabled: !root.reducedMotion
                    ColorAnimation { duration: Motion.clipboardFeedbackDuration }
                }
            }

            contentItem: Item {
                Rectangle {
                    id: kindBadge
                    x: Tokens.clipboardRowPadding
                    y: row.image ? Tokens.clipboardRowPadding : (parent.height - height) / 2
                    width: Math.max(Tokens.clipboardBadgeWidth, kindLabel.implicitWidth + Tokens.clipboardGap)
                    height: Tokens.clipboardBadgeHeight
                    radius: height / 2
                    color: row.selected
                        ? Qt.tint(Theme.surface, Qt.alpha(Theme.accent, Tokens.clipboardBadgeTint))
                        : Theme.surfaceHighest
                    Behavior on color {
                        enabled: !root.reducedMotion
                        ColorAnimation { duration: Motion.clipboardFeedbackDuration }
                    }

                    Text {
                        id: kindLabel
                        anchors.centerIn: parent
                        text: row.image ? row.modelData.label.toUpperCase() : "Aa"
                        color: Theme.fg
                        font.family: Tokens.fontFamily
                        font.pixelSize: row.image ? Tokens.fontSmall : Tokens.fontBody
                        font.weight: Font.DemiBold
                    }
                }

                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: Tokens.clipboardRowPadding
                    anchors.verticalCenter: kindBadge.verticalCenter
                    visible: row.image
                    text: row.image ? row.modelData.detail.replace("x", " × ") : ""
                    color: Theme.fgDim
                    font.family: Tokens.fontFamily
                    font.pixelSize: Tokens.fontCaption
                    font.features: { "tnum": 1 }
                }

                Loader {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: kindBadge.bottom
                    anchors.bottom: parent.bottom
                    anchors.margins: Tokens.clipboardRowPadding
                    active: row.image && !row.pooled
                    sourceComponent: Item {
                        Image {
                            id: picture
                            anchors.fill: parent
                            source: row.preview?.source ?? ""
                            sourceSize: Qt.size(Tokens.clipboardPreviewPixels, Tokens.clipboardPreviewPixels)
                            asynchronous: true
                            cache: false
                            fillMode: Image.PreserveAspectFit
                            opacity: status === Image.Ready ? 1 : 0
                            Behavior on opacity {
                                enabled: !root.reducedMotion
                                NumberAnimation { duration: Motion.clipboardFeedbackDuration }
                            }
                        }
                        Text {
                            anchors.centerIn: parent
                            visible: picture.status !== Image.Ready
                            text: (row.preview?.request === 0 && !row.preview.source) || picture.status === Image.Error
                                ? "Preview unavailable" : "Loading image…"
                            color: Theme.fgDim
                            font.family: Tokens.fontFamily
                            font.pixelSize: Tokens.fontBody
                        }
                    }
                }

                Text {
                    anchors.left: kindBadge.right
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: Tokens.clipboardGap
                    anchors.rightMargin: Tokens.clipboardRowPadding
                    visible: !row.image
                    text: row.modelData.label
                    color: Theme.fg
                    font.family: Tokens.fontFamily
                    font.pixelSize: Tokens.fontBody
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }
    }

    Text {
        anchors.fill: list
        visible: !root.entries.length
        text: root.loading ? "Loading history…"
            : root.error ? root.error
            : root.category === 2 ? "Copied images will appear here"
            : root.category === 1 ? "Copied text will appear here" : "Clipboard history is empty"
        color: Theme.fgDim
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.fontClock
        wrapMode: Text.Wrap
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }

    Text {
        id: errorLine
        anchors.left: list.left
        anchors.right: list.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Tokens.clipboardInset
        visible: root.error !== "" && root.entries.length > 0
        text: root.error
        color: Theme.fg
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.fontCaption
        elide: Text.ElideRight
    }
}
