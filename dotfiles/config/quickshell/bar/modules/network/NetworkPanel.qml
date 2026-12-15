// fili-panel network (iwd): Wi-Fi networks (click = connect, password if new, right click = forget), turn on,
// disconnect, link state (FiliInfo network). The actions go through fili-net (iwctl).
import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import qs.bar
import qs.controls
import qs

ColumnLayout {
    id: view
    spacing: FiliTheme.space1
    // Synoptique (fili-doctor) installed: "Troubleshoot…" opens its diagram of the Wi-Fi
    property bool hasDoctor: false
    Process {
        command: ["sh", "-c", "command -v fili-doctor-window"]
        running: true
        onExited: code => view.hasDoctor = code === 0
    }
    property var wifi: ({ device: "", powered: false, networks: [] })
    // No Wi-Fi device (a desktop on a cable, a VM): the panel is about the wired network, not Wi-Fi
    readonly property bool wired: wifi.device === ""
    property string asking: ""
    property string message: ""
    readonly property string net: FiliTheme.bin + "/fili-net"

    // Icon by signal strength (0-100, in steps of 25): md-wifi_strength_1..4 codes (Fili Icons font)
    function signalGlyph(signal) {
        return String.fromCodePoint(signal >= 75 ? 0xF0928 : signal >= 50 ? 0xF0925 : signal >= 25 ? 0xF0922 : 0xF091F);
    }
    function refresh() {
        if (!list.running)
            list.running = true;
    }
    function act(args, env) {
        message = "";
        job.command = ["sh", "-c", (env ?? "") + 'exec "$0" "$@"', net].concat(args);
        job.running = true;
    }
    function connect(n) {
        if (n.connected) {
            act(["disconnect"]);
        } else if (n.known || n.security === "open") {
            act(["connect", n.ssid]);
        } else {
            asking = n.ssid;
        }
    }
    Component.onCompleted: {
        refresh();
        scan.start();
    }
    Process {
        id: list
        command: [view.net, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    view.wifi = JSON.parse(text);
                } catch (e) {}
            }
        }
    }
    Process {
        id: job
        stderr: StdioCollector { id: jobErr }
        onExited: code => {
            view.message = code === 0 ? "" : jobErr.text.replace(/\x1b\[[0-9;]*m/g, "").trim().split("\n")[0];
            view.asking = "";
            view.refresh();
            info.refresh();
        }
    }
    // Scan on opening, list re-read afterwards (iwd takes a few seconds to refresh)
    Timer {
        id: scan
        interval: 100
        onTriggered: {
            view.act(["scan"]);
            relist.start();
        }
    }
    Timer { id: relist; interval: 3000; repeat: true; running: false; onTriggered: view.refresh() }

    RowLayout {
        Layout.fillWidth: true
        Text {
            text: view.wired ? FiliI18n.tr("Network") : "Wi-Fi"
            color: FiliTheme.voile
            font { family: FiliTheme.font; pixelSize: FiliTheme.size; weight: FiliTheme.weightAccent }
        }
        Item { Layout.fillWidth: true }
        PanelSwitch {
            objectName: "wifi-power"
            visible: view.wifi.device !== ""
            checked: view.wifi.powered
            onToggled: view.act(["power", view.wifi.powered ? "off" : "on"])
        }
    }
    // Captive portal (captive-portal check): sign in first
    PanelButton {
        objectName: "captive-portal"
        visible: BarState.portal !== ""
        glyph: "\uf071"
        label: FiliI18n.tr("Sign in to the network…")
        onClicked: {
            FiliPanel.close();
            FiliTheme.run("setsid -f " + FiliTheme.bin + "/captive-portal open");
        }
    }
    PanelSection { visible: view.wifi.networks.length > 0; text: FiliI18n.tr("NETWORKS") }
    Repeater {
        model: view.wifi.powered ? view.wifi.networks : []
        ColumnLayout {
            required property var modelData
            required property int index
            spacing: 2
            Layout.fillWidth: true
            PanelButton {
                objectName: "network"
                glyph: view.signalGlyph(modelData.signal)
                label: modelData.ssid
                sel: modelData.connected
                detail: modelData.connected ? FiliI18n.tr("connected") : modelData.known ? FiliI18n.tr("known") : modelData.security === "open" ? FiliI18n.tr("open") : FiliI18n.tr("encrypted")
                onClicked: b => {
                    if (b === Qt.RightButton) {
                        if (modelData.known)
                            view.act(["forget", modelData.ssid]);
                    } else {
                        view.connect(modelData);
                    }
                }
            }
            // Password field, aligned with the network labels; Enter = connect, Escape = cancel
            Rectangle {
                visible: view.asking === modelData.ssid
                Layout.fillWidth: true
                Layout.leftMargin: 34
                Layout.topMargin: 2
                Layout.bottomMargin: FiliTheme.space1
                implicitHeight: 30
                radius: FiliTheme.radiusControl
                color: FiliTheme.nuit2
                border { width: 1; color: pass.activeFocus ? FiliTheme.nuit4 : FiliTheme.nuit3 }
                TextInput {
                    id: pass
                    objectName: "passphrase"
                    anchors { left: parent.left; right: passEye.left; top: parent.top; bottom: parent.bottom; leftMargin: FiliTheme.space2; rightMargin: FiliTheme.space1 }
                    verticalAlignment: TextInput.AlignVCenter
                    echoMode: passEye.revealed ? TextInput.Normal : TextInput.Password
                    passwordCharacter: "⦁"
                    activeFocusOnTab: true
                    clip: true
                    onVisibleChanged: if (visible) { text = ""; forceActiveFocus(); }
                    color: FiliTheme.brume
                    selectionColor: FiliTheme.nuit4
                    selectedTextColor: FiliTheme.brume
                    font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                    onAccepted: view.act(["connect", view.asking], "FILI_NET_PASS=" + "'" + text.replace(/'/g, "'\\''") + "' ")
                    Keys.onEscapePressed: view.asking = ""
                    Text {
                        visible: !pass.text
                        anchors.verticalCenter: parent.verticalCenter
                        text: FiliI18n.tr("Password")
                        color: FiliTheme.ardoise
                        font: pass.font
                    }
                }
                // Show / hide the password (as FiliTextField of the kit)
                PasswordEye {
                    id: passEye
                    objectName: "passphrase-eye"
                    field: pass
                    anchors { right: enterGlyph.left; rightMargin: FiliTheme.space2; verticalCenter: parent.verticalCenter }
                }
                Text {
                    id: enterGlyph
                    anchors { right: parent.right; rightMargin: FiliTheme.space2; verticalCenter: parent.verticalCenter }
                    text: "↵"
                    color: pass.text ? FiliTheme.voile : FiliTheme.nuit4
                    font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                }
            }
            Rectangle {
                visible: modelData.connected && index < view.wifi.networks.length - 1
                Layout.fillWidth: true
                Layout.topMargin: FiliTheme.space1
                Layout.bottomMargin: 2
                implicitHeight: 1
                color: FiliTheme.nuit3
            }
        }
    }
    Text {
        visible: view.message !== ""
        text: view.message
        color: FiliTheme.cendre
        wrapMode: Text.Wrap
        Layout.fillWidth: true
        Layout.maximumWidth: 300
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeList }
    }
    PanelSection { text: FiliI18n.tr("LINK") }
    PanelInfo { id: info; topic: "network" }
    PanelButton {
        Layout.topMargin: FiliTheme.space1
        glyph: ""
        label: FiliI18n.tr("Advanced networks (impala)")
        visible: !view.wired
        dim: true
        onClicked: { FiliPanel.close(); FiliTheme.run(FiliTheme.bin + "/bar-tui impala"); }
    }
    PanelButton {
        visible: view.hasDoctor
        glyph: "\uf0f1"
        label: FiliI18n.tr("Troubleshoot…")
        dim: true
        onClicked: { FiliPanel.close(); FiliTheme.run("fili-doctor-window --page wifi"); }
    }
    PanelRestart {
        service: view.wired ? "network" : "wifi"
        label: view.wired ? FiliI18n.tr("Restart the network") : FiliI18n.tr("Restart Wi-Fi")
        unit: view.wired ? "dhcpcd" : "iwd"
        hint: FiliI18n.tr("No network or stuck connection? The connection drops for a few seconds.")
    }
}
