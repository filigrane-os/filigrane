// Settings page "Region" (fili-settings): how dates, numbers, money, units and paper are written, apart from the language
// (page Language) and from the keyboard (fili-keymap, the keyboard panel). `fili-region list` gives the regions that are
// installed, `fili-region set` changes it (the shell follows at once, applications opened afterwards too). The time zone is
// chosen in a searchable list (`fili-region zones`); `fili-region zone-set` changes the system file through polkit.
// Date and time (`fili-region time`): automatic time zone (from the network, `fili-region auto`), network time (chronyd,
// `fili-region ntp`) and, when it is off, the date and time set by hand (`fili-region time-set`).
import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import qs.controls

ColumnLayout {
    id: view
    spacing: FiliTheme.space1
    // [{locale, code, current}] from `fili-region list`, and the time zone from `fili-region zone`
    property var regions: []
    property string zone: ""
    // [{id, name, detail}] from `fili-region zones`, for the picker
    property var zones: []
    property bool choosingZone: false
    // "" = the formats follow the language
    readonly property string region: FiliI18n.region
    // Example of a date, a number and an amount in the region shown now
    readonly property var sample: new Date(2026, 11, 24, 18, 30)

    function pick(value) {
        FiliTheme.run(FiliTheme.bin + "/fili-region set " + value);
    }
    function setZone(zone) {
        view.zone = zone;
        choosingZone = false;
        FiliTheme.run(FiliTheme.bin + "/fili-region zone-set " + zone);
    }
    // {zone, auto_zone, ntp, ntp_available} from `fili-region time`
    property bool autoZone: false
    property bool ntp: true
    property bool ntpAvailable: true
    property string error: ""
    function refreshTime() {
        if (!FiliTheme.testing)
            timeState.running = true;
    }
    // A command of fili-region that may ask for a password: the settings are read again after it, its error is shown
    function timeJob(args) {
        error = "";
        if (FiliTheme.testing) {
            FiliTheme.ran = FiliTheme.ran.concat([args.join(" ")]);
            return;
        }
        job.command = [FiliTheme.bin + "/fili-region"].concat(args);
        job.running = true;
    }
    function setAutoZone(on) {
        autoZone = on;
        timeJob(["auto", on ? "on" : "off"]);
    }
    function setNtp(on) {
        timeJob(["ntp", on ? "on" : "off"]);
    }
    // The date and time typed by hand, read as YYYY-MM-DD HH:MM
    readonly property bool manualValid: /^\d{4}-\d{2}-\d{2}$/.test(dateField.text.trim()) && /^\d{1,2}:\d{2}$/.test(timeField.text.trim())
    function fillNow() {
        const d = new Date();
        dateField.text = Qt.formatDateTime(d, "yyyy-MM-dd");
        timeField.text = Qt.formatDateTime(d, "HH:mm");
    }
    function setManual() {
        if (!manualValid)
            return;
        const t = timeField.text.trim();
        timeJob(["time-set", dateField.text.trim() + " " + (t.length === 4 ? "0" + t : t)]);
    }
    Component.onCompleted: fillNow()
    onNtpChanged: if (!ntp) fillNow()
    function nameOf(code) {
        const l = Qt.locale(code);
        return l.nativeLanguageName.length > 0 ? l.nativeLanguageName.charAt(0).toUpperCase() + l.nativeLanguageName.slice(1) + " (" + l.nativeCountryName + ")" : code;
    }

    Process {
        id: list
        running: !FiliTheme.testing
        command: [FiliTheme.bin + "/fili-region", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    view.regions = JSON.parse(text);
                } catch (e) {}
            }
        }
    }
    Process {
        id: timeState
        running: !FiliTheme.testing
        command: [FiliTheme.bin + "/fili-region", "time"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const t = JSON.parse(text);
                    view.zone = t.zone;
                    view.autoZone = t.auto_zone;
                    view.ntp = t.ntp;
                    view.ntpAvailable = t.ntp_available;
                } catch (e) {}
            }
        }
    }
    Process {
        id: job
        stderr: StdioCollector {
            onStreamFinished: view.error = text.trim()
        }
        // Cancelled or refused authentication: nothing changed, said in words when the command did not
        onExited: code => {
            if (code !== 0 && view.error === "")
                view.error = FiliI18n.tr("Nothing changed: the authentication was cancelled or refused.");
            view.refreshTime();
        }
    }
    // Rounded text box (as on the Firewall page)
    component Field: Rectangle {
        id: field
        property alias text: input.text
        property string hint
        signal accepted
        implicitHeight: 28
        radius: FiliTheme.radiusControl
        color: FiliTheme.nuit2
        border { color: input.activeFocus ? FiliTheme.voile : FiliTheme.nuit4; width: FiliTheme.borderWidth }
        TextInput {
            id: input
            anchors { fill: parent; leftMargin: FiliTheme.space2; rightMargin: FiliTheme.space2 }
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            activeFocusOnTab: true
            inputMethodHints: Qt.ImhDigitsOnly
            color: FiliTheme.brume
            selectionColor: FiliTheme.voile
            selectedTextColor: FiliTheme.nuit
            font { family: FiliTheme.font; pixelSize: FiliTheme.size }
            Accessible.name: field.hint
            onAccepted: field.accepted()
            Text {
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                visible: input.text === "" && !input.activeFocus
                text: field.hint
                color: FiliTheme.ardoise
                font: input.font
            }
        }
    }

    Process {
        running: !FiliTheme.testing
        command: [FiliTheme.bin + "/fili-region", "zones"]
        stdout: StdioCollector {
            onStreamFinished: view.zones = text.split("\n").filter(l => l !== "").map(l => {
                const f = l.split("\t");
                return { id: f[0], name: f[0].replace(/_/g, " "), detail: [f[1], f[2]].filter(x => x).join(" · ") };
            })
        }
    }
    Text {
        text: FiliI18n.tr("Region")
        color: FiliTheme.voile
        font { family: FiliTheme.font; pixelSize: FiliTheme.size; weight: FiliTheme.weightAccent }
    }
    Text {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: FiliI18n.tr("How dates, numbers, money, units and paper are written. It is independent of the language of the interface and of the keyboard.")
        color: FiliTheme.brume2
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
    PanelSection { divided: false; text: FiliI18n.tr("FORMATS") }
    PanelSelect {
        objectName: "region"
        Layout.fillWidth: true
        model: [{ label: FiliI18n.tr("Same as the language"), value: "language" }].concat(view.regions.map(r => ({ label: view.nameOf(r.code), value: r.code })))
        current: view.region === "" ? "language" : view.region
        onPicked: v => view.pick(v)
    }
    Text {
        objectName: "region-sample"
        Layout.fillWidth: true
        Layout.topMargin: FiliTheme.space1
        wrapMode: Text.WordWrap
        text: FiliI18n.tr("Example: %1 · %2", FiliI18n.locale.toString(view.sample, "dddd d MMMM yyyy, HH:mm"), FiliI18n.locale.toString(1234567.89, "f", 2))
        color: FiliTheme.brume2
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
    PanelSection { text: FiliI18n.tr("TIME ZONE") }
    RowLayout {
        Layout.fillWidth: true
        Text {
            objectName: "zone"
            Layout.fillWidth: true
            text: view.zone.replace(/_/g, " ")
            elide: Text.ElideRight
            color: FiliTheme.brume
            font { family: FiliTheme.font; pixelSize: FiliTheme.size }
        }
        PanelButton {
            objectName: "zone-change"
            Layout.fillWidth: false
            Layout.preferredWidth: Math.max(100, implicitWidth)
            visible: !view.autoZone
            label: FiliI18n.tr("Change…")
            onClicked: view.choosingZone = true
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: FiliTheme.space1
        Text {
            Layout.fillWidth: true
            text: FiliI18n.tr("Set the time zone automatically")
            color: FiliTheme.brume
            elide: Text.ElideRight
            font { family: FiliTheme.font; pixelSize: FiliTheme.size }
        }
        PanelSwitch {
            objectName: "auto-zone"
            checked: view.autoZone
            onToggled: view.setAutoZone(!view.autoZone)
        }
    }
    Text {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: view.autoZone ? FiliI18n.tr("Each time the network comes back, the time zone of your public IP address is asked to ipinfo.io, and the clock follows it when you travel.") : FiliI18n.tr("The time zone you choose is kept in your configuration so that ./bootstrap.sh does not undo it. Automatic, it follows your network when you travel (your public IP address is sent to ipinfo.io).")
        color: FiliTheme.brume2
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
    PanelSection { text: FiliI18n.tr("DATE AND TIME") }
    RowLayout {
        Layout.fillWidth: true
        Text {
            Layout.fillWidth: true
            text: FiliI18n.tr("Set the date and time automatically")
            color: view.ntpAvailable ? FiliTheme.brume : FiliTheme.ardoise
            elide: Text.ElideRight
            font { family: FiliTheme.font; pixelSize: FiliTheme.size }
        }
        PanelSwitch {
            objectName: "ntp"
            checked: view.ntp
            switchable: view.ntpAvailable || view.ntp
            onToggled: view.setNtp(!view.ntp)
        }
    }
    Text {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: view.ntp ? FiliI18n.tr("The clock is kept right by network time servers (chronyd).") : FiliI18n.tr("Network time is off: set the date and time below. Changing them asks for your password.")
        color: FiliTheme.brume2
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
    RowLayout {
        visible: !view.ntp
        Layout.fillWidth: true
        Layout.topMargin: FiliTheme.space1
        spacing: FiliTheme.space2
        Field {
            id: dateField
            objectName: "manual-date"
            Layout.preferredWidth: 110
            hint: FiliI18n.tr("YYYY-MM-DD")
            onAccepted: view.setManual()
        }
        Field {
            id: timeField
            objectName: "manual-time"
            Layout.preferredWidth: 64
            hint: FiliI18n.tr("HH:MM")
            onAccepted: view.setManual()
        }
        PanelButton {
            objectName: "manual-set"
            Layout.fillWidth: true
            dim: !view.manualValid
            label: FiliI18n.tr("Set")
            onClicked: view.setManual()
        }
    }
    Text {
        visible: view.error !== ""
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: view.error
        color: FiliTheme.cendre
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
    AppPicker {
        open: view.choosingZone
        title: FiliI18n.tr("Choose a time zone")
        placeholder: FiliI18n.tr("Search a city or a country code")
        emptyText: FiliI18n.tr("No time zone found")
        entries: view.zones
        onPicked: e => view.setZone(e.id)
        onClosed: view.choosingZone = false
    }
}
