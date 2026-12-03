// Date and clock (time alone when the bar is squeezed, compact_at in module.toml; the date stays in the card). Hover = card (date, time zone, next events), click (left or right) = calendar pinned as a panel
// (wheel: previous/next month, middle click: current month)
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.bar

BarModule {
    id: clockItem
    // On a column: time over date, as wide as the bar
    readonly property bool vertical: FiliTheme.barVertical
    implicitWidth: vertical ? FiliTheme.barWidth : clockText.implicitWidth + (clockIcon.visible ? clockIcon.implicitWidth + FiliTheme.labelGap : 0) + 2 * FiliTheme.pad
    implicitHeight: vertical ? clockText.implicitHeight + 2 * FiliTheme.barPadV + 4 : FiliTheme.barHeight
    SystemClock { id: clock; precision: SystemClock.Minutes }
    // Time shown: the minute of SystemClock, checked again every 10 s. Its timer counts awake time only, so after a sleep
    // the old minute stayed up to a minute; and a new time zone (fili-region, `fili-shell clock`) needs the dates of the
    // JavaScript engine to be told (Date.timeZoneUpdated), else they keep the old offset.
    property date now: new Date()
    Connections {
        target: clock
        function onDateChanged() { clockItem.sync(); }
    }
    Timer {
        interval: 10000
        running: true
        repeat: true
        onTriggered: clockItem.sync()
    }
    Connections {
        target: FiliShell
        function onCommand(target, action, args) {
            if (target === "clock" && action === "calendar") {
                clockMouse.press(Qt.LeftButton);
            } else if (target === "clock") {
                Date.timeZoneUpdated();
                clockItem.now = new Date();
            }
        }
    }
    function sync() {
        const d = new Date();
        if (Qt.formatDateTime(d, "yyyyMMddHHmm") !== Qt.formatDateTime(now, "yyyyMMddHHmm"))
            now = d;
    }
    // Running timer or stopwatch (bar-timer, state read by BarState): replaces the date
    readonly property var timerState: BarState.timer
    readonly property bool timing: timerState["class"] !== "idle"
    // Hover card: date, time, time zone, week, then the next agenda events (BarState.agenda)
    readonly property var card: {
        const d = clockItem.now;
        const off = -d.getTimezoneOffset();
        const hm = n => String(n).padStart(2, "0");
        const utc = "UTC" + (off < 0 ? "−" : "+") + hm(Math.floor(Math.abs(off) / 60)) + ":" + hm(Math.abs(off) % 60);
        const day = Math.round((new Date(d.getFullYear(), d.getMonth(), d.getDate()) - new Date(d.getFullYear(), 0, 0)) / 864e5);
        // ISO week: the one of the Thursday of the week
        const thu = new Date(d.getFullYear(), d.getMonth(), d.getDate() + 3 - (d.getDay() + 6) % 7);
        const week = Math.floor((thu - new Date(thu.getFullYear(), 0, 1)) / 864e5 / 7) + 1;
        const rows = [
            [FiliI18n.tr("Local time"), FiliI18n.locale.toString(d, "HH:mm")],
            [FiliI18n.tr("Time zone"), Qt.formatDateTime(d, "tttt") + " (" + Qt.formatDateTime(d, "t") + ", " + utc + ")"],
            [FiliI18n.tr("Week"), FiliI18n.tr("%1 · day %2 of the year", week, day)]
        ];
        if (timing)
            rows.push([FiliI18n.tr("Timer"), timerState.text.trim()]);
        const today = new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
        const ev = BarState.agenda;
        if (ev === null)
            return { title: FiliI18n.locale.toString(d, "dddd d MMMM yyyy"), rows: rows, hint: FiliI18n.tr("click: calendar") };
        if (ev.length === 0)
            rows.push([FiliI18n.tr("Agenda"), FiliI18n.tr("no upcoming event")]);
        for (const e of ev) {
            const s = new Date(e.start * 1000);
            const n = Math.round((new Date(s.getFullYear(), s.getMonth(), s.getDate()).getTime() - today) / 864e5);
            const when = n === 0 ? FiliI18n.tr("Today") : n === 1 ? FiliI18n.tr("Tomorrow") : FiliI18n.locale.toString(s, "ddd d MMM");
            rows.push([when + " " + FiliI18n.locale.toString(s, "HH:mm"), e.title + (e.place ? "  ·  " + e.place : "")]);
        }
        return { title: FiliI18n.locale.toString(d, "dddd d MMMM yyyy"), rows: rows, hint: FiliI18n.tr("click: calendar") };
    }
    onCardChanged: if (clockMouse.containsMouse) FiliTooltip.update(clockMouse, card)
    // Calendar icon before the date, like the other modules (the timer carries its own)
    BarLabel {
        id: clockIcon
        visible: !clockItem.timing && !clockItem.vertical && !clockItem.compact
        anchors { verticalCenter: parent.verticalCenter; right: clockText.left; rightMargin: FiliTheme.labelGap }
        text: String.fromCodePoint(0xf073)
        color: FiliTheme.barMuted
    }
    BarLabel {
        id: clockText
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: clockIcon.visible ? (clockIcon.implicitWidth + FiliTheme.labelGap) / 2 : 0
        horizontalAlignment: Text.AlignHCenter
        text: clockItem.timing ? (clockItem.vertical ? clockItem.timerState.text.trim() : clockItem.timerState.text) : clockItem.vertical ? FiliI18n.locale.toString(clockItem.now, "HH:mm") + "\n" + FiliI18n.locale.toString(clockItem.now, "dd MMM") : clockItem.compact ? FiliI18n.locale.toString(clockItem.now, "HH:mm") : FiliI18n.locale.toString(clockItem.now, "ddd dd MMM  HH:mm")
        color: !clockItem.timing ? FiliTheme.barText : clockItem.timerState["class"] === "done" ? FiliTheme.cendre : FiliTheme.barText
        // Fixed-width digits: the clock does not shift every second
        font.family: clockItem.timing ? FiliTheme.mono : FiliTheme.font
        font.weight: Font.Normal
    }
    MouseArea {
        id: clockMouse
        objectName: "clock"
        // The calendar of this clock (read by the tests)
        readonly property var calendar: cal
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        onContainsMouseChanged: if (containsMouse) FiliTooltip.show(this, clockItem.card); else FiliTooltip.hide(this)
        onClicked: m => press(m.button)
        // Click (also called by the tests)
        function press(button) {
            FiliTooltip.hide();
            if (button === Qt.MiddleButton) {
                cal.shift = 0;
            } else {
                cal.pinned = !cal.pinned;
                if (cal.pinned) {
                    cal.shift = 0;
                    cal.show();
                } else {
                    cal.visible = false;
                }
            }
        }
        onWheel: w => cal.shift += w.angleDelta.y > 0 ? -1 : 1
    }
    // Pinned calendar: a click elsewhere on the screen closes it. Transparent window under the bar, with a hole at
    // the calendar's place (centred under the clock, FiliTheme.popupSpace under the bar) so that its buttons stay clickable.
    PanelWindow {
        id: dismiss
        visible: cal.pinned && cal.visible && !FiliTheme.testing
        screen: bar.screen
        anchors { top: true; bottom: true; left: true; right: true }
        margins {
            top: FiliTheme.barMargin("top")
            bottom: FiliTheme.barMargin("bottom")
            left: FiliTheme.barMargin("left")
            right: FiliTheme.barMargin("right")
        }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "fili-calendar-dismiss"
        color: "transparent"
        mask: Region {
            width: dismiss.width
            height: dismiss.height
            Region {
                // Where the calendar opens: centred on the clock along the bar (kept on the screen), FiliTheme.popupSpace from it
                x: FiliTheme.barEdge === "left" ? FiliTheme.popupSpace : FiliTheme.barEdge === "right" ? dismiss.width - cal.implicitWidth - FiliTheme.popupSpace : Math.max(0, Math.min(dismiss.width - cal.implicitWidth, clockItem.mapToItem(null, clockItem.width / 2, 0).x - cal.implicitWidth / 2))
                y: FiliTheme.barEdge === "bottom" ? dismiss.height - cal.implicitHeight - FiliTheme.popupSpace : FiliTheme.barVertical ? Math.max(0, Math.min(dismiss.height - cal.implicitHeight, clockItem.mapToItem(null, 0, clockItem.height / 2).y - cal.implicitHeight / 2)) : FiliTheme.popupSpace
                width: cal.implicitWidth
                height: cal.implicitHeight
                intersection: Intersection.Subtract
            }
        }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: FiliShell.popupOpened("")
        }
    }
    FiliCalendar {
        id: cal
        anchor.item: clockItem
        today: clockItem.now
    }
}
