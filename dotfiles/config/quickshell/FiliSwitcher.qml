pragma Singleton
// fili-switcher: window switcher like Cmd+Tab on the Mac and Alt+Tab on Windows. niri binds Mod+Tab / Alt+Tab to
// `fili-shell switcher next` (Shift: prev; Mod+grave: the windows of the current application only, `next app`): the first
// press opens it on the previous window (the most recently used after the current one), every other press walks one window
// further, and releasing Mod / Alt goes there. One icon per window (application icon, which tells more than a thumbnail),
// most recently used first; the name of the application and the title of the chosen window under the row. Arrows and
// H / L move (J / K or up / down across rows), Enter goes, Escape cancels, a click goes. A quick tap switches at once: the panel only appears after a short delay.
// The overlay takes the keyboard to see the release. On a quick tap the key is up before the overlay has the keyboard, so
// while it is open the switcher also asks bar-stats whether Mod / Alt is still held (`info mods`, a one-shot read of the
// keyboards' key state) and goes as soon as it is not. Without that answer (no access to the keyboards, no bar-stats) the
// switch happens by itself after a moment without a key (see the idle timer), so the keyboard is never kept.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs.bar

Singleton {
    id: sw
    property bool open: false
    // The panel is drawn (after the delay); before that the overlay is there only to see the release
    property bool shown: false
    property int current: 0
    // Windows of the current application only (Mod+grave)
    property bool sameApp: false
    // Windows at the opening, most recently used first (the list does not move while it is open)
    property var items: []
    // bar-stats answered whether the keys are held: the idle fallback is not needed
    property bool modsKnown: false

    readonly property int iconSize: 56
    readonly property int cell: 80

    // Display that has the focus: the switcher opens there
    readonly property string output: {
        const wsId = Niri.focused?.workspace_id ?? -1;
        const ws = Niri.workspaces.find(w => w.id === wsId) ?? Niri.workspaces.find(w => w.is_focused);
        return ws ? ws.output : "";
    }

    // Windows by recent use (Niri.focusSeq), the focused one first
    function recent(appOnly) {
        let list = Object.values(Niri.windows);
        const focused = Niri.focused;
        if (appOnly && focused)
            list = list.filter(w => (w.app_id ?? "") === (focused.app_id ?? ""));
        const seq = id => id === Niri.focusedId ? Infinity : (Niri.focusSeq[id] ?? 0);
        list.sort((a, b) => seq(b.id) - seq(a.id) || a.id - b.id);
        return list.map(w => ({
                    id: w.id,
                    appId: w.app_id ?? "",
                    name: TaskbarLayout.appName(w.app_id ?? "") || w.app_id || "?",
                    title: w.title ?? "",
                    icon: TaskbarLayout.appIcon(w.app_id ?? ""),
                    urgent: !!w.is_urgent,
                    minimized: Niri.workspaces.find(x => x.id === w.workspace_id)?.name === TaskbarLayout.minimizedName
                }));
    }

    // next | prev, with "app" for the windows of the current application only
    function step(dir, appOnly) {
        if (!open) {
            const list = recent(appOnly === true);
            if (list.length === 0)
                return;
            FiliShell.popupOpened("switcher");
            FiliTooltip.hide();
            items = list;
            sameApp = appOnly === true;
            current = 0;
            open = true;
            shown = false;
            modsKnown = false;
            delay.restart();
            poll.restart();
        }
        move(dir === "prev" ? -1 : 1);
    }
    function move(d) {
        if (items.length > 0)
            current = (current + d + items.length) % items.length;
        if (!modsKnown)
            idle.restart();
    }
    // Answer of bar-stats: {held: true|false|null}
    function mods(data) {
        if (!open || data?.held === null || data?.held === undefined)
            return;
        modsKnown = true;
        idle.stop();
        if (data.held === false)
            commit();
    }
    function commit() {
        const w = items[current];
        close();
        if (w?.minimized)
            // Back to its workspace and column, not a focus on the hidden workspace
            FiliTheme.run(FiliTheme.bin + "/fili-window restore " + Number(w.id));
        else if (w && w.id !== Niri.focusedId)
            Niri.action("focus-window", "--id", String(w.id));
    }
    function go(i) {
        current = i;
        commit();
    }
    function close() {
        open = false;
        shown = false;
        items = [];
        delay.stop();
        idle.stop();
        poll.stop();
    }

    Timer {
        id: delay
        // Below this a Mod+Tab tap switches without anything showing (back and forth between two windows)
        interval: 120
        onTriggered: sw.shown = true
    }
    Timer {
        id: idle
        // No key for this long: the release was missed (or came before the overlay took the keyboard), go to the window
        interval: 1500
        onTriggered: sw.commit()
    }
    Timer {
        id: poll
        // Is Mod / Alt still held? (a few microseconds in bar-stats, only while the switcher is open)
        interval: 40
        repeat: true
        triggeredOnStart: true
        onTriggered: FiliShell.request("info mods")
    }
    Connections {
        target: FiliShell
        function onPopupOpened(who) {
            if (who !== "switcher")
                sw.close();
        }
        function onInfo(topic, data) {
            if (topic === "mods")
                sw.mods(data);
        }
    }

    PanelWindow {
        id: win
        visible: sw.open && !FiliTheme.testing
        screen: Quickshell.screens.find(s => s.name === sw.output) ?? Quickshell.screens[0] ?? null
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "fili-switcher"
        WlrLayershell.keyboardFocus: sw.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        color: "transparent"

        // While it is open niri's own shortcuts are held back (Mod+arrows, Mod+H/L would move the windows behind it):
        // every key reaches the switcher, Mod+Tab included (Keys below)
        ShortcutInhibitor {
            window: win
            enabled: sw.open
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: sw.close()
        }
        FocusScope {
            id: keys
            anchors.fill: parent
            focus: true
            Keys.onPressed: e => {
                if (e.key === Qt.Key_Escape)
                    sw.close();
                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter)
                    sw.commit();
                else if (e.key === Qt.Key_Left || e.key === Qt.Key_H || e.key === Qt.Key_Backtab)
                    sw.move(-1);
                else if (e.key === Qt.Key_Right || e.key === Qt.Key_L || e.key === Qt.Key_Tab)
                    sw.move(1);
                else if (e.key === Qt.Key_QuoteLeft || e.key === Qt.Key_Dead_Grave || e.key === Qt.Key_AsciiTilde)
                    sw.move(e.modifiers & Qt.ShiftModifier ? -1 : 1);
                // Several rows: up and down change row
                else if (e.key === Qt.Key_Up || e.key === Qt.Key_K)
                    sw.move(box.rows > 1 ? -box.perRow : -1);
                else if (e.key === Qt.Key_Down || e.key === Qt.Key_J)
                    sw.move(box.rows > 1 ? box.perRow : 1);
                else if (!sw.modsKnown)
                    idle.restart();
                e.accepted = true;
            }
            // Releasing Mod or Alt (held to open it) goes to the chosen window
            Keys.onReleased: e => {
                if ([Qt.Key_Alt, Qt.Key_AltGr, Qt.Key_Meta, Qt.Key_Super_L, Qt.Key_Super_R].indexOf(e.key) >= 0)
                    sw.commit();
                e.accepted = true;
            }

            Rectangle {
                id: box
                visible: sw.shown
                anchors.centerIn: parent
                // As many icons per row as the screen allows, then more rows
                readonly property int perRow: Math.max(1, Math.min(sw.items.length, Math.floor((parent.width * 0.8 - 2 * FiliTheme.space4) / sw.cell)))
                readonly property int rows: Math.ceil(sw.items.length / perRow)
                width: perRow * sw.cell + 2 * FiliTheme.space4
                height: rows * sw.cell + FiliTheme.space2 + label.implicitHeight + 2 * FiliTheme.space4
                color: FiliTheme.nuit
                border { color: FiliTheme.border; width: FiliTheme.borderWidth }
                radius: FiliTheme.radiusWindow
                FiliCardDecor {}
                MouseArea { anchors.fill: parent }

                Grid {
                    id: grid
                    objectName: "switcher-grid"
                    anchors { top: parent.top; horizontalCenter: parent.horizontalCenter; topMargin: FiliTheme.space4 }
                    columns: box.perRow
                    Repeater {
                        model: sw.items
                        delegate: Item {
                            id: cell
                            required property var modelData
                            required property int index
                            readonly property bool selected: index === sw.current
                            width: sw.cell
                            height: sw.cell
                            Rectangle {
                                anchors { fill: parent; margins: 2 }
                                radius: FiliTheme.radiusControl * 2
                                color: cell.selected ? FiliTheme.alpha(FiliTheme.voile, 0.28) : area.containsMouse ? FiliTheme.nuit3 : "transparent"
                                border { color: cell.selected ? FiliTheme.voile : "transparent"; width: FiliTheme.borderWidth }
                            }
                            Image {
                                id: icon
                                anchors.centerIn: parent
                                width: sw.iconSize
                                height: sw.iconSize
                                sourceSize: Qt.size(sw.iconSize, sw.iconSize)
                                fillMode: Image.PreserveAspectFit
                                source: cell.modelData.icon
                                opacity: cell.modelData.minimized ? 0.55 : 1
                                visible: status === Image.Ready
                            }
                            // No icon in the theme: the first letter of the application
                            Text {
                                anchors.centerIn: parent
                                visible: !icon.visible
                                text: cell.modelData.name.charAt(0).toUpperCase()
                                color: FiliTheme.brume
                                font { family: FiliTheme.font; pixelSize: sw.iconSize * 0.6; weight: FiliTheme.weightAccent }
                            }
                            // Window asking for attention: a dot (and the word under the row when it is chosen)
                            Rectangle {
                                visible: cell.modelData.urgent
                                width: 10
                                height: 10
                                radius: 5
                                color: FiliTheme.cendre
                                anchors { top: parent.top; right: parent.right; margins: FiliTheme.space2 }
                            }
                            MouseArea {
                                id: area
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: sw.go(cell.index)
                            }
                        }
                    }
                }
                // Application and title of the chosen window
                Text {
                    id: label
                    objectName: "switcher-label"
                    anchors { top: grid.bottom; topMargin: FiliTheme.space2; left: parent.left; right: parent.right; leftMargin: FiliTheme.space4; rightMargin: FiliTheme.space4 }
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    readonly property var item: sw.items[sw.current]
                    text: item ? item.name + (item.title && item.title !== item.name ? "  ·  " + item.title : "") + (item.urgent ? "  ·  " + FiliI18n.tr("needs attention") : "") : ""
                    color: FiliTheme.brume
                    font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                }
            }
        }
    }
}
