// fili-taskbar: the taskbar, one per screen (bottom edge by default, TaskbarLayout): every window of the screen, grouped by
// workspace in the order niri lays them out (columns left to right), so that one glance tells what runs where and one click
// goes there, whatever the workspace. Click: focus the window; middle click: close it; right click: menu (close, screen). A merged icon (several windows of one
// application) and a folded workspace open the list of their windows. Hover: fili-tooltip.
// Like the fili-bar it squeezes itself, per screen, one level at a time while its row does not fit (TaskbarLayout.groups for
// the levels), and goes back as soon as there is room again.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Wayland
import qs

PanelWindow {
    id: win
    required property var modelData
    screen: modelData
    readonly property string edge: TaskbarLayout.edge
    // On the left or the right: a narrow column (one icon over its number per window); the corner shared with the fili-bar is
    // left to it (margins), so the two bars never overlap
    readonly property bool vertical: TaskbarLayout.vertical
    anchors {
        top: edge === "top" || vertical
        bottom: edge === "bottom" || vertical
        left: edge === "left" || !vertical
        right: edge === "right" || !vertical
    }
    margins {
        top: vertical && FiliTheme.barEdge === "top" ? FiliTheme.barThickness : 0
        bottom: vertical && FiliTheme.barEdge === "bottom" ? FiliTheme.barThickness : 0
        left: !vertical && FiliTheme.barEdge === "left" ? FiliTheme.barThickness : 0
        right: !vertical && FiliTheme.barEdge === "right" ? FiliTheme.barThickness : 0
    }
    // Automatic hiding ([taskbar] autohide): a thin strip on the edge that takes no room; the pointer on it, the hint mode, a
    // list or a menu open, or the moment after the pointer left (the timer) show the bar
    readonly property bool autohide: TaskbarLayout.autohide
    readonly property bool shown: !autohide || hinting || hov.hovered || leave.running || FiliShell.identify || listWins.length > 0 || menuItems.length > 0 || (FiliPanel.open && FiliPanel.hang !== "")
    HoverHandler {
        id: hov
        onHoveredChanged: if (!hovered) leave.restart()
    }
    Timer {
        id: leave
        interval: 600
    }
    implicitHeight: vertical ? 0 : shown ? FiliTheme.taskbarHeight : 2
    implicitWidth: vertical ? (shown ? FiliTheme.taskbarWidth : 2) : 0
    exclusionMode: autohide ? ExclusionMode.Ignore : ExclusionMode.Auto
    // Transparent window, background drawn by a rectangle: the surface needs its alpha channel from the start
    color: "transparent"
    Rectangle {
        objectName: "taskbar-fill"
        z: -3
        anchors.fill: parent
        color: win.shown ? Qt.alpha(FiliTheme.nuit, TaskbarLayout.alpha) : FiliTheme.toned(FiliTheme.taskbarTone, "hover")
    }
    visible: !FiliTheme.testing
    WlrLayershell.namespace: "fili-taskbar"
    // Hint mode: the bar of the display that has the focus takes the keyboard until the digits are given
    readonly property bool hinting: TaskbarHint.active && TaskbarHint.output === modelData.name
    WlrLayershell.keyboardFocus: hinting ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    onHintingChanged: if (hinting) keys.forceActiveFocus()
    Item {
        id: keys
        objectName: "taskbar-keys"
        focus: true
        Keys.onPressed: e => {
            if (!TaskbarHint.active)
                return;
            if (e.key === Qt.Key_Escape)
                TaskbarHint.cancel();
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter)
                TaskbarHint.commit();
            else if (e.key === Qt.Key_Backspace)
                TaskbarHint.erase();
            else
                TaskbarHint.type(e.text);
            e.accepted = true;
        }
        // Releasing Mod or Shift (the keys held to start the mode; Alt for the keypad) goes to the window
        Keys.onReleased: e => {
            if (TaskbarHint.active && [Qt.Key_Shift, Qt.Key_Alt, Qt.Key_AltGr, Qt.Key_Meta, Qt.Key_Super_L, Qt.Key_Super_R].indexOf(e.key) >= 0) {
                if (TaskbarHint.typed === "")
                    TaskbarHint.cancel();
                else
                    TaskbarHint.commit();
            }
            e.accepted = true;
        }
    }

    // Squeeze level and the width of the row measured at each level (tests drive the level by hand unless they ask for the measure)
    property int level: 0
    property var seen: []
    property string seenStamp: ""
    property bool measure: !FiliTheme.testing
    // Hint mode: one icon per window, no title, nothing merged or folded (the numbers name the windows)
    readonly property var groups: TaskbarLayout.groups(modelData.name, Niri.workspaces, Niri.windows, Niri.focusedId, TaskbarHint.active ? Math.min(level, 1) : level, TaskbarHint.active)
    // The row, left to right: every workspace of the screen (empty ones too; on a single screen only those in use), each its number then its windows (its group);
    // the minimized windows of unknown origin come last, without a number
    readonly property var segments: {
        const out = Niri.workspaces.filter(w => w.output === modelData.name && w.name !== TaskbarLayout.minimizedName).filter(w => !Niri.singleScreen || w.is_active || groups.some(g => g.id === w.id)).sort(TaskbarLayout.wsOrder)
            .map(ws => Object.assign({ id: ws.id, folded: false, entries: [], wins: [], count: 0 }, groups.find(g => g.id === ws.id), { ws: ws }));
        return out.concat(groups.filter(g => g.minimized).map(g => Object.assign({}, g, { ws: null })));
    }
    // Ground of a workspace: faint when it is the active one, full while Mod is held
    function wsGround(ws) {
        return ws?.is_active === true ? Qt.alpha(FiliTheme.toned(FiliTheme.taskbarTone, "hover"), TaskbarHint.held !== "" ? 1 : 0.5) : "transparent";
    }
    // Width the titles may take at levels 0 and 1: they shrink to share the room, down to titleMerge before the windows of
    // an application merge (level 1), down to titleMin before the titles are dropped (level 2), and grow back up to titleMax
    // when there is room again
    readonly property int titleMax: 180
    readonly property int titleMerge: 120
    readonly property int titleMin: 64
    function titleFloor(lvl) {
        return lvl === 0 && !TaskbarHint.active ? titleMerge : titleMin;
    }
    property int titleCap: titleMax
    // Natural widths of the titles shown in the row
    function titleWidths(item, out) {
        for (const c of item.children) {
            if (c.titleShown === true)
                out.push(c.titleNatural);
            else if (c.children && c.children.length > 0)
                titleWidths(c, out);
        }
        return out;
    }
    // Largest cap (floor..titleMax) with which the titles fit in the budget
    function capFor(nat, budget, floor) {
        const total = cap => nat.reduce((t, w) => t + Math.min(w, cap), 0);
        if (total(titleMax) <= budget)
            return titleMax;
        let lo = floor, hi = titleMax;
        while (hi - lo > 1) {
            const mid = (lo + hi) >> 1;
            if (total(mid) <= budget)
                lo = mid;
            else
                hi = mid;
        }
        return lo;
    }
    function fit() {
        if (!measure || width <= 0 || height <= 0) {
            if (level !== 0)
                level = 0;
            if (titleCap !== titleMax)
                titleCap = titleMax;
            return;
        }
        const avail = (vertical ? height : width) - 2 * FiliTheme.space1;
        let row = vertical ? rowItem.implicitHeight : rowItem.implicitWidth;
        // Widths measured at the other levels belong to the windows of that time: forget them when the windows change
        // (moved from or to another screen, opened, closed), or the bar would stay squeezed with room to spare
        const stamp = groups.map(g => g.id + ":" + g.wins.map(w => w.id).join(",")).join("|");
        if (stamp !== seenStamp) {
            seenStamp = stamp;
            seen = [];
        }
        const s = seen.slice();
        s[level] = row;
        if (level <= 1 && !vertical) {
            const nat = titleWidths(rowItem, []);
            const sum = cap => nat.reduce((t, w) => t + Math.min(w, cap), 0);
            const fixed = row - sum(titleCap);
            const floor = titleFloor(level);
            // The narrowest titles allowed at this level are what going back down to it needs to know
            s[level] = fixed + sum(floor);
            const cap = capFor(nat, avail - fixed, floor);
            if (cap !== titleCap) {
                titleCap = cap;
                settle.restart();
                seen = s;
                return;
            }
        }
        seen = s;
        const next = TaskbarLayout.nextLevel(level, avail, row, s);
        if (next !== level) {
            level = next;
            settle.restart();
        }
    }
    // Measured after the layout settled, not on every change of the windows
    Timer {
        id: settle
        interval: 150
        onTriggered: win.fit()
    }
    onWidthChanged: settle.restart()
    onHeightChanged: settle.restart()
    onGroupsChanged: settle.restart()

    // List of the windows of a merged icon or a folded workspace: opens beside the item, closes on a choice, on a click
    // elsewhere in the shell and as soon as the focus changes
    property var listWins: []
    function openList(item, wins) {
        FiliTooltip.hide();
        FiliShell.popupOpened("taskbar");
        place(item);
        listWins = wins;
    }
    // Middle of the item the menu or the list hangs from, in the bar window
    property point popupAt: Qt.point(0, 0)
    function place(item) {
        if (item)
            popupAt = item.mapToItem(null, item.width / 2, item.height / 2);
    }
    function closeList() {
        listWins = [];
        menuItems = [];
    }
    // Menu of a workspace (right click on its label or its number): [{ text, cmd }], cmd = niri action(s)
    // run on the display of the workspace once it has the focus (move-workspace-up/down act on the focused workspace)
    property var menuItems: []
    function openMenu(item, ws) {
        FiliTooltip.hide();
        FiliShell.popupOpened("taskbar");
        const at = "focus-workspace " + ws.idx;
        const items = [{ text: FiliI18n.tr("Go to the workspace"), cmd: at }];
        if (Niri.focusedId !== null && Niri.focused?.workspace_id !== ws.id)
            items.push({ text: FiliI18n.tr("Move the focused window here"), cmd: "move-window-to-workspace --window-id " + Niri.focusedId + " " + ws.idx });
        items.push({ text: FiliI18n.tr("Move up"), cmd: at + " && niri msg action move-workspace-up" });
        items.push({ text: FiliI18n.tr("Move down"), cmd: at + " && niri msg action move-workspace-down" });
        for (const s of Quickshell.screens)
            if (s.name !== ws.output)
                items.push({ text: FiliI18n.tr("Send to %1").replace("%1", s.name), cmd: at + " && niri msg action move-workspace-to-monitor " + s.name });
        listWins = [];
        place(item);
        menuItems = items.map(i => Object.assign(i, { output: ws.output }));
    }
    // Menu of a task (right click on its icon): close its windows, move them to another screen, or make the application always open on a
    // given screen (fili-app-output set / forget, niri window rule open-on-output). The saved screen is read first
    // (connector name, "" = none) so that the menu shows a check mark on it.
    property var taskPending: null
    function openTaskMenu(item, entry) {
        FiliTooltip.hide();
        FiliShell.popupOpened("taskbar");
        listWins = [];
        menuItems = [];
        const app = entry.app_id ?? "";
        place(item);
        taskPending = { item, entry };
        if (FiliTheme.testing || app === "") {
            showTaskMenu("");
            return;
        }
        savedOutput.command = ["sh", "-c", 'mon=$(' + FiliTheme.bin + '/fili-app-output list | awk -F"\t" -v a="$1" \'$1==a{print $2}\'); [ -n "$mon" ] && niri msg --json outputs | jq -r --arg m "$mon" \'to_entries[] | select("\(.value.make) \(.value.model) \(.value.serial // "Unknown")" == $m) | .key\'', "sh", app];
        savedOutput.running = true;
    }
    function showTaskMenu(saved) {
        const t = taskPending;
        if (!t)
            return;
        taskPending = null;
        const app = t.entry.app_id ?? "";
        const q = v => "'" + String(v).replace(/'/g, "") + "'";
        const items = [];
        const here = Niri.workspaces.find(w => w.id === t.entry.wins[0].workspace_id)?.output ?? win.modelData.name;
        for (const s of Quickshell.screens)
            if (s.name !== here)
                items.push({ text: FiliI18n.tr("Move to %1").replace("%1", s.name), sh: t.entry.wins.map(w => "niri msg action move-window-to-monitor --id " + Number(w.id) + " " + q(s.name)).join(" && ") });
        if (app !== "") {
            for (const s of Quickshell.screens)
                items.push({ text: (saved === s.name ? "✓ " : "") + FiliI18n.tr("Always open on %1").replace("%1", s.name), sh: 'mon=$(niri msg --json outputs | jq -r --arg c ' + q(s.name) + ' \'.[$c] | "\\(.make) \\(.model) \\(.serial // "Unknown")"\') && ' + FiliTheme.bin + '/fili-app-output set ' + q(app) + ' "$mon"' });
            if (saved !== "")
                items.push({ text: FiliI18n.tr("Open wherever niri decides"), sh: FiliTheme.bin + "/fili-app-output forget " + q(app) });
        }
        // Put aside (fili-window), unless they already are
        if (t.entry.wins.some(w => Niri.workspaces.find(x => x.id === w.workspace_id)?.name !== TaskbarLayout.minimizedName))
            items.push({ text: FiliI18n.tr("Minimize"), sh: t.entry.wins.map(w => FiliTheme.bin + "/fili-window minimize " + Number(w.id)).join(" && ") });
        // Close, last: the windows of this icon, then every window of the application when it has others elsewhere
        const close = wins => wins.map(w => "niri msg action close-window --id " + Number(w.id)).join("; ");
        const wins = t.entry.wins;
        items.push({ text: wins.length > 1 ? FiliI18n.tr("Close the %1 windows", wins.length) : FiliI18n.tr("Close"), sh: close(wins) });
        const all = app === "" ? [] : Object.values(Niri.windows).filter(w => w.app_id === app);
        if (all.length > wins.length)
            items.push({ text: FiliI18n.tr("Close all windows (%1)", all.length), sh: close(all) });
        menuItems = items;
    }
    Process {
        id: savedOutput
        stdout: StdioCollector {
            onStreamFinished: win.showTaskMenu(text.trim())
        }
    }
    onMenuItemsChanged: {
        if (menuItems.length > 0)
            FiliShell.identifyBy = modelData.name;
        else if (FiliShell.identifyBy === modelData.name)
            FiliShell.identifyBy = "";
    }
    // Name of the screen, far right (bottom of a column) while a menu or panel of a taskbar is open
    Text {
        objectName: "taskbar-screen-name"
        visible: FiliShell.identify && win.shown
        anchors {
            right: parent.right
            rightMargin: FiliTheme.space2
            verticalCenter: win.vertical ? undefined : parent.verticalCenter
            bottom: win.vertical ? parent.bottom : undefined
            bottomMargin: win.vertical ? FiliTheme.space1 : 0
        }
        width: Math.min(implicitWidth, win.vertical ? win.width - 4 : 200)
        elide: Text.ElideRight
        text: win.modelData.name
        color: FiliTheme.toned(FiliTheme.taskbarTone, "accent")
        font { family: FiliTheme.font; pixelSize: FiliTheme.tbList; weight: FiliTheme.weightAccent }
    }
    Connections {
        target: FiliShell
        function onPopupOpened(who) {
            if (who !== "taskbar")
                win.closeList();
        }
    }
    Connections {
        target: Niri
        function onFocusedIdChanged() { if (Niri.focusedId !== null) win.closeList(); }
    }

    // Click on the background of the bar: closes the list and the panels
    MouseArea {
        anchors.fill: parent
        z: -1
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onPressed: m => {
            win.closeList();
            FiliShell.popupOpened("");
            if (m.button === Qt.RightButton)
                FiliPanel.openBarMenu(win, m.x, m.y, "taskbar");
        }
    }
    // The last workspace takes all the room left: its ground runs to the end of the bar, a click or the wheel there acts on it
    Rectangle {
        id: rest
        readonly property var ws: win.segments.length > 0 ? win.segments[win.segments.length - 1].ws : null
        objectName: "taskbar-rest"
        z: -1
        visible: win.shown && ws !== null
        x: win.vertical ? 0 : rowItem.x + rowItem.width
        y: win.vertical ? rowItem.y + rowItem.height : 0
        width: win.vertical ? parent.width : Math.max(0, parent.width - x)
        height: win.vertical ? Math.max(0, parent.height - y) : parent.height
        color: win.wsGround(ws)
        property alias hover: restArea
        MouseArea {
            id: restArea
            anchors.fill: parent
            // The right button goes through: menu of the bar
            onClicked: {
                win.closeList();
                FiliShell.popupOpened("");
                Niri.onOutput(win.modelData.name, "focus-workspace " + rest.ws.idx);
            }
            onWheel: w => Niri.stepWorkspace(win.modelData.name, w.angleDelta.y > 0 ? "up" : "down")
        }
    }
    // The room the windows leave: the most useful shortcuts, faint like a watermark, as many as fit whole. The windows
    // come first: nothing while a title is shortened, icons are merged or a workspace is folded. Text only,
    // clicks go through to the ground below. [taskbar] hints = false hides them
    Item {
        id: hints
        objectName: "taskbar-hints"
        // Sets of five: a set gives way to the next every few minutes, and two screens never show the same one
        readonly property var sets: [
            [
                { key: "Super+Space", text: FiliI18n.tr("Menu") },
                { key: "Super+Return", text: FiliI18n.tr("Terminal") },
                { key: "Super+E", text: FiliI18n.tr("Files") },
                { key: "Super+Tab", text: FiliI18n.tr("Windows") },
                { key: "Super+K", text: FiliI18n.tr("All shortcuts") }
            ],
            [
                { key: "Super+O", text: FiliI18n.tr("Overview") },
                { key: "Super+F", text: FiliI18n.tr("Full width") },
                { key: "Super+W", text: FiliI18n.tr("Tabs") },
                { key: "Super+G", text: FiliI18n.tr("Lay out windows") },
                { key: "Super+L", text: FiliI18n.tr("Lock") }
            ],
            [
                { key: "Super+A", text: FiliI18n.tr("Bar panels") },
                { key: "Shift+Print", text: FiliI18n.tr("Screenshot") },
                { key: "Super+B", text: FiliI18n.tr("Do not disturb") },
                { key: "Super+Shift+N", text: FiliI18n.tr("Capture a thought") },
                { key: "Super+Shift+J", text: FiliI18n.tr("Join the meeting") }
            ],
            [
                { key: "Super+Alt+B", text: FiliI18n.tr("Open a notification") },
                { key: "Super+Shift+M", text: FiliI18n.tr("Minimize") },
                { key: "Super+Ctrl+M", text: FiliI18n.tr("Restore") },
                { key: "Super+P", text: FiliI18n.tr("Displays") },
                { key: "Super+Ctrl+A", text: FiliI18n.tr("Sound") }
            ]
        ]
        property int place: Math.max(0, TaskbarLayout.screens.indexOf(win.screen))
        readonly property var list: sets[(TaskbarLayout.hintTurn + place) % sets.length]
        // Length of the bar (the tests set it: their window is never mapped)
        property real span: win.width
        // Free width after the last window, a margin on each side
        readonly property real room: span - rowItem.x - rowItem.width - 2 * FiliTheme.space3
        // Width of the hints that fit whole
        readonly property real used: {
            let w = 0;
            for (let i = 0; i < hintRep.count; i++) {
                const h = hintRep.itemAt(i);
                if (h && h.x + h.width <= room)
                    w = h.x + h.width;
            }
            return w;
        }
        // Apart from `visible`, which also follows the bar itself (the tests read this)
        readonly property bool wanted: !win.vertical && TaskbarLayout.hints && !FiliShell.identify && !TaskbarHint.active
            && win.level === 0 && win.titleCap === win.titleMax && used > 0
        visible: win.shown && wanted
        // Against the right end of the bar
        x: span - FiliTheme.space3 - used
        width: used
        height: parent.height
        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: FiliTheme.space5
            Repeater {
                id: hintRep
                // A count, not the list: the items stay when the set changes, so their width is followed
                model: 5
                Row {
                    id: hint
                    required property int index
                    readonly property var modelData: hints.list[index]
                    spacing: FiliTheme.space2
                    opacity: x + width <= hints.room ? 1 : 0
                    // The keys, each in its cap, then what they do
                    Row {
                        spacing: FiliTheme.space1
                        Repeater {
                            model: hint.modelData.key.split("+")
                            Rectangle {
                                required property string modelData
                                width: cap.implicitWidth + FiliTheme.space3
                                height: cap.implicitHeight + FiliTheme.space1
                                radius: FiliTheme.radiusControl
                                color: "transparent"
                                border { color: FiliTheme.toned(FiliTheme.taskbarTone, "hover"); width: FiliTheme.borderWidth }
                                Text {
                                    id: cap
                                    anchors.centerIn: parent
                                    text: FiliHotkeys.caps[parent.modelData] ?? parent.modelData
                                    color: FiliTheme.toned(FiliTheme.taskbarTone, "muted")
                                    font { family: FiliTheme.font; pixelSize: FiliTheme.tbList }
                                }
                            }
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: hint.modelData.text
                        color: FiliTheme.toned(FiliTheme.taskbarTone, "muted")
                        font { family: FiliTheme.font; pixelSize: FiliTheme.tbList }
                    }
                }
            }
        }
    }
    // Thin line on the inner edge of the bar (none when the background is transparent)
    Rectangle {
        z: -1
        visible: TaskbarLayout.background !== "transparent"
        x: win.edge === "right" ? 0 : win.edge === "left" ? parent.width - 1 : 0
        y: win.edge === "bottom" ? 0 : win.edge === "top" ? parent.height - 1 : 0
        width: win.vertical ? 1 : parent.width
        height: win.vertical ? parent.height : 1
        color: FiliTheme.toned(FiliTheme.taskbarTone, "hover")
    }

    Grid {
        id: rowItem
        objectName: "taskbar-row"
        visible: win.shown
        // One row of items, or one column of them when the Quai stands on the left or the right
        columns: win.vertical ? 1 : 1000
        anchors {
            left: parent.left
            leftMargin: win.vertical ? 0 : FiliTheme.space1
            top: parent.top
            topMargin: win.vertical ? FiliTheme.space1 : 0
            bottom: win.vertical ? undefined : parent.bottom
            right: win.vertical ? parent.right : undefined
        }
        spacing: 0
        Repeater {
            model: win.segments
            Grid {
                id: grp
                required property var modelData
                required property int index
                objectName: "taskbar-group-" + modelData.id
                // Active workspace: its number and its windows sit on a faint lighter ground; the focused window keeps the full one.
                // While Mod is held it stands out: full ground, number in the accent
                readonly property bool lit: modelData.ws?.is_active === true && TaskbarHint.held !== ""
                readonly property color ground: win.wsGround(modelData.ws)
                columns: win.vertical ? 1 : 1000
                height: win.vertical ? implicitHeight : rowItem.height
                spacing: 0
                // A thin separator between two workspaces
                Item {
                    visible: grp.index > 0
                    width: win.vertical ? FiliTheme.taskbarWidth : 1
                    height: win.vertical ? 9 : grp.height
                    Rectangle {
                        anchors.centerIn: parent
                        width: win.vertical ? 16 : 1
                        height: win.vertical ? 1 : 16
                        color: FiliTheme.toned(FiliTheme.taskbarTone, "hover")
                    }
                }
                // Its number, before its windows, always shown, except while Mod+Shift is held or a window number is typed, so that
                // only one series of digits shows (its place stays reserved: the row does not move). Click goes there, wheel goes to the previous / next, right click opens the
                // menu of the workspace
                Item {
                    id: btn
                    readonly property var ws: grp.modelData.ws
                    visible: ws !== null
                    objectName: ws ? "taskbar-ws-" + ws.id : ""
                    property alias hover: btnHover
                    readonly property string label: ws ? TaskbarLayout.label(ws, Niri.workspaces.some(w => /^[0-9]+$/.test(w.name ?? ""))) : ""
                    height: !visible ? 0 : win.vertical ? FiliTheme.tb(20) : grp.height
                    width: !visible ? 0 : win.vertical ? FiliTheme.taskbarWidth : btnText.implicitWidth + 2 * FiliTheme.pad
                    Rectangle {
                        anchors.fill: parent
                        objectName: "taskbar-ground-ws"
                        color: btnHover.containsMouse ? FiliTheme.toned(FiliTheme.taskbarTone, "hover") : grp.ground
                    }
                    Text {
                        id: btnText
                        objectName: "taskbar-ws-num"
                        opacity: btnHover.containsMouse || (TaskbarHint.held !== "numbers" && !TaskbarHint.active) ? 1 : 0
                        anchors.centerIn: parent
                        width: win.vertical ? Math.min(implicitWidth, btn.width - 4) : implicitWidth
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                        text: btn.label
                        color: grp.lit ? FiliTheme.toned(FiliTheme.taskbarTone, "accent") : btn.ws?.is_active === true || btnHover.containsMouse ? FiliTheme.toned(FiliTheme.taskbarTone, "text") : FiliTheme.toned(FiliTheme.taskbarTone, "muted")
                        font { family: FiliTheme.font; pixelSize: FiliTheme.tbSmall; weight: btn.ws?.is_active === true ? FiliTheme.weightAccent : Font.Normal }
                    }
                    BarHover {
                        id: btnHover
                        anchors.fill: parent
                        tipEdge: win.edge
                        tip: {
                            const id = btn.ws?.id;
                            const wins = Object.values(Niri.windows).filter(w => w.workspace_id === id);
                            return {
                                title: btn.label === "\u2022" ? FiliI18n.tr("Unnumbered workspace") : FiliI18n.tr("Workspace %1", btn.label),
                                rows: wins.length ? wins.map(w => ["#" + TaskbarNumbers.numberOf(w.id) + " " + TaskbarLayout.appName(w.app_id), w.title ?? ""]) : [["", FiliI18n.tr("no window")]],
                                hint: FiliI18n.tr("click: go there · wheel: previous / next") + " · " + FiliI18n.tr("right click: menu")
                            };
                        }
                        onLeftClicked: Niri.onOutput(win.modelData.name, "focus-workspace " + btn.ws?.idx)
                        onRightClicked: win.openMenu(btn, btn.ws)
                        onWheelUp: Niri.stepWorkspace(win.modelData.name, "up")
                        onWheelDown: Niri.stepWorkspace(win.modelData.name, "down")
                    }
                }
                // Folded workspace: one cell with the window count that opens the list. An unfolded workspace has no label
                // of its own (the number just before says which one it is)
                Item {
                    id: chip
                    visible: grp.modelData.folded
                    objectName: "taskbar-label-" + grp.modelData.id
                    property alias hover: chipHover
                    height: !visible ? 0 : win.vertical ? 22 : grp.height
                    readonly property bool attending: grp.modelData.folded && grp.modelData.urgent && FiliTheme.attentions
                    implicitWidth: !visible ? 0 : win.vertical ? FiliTheme.taskbarWidth : chipText.implicitWidth + 2 * FiliTheme.pad
                    width: implicitWidth
                    Rectangle {
                        anchors.fill: parent
                        color: chip.attending ? FiliTheme.toned(FiliTheme.taskbarTone, "accent") : grp.modelData.folded && chipHover.containsMouse ? FiliTheme.toned(FiliTheme.taskbarTone, "hover") : "transparent"
                    }
                    Text {
                        id: chipText
                        anchors.centerIn: parent
                        width: win.vertical ? Math.min(implicitWidth, chip.width - 4) : implicitWidth
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                        text: "+" + grp.modelData.count
                        color: chip.attending ? FiliTheme.onFill(FiliTheme.toned(FiliTheme.taskbarTone, "accent")) : TaskbarHint.active ? FiliTheme.toned(FiliTheme.taskbarTone, "accent") : grp.modelData.urgent ? FiliTheme.toned(FiliTheme.taskbarTone, "warn") : grp.modelData.active ? FiliTheme.toned(FiliTheme.taskbarTone, "text") : FiliTheme.toned(FiliTheme.taskbarTone, "muted")
                        opacity: grp.modelData.wins.some(w => TaskbarHint.matches(TaskbarNumbers.numberOf(w.id))) || TaskbarHint.typed === "" ? 1 : 0.35
                        font { family: FiliTheme.font; pixelSize: FiliTheme.tbSmall; weight: grp.modelData.active || TaskbarHint.active ? FiliTheme.weightAccent : Font.Normal }
                    }
                    BarHover {
                        id: chipHover
                        anchors.fill: parent
                        tipEdge: win.edge
                        tip: {
                            const g = grp.modelData;
                            return {
                                title: g.label === "•" ? FiliI18n.tr("Unnumbered workspace") : FiliI18n.tr("Workspace %1", g.label),
                                rows: g.wins.length ? g.wins.map(w => ["#" + TaskbarNumbers.numberOf(w.id) + " " + TaskbarLayout.appName(w.app_id), w.title ?? ""]) : [["", FiliI18n.tr("no window")]],
                                hint: g.folded ? FiliI18n.tr("click: list of the windows · wheel: previous / next") : FiliI18n.tr("click: go there · wheel: previous / next")
                            };
                        }
                        onLeftClicked: {
                            if (grp.modelData.folded)
                                win.openList(chip, grp.modelData.wins);
                            else
                                Niri.onOutput(win.modelData.name, "focus-workspace " + win.workspaceIdx(grp.modelData.id));
                        }
                        onRightClicked: win.openMenu(chip, Niri.workspaces.find(w => w.id === grp.modelData.id))
                        onWheelUp: Niri.stepWorkspace(win.modelData.name, "up")
                        onWheelDown: Niri.stepWorkspace(win.modelData.name, "down")
                    }
                }
                Repeater {
                    model: grp.modelData.folded ? [] : grp.modelData.entries
                    Item {
                        id: cell
                        required property var modelData
                        required property int index
                        objectName: "task-" + modelData.key
                        property alias hover: cellHover
                        readonly property bool merged: modelData.wins.length > 1
                        // Asks for the user: the whole cell takes the accent, like the header of a fili-* window
                        // ([window] attention); its contents then take the colour that reads on it
                        readonly property bool attending: modelData.urgent && FiliTheme.attentions
                        readonly property color accentFill: FiliTheme.toned(FiliTheme.taskbarTone, "accent")
                        readonly property color onAccent: FiliTheme.onFill(accentFill)
                        // Read by the squeeze (FiliTaskbar.titleWidths)
                        readonly property bool titleShown: title.visible
                        readonly property real titleNatural: title.implicitWidth
                        height: win.vertical ? FiliTheme.taskbarWidth : grp.height
                        opacity: (cell.modelData.nums.some(n => TaskbarHint.matches(n)) ? 1 : 0.35) * (grp.modelData.minimized || cell.modelData.minimized ? 0.55 : 1)
                        implicitWidth: win.vertical ? FiliTheme.taskbarWidth : FiliTheme.pad + FiliTheme.tbIcon + (title.visible ? FiliTheme.space1 + title.width : 0) + FiliTheme.pad
                        width: implicitWidth
                        Rectangle {
                            objectName: "task-fill-" + cell.modelData.key
                            anchors.fill: parent
                            color: cell.attending ? cell.accentFill : cell.modelData.focused || cellHover.containsMouse ? FiliTheme.toned(FiliTheme.taskbarTone, "hover") : grp.ground
                        }
                        // Mark of the focused window, on the inner edge of the bar (like the active workspace of the fili-bar)
                        Rectangle {
                            visible: cell.modelData.focused
                            x: win.edge === "left" ? parent.width - width : 0
                            y: win.edge === "bottom" ? 0 : win.edge === "top" ? parent.height - height : 0
                            width: win.vertical ? 1 : parent.width
                            height: win.vertical ? parent.height : 1
                            color: FiliTheme.toned(FiliTheme.taskbarTone, "accent")
                        }
                        // Tab of a tabbed column (niri's Mod+W): a thin line along the outer edge of the icons of the column, one
                        // segment per tab, so that they read as one. The focus mark already says which one is active; the tooltip
                        // says "Tab 2 of 3".
                        Rectangle {
                            visible: cell.modelData.tab !== null
                            x: win.vertical ? (win.edge === "left" ? 0 : parent.width - 1) : 1
                            y: win.vertical ? 1 : (win.edge === "bottom" ? parent.height - 1 : 0)
                            width: win.vertical ? 1 : parent.width - 2
                            height: win.vertical ? parent.height - 2 : 1
                            color: FiliTheme.toned(FiliTheme.taskbarTone, "text2")
                        }
                        // Application icon, or its first letter when the theme has none
                        Item {
                            id: glyph
                            opacity: numText.visible ? 0 : 1
                            x: win.vertical ? (parent.width - width) / 2 : FiliTheme.pad
                            y: (parent.height - height) / 2
                            width: FiliTheme.tbIcon
                            height: FiliTheme.tbIcon
                            readonly property string source: TaskbarLayout.appIcon(cell.modelData.app_id)
                            IconImage {
                                anchors.fill: parent
                                visible: glyph.source !== ""
                                source: glyph.source
                                implicitSize: FiliTheme.tbIcon
                            }
                            Rectangle {
                                anchors.fill: parent
                                visible: glyph.source === ""
                                radius: FiliTheme.radiusMark
                                color: "transparent"
                                border { width: FiliTheme.borderWidth; color: FiliTheme.toned(FiliTheme.taskbarTone, "muted") }
                                Text {
                                    anchors.centerIn: parent
                                    text: (TaskbarLayout.appName(cell.modelData.app_id) || "?").charAt(0).toUpperCase()
                                    color: FiliTheme.toned(FiliTheme.taskbarTone, "text2")
                                    font { family: FiliTheme.font; pixelSize: FiliTheme.tbLabel; weight: FiliTheme.weightAccent }
                                }
                            }
                            // Urgent window: a dot on the icon, and the word in the card (colour is never the only signal)
                            Rectangle {
                                visible: cell.modelData.urgent
                                x: parent.width - 5
                                y: -2
                                width: 7
                                height: 7
                                radius: 4
                                color: cell.attending ? cell.onAccent : FiliTheme.toned(FiliTheme.taskbarTone, "warn")
                                border { width: 1; color: cell.attending ? cell.accentFill : FiliTheme.nuit }
                            }
                        }
                        Text {
                            id: title
                            visible: cell.modelData.title !== "" && !win.vertical
                            x: FiliTheme.pad + FiliTheme.tbIcon + FiliTheme.space1
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, win.level <= 1 ? win.titleCap : win.titleMax)
                            elide: Text.ElideRight
                            text: cell.modelData.title
                            color: cell.attending ? cell.onAccent : cell.modelData.focused ? FiliTheme.toned(FiliTheme.taskbarTone, "text") : FiliTheme.toned(FiliTheme.taskbarTone, "text2")
                            font { family: FiliTheme.font; pixelSize: FiliTheme.tbList }
                        }
                        // Number of the window (TaskbarNumbers), the one to type in the hint mode: shown while Mod+Shift is held or in that mode only, in place
                        // of the icon, so that the row does not move and never carries two series of digits at rest. On a column, "1."
                        // above the icon at all times. A merged icon (none in the hint mode) has the first number and how many more.
                        Text {
                            id: numText
                            objectName: "task-num-" + cell.modelData.key
                            visible: TaskbarHint.active || TaskbarHint.held === "numbers"
                            x: glyph.x + (glyph.width - width) / 2
                            y: (parent.height - height) / 2
                            text: cell.modelData.nums[0] + (cell.merged ? "+" + (cell.modelData.nums.length - 1) : "")
                            color: cell.attending ? cell.onAccent : cell.accentFill
                            font { family: FiliTheme.font; pixelSize: FiliTheme.tbSmall; weight: FiliTheme.weightAccent }
                        }
                        BarHover {
                            id: cellHover
                            anchors.fill: parent
                            tipEdge: win.edge
                            tip: {
                                const e = cell.modelData;
                                return {
                                    title: (cell.merged ? TaskbarLayout.appName(e.app_id) : ((e.wins[0].title ?? "") || TaskbarLayout.appName(e.app_id))) + (e.tab ? " · " + FiliI18n.tr("Tab %1 of %2", e.tab.index, e.tab.count) : ""),
                                    rows: e.wins.map(w => [(w.is_urgent ? FiliI18n.tr("URGENT") + " · " : "") + "#" + TaskbarNumbers.numberOf(w.id), w.title ?? ""]),
                                    hint: (cell.merged ? FiliI18n.tr("click: list of the windows") : FiliI18n.tr("click: go there · middle click: close")) + " · " + FiliI18n.tr("right click: menu")
                                };
                            }
                            onLeftClicked: {
                                if (cell.merged)
                                    win.openList(cell, cell.modelData.wins);
                                else
                                    win.focusWindow(cell.modelData.wins[0].id);
                            }
                            onRightClicked: win.openTaskMenu(cell, cell.modelData)
                            onMiddleClicked: {
                                if (!cell.merged)
                                    Niri.action("close-window", "--id", String(cell.modelData.wins[0].id));
                            }
                        }
                    }
                }
            }
        }
    }

    function focusWindow(id) {
        closeList();
        // A minimized window comes back to the focused workspace
        if (Niri.workspaces.find(w => w.id === Niri.windows[id]?.workspace_id)?.name === TaskbarLayout.minimizedName)
            Quickshell.execDetached([FiliTheme.bin + "/fili-window", "restore", String(id)]);
        else
            Niri.action("focus-window", "--id", String(id));
    }
    // Index of a workspace on its display (focus-workspace N)
    function workspaceIdx(id) {
        return (Niri.workspaces.find(w => w.id === id) ?? { idx: 1 }).idx;
    }

    TaskPopup {
        id: menu
        objectName: "taskbar-menu"
        bar: win
        wanted: win.menuItems.length > 0
        implicitWidth: Math.min(380, Math.max(180, mcol.implicitWidth + 2 * FiliTheme.space2))
        implicitHeight: mcol.implicitHeight + 2 * FiliTheme.space1
        Rectangle {
            anchors.fill: parent
            color: FiliTheme.nuit
            border { color: FiliTheme.border; width: FiliTheme.borderWidth }
            radius: FiliTheme.radiusWindow
            Column {
                id: mcol
                anchors { fill: parent; margins: FiliTheme.space1 }
                Repeater {
                    model: win.menuItems
                    Rectangle {
                        id: mrow
                        required property var modelData
                        objectName: "taskbar-menu-" + index
                        required property int index
                        property alias hover: mHover
                        width: mcol.width
                        height: 28
                        radius: FiliTheme.radiusControl
                        color: mHover.containsMouse ? FiliTheme.nuit3 : "transparent"
                        Text {
                            anchors { left: parent.left; leftMargin: FiliTheme.space2; right: parent.right; rightMargin: FiliTheme.space2; verticalCenter: parent.verticalCenter }
                            elide: Text.ElideRight
                            text: mrow.modelData.text
                            color: FiliTheme.brume
                            font { family: FiliTheme.font; pixelSize: FiliTheme.sizeList }
                        }
                        MouseArea {
                            id: mHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                const it = mrow.modelData;
                                win.closeList();
                                if (it.sh)
                                    FiliTheme.run(it.sh);
                                else
                                    Niri.onOutput(it.output, it.cmd);
                            }
                        }
                    }
                }
            }
        }
    }

    TaskPopup {
        id: list
        objectName: "taskbar-list"
        bar: win
        wanted: win.listWins.length > 0
        implicitWidth: Math.min(380, Math.max(180, col.implicitWidth + 2 * FiliTheme.space2))
        implicitHeight: col.implicitHeight + 2 * FiliTheme.space1
        Rectangle {
            anchors.fill: parent
            color: FiliTheme.nuit
            border { color: FiliTheme.border; width: FiliTheme.borderWidth }
            radius: FiliTheme.radiusWindow
            Column {
                id: col
                anchors { fill: parent; margins: FiliTheme.space1 }
                Repeater {
                    model: win.listWins
                    Rectangle {
                        id: row
                        required property var modelData
                        objectName: "taskbar-list-" + modelData.id
                        property alias hover: rowHover
                        width: col.width
                        height: 28
                        radius: FiliTheme.radiusControl
                        color: rowHover.containsMouse ? FiliTheme.nuit3 : "transparent"
                        Item {
                            id: rowGlyph
                            x: FiliTheme.space2
                            anchors.verticalCenter: parent.verticalCenter
                            width: 16
                            height: 16
                            readonly property string source: TaskbarLayout.appIcon(row.modelData.app_id)
                            IconImage {
                                anchors.fill: parent
                                visible: rowGlyph.source !== ""
                                source: rowGlyph.source
                                implicitSize: 16
                            }
                        }
                        Text {
                            anchors { left: parent.left; leftMargin: FiliTheme.space2 + 16 + FiliTheme.space2; right: parent.right; rightMargin: FiliTheme.space2; verticalCenter: parent.verticalCenter }
                            elide: Text.ElideRight
                            text: "#" + TaskbarNumbers.numberOf(row.modelData.id) + "  " + (row.modelData.is_urgent ? FiliI18n.tr("URGENT") + " · " : "") + (row.modelData.title || TaskbarLayout.appName(row.modelData.app_id))
                            color: row.modelData.id === Niri.focusedId ? FiliTheme.voile : FiliTheme.brume
                            font { family: FiliTheme.font; pixelSize: FiliTheme.sizeList }
                        }
                        MouseArea {
                            id: rowHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                            onClicked: m => {
                                if (m.button === Qt.MiddleButton)
                                    Niri.action("close-window", "--id", String(row.modelData.id));
                                else
                                    win.focusWindow(row.modelData.id);
                            }
                        }
                    }
                }
            }
        }
    }

    // A menu or list of the taskbar: a layer surface the size of its card, beside the item it comes from. Closes like
    // fili-panel: Escape, or the focus lost (a click anywhere else)
    component TaskPopup: PanelWindow {
        id: popup
        required property var bar
        required property bool wanted
        default property alias card: scope.data
        screen: bar.screen
        visible: wanted && !FiliTheme.testing
        readonly property real gap: FiliTheme.taskbarThickness + FiliTheme.popupSpace
        function along(at, size, room) {
            return Math.max(8, Math.min(room - size - 8, at - size / 2));
        }
        anchors {
            top: bar.edge !== "bottom"
            bottom: bar.edge === "bottom"
            left: bar.edge !== "right"
            right: bar.edge === "right"
        }
        margins.top: bar.vertical ? along(bar.margins.top + bar.popupAt.y, implicitHeight, screen?.height ?? 0) : bar.edge === "top" ? gap : 0
        margins.bottom: bar.edge === "bottom" ? gap : 0
        margins.left: bar.edge === "left" ? gap : bar.vertical ? 0 : along(bar.margins.left + bar.popupAt.x, implicitWidth, screen?.width ?? 0)
        margins.right: bar.edge === "right" ? gap : 0
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "fili-taskbar-popup"
        WlrLayershell.keyboardFocus: wanted ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        color: "transparent"
        FocusScope {
            id: scope
            anchors.fill: parent
            focus: true
            Keys.onEscapePressed: popup.bar.closeList()
            // Focus received on opening then lost: close
            property bool held: false
            Window.onActiveChanged: {
                if (Window.active)
                    held = true;
                else if (held)
                    popup.bar.closeList();
            }
            Connections {
                target: popup
                function onWantedChanged() { scope.held = false; }
            }
        }
    }
}
