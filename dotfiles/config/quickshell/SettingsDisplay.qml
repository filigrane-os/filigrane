// Settings page "Display" (fili-settings): the outputs on a canvas, named by their model (drag to place them, snapping
// to edges; from the keyboard, Tab to one, arrows to put it on that side of the others, Enter applies), then for
// the chosen output power, resolution, refresh rate, scale, rotation and VRR, the kanshi profile.
// Changes go through `niri msg output` (temporary, applied at once); resolution, rotation and power-off must
// be confirmed within 15 s (or when the window closes), else the previous state comes back. Scale applies without
// confirmation: it never makes the screen unusable and can be picked again with one click. Dragging only stages the
// layout; "Apply" commits it (the screens do not move at each drag), "Reset" lines the screens up again and
// "Identify" shows each output's name on its own screen, "Rescan" reads the connected outputs again (the page also does
// it by itself when a screen appears or goes away). All connected outputs are listed, on or off, including those niri
// has no output for (no graphics pipe left): they can be turned on too; turning one on beyond what the graphics card
// drives shows a message (turn another one off first). "Save" writes the kanshi
// profile (display-save), re-applied whenever a display is plugged in. The page says whether the connected screens have
// one; an existing profile follows what is applied and kept, a new set of screens is only saved by the button. Saved
// profiles are listed, each with a drawing of its layout, and can be moved to the trash; a file written by hand is only listed, and the page says when it is
// the one that applies to these screens. Workspaces and applications per display have
// their own page (SettingsWorkspaces). Brightness, appearance and night light stay in
// the fili-panel (DisplayPanel): they are frequent, instant and reversible.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.controls

ColumnLayout {
    id: view
    spacing: FiliTheme.space2
    // Outputs sorted by name (niri msg -j outputs); logical = null for an output that is off
    property var outputs: []
    property string sel: ""
    // Connectors the kernel reports as connected but niri has no output for (e.g. MST ports whose display cannot be
    // read: no EDID). Listed as off, with an explanation, instead of vanishing.
    property var undetected: []
    readonly property var undetectedNames: undetected.filter(n => !outputs.some(o => o.name === n))
    readonly property var cur: outputs.find(o => o.name === sel) ?? null
    readonly property var active: outputs.filter(o => o.logical)
    // Drag in progress: {name, x, y} in logical pixels
    property var ghost: null
    // Positions staged by dragging, not applied yet: name -> {x, y}
    property var pending: ({})
    // Staged moves, or an output touching no other one (the pointer cannot cross a gap): Apply has something to do
    readonly property bool dirty: Object.keys(pending).length > 0 || gapped.length > 0
    readonly property var gapped: {
        if (active.length < 2)
            return [];
        const rs = active.map(o => rect(o));
        const touch = (a, b) => ((a.x + a.w === b.x || b.x + b.w === a.x) && a.y < b.y + b.h && b.y < a.y + a.h)
            || ((a.y + a.h === b.y || b.y + b.h === a.y) && a.x < b.x + b.w && b.x < a.x + a.w);
        return active.filter((o, i) => !rs.some((r, j) => j !== i && touch(rs[i], r))).map(o => o.name);
    }
    // Message under the canvas (e.g. too many outputs for the graphics card), and the number of outputs found
    // drivable at once (0 = not known yet)
    property string notice: ""
    property int limit: 0
    property string enabling: ""
    // State before the first change to confirm, and seconds left
    property var snap: null
    property int secs: 0
    readonly property int canvasH: 140
    // From `display-save status`: "saved", "changed", "unsaved", "manual" (empty = not read), the hand-written file
    // that applies, and the saved profiles
    property string manualFile: ""
    property string profileState: ""
    property var profiles: []
    readonly property string saveTool: FiliTheme.bin + "/display-save"

    function cmd(name, args) {
        return "niri msg output '" + name + "' " + args;
    }
    function transformName(t) {
        return String(t).replace(/^Flipped(\d+)$/, "flipped-$1").toLowerCase();
    }
    function modeArg(m) {
        return m.width + "x" + m.height + "@" + (m.refresh_rate / 1000).toFixed(3);
    }
    // Logical size of an output (niri's own; the same while dragging)
    function rect(o) {
        const g = ghost && ghost.name === o.name ? ghost : pending[o.name] ?? o.logical;
        return { x: g.x, y: g.y, w: o.logical.width, h: o.logical.height };
    }

    // Outputs requested on niri's socket (Outputs request), without `niri msg`
    function read() {
        if (!FiliTheme.testing) {
            sysfs.running = true;
            restatus.restart();
        }
        Niri.request("Outputs", o => {
            // Closed before the reply: nothing left to update
            if (!o || !view)
                return;
            view.outputs = Object.values(o).sort((a, b) => a.name.localeCompare(b.name));
            if (!view.cur)
                view.sel = (view.active[0] ?? view.outputs[0] ?? { name: "" }).name;
            // An output asked to turn on that stayed off: the graphics card drives no more outputs
            const e = view.enabling;
            view.enabling = "";
            const eo = e ? view.outputs.find(x => x.name === e) : null;
            if (eo && !eo.logical && view.active.length > 0) {
                view.limit = view.active.length;
                view.notice = FiliI18n.tr("Only %1 display(s) can be on at once with this graphics card: turn one off first", view.active.length);
            } else if (e && !eo) {
                // Connected without an output: niri found no graphics pipe for it
                view.notice = FiliI18n.tr("No graphics pipe is free for %1: turn another display off first, then turn it on again", e);
            }
        });
    }
    Component.onCompleted: {
        read();
    }
    function readProfiles(text) {
        try {
            const s = JSON.parse(text);
            profileState = s.state;
            manualFile = s.manual ?? "";
            profiles = s.profiles;
        } catch (e) {
            profileState = "";
            profiles = [];
        }
    }
    Process {
        id: status
        command: [view.saveTool, "status"]
        stdout: StdioCollector {
            onStreamFinished: view.readProfiles(text)
        }
    }
    // Once niri has applied a change (and display-save has written it)
    Timer {
        id: restatus
        interval: 700
        onTriggered: if (!FiliTheme.testing) status.running = true
    }
    // A change that is applied for good: the profile of these screens follows it, if there is one
    Timer {
        id: follow
        interval: 700
        onTriggered: view.updateProfile()
    }
    function updateProfile() {
        // Never while a change waits to be confirmed
        if (snap)
            return;
        FiliTheme.run(saveTool + " update");
        restatus.restart();
    }
    function saveProfile() {
        keep(false);
        FiliTheme.run(saveTool);
        restatus.restart();
    }
    function removeProfile(file) {
        FiliTheme.run(saveTool + " remove '" + file.replace(/'/g, "'\\''") + "'");
        restatus.restart();
    }
    Process {
        id: sysfs
        command: ["sh", "-c", "for d in /sys/class/drm/card*-*; do [ \"$(cat \"$d/status\" 2>/dev/null)\" = connected ] && { n=${d##*/}; echo \"${n#card?-}\"; }; done"]
        stdout: StdioCollector {
            onStreamFinished: view.undetected = text.split("\n").filter(n => n !== "")
        }
    }
    Timer {
        id: reread
        interval: 500
        onTriggered: view.read()
    }
    // A screen appears or goes away (plugged, turned on or off from elsewhere: niri msg, kanshi, the lid): read again
    Connections {
        target: Quickshell
        function onScreensChanged() {
            reread.restart();
        }
    }
    // Applies `niri msg output` arguments; risky = to be confirmed (back to the previous state after 15 s)
    function apply(name, args, risky) {
        if (risky && !snap && cur) {
            snap = cur;
            secs = 15;
            confirm.restart();
        }
        FiliTheme.run(cmd(name, args));
        reread.restart();
    }
    function keep(remember) {
        const changed = snap !== null;
        confirm.stop();
        snap = null;
        if (changed && remember !== false)
            follow.restart();
    }
    function revert() {
        confirm.stop();
        const s = snap;
        snap = null;
        if (!s)
            return;
        let c = cmd(s.name, "on");
        if (!s.logical)
            c = cmd(s.name, "off");
        else {
            c += "; " + cmd(s.name, "mode " + modeArg(s.modes[s.current_mode]));
            c += "; " + cmd(s.name, "scale " + s.logical.scale);
            c += "; " + cmd(s.name, "transform " + transformName(s.logical.transform));
            c += "; " + cmd(s.name, "position set " + s.logical.x + " " + s.logical.y);
        }
        FiliTheme.run(c);
        reread.restart();
    }
    Timer {
        id: confirm
        interval: 1000
        repeat: true
        onTriggered: {
            view.secs -= 1;
            if (view.secs <= 0)
                view.revert();
        }
    }

    // Turns on a connected output niri has no output for: niri gives it a free graphics pipe, or that of a display
    // turned off
    function turnOnUndetected(name) {
        notice = "";
        enabling = name;
        FiliTheme.run(cmd(name, "on"));
        reread.restart();
    }
    function setPower(o, on) {
        notice = "";
        if (on && limit > 0 && active.length >= limit) {
            notice = FiliI18n.tr("Only %1 display(s) can be on at once with this graphics card: turn one off first", limit);
            return;
        }
        if (on)
            enabling = o.name;
        apply(o.name, on ? "on" : "off", !on);
    }
    // Resolution: keeps the current refresh rate if the new mode has it, else the highest
    function setResolution(o, r) {
        const cm = o.modes[o.current_mode];
        const same = o.modes.filter(m => m.width === r.w && m.height === r.h);
        if (!same.length)
            return;
        const m = same.find(x => x.refresh_rate === cm.refresh_rate) ?? same.reduce((a, b) => b.refresh_rate > a.refresh_rate ? b : a);
        apply(o.name, "mode " + modeArg(m), true);
    }
    function setRefresh(o, rate) {
        const cm = o.modes[o.current_mode];
        const m = o.modes.find(x => x.width === cm.width && x.height === cm.height && x.refresh_rate === rate);
        if (m)
            apply(o.name, "mode " + modeArg(m), true);
    }
    function setScale(o, s) {
        // neighbours re-snap: the logical size changes
        apply(o.name, "scale " + s, false);
        follow.restart();
    }
    function setTransform(o, t) {
        apply(o.name, "transform " + t, true);
    }

    // Snapping: the output always ends up touching another one (the pointer cannot cross a gap), on the side nearest
    // to where it was dropped, keeping at least `m` px of shared edge; then edges align to the others within 40 logical px
    function snapPos(o, x, y) {
        const r = rect(o);
        const T = 40;
        const others = active.filter(p => p.name !== o.name).map(p => rect(p));
        if (!others.length)
            return { x: Math.round(x), y: Math.round(y) };
        const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));
        let best = null, bd = Infinity;
        for (const q of others) {
            const mx = Math.min(100, r.w, q.w), my = Math.min(100, r.h, q.h);
            const cx = clamp(x, q.x - r.w + mx, q.x + q.w - mx), cy = clamp(y, q.y - r.h + my, q.y + q.h - my);
            for (const c of [{ x: q.x + q.w, y: cy }, { x: q.x - r.w, y: cy }, { x: cx, y: q.y + q.h }, { x: cx, y: q.y - r.h }]) {
                // not overlapping any output
                if (others.some(z => c.x < z.x + z.w && c.x + r.w > z.x && c.y < z.y + z.h && c.y + r.h > z.y))
                    continue;
                const d = Math.hypot(c.x - x, c.y - y);
                if (d < bd) { bd = d; best = c; }
            }
        }
        if (!best)
            return { x: Math.round(x), y: Math.round(y) };
        // Align edges on the free axis (only if it keeps the contact)
        let bx = best.x, by = best.y;
        const vertical = others.some(q => best.y === q.y + q.h || best.y === q.y - r.h);
        for (const q of others) {
            const cs = vertical ? [q.x, q.x + q.w - r.w] : [q.y, q.y + q.h - r.h];
            for (const c of cs) {
                if (vertical && Math.abs(c - bx) < T && c < q.x + q.w && c + r.w > q.x) bx = c;
                if (!vertical && Math.abs(c - by) < T && c < q.y + q.h && c + r.h > q.y) by = c;
            }
        }
        return { x: Math.round(bx), y: Math.round(by) };
    }
    // The name a person knows a screen by: its model, else its maker, else the connector
    function screenName(o) {
        const known = v => v && v !== "Unknown" ? v : "";
        return known(o.model) || known(o.make) || o.name;
    }
    // Keyboard: the screen goes to that side of all the others ("left", "right", "up", "down"), lined up with the one
    // it then touches
    function placeSide(o, side) {
        const others = active.filter(p => p.name !== o.name).map(p => rect(p));
        if (!others.length)
            return;
        const edge = { left: q => -q.x, right: q => q.x + q.w, up: q => -q.y, down: q => q.y + q.h }[side];
        const q = others.reduce((a, b) => edge(b) > edge(a) ? b : a);
        const r = rect(o);
        move(o, side === "left" ? q.x - r.w : side === "right" ? q.x + q.w : q.x,
            side === "up" ? q.y - r.h : side === "down" ? q.y + q.h : q.y);
    }
    // A saved layout scaled to fit a box: the rectangles to draw, and the size they take
    function miniature(screens, maxW, maxH) {
        if (!screens.length)
            return { w: 0, h: 0, rects: [] };
        const x = Math.min(...screens.map(s => s.x)), y = Math.min(...screens.map(s => s.y));
        const w = Math.max(...screens.map(s => s.x + s.w)) - x, h = Math.max(...screens.map(s => s.y + s.h)) - y;
        const k = Math.min(maxW / w, maxH / h);
        return { w: w * k, h: h * k, rects: screens.map(s => ({ label: s.label, serial: s.serial,
            x: (s.x - x) * k, y: (s.y - y) * k, w: s.w * k, h: s.h * k })) };
    }
    // A tablet or a laptop as a screen (fili-sidecar, optional): off, a screen of its own, or a copy of this one.
    // The code to scan stays in the bar's panel
    property bool tabletAvailable: false
    property var tablet: ({ on: false })
    property string tabletError: ""
    readonly property string tabletCmd: 'PATH="' + FiliTheme.bin + ':$PATH"; command -v fili-sidecar >/dev/null || exit 127; exec fili-sidecar '
    Process {
        id: readTablet
        running: true
        command: ["sh", "-c", view.tabletCmd + "status --json"]
        stdout: StdioCollector { id: tabletOut }
        onExited: code => {
            view.tabletAvailable = code !== 127;
            if (code !== 0 || tabletAct.running)
                return;
            try {
                view.tablet = JSON.parse(tabletOut.text);
            } catch (e) {}
        }
    }
    Process {
        id: tabletAct
        stderr: StdioCollector { id: tabletErr }
        onExited: code => {
            view.tabletError = code === 0 ? "" : tabletErr.text.trim().replace(/^fili-sidecar: /, "").split("\n").pop();
            readTablet.running = true;
        }
    }
    Timer {
        interval: 3000
        repeat: true
        running: view.tabletAvailable && view.visible
        onTriggered: if (!readTablet.running && !tabletAct.running) readTablet.running = true
    }
    function tabletRun(verb) {
        tabletError = "";
        if (FiliTheme.testing) {
            FiliTheme.ran = FiliTheme.ran.concat(["fili-sidecar " + verb]);
            return;
        }
        tabletAct.command = ["sh", "-c", tabletCmd + verb];
        tabletAct.running = true;
    }
    function setTablet(mode) {
        tablet = Object.assign({}, tablet, { on: mode !== "off", mirror: mode === "mirror" });
        tabletRun(mode === "off" ? "off" : mode === "mirror" ? "on --mirror" : "on");
    }
    // Stages a position (nothing moves until Apply)
    function move(o, x, y) {
        const p = snapPos(o, x, y);
        const m = Object.assign({}, pending);
        if (p.x === o.logical.x && p.y === o.logical.y)
            delete m[o.name];
        else
            m[o.name] = p;
        pending = m;
        return p;
    }
    // Commits the layout in one go. Every output that is on gets an explicit position (staged or current): niri keeps
    // re-placing the outputs without one whenever another output moves, which scrambled the layout after Apply.
    function applyLayout() {
        if (!dirty)
            return;
        // Close the gaps first (snapPos reads the staged positions of the others)
        for (const o of active.filter(x => gapped.indexOf(x.name) >= 0)) {
            const r = rect(o);
            const m = Object.assign({}, pending);
            m[o.name] = snapPos(o, r.x, r.y);
            pending = m;
        }
        const c = active.map(o => {
            const p = pending[o.name] ?? o.logical;
            return cmd(o.name, "position set " + p.x + " " + p.y);
        });
        pending = ({});
        FiliTheme.run(c.join("; "));
        reread.restart();
        follow.restart();
    }
    // Outputs that are on lined up left to right (the internal panel first), tops aligned, applied at once
    function resetLayout() {
        pending = ({});
        notice = "";
        const list = active.slice().sort((a, b) => (/^eDP/.test(b.name) ? 1 : 0) - (/^eDP/.test(a.name) ? 1 : 0) || a.name.localeCompare(b.name));
        let x = 0;
        const c = [];
        for (const o of list) {
            c.push(cmd(o.name, "position set " + x + " 0"));
            x += o.logical.width;
        }
        if (c.length)
            FiliTheme.run(c.join("; "));
        reread.restart();
        follow.restart();
    }
    // Re-reads the connected outputs (a display plugged in or woken up after the page opened)
    function rescan() {
        notice = "";
        limit = 0;
        read();
    }
    function identify() {
        const l = {};
        for (const o of outputs)
            l[o.name] = ((o.make ?? "") + " " + (o.model ?? "")).trim();
        FiliIdentify.show(l);
    }

    // Resolution and refresh rate choices of the chosen output
    readonly property var resolutions: {
        if (!cur || !cur.logical)
            return [];
        const seen = {}, out = [];
        for (const m of cur.modes) {
            const k = m.width + "x" + m.height;
            if (!seen[k]) {
                seen[k] = true;
                out.push({ label: m.width + "×" + m.height, value: k, area: m.width * m.height, w: m.width, h: m.height });
            }
        }
        return out.sort((a, b) => b.area - a.area).slice(0, 8);
    }
    readonly property var curMode: cur && cur.logical ? cur.modes[cur.current_mode] : null
    readonly property var refreshes: {
        if (!curMode)
            return [];
        const seen = {}, out = [];
        for (const m of cur.modes) {
            if (m.width !== curMode.width || m.height !== curMode.height)
                continue;
            const hz = Math.round(m.refresh_rate / 1000);
            if (seen[hz] === undefined) {
                seen[hz] = out.length;
                out.push({ label: hz + " Hz", value: m.refresh_rate });
            } else if (m.refresh_rate > out[seen[hz]].value)
                out[seen[hz]].value = m.refresh_rate;
        }
        return out.sort((a, b) => b.value - a.value);
    }
    readonly property var scales: [1, 1.25, 1.5, 1.75, 2, 3].map(s => ({ label: String(s), value: s }))
    readonly property var transforms: [["normal", "0°"], ["90", "90°"], ["180", "180°"], ["270", "270°"]].map(t => ({ label: t[1], value: t[0] }))

    Text {
        text: FiliI18n.tr("Displays")
        color: FiliTheme.voile
        font { family: FiliTheme.font; pixelSize: FiliTheme.size; weight: FiliTheme.weightAccent }
    }
    Text {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: FiliI18n.tr("The screens plugged in: where each one sits next to the others, its resolution, scale and rotation. Drag a screen in the drawing to move it, or Tab to it and use the arrow keys.")
        color: FiliTheme.brume2
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }

    // Canvas: outputs that are on, to scale; drag to move
    Item {
        id: canvas
        objectName: "canvas"
        Layout.fillWidth: true
        implicitHeight: view.canvasH
        visible: view.active.length > 0
        // Logical area covered (with a margin to drag outwards) and scale factor
        readonly property var box: {
            let x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9;
            for (const o of view.active) {
                x0 = Math.min(x0, o.logical.x); y0 = Math.min(y0, o.logical.y);
                x1 = Math.max(x1, o.logical.x + o.logical.width); y1 = Math.max(y1, o.logical.y + o.logical.height);
            }
            const pad = Math.max(x1 - x0, y1 - y0) * 0.3;
            return { x: x0 - pad, y: y0 - pad, w: x1 - x0 + 2 * pad, h: y1 - y0 + 2 * pad };
        }
        readonly property real k: view.active.length ? Math.min(width / box.w, height / box.h) : 1
        readonly property real offX: (width - box.w * k) / 2
        readonly property real offY: (height - box.h * k) / 2

        Rectangle {
            anchors.fill: parent
            radius: FiliTheme.radiusControl
            color: FiliTheme.nuit3
            opacity: 0.4
        }
        Repeater {
            model: view.active
            Rectangle {
                id: tile
                required property var modelData
                readonly property var r: view.rect(modelData)
                readonly property bool picked: modelData.name === view.sel
                x: canvas.offX + (r.x - canvas.box.x) * canvas.k
                y: canvas.offY + (r.y - canvas.box.y) * canvas.k
                width: r.w * canvas.k
                height: r.h * canvas.k
                radius: FiliTheme.radiusMark
                color: picked ? FiliTheme.nuit4 : FiliTheme.nuit
                border.color: picked ? FiliTheme.voile : FiliTheme.ardoise
                border.width: activeFocus ? 2 * FiliTheme.borderWidth : FiliTheme.borderWidth
                activeFocusOnTab: view.active.length > 1
                onActiveFocusChanged: if (activeFocus) view.sel = modelData.name
                function arrow(e, side) {
                    // Shift+arrows stay with the window
                    if (e.modifiers & Qt.ShiftModifier) {
                        e.accepted = false;
                        return;
                    }
                    FiliShell.keyNav = true;
                    view.placeSide(modelData, side);
                }
                Keys.onLeftPressed: e => arrow(e, "left")
                Keys.onRightPressed: e => arrow(e, "right")
                Keys.onUpPressed: e => arrow(e, "up")
                Keys.onDownPressed: e => arrow(e, "down")
                Keys.onReturnPressed: view.applyLayout()
                Keys.onEnterPressed: view.applyLayout()
                Column {
                    anchors.centerIn: parent
                    width: parent.width - FiliTheme.space1
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        text: view.screenName(tile.modelData)
                        color: tile.picked ? FiliTheme.voile : FiliTheme.brume2
                        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
                    }
                    // The connector, when the tile is tall enough for two lines
                    Text {
                        visible: text !== view.screenName(tile.modelData) && tile.height >= 2 * implicitHeight + FiliTheme.space1
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        text: tile.modelData.name
                        color: FiliTheme.ardoise
                        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.SizeAllCursor
                    // The page scrolls (Flickable): without this it steals the drag and the screen does not move
                    preventStealing: true
                    property point from
                    property var start
                    onPressed: m => {
                        view.sel = tile.modelData.name;
                        from = mapToItem(canvas, m.x, m.y);
                        start = Qt.point(tile.modelData.logical.x, tile.modelData.logical.y);
                    }
                    onPositionChanged: m => {
                        if (!pressed)
                            return;
                        const p = mapToItem(canvas, m.x, m.y);
                        const s = view.snapPos(tile.modelData, start.x + (p.x - from.x) / canvas.k, start.y + (p.y - from.y) / canvas.k);
                        view.ghost = { name: tile.modelData.name, x: s.x, y: s.y };
                    }
                    onReleased: {
                        const g = view.ghost;
                        if (g && (g.x !== start.x || g.y !== start.y))
                            view.move(tile.modelData, g.x, g.y);
                        view.ghost = null;
                    }
                }
            }
        }
    }
    Text {
        visible: view.outputs.length === 0
        text: FiliI18n.tr("No display found")
        color: FiliTheme.ardoise
        font { family: FiliTheme.font; pixelSize: FiliTheme.size }
    }

    RowLayout {
        visible: view.active.length > 0
        Layout.fillWidth: true
        // Layout actions below the canvas they act on, right-aligned, default action (Apply) last
        Item { Layout.fillWidth: true }
        PanelChips {
            Layout.fillWidth: false
            model: [{ label: FiliI18n.tr("Identify"), value: "identify" }, { label: FiliI18n.tr("Rescan"), value: "rescan" }, { label: FiliI18n.tr("Reset"), value: "reset" }]
            onPicked: v => v === "identify" ? view.identify() : v === "rescan" ? view.rescan() : view.resetLayout()
        }
        PanelChips {
            objectName: "apply"
            Layout.fillWidth: false
            opacity: view.dirty ? 1 : 0.4
            model: [{ label: FiliI18n.tr("Apply"), value: "apply" }]
            onPicked: view.applyLayout()
        }
    }
    Text {
        visible: view.notice !== ""
        objectName: "notice"
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: view.notice
        color: FiliTheme.sable
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }

    // All connected outputs, on or off (the lid closed removes the internal one from the canvas, not from here)
    PanelSection { visible: view.outputs.length + view.undetectedNames.length > 0; text: FiliI18n.tr("CONNECTED DISPLAYS") }
    PanelChips {
        visible: view.outputs.length + view.undetectedNames.length > 0
        model: view.outputs.map(o => ({ label: o.name + " · " + (o.logical ? FiliI18n.tr("on") : FiliI18n.tr("off")), value: o.name }))
            .concat(view.undetectedNames.map(n => ({ label: n + " · " + FiliI18n.tr("off"), value: n })))
        current: view.sel
        onPicked: v => view.sel = v
    }
    // Connected output niri has no output for: same row as a known output (name and power), then why it is off
    RowLayout {
        visible: view.cur === null && view.undetectedNames.indexOf(view.sel) >= 0
        Layout.fillWidth: true
        Text {
            text: view.sel
            color: FiliTheme.brume
            Layout.fillWidth: true
            elide: Text.ElideRight
            font { family: FiliTheme.font; pixelSize: FiliTheme.size; weight: FiliTheme.weightAccent }
        }
        PanelSwitch {
            objectName: "undetectedPower"
            checked: false
            onToggled: view.turnOnUndetected(view.sel)
        }
    }
    Text {
        objectName: "undetected"
        visible: view.cur === null && view.undetectedNames.indexOf(view.sel) >= 0
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: FiliI18n.tr("%1 is connected but has no graphics pipe: the graphics card drives a limited number of displays. Turning it on takes the pipe of a display that is off; if none is free, turn another display off first.", view.sel)
        color: FiliTheme.sable
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }

    // Chosen output
    PanelSection { visible: view.cur !== null; text: FiliI18n.tr("SELECTED DISPLAY") }
    RowLayout {
        visible: view.cur !== null
        Layout.fillWidth: true
        Text {
            text: view.cur ? ((view.cur.make ?? "") + " " + (view.cur.model ?? "")).trim() || view.cur.name : ""
            color: FiliTheme.brume
            Layout.fillWidth: true
            elide: Text.ElideRight
            font { family: FiliTheme.font; pixelSize: FiliTheme.size; weight: FiliTheme.weightAccent }
        }
        PanelSwitch {
            objectName: "power"
            checked: view.cur !== null && view.cur.logical !== null
            // the last output that is on cannot be turned off
            switchable: view.cur !== null && (view.cur.logical === null || view.active.length > 1)
            onToggled: view.setPower(view.cur, !checked)
        }
    }

    PanelSection { visible: view.curMode !== null; divided: false; Layout.topMargin: FiliTheme.space1; text: FiliI18n.tr("RESOLUTION") }
    PanelChips {
        objectName: "resolution"
        visible: view.curMode !== null
        model: view.resolutions
        current: view.curMode ? view.curMode.width + "x" + view.curMode.height : ""
        onPicked: v => view.setResolution(view.cur, view.resolutions.find(r => r.value === v))
    }
    PanelSection { visible: view.refreshes.length > 1; divided: false; Layout.topMargin: FiliTheme.space1; text: FiliI18n.tr("REFRESH RATE") }
    PanelChips {
        objectName: "refresh"
        visible: view.refreshes.length > 1
        model: view.refreshes
        current: view.curMode ? view.curMode.refresh_rate : 0
        onPicked: v => view.setRefresh(view.cur, v)
    }
    PanelSection { visible: view.curMode !== null; divided: false; Layout.topMargin: FiliTheme.space1; text: FiliI18n.tr("SCALE") }
    PanelChips {
        objectName: "scale"
        visible: view.curMode !== null
        model: view.scales
        current: view.cur && view.cur.logical ? view.cur.logical.scale : 0
        onPicked: v => view.setScale(view.cur, v)
    }
    PanelSection { visible: view.curMode !== null; divided: false; Layout.topMargin: FiliTheme.space1; text: FiliI18n.tr("ROTATION") }
    PanelChips {
        objectName: "transform"
        visible: view.curMode !== null
        model: view.transforms
        current: view.cur && view.cur.logical ? view.transformName(view.cur.logical.transform) : ""
        onPicked: v => view.setTransform(view.cur, v)
    }
    RowLayout {
        visible: view.cur !== null && view.cur.vrr_supported && view.cur.logical !== null
        Layout.fillWidth: true
        Layout.topMargin: FiliTheme.space1
        Text {
            text: FiliI18n.tr("Variable refresh rate (VRR)")
            color: FiliTheme.brume
            Layout.fillWidth: true
            font { family: FiliTheme.font; pixelSize: FiliTheme.size }
        }
        PanelSwitch {
            objectName: "vrr"
            checked: view.cur !== null && view.cur.vrr_enabled
            onToggled: view.apply(view.cur.name, "vrr " + (checked ? "off" : "on"), false)
        }
    }

    // Confirmation of risky changes
    Rectangle {
        objectName: "confirm"
        visible: view.snap !== null
        Layout.fillWidth: true
        Layout.topMargin: FiliTheme.space2
        implicitHeight: 34
        radius: FiliTheme.radiusControl
        color: FiliTheme.nuit3
        RowLayout {
            anchors { fill: parent; leftMargin: FiliTheme.space2; rightMargin: FiliTheme.space2 }
            Text {
                text: FiliI18n.tr("Keep these settings? %1 s", view.secs)
                color: FiliTheme.sable
                Layout.fillWidth: true
                font { family: FiliTheme.font; pixelSize: FiliTheme.size }
            }
            PanelChips {
                Layout.fillWidth: false
                model: [{ label: FiliI18n.tr("Keep"), value: "keep" }, { label: FiliI18n.tr("Cancel"), value: "revert" }]
                onPicked: v => v === "keep" ? view.keep() : view.revert()
            }
        }
    }

    PanelSection { text: FiliI18n.tr("PROFILE") }
    Text {
        objectName: "profile-state"
        visible: view.profileState !== ""
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: view.profileState === "manual" ? FiliI18n.tr("These displays follow a profile written by hand (%1): edit that file to change it.", view.manualFile)
            : view.profileState === "saved" ? FiliI18n.tr("Saved: this layout comes back when these displays are plugged in.")
            : view.profileState === "changed" ? FiliI18n.tr("Changed since saved.")
            : FiliI18n.tr("Not saved: this layout is lost when a display is unplugged.")
        color: view.profileState === "saved" ? FiliTheme.brume2 : FiliTheme.sable
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
    PanelButton {
        objectName: "save"
        visible: view.profileState !== "saved" && view.profileState !== "manual"
        glyph: ""
        label: FiliI18n.tr("Save for these displays")
        detail: "kanshi"
        onClicked: view.saveProfile()
    }
    Repeater {
        model: view.profiles
        ColumnLayout {
            id: saved
            required property var modelData
            Layout.fillWidth: true
            spacing: FiliTheme.space1
            RowLayout {
                Layout.fillWidth: true
                spacing: FiliTheme.space2
                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: (saved.modelData.manual ? saved.modelData.file : saved.modelData.screens.join(" + ")) + (saved.modelData.current ? " · " + FiliI18n.tr("connected now") : "")
                    color: saved.modelData.current ? FiliTheme.brume : FiliTheme.brume2
                    font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                }
                PanelChips {
                    visible: !saved.modelData.manual
                    Layout.fillWidth: false
                    model: [{ label: FiliI18n.tr("Remove"), value: saved.modelData.file }]
                    onPicked: v => view.removeProfile(v)
                }
            }
            // One drawing per profile of the file (a hand-written one may hold several, then each is named)
            Flow {
                id: drawings
                Layout.fillWidth: true
                spacing: FiliTheme.space3
                Repeater {
                    model: saved.modelData.layouts ?? []
                    Column {
                        id: drawing
                        required property var modelData
                        readonly property var map: view.miniature(modelData.screens, drawings.width, 64)
                        spacing: FiliTheme.space1
                        Item {
                            width: drawing.map.w
                            height: drawing.map.h
                            Repeater {
                                model: drawing.map.rects
                                Rectangle {
                                    id: mini
                                    required property var modelData
                                    objectName: "profile-screen"
                                    x: modelData.x
                                    y: modelData.y
                                    width: modelData.w
                                    height: modelData.h
                                    radius: FiliTheme.radius
                                    color: "transparent"
                                    border.color: FiliTheme.ardoise
                                    border.width: FiliTheme.borderWidth
                                    clip: true
                                    Column {
                                        anchors.centerIn: parent
                                        width: parent.width - FiliTheme.space1
                                        Text {
                                            width: parent.width
                                            horizontalAlignment: Text.AlignHCenter
                                            elide: Text.ElideRight
                                            text: mini.modelData.label
                                            color: FiliTheme.brume2
                                            font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
                                        }
                                        // Identical models are told apart by the end of their serial number
                                        Text {
                                            visible: text !== "" && mini.height >= 2 * implicitHeight + FiliTheme.space1
                                            width: parent.width
                                            horizontalAlignment: Text.AlignHCenter
                                            elide: Text.ElideRight
                                            text: mini.modelData.serial ?? ""
                                            color: FiliTheme.ardoise
                                            font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
                                        }
                                    }
                                }
                            }
                        }
                        Text {
                            visible: text !== ""
                            width: Math.max(drawing.map.w, 1)
                            elide: Text.ElideRight
                            text: drawing.modelData.name
                            color: FiliTheme.ardoise
                            font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
                        }
                    }
                }
            }
        }
    }
    PanelSection { visible: view.tabletAvailable; text: FiliI18n.tr("TABLET OR LAPTOP") }
    PanelChips {
        objectName: "tablet-mode"
        visible: view.tabletAvailable
        model: [{ label: FiliI18n.tr("Off"), value: "off" }, { label: FiliI18n.tr("Extend"), value: "extend" },
            { label: FiliI18n.tr("Mirror"), value: "mirror" }]
        current: !view.tablet.on ? "off" : view.tablet.mirror ? "mirror" : "extend"
        onPicked: v => view.setTablet(v)
    }
    Text {
        visible: view.tabletAvailable && text !== ""
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        text: view.tabletError !== "" ? view.tabletError
            : !view.tablet.on ? "" : view.tablet.client ? view.tablet.client.name || view.tablet.client.address || ""
            : FiliI18n.tr("Waiting for the device.")
        color: view.tabletError !== "" ? FiliTheme.cendre : FiliTheme.ardoise
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
    PanelButton {
        objectName: "tablet-android"
        visible: view.tabletAvailable && typeof view.tablet.android === "string" && !view.tablet.client
        glyph: "\uf17b"
        label: view.tablet.android || FiliI18n.tr("Android device on USB")
        detail: FiliI18n.tr("Open on the device")
        onClicked: view.tabletRun(view.tablet.mirror ? "adb --mirror" : "adb")
    }
    PanelButton {
        visible: view.tabletAvailable && view.tablet.on === true && !view.tablet.client
        glyph: "→"
        label: FiliI18n.tr("Show the code to scan…")
        onClicked: Quickshell.execDetached([FiliTheme.bin + "/fili-shell", "panel", "display"])
    }
    // Workspaces and applications per display: their own page
    PanelButton {
        objectName: "workspaces-page"
        glyph: "→"
        label: FiliI18n.tr("Workspaces and applications per display…")
        onClicked: FiliSettings.page = "workspaces"
    }

    // Closed with a change pending confirmation: go back rather than leave an unusable screen
    Component.onDestruction: if (snap) revert()
}
