pragma Singleton
// fili-taskbar: which windows the taskbar (FiliTaskbar.qml) lists, and how it squeezes. One bar per screen, listing the
// windows of that screen grouped by workspace, in the order niri lays them out. Settings: [taskbar] of fili-bar.toml
// (dotfiles/config/filigrane/fili-bar.toml lists them):
//   [taskbar]
//   enabled = true         # false: no taskbar
//   scale = 100            # size of the bar, its text and its icons, in percent (80 to 160)
//   edge = "bottom"        # "bottom" (default) | "top" | "left" | "right"; the edge of the fili-bar is never shared (the taskbar takes the opposite one)
//   screens = "all"        # "all" (default) or a list of output names, like [bar] screens
//   autohide = false       # true: hidden until the pointer touches the edge, takes no room
//   background = "solid"   # "solid" (default) | "translucent" | "transparent"
//   hints = true           # false: no keyboard shortcuts in the room the windows leave (they change every 5 minutes)
import QtQuick
import Quickshell
import qs

Singleton {
    id: taskbar
    readonly property var conf: BarLayout.parsed.taskbar ?? ({})
    readonly property bool enabled: String(conf.enabled ?? "true") !== "false"
    // Edge of the screen: the one asked for ("top", "bottom" (default), "left" or "right"), unless the fili-bar sits there (then the opposite one)
    readonly property string edge: {
        const want = ["top", "bottom", "left", "right"].indexOf(conf.edge) >= 0 ? conf.edge : "bottom";
        return want === FiliTheme.barEdge ? ({ top: "bottom", bottom: "top", left: "right", right: "left" })[want] : want;
    }
    // On the left or the right the Quai is a narrow column: one icon over its number per window, no titles
    readonly property bool vertical: edge === "left" || edge === "right"
    // Hidden until the pointer touches its edge ([taskbar] autohide = true); it then takes no room: the windows use the whole screen
    readonly property bool autohide: String(conf.autohide ?? "false") === "true"
    // Size in percent (80-160, 100 by default): the thickness, the text and the icons of the Quai
    readonly property real scale: Math.max(0.8, Math.min(1.6, (parseFloat(conf.scale) || 100) / 100))
    Binding { target: FiliTheme; property: "taskbarScale"; value: taskbar.scale }
    // Keyboard shortcuts written faintly in the free room (FiliTaskbar)
    readonly property bool hints: String(conf.hints ?? "true") !== "false"
    // Which set of shortcuts is shown: the next one every five minutes (each screen starts at its own, FiliTaskbar)
    property int hintTurn: 0
    Timer {
        interval: 5 * 60 * 1000
        running: taskbar.enabled && taskbar.hints
        repeat: true
        onTriggered: taskbar.hintTurn++
    }
    // Background, like the fili-bar: "solid" (default) | "translucent" | "transparent"
    readonly property string background: BarLayout.backgrounds[conf.background] !== undefined ? conf.background : "solid"
    readonly property real alpha: BarLayout.backgrounds[taskbar.background]
    Binding { target: FiliTheme; property: "taskbarTone"; value: BarLayout.toneFor(taskbar.edge, taskbar.alpha) }
    Binding { target: FiliTheme; property: "taskbarEdge"; value: taskbar.enabled && !taskbar.autohide ? taskbar.edge : "" }

    // Screens that get a taskbar (a list that matches no connected screen gives all of them, like the fili-bar)
    readonly property var screens: {
        if (!enabled)
            return [];
        const v = conf.screens;
        const list = Array.isArray(v) ? v : (v ? [v] : []);
        const all = Quickshell.screens;
        const some = list.indexOf("all") >= 0 ? [] : all.filter(s => list.indexOf(s.name) >= 0);
        return some.length > 0 ? some : all;
    }

    // Squeeze levels (the bar goes up one step at a time while its row does not fit, down again when it does):
    // 0 icon and title of every window; 1 the windows of one application in a workspace merge into one icon with a count
    // (as soon as the titles would shrink much, so that a bar that fills up gathers its windows first, titles kept for
    // the lone ones); 2 the title of the focused window only; 3 the workspaces that are not shown on their screen fold
    // into a label and a count. Click on a merged icon or a folded workspace opens the list of its windows.
    readonly property int maxLevel: 3
    function nextLevel(level, avail, row, seen) {
        const next = BarLayout.nextLevel(level, avail, row, seen, maxLevel);
        // Width of the lower level unknown (forgotten when the windows changed): try it when there is room at all; if it does
        // not fit, the measure taken there sends the bar back up and is kept until the windows change again
        if (next === level && level > 0 && seen[level - 1] === undefined && row + 16 <= avail)
            return level - 1;
        return next;
    }

    // Place of a window in its workspace: niri's columns left to right, then the tiles of a column, floating ones last
    function order(a, b) {
        const pa = a.layout?.pos_in_scrolling_layout, pb = b.layout?.pos_in_scrolling_layout;
        if (pa && pb)
            return pa[0] - pb[0] || pa[1] - pb[1];
        if (pa || pb)
            return pa ? -1 : 1;
        return a.id - b.id;
    }
    // Natural order of two names: "2" before "10", "a" before "b" (case ignored)
    function naturalCompare(a, b) {
        const pa = String(a).toLowerCase().match(/\d+|\D+/g) ?? [], pb = String(b).toLowerCase().match(/\d+|\D+/g) ?? [];
        for (let i = 0; i < Math.min(pa.length, pb.length); i++) {
            const x = pa[i], y = pb[i];
            if (x === y)
                continue;
            const nx = /^\d/.test(x), ny = /^\d/.test(y);
            if (nx && ny)
                return Number(x) - Number(y) || x.length - y.length;
            return x < y ? -1 : 1;
        }
        return pa.length - pb.length;
    }
    // Order of the workspaces of a screen, left to right: the named ones in alphanumeric order, then the unnamed ones as niri has
    // them (a workspace keeps its place whatever niri's order, which moves with every workspace that opens or closes)
    function wsOrder(a, b) {
        const na = a.name ?? "", nb = b.name ?? "";
        if (na && nb)
            return naturalCompare(na, nb);
        if (na || nb)
            return na ? -1 : 1;
        return a.idx - b.idx;
    }
    // Label of a workspace in the bar: its name, else its index on the display, else a dot (numbered workspaces, like the
    // workspaces module of the fili-bar)
    function label(ws, numbered) {
        return ws.name ?? (numbered ? "•" : String(ws.idx));
    }
    // Tabs of the windows of one workspace: { id: { index, count, active } } for every window of a tabbed column (two tall
    // windows or more in one column, see Niri.isTall); the active tab is the one that had the focus last
    function tabbed(wins) {
        const cols = {};
        for (const w of wins) {
            const p = w.layout?.pos_in_scrolling_layout;
            if (p && w.tall)
                (cols[p[0]] = cols[p[0]] ?? []).push(w);
        }
        const out = {};
        for (const list of Object.values(cols)) {
            if (list.length < 2)
                continue;
            const last = list.reduce((a, b) => (Niri.focusSeq[b.id] ?? 0) > (Niri.focusSeq[a.id] ?? 0) ? b : a);
            list.forEach((w, i) => out[w.id] = { index: i + 1, count: list.length, active: w === last });
        }
        return out;
    }
    // The groups of one screen: workspaces left to right (those with a window, and the active one), each
    //   { id, label, active, urgent, count, folded, wins: [window...], entries: [entry...] }
    // entry = { key, app_id, wins: [window...], nums: [number...], focused, urgent, tab, title }: one window, or from level 1 all the windows of
    // one application of the workspace (tab = { index, count, active } for a window in a tabbed column, else null; title = the title to show, "" for the icon alone).
    // noMerge (hint mode: the numbers name the windows): one icon per window, level 1 then keeps the focused title only.
    // Name of the workspace where fili-window puts minimized windows aside
    readonly property string minimizedName: "minimized"
    function groups(output, workspaces, windows, focusedId, level, noMerge) {
        const merge = level >= 1 && !noMerge;
        const focusedOnly = noMerge ? level >= 1 : level >= 2;
        // A minimized window stays where it was: its icon is counted in its old workspace (just before the column it left), dimmed
        const hidden = workspaces.find(w => w.name === minimizedName);
        const was = TaskbarMinimized.map;
        const all = Object.values(windows).map(w => {
            const at = hidden && w.workspace_id === hidden.id ? was[w.id] : undefined;
            if (!at || !workspaces.some(x => x.id === at.ws))
                return w;
            return Object.assign({}, w, { workspace_id: at.ws, minimized: true, layout: at.col == null ? {} : { pos_in_scrolling_layout: [at.col - 0.5, at.row ?? 1] } });
        });
        const numbered = workspaces.some(w => /^[0-9]+$/.test(w.name ?? ""));
        const out = [];
        for (const ws of workspaces.filter(w => w.output === output).sort(wsOrder)) {
            const wins = all.filter(w => w.workspace_id === ws.id).sort(order);
            if (wins.length === 0 && !ws.is_active)
                continue;
            const focusedHere = wins.some(w => w.id === focusedId);
            const tabs = tabbed(wins);
            const entries = [];
            for (const w of wins) {
                const prev = merge ? entries.find(e => e.app_id === (w.app_id ?? "")) : undefined;
                if (prev)
                    prev.wins.push(w);
                else
                    entries.push({ key: (merge ? "a" + ws.id + "/" + (w.app_id ?? "") : "w" + w.id), app_id: w.app_id ?? "", wins: [w] });
            }
            for (const e of entries) {
                e.nums = e.wins.map(w => TaskbarNumbers.numberOf(w.id));
                e.focused = e.wins.some(w => w.id === focusedId);
                e.urgent = e.wins.some(w => w.is_urgent);
                e.minimized = e.wins.every(w => w.minimized);
                // Place among the tabs of its column (one window only: a merged icon has no tab of its own)
                e.tab = e.wins.length === 1 ? tabs[e.wins[0].id] ?? null : null;
                // Title: every lone window, then from level 2 the focused one only (never a merged icon)
                e.title = e.wins.length === 1 && (!focusedOnly || e.focused) ? (e.wins[0].title ?? "") : "";
            }
            out.push({
                id: ws.id,
                label: label(ws, numbered),
                active: ws.is_active,
                urgent: wins.some(w => w.is_urgent),
                // Windows put aside by fili-window: shown last and dimmed, a click brings them back
                minimized: ws.name === minimizedName,
                count: wins.length,
                folded: level >= 3 && !ws.is_active && !focusedHere,
                wins: wins,
                entries: entries
            });
        }
        // The minimized windows come last (stable partition)
        return out.filter(g => !g.minimized).concat(out.filter(g => g.minimized));
    }

    // Name of an application for the card and the list: its desktop entry, else its app_id
    function appName(appId) {
        const e = appId ? DesktopEntries.heuristicLookup(appId) : null;
        return e?.name || appId || "";
    }
    // Theme icon of an application (path), "" when it has none
    function appIcon(appId) {
        const e = appId ? DesktopEntries.heuristicLookup(appId) : null;
        return FiliTheme.icon(e?.icon ?? "");
    }
}
