import QtQuick
import "../../core"

Item {
    id: root
    required property int seconds
    readonly property int hours: Math.floor(seconds / 3600)
    readonly property string digits: (hours ? hours + ":" : "")
        + String(Math.floor(seconds / 60) % 60).padStart(2, "0")
        + ":" + String(seconds % 60).padStart(2, "0")
    implicitWidth: cells.width
    implicitHeight: Tokens.fontClock + Tokens.spacing

    Row {
        id: cells
        anchors.centerIn: parent
        Repeater {
            // Assign positions from the right so adding an hour keeps the existing cells.
            model: root.digits.length
            delegate: Item {
                id: cell
                required property int index
                readonly property string next: root.digits.charAt(root.digits.length - index - 1)
                property string current: next
                property string previous: ""
                property real roll: 1
                width: next === ":" ? Math.ceil(Tokens.fontClock * 0.35) : Math.ceil(Tokens.fontClock * 0.65)
                height: root.implicitHeight
                clip: true

                onNextChanged: {
                    if (next === current)
                        return;
                    digitRoll.stop();
                    previous = current;
                    current = next;
                    if (previous && !Motion.reducedMotion) {
                        roll = 0;
                        digitRoll.start();
                    } else {
                        roll = 1;
                    }
                }

                component Digit: Text {
                    width: cell.width
                    height: cell.height
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    color: Theme.fg
                    font.family: Tokens.fontFamily
                    font.pixelSize: Tokens.fontClock
                    font.weight: Font.DemiBold
                    font.features: ({ tnum: 1 })
                }

                Digit {
                    text: cell.previous
                    visible: cell.roll < 1
                    opacity: 1 - cell.roll
                    transform: Translate { y: -cell.height * cell.roll }
                }
                Digit {
                    text: cell.current
                    opacity: cell.roll
                    transform: Translate { y: cell.height * (1 - cell.roll) }
                }
                NumberAnimation {
                    id: digitRoll
                    target: cell
                    property: "roll"
                    to: 1
                    duration: Math.round(Motion.recorderDigit / Motion.timeScale)
                    easing.type: Easing.OutCubic
                }
            }
        }
        layoutDirection: Qt.RightToLeft
    }
}
