// Settings page "Lock Screen" (fili-settings): the other ways to unlock the lock screen (fili-lock) than the password.
// - A sign drawn on 3 x 3 dots: drawn twice here, stored by `fili-lock-auth sign set` (a hash only; the sign goes
//   through the environment of the process, never its arguments). The grid is the one of fili-lock
//   (~/.config/fili-lock/SignPad.qml), loaded with this page's colours.
// - A fingerprint: fprintd (optional package) with a reader; fingers added with fprintd-enroll, removed with
//   fprintd-delete. Touch ID of the Macs with a T2 chip is not reachable from Linux: said when such a Mac is detected.
// Which ways are on: `fili-lock-auth enable|disable` ([unlock] of ~/.config/filigrane/lock.toml). The password always
// works and is required after a restart, after 5 failures and 48 hours after it was last typed (fili-lock-auth).
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.controls

ColumnLayout {
    id: view
    spacing: FiliTheme.space1
    readonly property string cli: FiliTheme.tool("fili-lock-auth")
    // `fili-lock-auth status`
    property bool signOn: false
    property bool signSet: false
    property bool fingerprintOn: false
    property bool ready: false
    // Why only the password unlocks now (fili-lock-auth: restart, failures, time; "" = the sign is accepted)
    property string passwordReason: ""
    // Recording a sign: 0 = no, 1 = first drawing, 2 = confirmation
    property int recording: 0
    property string firstSign: ""
    property string signMessage: ""
    // Fingerprint: fprintd installed, a reader found, fingers enrolled, Mac with a T2 chip
    property bool hasFprintd: false
    property bool hasReader: false
    property var fingers: []
    property bool macT2: false
    property bool enrolling: false
    property string fingerMessage: ""
    readonly property var fingerOrder: ["right-index-finger", "left-index-finger", "right-middle-finger", "left-middle-finger", "right-thumb", "left-thumb", "right-ring-finger", "left-ring-finger"]
    readonly property string nextFinger: fingerOrder.find(f => fingers.indexOf(f) < 0) ?? ""

    function fingerName(f) {
        return ({
            "right-index-finger": FiliI18n.tr("Right index finger"),
            "left-index-finger": FiliI18n.tr("Left index finger"),
            "right-middle-finger": FiliI18n.tr("Right middle finger"),
            "left-middle-finger": FiliI18n.tr("Left middle finger"),
            "right-thumb": FiliI18n.tr("Right thumb"),
            "left-thumb": FiliI18n.tr("Left thumb"),
            "right-ring-finger": FiliI18n.tr("Right ring finger"),
            "left-ring-finger": FiliI18n.tr("Left ring finger")
        })[f] ?? f;
    }
    // Text of `fili-lock-auth status`
    function loadStatus(text) {
        let st;
        try {
            st = JSON.parse(text);
        } catch (e) {
            return;
        }
        signOn = st.sign.enabled;
        signSet = st.sign.set;
        fingerprintOn = st.fingerprint.enabled;
        passwordReason = st.password;
        ready = true;
    }
    // Output of the fingerprint probe: line 1 "t2" or "-", then "nofprintd" or what fprintd-list says
    function loadFingers(text) {
        const lines = text.split("\n");
        macT2 = lines[0] === "t2";
        const rest = lines.slice(1).join("\n");
        hasFprintd = rest.indexOf("nofprintd") < 0;
        hasReader = hasFprintd && !/No devices available/i.test(rest) && /Fingerprints for user|has no fingers enrolled/i.test(rest);
        fingers = hasReader ? (rest.match(/#\d+:\s*(\S+)/g) ?? []).map(m => m.replace(/#\d+:\s*/, "")) : [];
    }
    function refresh() {
        if (FiliTheme.testing)
            return;
        status.running = false;
        status.running = true;
        probe.running = false;
        probe.running = true;
    }
    function setWay(what, on) {
        if (what === "sign")
            signOn = on;
        else
            fingerprintOn = on;
        FiliTheme.run(cli + (on ? " enable " : " disable ") + what);
    }

    // Sign: drawn twice, then stored
    function startRecording() {
        firstSign = "";
        signMessage = FiliI18n.tr("Draw your new sign: at least 4 dots.");
        recording = 1;
    }
    function cancelRecording() {
        recording = 0;
        firstSign = "";
        signMessage = "";
    }
    function drawn(sign) {
        if (recording === 1) {
            firstSign = sign;
            recording = 2;
            signMessage = FiliI18n.tr("Draw it again to confirm.");
        } else if (recording === 2) {
            if (sign !== firstSign) {
                firstSign = "";
                recording = 1;
                signMessage = FiliI18n.tr("The two signs differ. Draw your new sign again.");
                return;
            }
            saveSign(sign);
        }
    }
    // Tests: FiliTheme.ran gets the command without the sign
    function saveSign(sign) {
        recording = 0;
        firstSign = "";
        signMessage = "";
        signSet = true;
        signOn = true;
        if (FiliTheme.testing) {
            FiliTheme.ran = FiliTheme.ran.concat([cli + " sign set"]);
            return;
        }
        signSave.sign = sign;
        signSave.running = true;
    }
    function clearSign() {
        signSet = false;
        signOn = false;
        FiliTheme.run(cli + " sign clear");
    }

    function enroll() {
        if (nextFinger === "" || enrolling)
            return;
        enrolling = true;
        fingerMessage = FiliI18n.tr("Touch the fingerprint reader with your %1.", fingerName(nextFinger).toLowerCase());
        enrollProc.command = ["fprintd-enroll", "-f", nextFinger];
        enrollProc.running = true;
    }
    function removeFingers() {
        fingerprintOn = false;
        FiliTheme.run(cli + " disable fingerprint");
        FiliTheme.run("fprintd-delete \"$USER\"");
        fingers = [];
        refreshLater.start();
    }

    Process {
        id: status
        running: !FiliTheme.testing
        command: [view.cli, "status"]
        stdout: StdioCollector {
            onStreamFinished: view.loadStatus(text)
        }
    }
    Process {
        id: probe
        running: !FiliTheme.testing
        command: ["sh", "-c", "if lspci -n 2>/dev/null | grep -qE '106b:180[12]'; then echo t2; else echo -; fi; command -v fprintd-list >/dev/null || { echo nofprintd; exit 0; }; fprintd-list \"$USER\" 2>&1"]
        stdout: StdioCollector {
            onStreamFinished: view.loadFingers(text)
        }
    }
    Process {
        id: signSave
        property string sign: ""
        command: [view.cli, "sign", "set"]
        environment: ({ FILI_LOCK_SIGN: signSave.sign })
        onExited: code => {
            signSave.sign = "";
            if (code !== 0)
                view.signMessage = FiliI18n.tr("The sign could not be saved.");
            view.refresh();
        }
    }
    Process {
        id: enrollProc
        stdout: SplitParser {
            onRead: line => {
                const m = line.match(/Enroll result:\s*(\S+)/);
                if (!m)
                    return;
                if (m[1] === "enroll-stage-passed")
                    view.fingerMessage = FiliI18n.tr("Lift your finger and touch the reader again.");
                else if (m[1] === "enroll-completed")
                    view.fingerMessage = FiliI18n.tr("Fingerprint added.");
                else if (m[1] !== "enroll-retry-scan" && m[1] !== "enroll-swipe-too-short" && m[1] !== "enroll-finger-not-centered" && m[1] !== "enroll-remove-and-retry")
                    view.fingerMessage = FiliI18n.tr("The fingerprint was not added. Try again.");
                else
                    view.fingerMessage = FiliI18n.tr("Not read well: touch the reader again.");
            }
        }
        onExited: code => {
            view.enrolling = false;
            if (code === 0 && !view.fingerprintOn)
                view.setWay("fingerprint", true);
            view.refresh();
        }
    }
    Timer {
        id: refreshLater
        interval: 800
        onTriggered: view.refresh()
    }
    // A fingerprint being added stops when the page closes
    Component.onDestruction: {
        if (enrollProc.running)
            enrollProc.signal(15);
    }

    Text {
        text: FiliI18n.tr("Lock Screen")
        color: FiliTheme.voile
        font { family: FiliTheme.font; pixelSize: FiliTheme.size; weight: FiliTheme.weightAccent }
    }
    Text {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: FiliI18n.tr("Other ways to unlock the screen than your password. The password always works, and is the only way after a restart, after 5 failed attempts, and 48 hours after you last typed it.")
        color: FiliTheme.brume2
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }

    // --- Sign
    PanelSection { divided: false; text: FiliI18n.tr("SIGN") }
    RowLayout {
        Layout.fillWidth: true
        Text {
            Layout.fillWidth: true
            text: FiliI18n.tr("Unlock with a sign")
            color: view.signSet ? FiliTheme.brume : FiliTheme.ardoise
            elide: Text.ElideRight
            font { family: FiliTheme.font; pixelSize: FiliTheme.size }
        }
        PanelSwitch {
            objectName: "sign"
            checked: view.signOn && view.signSet
            switchable: view.signSet
            onToggled: view.setWay("sign", !view.signOn)
        }
    }
    Text {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: FiliI18n.tr("Join at least 4 of 9 dots with the trackpad or the mouse: press and drag, or click a dot, move over the others and click again. A sign is easier to guess than a password: keep it for the lock screen.")
        color: FiliTheme.brume2
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
    RowLayout {
        Layout.topMargin: FiliTheme.space2
        visible: view.recording === 0
        spacing: FiliTheme.space2
        PanelButton {
            objectName: "set-sign"
            Layout.fillWidth: false
            Layout.preferredWidth: Math.max(140, implicitWidth)
            label: view.signSet ? FiliI18n.tr("Change the sign…") : FiliI18n.tr("Set a sign…")
            onClicked: view.startRecording()
        }
        PanelButton {
            objectName: "clear-sign"
            visible: view.signSet
            Layout.fillWidth: false
            Layout.preferredWidth: Math.max(140, implicitWidth)
            label: FiliI18n.tr("Remove the sign")
            onClicked: view.clearSign()
        }
    }
    ColumnLayout {
        Layout.fillWidth: true
        Layout.topMargin: FiliTheme.space2
        visible: view.recording > 0
        spacing: FiliTheme.space2
        Text {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: view.signMessage
            color: FiliTheme.brume
            font { family: FiliTheme.font; pixelSize: FiliTheme.size }
        }
        // The grid of fili-lock, with the colours of the shell
        Loader {
            id: padLoader
            objectName: "sign-pad"
            Layout.alignment: Qt.AlignHCenter
            active: view.recording > 0 && !FiliTheme.testing
            source: "file://" + Quickshell.env("HOME") + "/.config/fili-lock/SignPad.qml"
            onLoaded: {
                item.dotColor = FiliTheme.brume2;
                item.lineColor = FiliTheme.voile;
                item.errorColor = FiliTheme.cendre;
            }
            Connections {
                target: padLoader.item
                function onDrawn(sign) {
                    view.drawn(sign);
                    padLoader.item.reset();
                }
                function onTooShort() {
                    view.signMessage = FiliI18n.tr("A sign joins at least 4 dots. Draw it again.");
                }
            }
        }
        PanelButton {
            objectName: "cancel-sign"
            Layout.fillWidth: false
            Layout.preferredWidth: 100
            label: FiliI18n.tr("Cancel")
            onClicked: view.cancelRecording()
        }
    }
    Text {
        Layout.fillWidth: true
        visible: view.recording === 0 && view.signMessage !== ""
        wrapMode: Text.WordWrap
        text: view.signMessage
        color: FiliTheme.cendre
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }

    // The sign is set but the next lock still asks for the password (not typed since the restart, too many failures,
    // 48 hours): said here, otherwise the grid seems missing
    Text {
        objectName: "password-first"
        Layout.fillWidth: true
        visible: view.recording === 0 && view.passwordReason !== "" && ((view.signOn && view.signSet) || (view.fingerprintOn && view.fingers.length > 0))
        wrapMode: Text.WordWrap
        text: view.passwordReason === "restart" ? FiliI18n.tr("Not active yet: unlock once with your password after this restart, then the sign and the fingerprint work.")
            : view.passwordReason === "failures" ? FiliI18n.tr("Paused after too many failed attempts: unlock once with your password.")
            : FiliI18n.tr("Paused: your password was not typed for 48 hours. Unlock once with it.")
        color: FiliTheme.sable
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }

    // --- Fingerprint
    PanelSection { divided: false; text: FiliI18n.tr("FINGERPRINT") }
    RowLayout {
        Layout.fillWidth: true
        Text {
            Layout.fillWidth: true
            text: FiliI18n.tr("Unlock with a fingerprint")
            color: view.fingers.length > 0 ? FiliTheme.brume : FiliTheme.ardoise
            elide: Text.ElideRight
            font { family: FiliTheme.font; pixelSize: FiliTheme.size }
        }
        PanelSwitch {
            objectName: "fingerprint"
            checked: view.fingerprintOn && view.fingers.length > 0
            switchable: view.fingers.length > 0
            onToggled: view.setWay("fingerprint", !view.fingerprintOn)
        }
    }
    Text {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: !view.hasFprintd ? FiliI18n.tr("Fingerprint support is not installed. With a fingerprint reader, install it with: sudo xbps-install fprintd")
            : !view.hasReader ? FiliI18n.tr("No fingerprint reader found.")
            : view.fingers.length === 0 ? FiliI18n.tr("No fingerprint yet: add a finger.")
            : FiliI18n.tr("Fingers: %1", view.fingers.map(f => view.fingerName(f)).join(", "))
        color: FiliTheme.brume2
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
    Text {
        Layout.fillWidth: true
        visible: view.macT2 && !view.hasReader
        wrapMode: Text.WordWrap
        text: FiliI18n.tr("The Touch ID sensor of this Mac is kept by its T2 chip, which Linux cannot use. A USB fingerprint reader supported by libfprint works.")
        color: FiliTheme.sable
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
    RowLayout {
        Layout.topMargin: FiliTheme.space2
        visible: view.hasReader
        spacing: FiliTheme.space2
        PanelButton {
            objectName: "add-finger"
            Layout.fillWidth: false
            Layout.preferredWidth: Math.max(140, implicitWidth)
            dim: view.enrolling || view.nextFinger === ""
            label: FiliI18n.tr("Add a finger…")
            onClicked: view.enroll()
        }
        PanelButton {
            objectName: "remove-fingers"
            visible: view.fingers.length > 0
            Layout.fillWidth: false
            Layout.preferredWidth: Math.max(160, implicitWidth)
            dim: view.enrolling
            label: FiliI18n.tr("Remove the fingerprints")
            onClicked: if (!view.enrolling) view.removeFingers()
        }
    }
    Text {
        Layout.fillWidth: true
        visible: view.fingerMessage !== ""
        wrapMode: Text.WordWrap
        text: view.fingerMessage
        color: FiliTheme.brume
        font { family: FiliTheme.font; pixelSize: FiliTheme.size }
    }
}
