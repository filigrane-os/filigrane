pragma Singleton
// fili-osd: small on-screen display (modal HUD) for the volume, the screen brightness and the keyboard backlight.
// The keys of niri call `fili-shell osd KIND ACTION [fine]`; the change is made here, then the new level is shown for a moment.
//   KIND: volume | brightness | keyboard      ACTION: up | down      (volume also: mute = toggle)
// A coarse step by default (so a long press gets somewhere quickly); with Alt held ("fine") the step is small.
// Several presses (key repeat) queue up and run one after the other, so no step is lost.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Singleton {
    id: osd
    // Steps in percent: [coarse, fine]
    readonly property var steps: ({ volume: [10, 2], brightness: [8, 1], keyboard: [20, 5] })

    property string kind: "volume"
    property int level: 0
    property bool muted: false
    // Own flag, not hide.running: Timer.restart() flips running off and on, which made the window blink
    property bool open: false
    property var queue: []

    // Shell command of an action: changes the level, then prints "KIND PERCENT MUTED" (MUTED = 0|1)
    function script(k, action, fine) {
        const st = steps[k]?.[fine ? 1 : 0];
        const sign = action === "down" ? "-" : "+";
        if (k === "volume") {
            const sink = "@DEFAULT_AUDIO_SINK@";
            const change = action === "mute" ? "wpctl set-mute " + sink + " toggle"
                : (action === "up" ? "wpctl set-mute " + sink + " 0; " : "") + "wpctl set-volume " + sink + " " + st + "%" + sign + " -l 1.0";
            return change + "; wpctl get-volume " + sink + " | awk '{ printf \"volume %d %d\\n\", $2 * 100 + 0.5, ($3 == \"[MUTED]\") }'";
        }
        if (k === "brightness")
            return "brightnessctl -m -n -d intel_backlight set " + st + "%" + sign + " | awk -F, '{ printf \"brightness %d 0\\n\", $4 }'; "
                + FiliTheme.bin + "/fili-shell bar refresh 23";
        if (k === "keyboard")
            return "brightnessctl -m -d '*kbd_backlight' set " + st + "%" + sign + " | awk -F, '{ printf \"keyboard %d 0\\n\", $4 }'";
        return "";
    }

    function step(k, action, fine) {
        const s = script(k, action, fine);
        if (!s || FiliTheme.testing)
            return;
        if (queue.length < 30)
            queue = queue.concat([s]);
        next();
    }
    function next() {
        if (worker.running || queue.length === 0)
            return;
        worker.command = ["sh", "-c", queue[0]];
        queue = queue.slice(1);
        worker.running = true;
    }
    // "KIND PERCENT MUTED" -> shows the level
    function show(line) {
        const m = /^(volume|brightness|keyboard) (\d+) ([01])$/.exec(line.trim());
        if (!m)
            return;
        kind = m[1];
        level = Math.max(0, Math.min(100, parseInt(m[2])));
        muted = m[3] === "1";
        open = true;
        hide.restart();
    }

    Process {
        id: worker
        stdout: SplitParser { onRead: line => osd.show(line) }
        onExited: osd.next()
    }
    Timer {
        id: hide
        interval: 1400
        onTriggered: osd.open = false
    }

    // Glyph of the shown kind (Material Design icons of the Nerd Font)
    readonly property string glyph: String.fromCodePoint(kind === "brightness" ? 0xf00df
        : kind === "keyboard" ? 0xf030c
        : muted || level === 0 ? 0xf0581 : level < 34 ? 0xf057f : level < 67 ? 0xf0580 : 0xf057e)

    PanelWindow {
        visible: osd.open && !FiliTheme.testing
        anchors { bottom: true }
        margins.bottom: 96
        implicitWidth: 260
        implicitHeight: 64
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "fili-osd"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        color: "transparent"
        mask: Region {}

        Rectangle {
            anchors.fill: parent
            color: FiliTheme.nuit
            border { color: FiliTheme.border; width: FiliTheme.borderWidth }
            radius: FiliTheme.radiusWindow
            RowLayout {
                anchors { fill: parent; margins: FiliTheme.space4 }
                spacing: FiliTheme.space3
                Text {
                    Layout.preferredWidth: 32
                    horizontalAlignment: Text.AlignHCenter
                    text: osd.glyph
                    color: osd.muted ? FiliTheme.ardoise : FiliTheme.voile
                    font { family: FiliTheme.font; pixelSize: 26 }
                }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 6
                    radius: 3
                    color: FiliTheme.border
                    Rectangle {
                        width: parent.width * (osd.muted ? 0 : osd.level) / 100
                        height: parent.height
                        radius: 3
                        color: FiliTheme.voile
                    }
                }
                Text {
                    Layout.preferredWidth: 40
                    horizontalAlignment: Text.AlignRight
                    text: osd.muted ? "—" : osd.level + "%"
                    color: FiliTheme.brume
                    font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                }
            }
        }
    }
}
