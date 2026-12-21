pragma Singleton
// Disposition (fili-arrange): lay out the windows of the workspace from one typed line. Mod+G runs
// `fili-shell arrange`, which opens this modal on the windows on screen, cursor at the end: one usually starts from them
// (a letter typed then adds a column on the right, ↓ a window below; Backspace clears the line to start from nothing).
// Type the start of an application's name; the best match shows as grey text after the cursor (open windows first, then
// the applications most used). → (or |) accepts it and starts a column on the right, ↓ (or /) puts the next one below in
// the same column, Tab offers the next match (another window of the same application, then "open a new one"), Enter
// applies, Escape closes, Ctrl+Z puts back the layout the last Disposition replaced. With the line empty
// the recent layouts are listed: ↓ / ↑ choose, Enter applies. A sketch under the line shows the columns as they will be.
// The names, the windows, the applications and the history come from `fili-arrange --state`; the layout is applied by
// `fili-arrange` (same grammar, docs/plan-arrange.md), which is usable without this modal.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.bar

Singleton {
    id: ar
    property bool open: false
    // What fili-arrange --state answered (windows by recent use, applications by use)
    property string current: ""
    property var windows: []
    property var apps: []
    property var history: []
    property bool canUndo: false
    property bool loaded: false
    // Line typed, cursor position (both mirrored from the input so the logic can be tested without it)
    property string text: ""
    property int cursor: 0
    // The line is still the windows on screen read at the opening (cursor at the end, nothing typed yet)
    property bool untouched: true
    // Row of the history list chosen with ↓ / ↑, -1 = none
    property int pick: -1
    // Tab choices: { token index: { raw, key } } (the match "w:ID" or "a:Name" chosen for that token while its text stays raw)
    property var choices: ({})
    // Message under the line (an item that names nothing), cleared by typing
    property string error: ""
    // Enter took the name being typed (completed, its list closed): the next Enter applies the layout
    property bool accepted: false

    readonly property var parsed: parse(text)
    readonly property var resolved: resolveAll(parsed, choices)
    // Index of the token under the cursor (the one Tab and the grey text are about), -1 = none
    readonly property int active: activeToken(parsed, cursor)
    readonly property bool listing: text.trim() === "" && history.length > 0
    readonly property string ghost: ghostText()
    // Every match of the name being typed, listed under the line when there is a choice (two windows of Chrome, a new
    // one): { list, at } (at = the one taken), or null
    readonly property var matches: {
        const r = !untouched && !accepted && active >= 0 ? resolved[active] : null;
        if (!r || r.kind === "none" || r.list.length < 2)
            return null;
        return { list: r.list, at: Math.max(0, r.list.findIndex(c => keyOf(c) === keyOf(r))) };
    }

    readonly property string output: {
        const wsId = Niri.focused?.workspace_id ?? -1;
        const ws = Niri.workspaces.find(w => w.id === wsId) ?? Niri.workspaces.find(w => w.is_focused);
        return ws ? ws.output : "";
    }

    signal reset

    // ------------------------------------------------------------ text

    function fold(s) {
        return String(s ?? "").normalize("NFKD").replace(/[\u0300-\u036f]/g, "").toLowerCase().trim();
    }
    // 3 exact, 2 word prefix, 1 letters in order, 0 no match (same rule as fili-arrange)
    function score(query, ...names) {
        const q = fold(query);
        if (!q)
            return 0;
        let best = 0;
        for (const raw of names) {
            const n = fold(raw);
            if (!n)
                continue;
            if (n === q)
                return 3;
            if (n.startsWith(q) || n.split(/[\s\-_.]+/).some(w => w.startsWith(q))) {
                best = Math.max(best, 2);
                continue;
            }
            let i = 0;
            for (const c of n)
                if (c === q[i])
                    i++;
            if (i === q.length)
                best = Math.max(best, 1);
        }
        return best;
    }

    // Line -> { columns: [[token]], tokens: [token] }; a token: { raw, start, end, name, title, view, id, col, row }.
    // | and → start a column, / and ↓ a row; inside double quotes they are text.
    function parse(s) {
        const tokens = [], columns = [[]];
        let start = 0, quoted = false, col = 0;
        const push = end => {
            const raw = s.slice(start, end);
            const lead = raw.length - raw.replace(/^\s+/, "").length;
            const body = raw.trim();
            if (body) {
                const m = body.match(/^([^:#"]+?)\s*(?::\s*(?:"([^"]*)"?|([^#"\s][^#"]*?)))?\s*(?:#(\d+))?$/);
                const t = { i: tokens.length, raw: body, start: start + lead, end: start + lead + body.length, col: col, row: columns[col].length,
                    name: m ? m[1].trim() : body, title: m && m[2] !== undefined ? m[2] : null, view: m && m[3] ? m[3].trim() : null,
                    id: m && m[4] ? Number(m[4]) : null, bad: !m };
                columns[col].push(t);
                tokens.push(t);
            }
        };
        for (let i = 0; i < s.length; i++) {
            const c = s[i];
            if (c === '"')
                quoted = !quoted;
            else if (!quoted && (c === "|" || c === "→" || c === "/" || c === "↓")) {
                push(i);
                start = i + 1;
                if ((c === "|" || c === "→") && columns[col].length > 0) {
                    columns.push([]);
                    col++;
                }
            }
        }
        push(s.length);
        return { columns: columns.filter(c => c.length > 0), tokens: tokens };
    }

    function activeToken(p, pos) {
        for (let i = 0; i < p.tokens.length; i++)
            if (pos >= p.tokens[i].start && pos <= p.tokens[i].end)
                return i;
        return -1;
    }

    // ------------------------------------------------------------ names

    // Matches of a token, best match first; at equal match, open windows (by recent use) not taken by another token come
    // before the applications to open (by use)
    function candidates(t, taken) {
        if (!t || t.bad)
            return [];
        const all = windows.filter(w => !taken.has(w.id)).map(w => ({ s: score(t.name, w.name, w.app_id), win: 1,
                    c: { kind: "window", id: w.id, name: w.name, title: w.title, icon: w.icon, minimized: w.minimized } }))
            .filter(x => x.s > 0 && (t.title === null || fold(x.c.title).includes(fold(t.title))));
        if (t.title === null)
            for (const a of apps) {
                const s = score(t.name, a.name);
                if (s > 0)
                    all.push({ s: s, win: 0, c: { kind: "app", name: a.name, icon: a.icon } });
            }
        all.forEach((x, i) => x.at = i);
        all.sort((a, b) => b.s - a.s || b.win - a.win || a.at - b.at);
        return all.map(x => x.c);
    }

    function keyOf(c) {
        return c.kind === "window" ? "w:" + c.id : "a:" + c.name;
    }
    // One match per token, left to right (explicit #id first, as fili-arrange does): { kind, id, name, title, icon, list }
    // or { kind: "none", list: [] }; list = the matches Tab walks; the Tab choice of a token wins while its text is unchanged
    function resolveAll(p, picks) {
        const taken = new Set(), out = [];
        for (const t of p.tokens)
            if (t.id !== null && windows.some(w => w.id === t.id))
                taken.add(t.id);
        p.tokens.forEach((t, i) => {
            const w = t.id !== null ? windows.find(w => w.id === t.id) : undefined;
            if (w) {
                const c = { kind: "window", id: w.id, name: w.name, title: w.title, icon: w.icon, minimized: w.minimized };
                c.list = [c];
                out.push(c);
                return;
            }
            const list = candidates(t, taken);
            const pk = picks[i] && picks[i].raw === t.raw ? picks[i].key : "";
            const r = Object.assign({}, list.find(c => keyOf(c) === pk) ?? list[0] ?? { kind: "none", name: t.name });
            r.list = list;
            if (r.kind === "window")
                taken.add(r.id);
            out.push(r);
        });
        return out;
    }

    // Grey text after the cursor: the rest of the name when the typed text starts it, else the whole name; the title too
    // when the application has several windows
    function ghostText() {
        if (untouched || active < 0 || cursor !== text.length)
            return "";
        const t = parsed.tokens[active], r = resolved[active];
        if (!t || !r || r.kind === "none" || t.title !== null || t.id !== null)
            return "";
        const more = r.kind === "window" && windows.filter(w => w.name === r.name).length > 1 ? "  ·  " + r.title : "";
        if (fold(r.name) === fold(t.raw))
            return more;
        return (fold(r.name).startsWith(fold(t.raw)) ? r.name.slice(t.raw.length) : "  " + r.name) + more;
    }

    // ------------------------------------------------------------ editing

    function setText(s, pos) {
        text = s;
        cursor = pos === undefined ? s.length : pos;
        untouched = false;
        accepted = false;
        pick = -1;
        error = "";
        reset();
    }
    // The typed text of the active token becomes the name it resolves to (its Tab choice stays with it)
    function complete() {
        if (active < 0)
            return;
        const t = parsed.tokens[active], r = resolved[active];
        if (!r || r.kind === "none" || t.title !== null || t.id !== null)
            return;
        const s = text.slice(0, t.start) + r.name + text.slice(t.end);
        const next = Object.assign({}, choices);
        next[active] = { raw: r.name, key: keyOf(r) };
        choices = next;
        setText(s, t.start + r.name.length);
    }
    // → / ↓: accept the active token, then a new column (sep "|") or a row below ("/")
    function separate(sep) {
        if (untouched) {
            untouched = false;
            cursor = text.length;
        }
        complete();
        const base = text.replace(/\s+$/, "");
        if (base === "" || /[|/]$/.test(base))
            return;
        setText(base + (sep === "|" ? " | " : " / "));
    }
    // A click in the list of matches: that one for the active token
    function choose(k) {
        const m = matches;
        if (!m || k < 0 || k >= m.list.length)
            return;
        const next = Object.assign({}, choices);
        next[active] = { raw: parsed.tokens[active].raw, key: keyOf(m.list[k]) };
        choices = next;
    }
    // Enter: first takes the name being typed (completion, choice in the list), then applies the layout
    function enter() {
        if (!untouched && !accepted && active >= 0 && pick < 0 && (ghost !== "" || matches !== null)) {
            complete();
            accepted = true;
            return;
        }
        apply();
    }

    // ------------------------------------------------------------ the sketch, with the mouse

    // Text of a token once moved: the name it resolves to (its title, view or id kept), else what was typed
    function tokenText(t) {
        const r = resolved[t.i];
        if (!r || r.kind === "none" || t.bad)
            return t.raw;
        return r.name + (t.title !== null ? ':"' + t.title + '"' : "") + (t.view ? ":" + t.view : "") + (t.id !== null ? "#" + t.id : "");
    }
    // Where a tile dropped at (x, y) of a sketch w × h goes: { col, row, newCol } (newCol: a new column at index col,
    // else row = the place in column col). The outer quarters of a column make a new column, the middle stacks.
    function dropAt(x, y, w, h, gap) {
        const cols = parsed.columns, n = cols.length;
        if (n === 0)
            return null;
        const cw = (w - (n - 1) * gap) / n;
        const c = Math.max(0, Math.min(n - 1, Math.floor(x / (cw + gap))));
        const rx = x - c * (cw + gap);
        if (rx < cw / 4)
            return { col: c, row: 0, newCol: true };
        if (rx > cw * 3 / 4)
            return { col: c + 1, row: 0, newCol: true };
        const m = cols[c].length, rh = (h - (m - 1) * gap) / m;
        return { col: c, row: Math.max(0, Math.min(m, Math.floor((y + (rh + gap) / 2) / (rh + gap)))), newCol: false };
    }
    // Move token i to a drop place: the line is written again, each window keeps the match it had
    function moveToken(i, d) {
        const t = parsed.tokens[i];
        if (!t || !d)
            return;
        const cols = parsed.columns.map(c => c.slice());
        cols[t.col][t.row] = null;
        if (d.newCol)
            cols.splice(d.col, 0, [t]);
        else
            cols[d.col].splice(d.row, 0, t);
        const out = cols.map(c => c.filter(x => x !== null)).filter(c => c.length > 0);
        const next = {};
        let k = 0;
        for (const c of out)
            for (const x of c) {
                const r = resolved[x.i];
                if (r && r.kind !== "none")
                    next[k] = { raw: tokenText(x), key: keyOf(r) };
                k++;
            }
        const line = out.map(c => c.map(tokenText).join(" / ")).join(" | ");
        choices = next;
        setText(line);
        accepted = true;
    }
    // A click on a tile: the cursor goes to that name
    function focusToken(i) {
        const t = parsed.tokens[i];
        if (!t)
            return;
        untouched = false;
        cursor = t.end;
        accepted = true;
        reset();
    }
    // Tab: the next match of the active token (Shift+Tab: the previous one)
    function cycle(d) {
        if (active < 0)
            return;
        const t = parsed.tokens[active], r = resolved[active];
        if (!r || r.list.length < 2)
            return;
        const at = Math.max(0, r.list.findIndex(c => keyOf(c) === keyOf(r)));
        const next = Object.assign({}, choices);
        next[active] = { raw: t.raw, key: keyOf(r.list[(at + d + r.list.length) % r.list.length]) };
        choices = next;
        untouched = false;
        accepted = false;
    }

    // ------------------------------------------------------------ applying

    // What fili-arrange receives: windows by name and id, applications by their exact name; null with a message when an
    // item names nothing
    function submitText() {
        if (parsed.tokens.length === 0)
            return null;
        const cols = [];
        for (const col of parsed.columns) {
            const items = [];
            for (const t of col) {
                const r = resolved[t.i];
                if (!r || r.kind === "none" || t.bad) {
                    error = FiliI18n.tr("Nothing is called “%1”", t.name);
                    return null;
                }
                items.push(r.kind === "window" ? r.name.replace(/[|/:#"]/g, " ") + "#" + r.id : r.name);
            }
            cols.push(items.join(" / "));
        }
        return cols.join(" | ");
    }
    function shq(s) {
        return "'" + String(s).replace(/'/g, "'\\''") + "'";
    }
    function apply() {
        if (listing && pick >= 0)
            return run(history[pick]);
        if (untouched)
            return close();
        const s = submitText();
        if (s !== null)
            run(s);
    }
    function run(line) {
        close();
        FiliTheme.run(FiliTheme.bin + "/fili-arrange -- " + shq(line));
    }
    function undo() {
        if (!canUndo)
            return;
        close();
        FiliTheme.run(FiliTheme.bin + "/fili-arrange --undo");
    }
    function move(d) {
        if (history.length === 0)
            return;
        pick = Math.max(-1, Math.min(history.length - 1, pick + d));
    }

    // ------------------------------------------------------------ opening

    // Answer of fili-arrange --state
    function load(data) {
        current = data?.current ?? "";
        windows = data?.windows ?? [];
        apps = data?.apps ?? [];
        history = (data?.history ?? []).filter(h => h !== current);
        canUndo = !!data?.undo;
        loaded = true;
        text = current;
        cursor = current.length;
        untouched = true;
        pick = -1;
        choices = ({});
        error = "";
        reset();
    }
    function toggle() {
        if (open)
            return close();
        FiliShell.popupOpened("arrange");
        FiliTooltip.hide();
        loaded = false;
        text = "";
        cursor = 0;
        untouched = true;
        open = true;
        if (!FiliTheme.testing)
            read.running = true;
    }
    function close() {
        open = false;
        read.running = false;
    }

    Process {
        id: read
        command: [FiliTheme.bin + "/fili-arrange", "--state"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!ar.open)
                    return;
                try {
                    ar.load(JSON.parse(text));
                } catch (e) {
                    ar.load({});
                }
            }
        }
    }
    Connections {
        target: FiliShell
        function onPopupOpened(who) {
            if (who !== "arrange")
                ar.close();
        }
    }

    // Keyboard key as a label (help in the footer), as in the fili-launcher
    component KeyCap: Rectangle {
        property alias text: capText.text
        implicitWidth: capText.implicitWidth + 12
        implicitHeight: 20
        radius: FiliTheme.radiusControl
        color: FiliTheme.nuit2
        border { width: 1; color: FiliTheme.nuit4 }
        Text {
            id: capText
            anchors.centerIn: parent
            color: FiliTheme.brume2
            font { family: FiliTheme.mono; pixelSize: FiliTheme.sizeSmall }
        }
    }
    component Help: RowLayout {
        property alias key: cap.text
        property alias label: what.text
        spacing: FiliTheme.space1
        KeyCap { id: cap }
        Text {
            id: what
            color: FiliTheme.ardoise
            font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
        }
    }

    PanelWindow {
        id: win
        visible: ar.open && !FiliTheme.testing
        screen: Quickshell.screens.find(s => s.name === ar.output) ?? Quickshell.screens[0] ?? null
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "fili-arrange"
        WlrLayershell.keyboardFocus: ar.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        // Deep night at 35 %, blurred by niri (layer-rule, as the fili-launcher)
        color: FiliTheme.alpha(FiliTheme.nuitProfond, 0.35)

        // niri's shortcuts held back while it is open (Mod+arrows would move the windows behind it)
        ShortcutInhibitor {
            window: win
            enabled: ar.open
        }

        MouseArea {
            anchors.fill: parent
            onClicked: ar.close()
        }

        Rectangle {
            id: box
            readonly property int pad: 18
            width: Math.min(win.width - 64, 720)
            height: column.implicitHeight + 2 * pad
            x: (win.width - width) / 2
            y: Math.round(win.height * 0.2)
            color: FiliTheme.alpha(FiliTheme.nuit, 0.94)
            radius: FiliTheme.radiusWindow
            border { width: 1; color: FiliTheme.nuit4 }
            MouseArea { anchors.fill: parent }

            ColumnLayout {
                id: column
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: box.pad }
                spacing: FiliTheme.space3

                Text {
                    text: FiliI18n.tr("Layout").toUpperCase()
                    color: FiliTheme.ardoise
                    font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall; weight: FiliTheme.weightAccent; letterSpacing: 1.6 }
                }

                // The line
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 44
                    radius: FiliTheme.radiusWindow
                    color: FiliTheme.nuit2
                    border { width: 1; color: ar.error ? FiliTheme.cendre : input.activeFocus ? FiliTheme.nuit4 : "transparent" }
                    TextInput {
                        id: input
                        objectName: "arrange-input"
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: FiliTheme.space3; rightMargin: FiliTheme.space3 }
                        focus: ar.open
                        color: FiliTheme.brume
                        selectionColor: FiliTheme.nuit3
                        selectedTextColor: FiliTheme.brume
                        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeTitle + 2; weight: Font.Light }
                        clip: true
                        // The logic owns the text: typed changes go to it, its changes come back here
                        onTextEdited: ar.setText(text, cursorPosition)
                        onCursorPositionChanged: ar.cursor = cursorPosition
                        Connections {
                            target: ar
                            function onReset() {
                                if (input.text !== ar.text)
                                    input.text = ar.text;
                                input.cursorPosition = ar.cursor;
                                input.forceActiveFocus();
                            }
                        }
                        // Grey rest of the name, right after the cursor
                        Text {
                            x: input.cursorRectangle.x + 1
                            anchors.verticalCenter: parent.verticalCenter
                            visible: ar.ghost !== ""
                            text: ar.ghost
                            textFormat: Text.PlainText
                            color: FiliTheme.ardoise
                            font: input.font
                        }
                        Text {
                            visible: input.text === ""
                            width: input.width
                            elide: Text.ElideRight
                            text: ar.loaded ? FiliI18n.tr("Applications, → to the right, ↓ below") : "…"
                            color: FiliTheme.ardoise
                            font: input.font
                        }
                        Keys.onPressed: k => {
                            const ctrl = k.modifiers & Qt.ControlModifier;
                            const atEnd = input.cursorPosition === input.text.length && input.selectedText === "";
                            if (k.key === Qt.Key_Escape)
                                ar.close();
                            else if (k.key === Qt.Key_Return || k.key === Qt.Key_Enter)
                                ar.enter();
                            else if (ctrl && k.key === Qt.Key_Z)
                                ar.undo();
                            else if (ar.untouched && k.key === Qt.Key_Backspace && input.selectedText === "")
                                ar.setText("", 0);
                            else if (ar.listing && (k.key === Qt.Key_Down || k.key === Qt.Key_Up))
                                ar.move(k.key === Qt.Key_Down ? 1 : -1);
                            else if (k.key === Qt.Key_Right && atEnd)
                                ar.separate("|");
                            else if (k.key === Qt.Key_Down && atEnd)
                                ar.separate("/");
                            else if (k.text === "|" || k.text === "→")
                                ar.separate("|");
                            else if (k.text === "/" || k.text === "↓")
                                ar.separate("/");
                            else if (k.key === Qt.Key_Tab)
                                ar.cycle(1);
                            else if (k.key === Qt.Key_Backtab)
                                ar.cycle(-1);
                            else if (ar.untouched && atEnd && /^[^\s|/:"#]$/.test(k.text) && !ctrl) {
                                // A name typed after the windows on screen: a new column on their right
                                ar.separate("|");
                                return;
                            } else
                                return;
                            k.accepted = true;
                        }
                    }
                }

                Text {
                    Layout.fillWidth: true
                    visible: ar.error !== ""
                    text: ar.error
                    elide: Text.ElideRight
                    color: FiliTheme.cendre
                    font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
                }

                // Recent layouts (empty or untouched line)
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: ar.listing
                    spacing: 0
                    Text {
                        text: FiliI18n.tr("Recent").toUpperCase()
                        color: FiliTheme.ardoise
                        Layout.bottomMargin: FiliTheme.space1
                        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall; weight: FiliTheme.weightAccent; letterSpacing: 1.6 }
                    }
                    Repeater {
                        model: ar.listing ? ar.history : []
                        delegate: Rectangle {
                            id: row
                            required property string modelData
                            required property int index
                            readonly property bool sel: index === ar.pick
                            Layout.fillWidth: true
                            implicitHeight: 32
                            radius: FiliTheme.radiusControl
                            color: sel ? FiliTheme.nuit3 : hover.containsMouse ? FiliTheme.alpha(FiliTheme.nuit3, 0.5) : "transparent"
                            Rectangle {
                                visible: row.sel
                                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                width: 3
                                height: 18
                                radius: FiliTheme.radiusMark
                                color: FiliTheme.voile
                            }
                            Text {
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: FiliTheme.space3; rightMargin: FiliTheme.space3 }
                                text: row.modelData
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: row.sel ? FiliTheme.brume : FiliTheme.brume2
                                font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                            }
                            MouseArea {
                                id: hover
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: ar.run(row.modelData)
                            }
                        }
                    }
                }

                // Every match of the name being typed: Tab / Shift+Tab or a click choose
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: ar.matches !== null && !ar.listing
                    spacing: 0
                    Repeater {
                        model: ar.matches ? ar.matches.list.slice(0, 8) : []
                        delegate: Rectangle {
                            id: mrow
                            required property var modelData
                            required property int index
                            readonly property bool sel: index === ar.matches?.at
                            Layout.fillWidth: true
                            implicitHeight: 32
                            radius: FiliTheme.radiusControl
                            color: sel ? FiliTheme.nuit3 : mhover.containsMouse ? FiliTheme.alpha(FiliTheme.nuit3, 0.5) : "transparent"
                            Rectangle {
                                visible: mrow.sel
                                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                width: 3
                                height: 18
                                radius: FiliTheme.radiusMark
                                color: FiliTheme.voile
                            }
                            Image {
                                id: micon
                                anchors { left: parent.left; leftMargin: FiliTheme.space3; verticalCenter: parent.verticalCenter }
                                width: 18
                                height: 18
                                sourceSize: Qt.size(18, 18)
                                source: FiliTheme.icon(mrow.modelData.icon ?? "")
                            }
                            Text {
                                id: mname
                                anchors { left: micon.right; leftMargin: FiliTheme.space2; verticalCenter: parent.verticalCenter }
                                width: Math.min(implicitWidth, parent.width * 0.4)
                                text: mrow.modelData.name
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: mrow.sel ? FiliTheme.brume : FiliTheme.brume2
                                font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                            }
                            Text {
                                anchors { left: mname.right; right: parent.right; leftMargin: FiliTheme.space2; rightMargin: FiliTheme.space3; verticalCenter: parent.verticalCenter }
                                text: mrow.modelData.kind === "app" ? "＋ " + FiliI18n.tr("New window")
                                    : (mrow.modelData.minimized ? FiliI18n.tr("Minimized") + "  ·  " : "") + mrow.modelData.title
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: FiliTheme.ardoise
                                font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                            }
                            MouseArea {
                                id: mhover
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: ar.choose(mrow.index)
                            }
                        }
                    }
                }

                // Sketch of the layout: one box per column, its windows stacked
                Item {
                    id: sketch
                    objectName: "arrange-sketch"
                    Layout.fillWidth: true
                    implicitHeight: 200
                    visible: !ar.listing && ar.parsed.columns.length > 0
                    readonly property int gap: FiliTheme.space1
                    // Drag of a tile: the token moved and where it would go
                    property int from: -1
                    property var hint: null
                    // Where the dragged tile goes: a bar between columns, or between the tiles of a column
                    Rectangle {
                        z: 2
                        visible: sketch.hint !== null
                        color: FiliTheme.voile
                        radius: FiliTheme.radiusMark
                        readonly property int n: Math.max(1, ar.parsed.columns.length)
                        readonly property real cw: (sketch.width - (n - 1) * sketch.gap) / n
                        readonly property int m: sketch.hint && !sketch.hint.newCol ? ar.parsed.columns[sketch.hint.col]?.length ?? 1 : 1
                        readonly property real rh: (sketch.height - (m - 1) * sketch.gap) / m
                        x: !sketch.hint ? 0 : sketch.hint.newCol ? Math.max(0, Math.min(sketch.width - 3, sketch.hint.col * (cw + sketch.gap) - sketch.gap / 2 - 1.5))
                            : sketch.hint.col * (cw + sketch.gap)
                        y: !sketch.hint || sketch.hint.newCol ? 0 : Math.max(0, Math.min(sketch.height - 3, sketch.hint.row * (rh + sketch.gap) - sketch.gap / 2 - 1.5))
                        width: sketch.hint && !sketch.hint.newCol ? cw : 3
                        height: sketch.hint && !sketch.hint.newCol ? 3 : sketch.height
                    }
                    Row {
                        anchors.fill: parent
                        spacing: sketch.gap
                        Repeater {
                            model: ar.parsed.columns
                            delegate: Column {
                                id: colItem
                                required property var modelData
                                readonly property int count: ar.parsed.columns.length
                                width: (sketch.width - (count - 1) * sketch.gap) / count
                                height: sketch.height
                                spacing: sketch.gap
                                Repeater {
                                    model: colItem.modelData
                                    delegate: Rectangle {
                                        id: tile
                                        required property var modelData
                                        readonly property int idx: modelData.i
                                        readonly property var res: ar.resolved[idx] ?? { kind: "none", name: modelData.name }
                                        readonly property bool none: res.kind === "none"
                                        readonly property bool here: idx === ar.active && !ar.untouched
                                        width: colItem.width
                                        height: (colItem.height - (colItem.modelData.length - 1) * sketch.gap) / colItem.modelData.length
                                        radius: FiliTheme.radiusControl
                                        color: tile.here ? FiliTheme.nuit3 : FiliTheme.nuit2
                                        opacity: sketch.from === tile.idx ? 0.4 : 1
                                        border { width: 1; color: tile.none ? FiliTheme.cendre : tile.here ? FiliTheme.voile : FiliTheme.nuit4 }
                                        clip: true
                                        Column {
                                            anchors.centerIn: parent
                                            width: parent.width - 2 * FiliTheme.space2
                                            spacing: FiliTheme.space1
                                            Image {
                                                id: icon
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                readonly property int side: tile.height >= 96 ? 32 : 20
                                                width: side
                                                height: side
                                                sourceSize: Qt.size(side, side)
                                                source: tile.none ? "" : FiliTheme.icon(tile.res.icon ?? "")
                                                visible: status === Image.Ready
                                            }
                                            Text {
                                                width: parent.width
                                                horizontalAlignment: Text.AlignHCenter
                                                elide: Text.ElideRight
                                                textFormat: Text.PlainText
                                                text: tile.res.name
                                                color: tile.none ? FiliTheme.cendre : FiliTheme.brume
                                                font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                                            }
                                            // Which window, or what will happen: a word, not only a colour
                                            Text {
                                                width: parent.width
                                                horizontalAlignment: Text.AlignHCenter
                                                elide: Text.ElideRight
                                                textFormat: Text.PlainText
                                                visible: text !== "" && tile.height >= 64
                                                text: tile.none ? FiliI18n.tr("Unknown") : tile.res.kind === "app" ? "＋ " + FiliI18n.tr("Will open")
                                                    : tile.res.minimized ? FiliI18n.tr("Minimized") : (tile.res.title !== tile.res.name ? tile.res.title : "")
                                                color: tile.none ? FiliTheme.cendre : FiliTheme.ardoise
                                                font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
                                            }
                                        }
                                        // Drag to rearrange (the line is written again), click to edit that name
                                        MouseArea {
                                            anchors.fill: parent
                                            property point start
                                            cursorShape: sketch.from === tile.idx ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                            preventStealing: true
                                            onPressed: m => start = Qt.point(m.x, m.y)
                                            onPositionChanged: m => {
                                                if (sketch.from < 0 && Math.abs(m.x - start.x) + Math.abs(m.y - start.y) < 6)
                                                    return;
                                                sketch.from = tile.idx;
                                                const p = mapToItem(sketch, m.x, m.y);
                                                sketch.hint = ar.dropAt(p.x, p.y, sketch.width, sketch.height, sketch.gap);
                                            }
                                            onReleased: {
                                                if (sketch.from === tile.idx)
                                                    ar.moveToken(tile.idx, sketch.hint);
                                                else
                                                    ar.focusToken(tile.idx);
                                                sketch.from = -1;
                                                sketch.hint = null;
                                            }
                                            onCanceled: {
                                                sketch.from = -1;
                                                sketch.hint = null;
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Keys
                Flow {
                    Layout.fillWidth: true
                    spacing: FiliTheme.space3
                    Help { key: "→"; label: FiliI18n.tr("right") }
                    Help { key: "↓"; label: FiliI18n.tr("below") }
                    Help { key: "Tab"; label: FiliI18n.tr("other window") }
                    Help { key: "↵"; label: FiliI18n.tr("apply") }
                    Help { visible: ar.canUndo; key: "Ctrl+Z"; label: FiliI18n.tr("undo the last one") }
                    Help { key: "Esc"; label: FiliI18n.tr("close") }
                }
            }
        }
    }
}
