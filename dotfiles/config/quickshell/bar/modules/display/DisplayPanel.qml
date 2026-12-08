// fili-panel display: the frequent, instant and reversible settings of the screen: brightness of the internal display
// (read by bar-stats, set by brightnessctl), dark or light appearance (fili-theme) and night light. Everything you set
// once (layout of the outputs, resolution, refresh rate, scale, rotation, VRR, profile, accent colour) lives in the
// Display page of fili-settings (SettingsDisplay), one click away from the foot of this panel. Extended display:
// fili-sidecar turns a tablet or a laptop into a screen next to this one, or shows it a copy of the screen (QR code to scan, device, Disconnect).
import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import qs.controls
import qs

ColumnLayout {
    id: view
    // Settings page opened by the gear at the top right of the panel (FiliPanel)
    readonly property string settingsPage: "display"
    spacing: FiliTheme.space1
    property real screen: -1

    Component.onCompleted: {
        // Brightness of the internal display (display stat of bar-stats, in %), -1: none
        const b = FiliShell.stats.display?.screen ?? -1;
        screen = b < 0 ? -1 : b / 100;
        readNight.running = true;
        readSidecar.running = true;
    }
    // Night light (wlsunset): on when the screen is really warmed (same criterion as bar-status)
    property bool night: false
    Process {
        id: readNight
        command: ["sh", "-c", 'exec "$0" night | grep -q \'"class":"active"\'', FiliTheme.bin + "/bar-status"]
        onExited: code => view.night = code === 0
    }

    // fili-sidecar (optional app): status read while the panel is open; available = the command exists
    property bool sidecarAvailable: false
    property var sidecar: ({ on: false })
    property bool sidecarBusy: false
    property string sidecarError: ""
    readonly property var sidecarClient: sidecar.on && sidecar.client ? sidecar.client : null
    readonly property string sidecarCmd: 'PATH="' + FiliTheme.bin + ':$PATH"; command -v fili-sidecar >/dev/null || exit 127; exec fili-sidecar '
    Process {
        id: readSidecar
        command: ["sh", "-c", view.sidecarCmd + "status --json"]
        stdout: StdioCollector { id: sidecarOut }
        onExited: code => {
            view.sidecarAvailable = code !== 127;
            try {
                if (code === 0)
                    view.sidecar = JSON.parse(sidecarOut.text);
            } catch (e) {}
            const port = view.sidecarPort;
            if (port && port !== view.firewallPort && !readFirewall.running) {
                view.firewallPort = port;
                readFirewall.running = true;
            }
        }
    }
    // Firewall of Filigrane (fili-firewall): incoming refused by default, the device needs the port (TCP page,
    // UDP media) open to the local network
    readonly property string sidecarPort: ((view.sidecar.url ?? "").match(/:(\d+)\//) ?? [])[1] ?? ""
    property string firewallPort: ""
    property bool firewallBlocks: false
    Process {
        id: readFirewall
        command: ["sh", "-c", 'PATH="' + FiliTheme.bin + ':$PATH"; command -v fili-firewall >/dev/null || exit 0; exec fili-firewall list']
        stdout: StdioCollector { id: firewallOut }
        onExited: view.firewallBlocks = view.blocks(firewallOut.text, view.firewallPort)
    }
    // From `fili-firewall list`: filtering on, and the port not open in TCP and UDP (no output: no firewall)
    function blocks(list, port) {
        const l = list.split("\n");
        const open = p => l.some(x => x.startsWith("port " + p + ":" + port + ":"));
        return l.indexOf("enabled on") >= 0 && !(open("tcp") && open("udp"));
    }
    Timer {
        interval: 1500
        repeat: true
        running: view.sidecarAvailable && view.visible
        onTriggered: if (!readSidecar.running && !sidecarAct.running) readSidecar.running = true
    }
    // on / off / disconnect; the error (stderr) is shown under the switch
    Process {
        id: sidecarAct
        stderr: StdioCollector { id: sidecarErr }
        onExited: code => {
            view.sidecarBusy = false;
            view.sidecarError = code === 0 ? "" : sidecarErr.text.trim().replace(/^fili-sidecar: /, "").split("\n").pop();
            readSidecar.running = true;
        }
    }
    // Extend or mirror: the running mode, else the one the next start takes
    property bool mirrorNext: false
    readonly property bool sidecarMirror: sidecar.on ? sidecar.mirror === true : mirrorNext
    function setMirror(mirror) {
        mirrorNext = mirror;
        if (!sidecar.on)
            return;
        sidecar = Object.assign({}, sidecar, { mirror: mirror });
        sidecarRun(mirror ? "on --mirror" : "on");
    }
    function sidecarRun(verb) {
        sidecarShell("fili-sidecar " + verb, sidecarCmd + verb);
    }
    // Opens the port to the local network (authentication window of the shell, polkit), then reads the firewall again
    function allowSidecar() {
        const p = sidecarPort;
        const cmd = "fili-firewall open tcp " + p + " lan Sidecar && fili-firewall open udp " + p + " lan Sidecar";
        firewallPort = "";
        sidecarShell(cmd, 'PATH="' + FiliTheme.bin + ':$PATH"; ' + cmd);
    }
    function sidecarShell(recorded, cmd) {
        sidecarError = "";
        if (FiliTheme.testing) {
            FiliTheme.run(recorded);
            return;
        }
        sidecarBusy = true;
        sidecarAct.command = ["sh", "-c", cmd];
        sidecarAct.running = true;
    }

    Text {
        text: FiliI18n.tr("Displays")
        color: FiliTheme.voile
        font { family: FiliTheme.font; pixelSize: FiliTheme.size; weight: FiliTheme.weightAccent }
    }

    PanelSection { visible: view.screen >= 0; text: FiliI18n.tr("BRIGHTNESS") }
    PanelSlider {
        objectName: "screen"
        visible: view.screen >= 0
        glyph: ""
        value: Math.max(0, view.screen)
        onMoved: v => {
            view.screen = Math.max(0.01, v);
            FiliTheme.run("brightnessctl -q set " + Math.max(1, Math.round(v * 100)) + "%; " + FiliTheme.bin + "/fili-shell bar refresh 23");
        }
    }

    // Dark (default) or light mode: shell, GTK, browser (portal), foot, niri, wallpaper (fili-theme)
    PanelSection { text: FiliI18n.tr("APPEARANCE") }
    PanelChips {
        objectName: "theme"
        model: [{ label: FiliI18n.tr("Dark"), value: "dark" }, { label: FiliI18n.tr("Light"), value: "light" }]
        current: FiliTheme.mode
        onPicked: v => {
            FiliTheme.mode = v;
            FiliTheme.run(FiliTheme.bin + "/fili-theme " + v);
        }
    }

    PanelSection { text: FiliI18n.tr("NIGHT LIGHT") }
    RowLayout {
        Layout.fillWidth: true
        Text {
            text: FiliI18n.tr("Warm tint (4500 K)")
            wrapMode: Text.Wrap
            color: FiliTheme.brume
            Layout.fillWidth: true
            font { family: FiliTheme.font; pixelSize: FiliTheme.size }
        }
        PanelSwitch {
            objectName: "night"
            checked: view.night
            onToggled: {
                view.night = !view.night;
                FiliTheme.run(FiliTheme.bin + "/bar-toggle night " + (view.night ? "on" : "off"));
            }
        }
    }

    // Extended display: a tablet or a laptop on the same network, through its browser (fili-sidecar)
    PanelSection { visible: view.sidecarAvailable; text: FiliI18n.tr("TABLET OR LAPTOP") }
    RowLayout {
        visible: view.sidecarAvailable
        Layout.fillWidth: true
        Text {
            text: FiliI18n.tr("Tablet or laptop over Wi-Fi")
            wrapMode: Text.Wrap
            color: FiliTheme.brume
            Layout.fillWidth: true
            font { family: FiliTheme.font; pixelSize: FiliTheme.size }
        }
        PanelSwitch {
            objectName: "sidecar"
            checked: view.sidecar.on || view.sidecarBusy
            switchable: !view.sidecarBusy
            onToggled: {
                const on = !view.sidecar.on;
                view.sidecar = { on: on };
                view.sidecarRun(!on ? "off" : view.mirrorNext ? "on --mirror" : "on");
            }
        }
    }
    PanelChips {
        objectName: "sidecar-mode"
        visible: view.sidecarAvailable
        model: [{ label: FiliI18n.tr("Extend"), value: "extend" }, { label: FiliI18n.tr("Mirror"), value: "mirror" }]
        current: view.sidecarMirror ? "mirror" : "extend"
        onPicked: v => view.setMirror(v === "mirror")
    }
    Text {
        objectName: "sidecar-error"
        visible: view.sidecarAvailable && view.sidecarError !== ""
        text: view.sidecarError
        wrapMode: Text.Wrap
        maximumLineCount: 3
        elide: Text.ElideRight
        color: FiliTheme.cendre
        Layout.fillWidth: true
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
    // An Android device on USB with debugging on: forward the port with adb and open the page on it (starts the
    // display when it is off)
    PanelButton {
        objectName: "sidecar-android"
        visible: view.sidecarAvailable && typeof view.sidecar.android === "string" && !view.sidecarClient && !view.sidecarBusy
        glyph: "\uf17b"
        label: view.sidecar.android ? view.sidecar.android : FiliI18n.tr("Android device on USB")
        detail: FiliI18n.tr("Open on the device")
        onClicked: view.sidecarRun(view.sidecarMirror ? "adb --mirror" : "adb")
    }
    // The firewall refuses the device: say it, and offer to open the port to the local network
    Text {
        visible: view.sidecarAvailable && view.sidecar.on === true && view.firewallBlocks
        text: FiliI18n.tr("The firewall blocks the device (port %1).", view.sidecarPort)
        wrapMode: Text.Wrap
        color: FiliTheme.cendre
        Layout.fillWidth: true
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
    PanelButton {
        objectName: "sidecar-firewall"
        visible: view.sidecarAvailable && view.sidecar.on === true && view.firewallBlocks
        glyph: "\uf132"
        label: FiliI18n.tr("Allow on the local network")
        onClicked: view.allowSidecar()
    }
    // Waiting for a device: the QR code of the address (scanned by the tablet's camera), and the address itself
    ColumnLayout {
        visible: view.sidecarAvailable && view.sidecar.on === true && !view.sidecarClient
        Layout.fillWidth: true
        spacing: FiliTheme.space2
        Rectangle {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: FiliTheme.space1
            implicitWidth: 148
            implicitHeight: 148
            radius: FiliTheme.radiusControl
            // Always white: a QR code needs its light margin, in dark mode too
            color: "#ffffff"
            Image {
                objectName: "sidecar-qr"
                anchors { fill: parent; margins: FiliTheme.space1 }
                source: view.sidecar.qr ? "file://" + view.sidecar.qr : ""
                sourceSize { width: 280; height: 280 }
                smooth: false
                fillMode: Image.PreserveAspectFit
            }
        }
        Text {
            text: FiliI18n.tr("Scan the code with the device, or open this address in its browser:")
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            color: FiliTheme.ardoise
            Layout.fillWidth: true
            font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
        }
        Text {
            objectName: "sidecar-url"
            text: (view.sidecar.url ?? "").replace(/#.*/, "")
            elide: Text.ElideMiddle
            horizontalAlignment: Text.AlignHCenter
            color: FiliTheme.brume
            Layout.fillWidth: true
            font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
        }
    }
    // A device is there: its name, and Disconnect (sends it away and changes the code)
    PanelButton {
        objectName: "sidecar-device"
        visible: view.sidecarAvailable && view.sidecarClient !== null
        glyph: "\uf10a"
        label: view.sidecarClient ? (view.sidecarClient.name || view.sidecarClient.address || "") : ""
        detail: view.sidecarClient && !view.sidecarClient.connected ? FiliI18n.tr("Connecting…") : FiliI18n.tr("Disconnect")
        onClicked: view.sidecarRun("disconnect")
    }
}
