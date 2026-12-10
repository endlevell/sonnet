import QtQuick
import QtQml.Models
import Quickshell.Widgets
import "../core"

FocusScope {
    id: root
    objectName: "wallpaperPicker"
    property var snapshot: ({session:0,position:0,selected:null,total:0,name:"",directory:"~/Pictures/Wallpaper",items:[],applying:false,error:null})
    property bool reducedMotion: Motion.reducedMotion
    property bool ready: false
    property var sessionSeen: null
    property bool motionEnabled: false
    property real travel: 0
    property real dragBase: 0
    property real dragDisplacement: 0
    property real wheelProgress: 0
    readonly property real stride: Tokens.wallpaperPreviewWidth - Tokens.launcherInset
    readonly property real sideStride: Tokens.wallpaperPreviewWidth * Tokens.wallpaperSideScale + Tokens.wallpaperPreviewGap
    readonly property real dragFraction: drag.active ? Math.max(-1, Math.min(1, dragDisplacement / stride)) : 0
    readonly property bool canNavigate: !drag.active && snapshot.total > 1
    readonly property bool canSelect: canNavigate && Math.abs(snapshot.position - travel) < Tokens.wallpaperInputLag
    readonly property bool canApply: !drag.active && snapshot.total > 0 && Math.abs(snapshot.position - travel) < Tokens.wallpaperInputLag
    readonly property bool statusVisible: !!snapshot.error
    readonly property string announcement: snapshot.error || snapshot.name
    signal moveRequested(int direction)
    signal selectRequested(int offset)
    signal applyRequested()
    signal closeRequested()
    signal previewRequested(string source)
    property point lastPointerPosition: Qt.point(-1, -1)
    focus: true
    Accessible.role: Accessible.Pane
    Accessible.name: "Wallpaper picker"
    onAnnouncementChanged: { if (ready && enabled && announcement) Accessible.announce(announcement, Accessible.Polite); }
    function synchronize(): void {
        const fresh = sessionSeen !== snapshot.session;
        const replaced = fresh || snapshot.query !== querySeen;
        motionEnabled = !replaced && !reducedMotion
            && Math.abs(snapshot.position - travel) <= 2 + Tokens.wallpaperInputLag;
        travel = snapshot.position;
        if (replaced) thumbnails.clear();
        synchronizeThumbnails();
        sessionSeen = snapshot.session;
        querySeen = snapshot.query;
        if (enabled && fresh) forceActiveFocus();
    }
    function synchronizeThumbnails(): void {
        const position = snapshot.position;
        const items = snapshot.items;
        // A slot can repeat the same image in a small catalog. Keep each overlapping
        // slot and its loaded thumbnail while the carousel spring moves it.
        for (let i = thumbnails.count - 1; i >= 0; --i) {
            const slot = thumbnails.get(i).slot;
            if (!items.some(item => position + item.offset === slot)) thumbnails.remove(i);
        }
        for (let i = 0; i < items.length; ++i) {
            const item = items[i];
            const slot = position + item.offset;
            if (i === thumbnails.count || thumbnails.get(i).slot !== slot)
                thumbnails.insert(i, {slot, imageUrl: item.url, label: item.name});
        }
    }
    function navigate(direction: int): void {
        if (canNavigate) moveRequested(direction);
    }
    function activate(): void { if (canApply) applyRequested(); }
    function selectCard(offset: int): void {
        if (offset === 0) activate();
        else if (canSelect) selectRequested(offset);
    }
    onSnapshotChanged: { if (ready) synchronize(); }
    property var querySeen: null
    onEnabledChanged: { if (enabled && ready) forceActiveFocus(); }
    Behavior on travel {
        enabled: root.motionEnabled && !root.reducedMotion
        SpringAnimation { spring: Motion.carouselSpring; damping: Motion.carouselDamping; mass: Motion.carouselMass; epsilon: Motion.carouselEpsilon }
    }
    Keys.onLeftPressed: event => { navigate(-1); event.accepted = true; }
    Keys.onRightPressed: event => { navigate(1); event.accepted = true; }
    Keys.onReturnPressed: event => { if (!event.isAutoRepeat) activate(); event.accepted = true; }
    Keys.onEnterPressed: event => { if (!event.isAutoRepeat) activate(); event.accepted = true; }
    Keys.onEscapePressed: event => { closeRequested(); event.accepted = true; }

    ListModel { id: thumbnails }

    Item {
        id: carousel
        objectName: "wallpaperCarousel"
        width: parent.width
        height: Tokens.wallpaperCarouselHeight
        visible: root.snapshot.total > 0
        clip: true
        Repeater {
            model: thumbnails
            delegate: ClippingRectangle {
                id: card
                required property real slot
                required property string imageUrl
                required property string label
                readonly property int offset: slot - root.snapshot.position
                readonly property real distance: slot - root.travel + root.dragFraction
                readonly property real near: Math.min(1, Math.abs(distance))
                readonly property real far: Math.max(0, Math.abs(distance) - 1)
                objectName: "wallpaperPreview"
                enabled: offset === 0 ? root.canApply : root.canSelect
                width: Tokens.wallpaperPreviewWidth
                height: Tokens.wallpaperPreviewHeight
                x: (carousel.width - width) / 2 + Math.sign(distance) * (near * root.stride + far * root.sideStride)
                y: (carousel.height - height) / 2
                scale: Math.max(Tokens.wallpaperFarScale, 1 - (1 - Tokens.wallpaperSideScale) * near
                    - (Tokens.wallpaperSideScale - Tokens.wallpaperFarScale) * far)
                opacity: Math.max(0, 1 - Tokens.wallpaperSideFade * Math.abs(distance))
                z: 3 - Math.abs(distance)
                radius: Tokens.radiusMedium
                color: Theme.surfaceRaised
                Accessible.role: Accessible.Button
                Accessible.name: label
                Accessible.description: offset === 0 ? "Apply selected wallpaper" : "Browse wallpaper"
                Accessible.ignored: Math.abs(distance) > 2.5
                Accessible.selectable: true
                Accessible.selected: offset === 0
                Accessible.onPressAction: root.selectCard(offset)
                Image {
                    id: preview
                    objectName: "wallpaperImage"
                    anchors.fill: parent
                    source: card.imageUrl
                    asynchronous: true
                    sourceSize: Qt.size(Tokens.wallpaperPreviewWidth, Tokens.wallpaperPreviewHeight)
                    fillMode: Image.PreserveAspectCrop
                }
                Text {
                    anchors.centerIn: parent
                    visible: preview.status === Image.Error
                    text: "Preview unavailable"
                    color: Theme.fgDim
                    font.family: Tokens.fontFamily
                    font.pixelSize: Tokens.fontCaption
                }
                HoverHandler {
                    enabled: card.enabled && preview.status === Image.Ready
                    function previewIfMoved(): void {
                        if (!hovered) return;
                        const position = point.scenePosition;
                        // A card can move underneath a stationary pointer during navigation.
                        if (position.x === root.lastPointerPosition.x && position.y === root.lastPointerPosition.y) return;
                        root.lastPointerPosition = position;
                        root.previewRequested(card.imageUrl);
                    }
                    onHoveredChanged: previewIfMoved()
                    onPointChanged: previewIfMoved()
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.selectCard(card.offset)
                }
            }
        }
        DragHandler {
            id: drag
            target: null
            enabled: root.snapshot.total > 1
            yAxis.enabled: false
            // Some Qt versions clear the reported translation before deactivation.
            onActiveTranslationChanged: { if (active) root.dragDisplacement = activeTranslation.x; }
            onActiveChanged: {
                if (active) {
                    root.dragDisplacement = 0;
                    const current = root.travel;
                    root.motionEnabled = false;
                    root.travel = current;
                    root.dragBase = current;
                } else {
                    const displacement = root.dragDisplacement;
                    const fraction = Math.max(-1, Math.min(1, displacement / root.stride));
                    root.motionEnabled = false;
                    root.travel = root.dragBase - fraction;
                    root.motionEnabled = !root.reducedMotion;
                    if (Math.abs(displacement) > Tokens.wallpaperDragThreshold)
                        root.moveRequested(displacement > 0 ? -1 : 1);
                    else root.travel = root.snapshot.position;
                }
            }
        }
        WheelHandler {
            target: null
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                const angle = event.angleDelta.x || event.angleDelta.y;
                const pixels = event.pixelDelta.x || event.pixelDelta.y;
                root.wheelProgress += angle ? angle / Tokens.wallpaperWheelAngle : pixels / Tokens.wallpaperWheelPixels;
                if (Math.abs(root.wheelProgress) >= 1) {
                    root.navigate(root.wheelProgress < 0 ? 1 : -1);
                    root.wheelProgress %= 1;
                }
                event.accepted = true;
            }
        }
    }
    Text {
        x: Tokens.launcherInset
        width: parent.width - x * 2
        height: root.height - y - (root.statusVisible ? Tokens.wallpaperStatusHeight : 0) - Tokens.launcherRowInset
        visible: root.snapshot.total === 0
        text: root.snapshot.query ? "No matching wallpapers" : "Add images to\n" + root.snapshot.directory
        textFormat: Text.PlainText
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        color: Theme.fgDim
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.fontBody
    }
    Text {
        objectName: "wallpaperStatus"
        x: Tokens.launcherInset
        y: root.height - Tokens.wallpaperStatusHeight
        width: parent.width - x * 2
        height: Tokens.wallpaperStatusHeight
        visible: root.statusVisible
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideMiddle
        text: root.snapshot.error || ""
        textFormat: Text.PlainText
        color: root.snapshot.error ? Theme.fg : Theme.fgDim
        font.family: Tokens.fontFamily
        font.pixelSize: Tokens.fontCaption
    }
    Component.onCompleted: { ready = true; synchronize(); }
}
