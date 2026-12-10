import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Layouts
import "../../core"

Rectangle {
    id: root
    objectName: "dashboardCalendar"
    required property date today
    required property bool reducedMotion
    property date selected: today
    property date monthDate: new Date(today.getFullYear(), today.getMonth(), 1)
    property int direction: 1
    readonly property var calendarLocale: Qt.locale()

    radius: Tokens.radiusLarge
    color: Theme.surface

    function monthStart(date: date): date {
        return new Date(date.getFullYear(), date.getMonth(), 1);
    }

    function showMonth(date: date): void {
        const next = monthStart(date);
        if (next.getTime() === monthDate.getTime()) return;
        direction = next > monthDate ? 1 : -1;
        monthDate = next;
        if (!reducedMotion) reveal.restart();
    }

    function moveMonth(delta: int): void {
        showMonth(new Date(monthDate.getFullYear(), monthDate.getMonth() + delta, 1));
    }

    function selectToday(): void {
        selected = today;
        showMonth(today);
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.dashboardInset
        spacing: Tokens.grid
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: Tokens.dashboardCalendarHeader
            spacing: Tokens.grid
            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.monthDate.toLocaleDateString(root.calendarLocale, "MMMM yyyy")
                color: Theme.fg
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.fontBody + Tokens.grid
                font.weight: Font.Bold
                elide: Text.ElideRight
            }
            DashboardButton {
                text: "‹"
                Accessible.name: "Previous month"
                quiet: true
                reducedMotion: root.reducedMotion
                onClicked: root.moveMonth(-1)
            }
            DashboardButton {
                text: "Today"
                quiet: true
                reducedMotion: root.reducedMotion
                onClicked: root.selectToday()
            }
            DashboardButton {
                text: "›"
                Accessible.name: "Next month"
                quiet: true
                reducedMotion: root.reducedMotion
                onClicked: root.moveMonth(1)
            }
        }
        Controls.DayOfWeekRow {
            Layout.fillWidth: true
            Layout.preferredHeight: Tokens.dashboardCalendarDays
            locale: root.calendarLocale
            spacing: Tokens.grid
            padding: 0
            delegate: Text {
                required property string shortName
                text: shortName
                color: Theme.fgDim
                font.family: Tokens.fontFamily
                font.pixelSize: Tokens.fontCaption
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
        }
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            Controls.MonthGrid {
                id: calendar
                anchors.fill: parent
                locale: root.calendarLocale
                month: root.monthDate.getMonth()
                year: root.monthDate.getFullYear()
                spacing: Tokens.grid
                opacity: root.reducedMotion ? 1 : reveal.progress
                transform: Translate { x: root.reducedMotion ? 0 : root.direction * (1 - reveal.progress) * Motion.dashboardMonthOffset }

                delegate: DashboardButton {
                    required property var model
                    opacity: model.month === calendar.month ? 1 : 0
                    enabled: model.month === calendar.month
                    reducedMotion: root.reducedMotion
                    quiet: true
                    selected: model.date.toDateString() === root.selected.toDateString()
                    text: String(model.day)
                    Accessible.name: model.date.toLocaleDateString(root.calendarLocale, "dddd d MMMM yyyy")
                    onClicked: root.selected = model.date
                }
            }
            NumberAnimation {
                id: reveal
                property real progress: 1
                target: reveal
                property: "progress"
                from: 0
                to: 1
                duration: Math.round(Motion.dashboardMonthDuration / Motion.timeScale)
                easing.type: Motion.incomingEasing
            }
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: Tokens.hairline
            color: Theme.border
        }
        Text {
            Layout.fillWidth: true
            Layout.preferredHeight: Tokens.dashboardCalendarDays
            verticalAlignment: Text.AlignBottom
            text: root.selected.toLocaleDateString(root.calendarLocale, "dddd, d MMMM")
            color: Theme.fgDim
            font.family: Tokens.fontFamily
            font.pixelSize: Tokens.fontCaption
            elide: Text.ElideRight
        }
    }
}
