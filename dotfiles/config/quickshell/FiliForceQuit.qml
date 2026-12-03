pragma Singleton
// fili-force-quit: "Force Quit Applications" window in the middle of the screen, like Cmd+Option+Esc on the Mac
// (Mod+Alt+Escape, `fili-shell forcequit`). Lists the running applications (one row per process that owns
// windows, from niri) and the fili-shell itself (Quickshell: it restarts by itself, see niri's spawn-at-startup loop).
// ↑ ↓ choose, Enter or "Force Quit" asks to confirm, Enter again kills the process (SIGKILL, like the Mac: unsaved
// changes are lost); Escape cancels the confirmation, then closes. Nothing runs while the window is closed.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.bar
import qs.controls

Singleton {
    id: fq
    property bool open: false
    property int current: 0
    // The row waiting for the confirmation (null = list mode)
    property var confirming: null
    property int shellPid: 0

    // One row per process owning windows, sorted by name, then the fili-shell
    readonly property var apps: {
        const byPid = {};
        for (const w of Object.values(Niri.windows)) {
            if (!w.pid || w.pid === shellPid)
                continue;
            const a = byPid[w.pid] ?? (byPid[w.pid] = { pid: w.pid, appId: w.app_id ?? "", windows: 0, title: w.title ?? "" });
            a.windows += 1;
        }
        const list = Object.values(byPid).map(a => ({
                    pid: a.pid,
                    name: TaskbarLayout.appName(a.appId) || a.title || String(a.pid),
                    icon: TaskbarLayout.appIcon(a.appId),
                    detail: a.windows > 1 ? FiliI18n.tr("%1 windows", a.windows) : "",
                    shell: false
                }));
        list.sort((x, y) => x.name.localeCompare(y.name));
        if (shellPid > 0)
            list.push({ pid: shellPid, name: FiliI18n.tr("Filigrane shell"), icon: "", detail: FiliI18n.tr("restarts by itself"), shell: true });
        return list;
    }
    onAppsChanged: current = Math.max(0, Math.min(current, apps.length - 1))

    function show() {
        FiliShell.popupOpened("forcequit");
        FiliPanel.close();
        confirming = null;
        current = 0;
        if (shellPid === 0 && !FiliTheme.testing) {
            pidReader.running = false;
            pidReader.running = true;
        }
        open = true;
    }
    function toggle() {
        if (open)
            close();
        else
            show();
    }
    function close() {
        open = false;
        confirming = null;
    }
    function move(d) {
        if (confirming === null && apps.length > 0)
            current = (current + d + apps.length) % apps.length;
    }
    // First step: ask; second step (confirm()): kill
    function ask(i) {
        if (i >= 0 && i < apps.length) {
            current = i;
            confirming = apps[i];
        }
    }
    function confirm() {
        const a = confirming;
        if (!a)
            return;
        const cmd = ["kill", "-KILL", String(a.pid)];
        close();
        if (FiliTheme.testing)
            FiliTheme.ran = FiliTheme.ran.concat([cmd.join(" ")]);
        else
            Quickshell.execDetached(cmd);
    }
    function back() {
        if (confirming !== null)
            confirming = null;
        else
            close();
    }

    // Pid of the fili-shell: the parent of a shell started by it
    Process {
        id: pidReader
        command: ["sh", "-c", "echo $PPID"]
        stdout: StdioCollector {
            onStreamFinished: fq.shellPid = parseInt(text) || 0
        }
    }
    Connections {
        target: FiliShell
        function onPopupOpened(who) {
            if (who !== "forcequit")
                fq.close();
        }
    }

    PanelWindow {
        visible: fq.open && !FiliTheme.testing
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "fili-force-quit"
        WlrLayershell.keyboardFocus: fq.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        color: "#99101419"

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: fq.close()
        }
        FocusScope {
            anchors.fill: parent
            focus: true
            Keys.onEscapePressed: fq.back()
            Keys.onUpPressed: fq.move(-1)
            Keys.onDownPressed: fq.move(1)
            Keys.onReturnPressed: fq.confirming !== null ? fq.confirm() : fq.ask(fq.current)
            Keys.onEnterPressed: fq.confirming !== null ? fq.confirm() : fq.ask(fq.current)

            Rectangle {
                anchors.centerIn: parent
                width: 440
                height: col.implicitHeight + 2 * FiliTheme.space5
                color: FiliTheme.nuit
                border { color: FiliTheme.border; width: FiliTheme.borderWidth }
                radius: FiliTheme.radiusWindow
                MouseArea { anchors.fill: parent }

                ColumnLayout {
                    id: col
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: FiliTheme.space5 }
                    spacing: FiliTheme.space3

                    Text {
                        Layout.fillWidth: true
                        text: FiliI18n.tr("Force Quit Applications")
                        color: FiliTheme.brume
                        font { family: FiliTheme.font; pixelSize: FiliTheme.size; weight: FiliTheme.weightAccent }
                    }
                    Text {
                        Layout.fillWidth: true
                        text: FiliI18n.tr("If an application doesn't respond for a while, select its name and click Force Quit.")
                        color: FiliTheme.brume2
                        wrapMode: Text.WordWrap
                        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeList }
                    }

                    // List of the applications
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: Math.min(fq.apps.length, 9) * 32 + 2
                        color: FiliTheme.nuitProfond
                        border { color: FiliTheme.border; width: FiliTheme.borderWidth }
                        radius: FiliTheme.radiusControl
                        clip: true
                        ListView {
                            id: list
                            anchors { fill: parent; margins: 1 }
                            model: fq.apps
                            currentIndex: fq.current
                            boundsBehavior: Flickable.StopAtBounds
                            onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                            delegate: Rectangle {
                                id: row
                                required property var modelData
                                required property int index
                                readonly property bool selected: index === fq.current
                                width: list.width
                                height: 32
                                color: selected ? FiliTheme.alpha(FiliTheme.voile, 0.22) : rowArea.containsMouse ? FiliTheme.nuit3 : "transparent"
                                RowLayout {
                                    anchors { fill: parent; leftMargin: FiliTheme.space2; rightMargin: FiliTheme.space3 }
                                    spacing: FiliTheme.space2
                                    Image {
                                        Layout.preferredWidth: 20
                                        Layout.preferredHeight: 20
                                        sourceSize: Qt.size(20, 20)
                                        fillMode: Image.PreserveAspectFit
                                        source: row.modelData.shell ? "file://" + Quickshell.env("HOME") + "/.local/share/filigrane/filigrane-" + (FiliTheme.light ? "couleur" : "sombre") + ".svg" : row.modelData.icon
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: row.modelData.name
                                        color: FiliTheme.brume
                                        elide: Text.ElideRight
                                        font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                                    }
                                    Text {
                                        Layout.maximumWidth: 220
                                        text: row.modelData.detail
                                        visible: text !== ""
                                        color: FiliTheme.brume2
                                        elide: Text.ElideRight
                                        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
                                    }
                                }
                                MouseArea {
                                    id: rowArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: if (fq.confirming === null) fq.current = row.index
                                    onDoubleClicked: if (fq.confirming === null) fq.ask(row.index)
                                }
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: fq.apps.length === 0
                        text: FiliI18n.tr("No application is running.")
                        color: FiliTheme.brume2
                        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeList }
                    }

                    // Confirmation, in place of the buttons' hint
                    Text {
                        Layout.fillWidth: true
                        visible: fq.confirming !== null
                        text: fq.confirming ? FiliI18n.tr("Do you want to force “%1” to quit? Its unsaved changes will be lost.", fq.confirming.name) : ""
                        color: FiliTheme.cendre
                        wrapMode: Text.WordWrap
                        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeList }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: FiliTheme.space2
                        Item { Layout.fillWidth: true }
                        PanelButton {
                            objectName: "forcequit-cancel"
                            Layout.fillWidth: false
                            implicitWidth: 110
                            label: FiliI18n.tr("Cancel")
                            onClicked: fq.back()
                        }
                        PanelButton {
                            objectName: "forcequit-kill"
                            Layout.fillWidth: false
                            implicitWidth: 130
                            label: FiliI18n.tr("Force Quit")
                            sel: true
                            dim: fq.apps.length === 0
                            onClicked: fq.confirming !== null ? fq.confirm() : fq.ask(fq.current)
                        }
                    }
                }
            }
        }
    }
}
