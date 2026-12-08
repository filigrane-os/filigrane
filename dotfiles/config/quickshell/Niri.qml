pragma Singleton
// State of niri (workspaces, windows, keyboard layout) from its event stream (socket $NIRI_SOCKET):
// Quickshell has no niri module, the event stream gives everything without querying.
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: niri
    property var workspaces: []
    property var windows: ({})
    property var focusedId: null
    // Order in which the windows had the focus (id -> sequence number): the active tab of a tabbed column is the last
    // focused window of the column. Seeded from niri's focus timestamps, then counted up here.
    property var focusSeq: ({})
    property real focusClock: 0
    function setFocused(id) {
        if (id !== null && id !== undefined) {
            niri.focusClock += 1;
            niri.focusSeq[id] = niri.focusClock;
        }
        niri.focusedId = id;
    }
    // Windows of a tabbed column are as tall as the column, those of a stacked one share its height: a tile taller than
    // 3/4 of its screen can only be a lone window or a tab (niri does not say which columns are tabbed). A window
    // carries it as `tall`.
    function isTall(w, layout) {
        const h = layout?.tile_size?.[1];
        if (!h || !layout.pos_in_scrolling_layout)
            return false;
        const out = (niri.workspaces.find(x => x.id === w.workspace_id) ?? {}).output;
        const screen = Quickshell.screens.find(s => s.name === out);
        return !!screen && h > 0.75 * screen.height;
    }
    // Whether the focused window covers its whole screen: fullscreen. niri does not say it, but a maximized window
    // leaves the bar visible, so it is shorter. Asked when needed, not a binding: layouts are updated in place.
    function fullscreen() {
        const w = niri.windows[niri.focusedId];
        const size = w?.layout?.window_size;
        if (!size)
            return false;
        const out = (niri.workspaces.find(x => x.id === w.workspace_id) ?? {}).output;
        const screen = Quickshell.screens.find(s => s.name === out);
        return !!screen && size[0] >= screen.width - 1 && size[1] >= screen.height - 1;
    }
    property var layouts: []
    property int layout: 0
    // Layout used before the current one ("previous" toggle, like Ctrl+Space of the Omarchy picker)
    property int previousLayout: -1

    readonly property var focused: focusedId !== null ? windows[focusedId] ?? null : null
    // A window opened after the start of the stream (not one of the windows already there)
    signal windowOpened(var window)
    property bool seeded: false

    function action(...args) {
        if (FiliTheme.testing)
            FiliTheme.ran = FiliTheme.ran.concat(["niri msg action " + args.join(" ")]);
        else
            Quickshell.execDetached(["niri", "msg", "action", ...args]);
    }

    // Niri action on a given display (connector): focus-monitor first, since focus-workspace N and
    // focus-workspace-up/down act on the display that has the focus
    // Up or down among the workspaces in use of a display (fili-workspace)
    function stepWorkspace(output, dir) {
        FiliTheme.run("niri msg action focus-monitor '" + String(output).replace(/'/g, "") + "' && " + FiliTheme.bin + "/fili-workspace " + dir);
    }
    function onOutput(output, act) {
        FiliTheme.run("niri msg action focus-monitor '" + String(output).replace(/'/g, "") + "' && niri msg action " + act);
    }

    // Window of an MPRIS player (niri id, or null): browsers publish "…instance<pid>" (the pid of the window),
    // the other players are found through their desktop entry (desktopEntry = app_id); if several windows remain
    // (tabs, PWAs), the one whose title contains the track; otherwise (the track plays in a background tab,
    // whose title does not appear) a browser window rather than a PWA (app_id "chrome-site__-Default")
    function playerWindow(wins, dbusName, desktopEntry, track) {
        const pid = /\.instance(\d+)$/.exec(dbusName ?? "");
        const entry = (desktopEntry ?? "").toLowerCase();
        let c = Object.values(wins).filter(w => pid ? w.pid === Number(pid[1]) : entry !== "" && (w.app_id ?? "").toLowerCase() === entry);
        if (c.length > 1 && track) {
            const t = c.filter(w => (w.title ?? "").indexOf(track) >= 0);
            const nonPwa = c.filter(w => (w.app_id ?? "").indexOf("__") < 0);
            c = t.length > 0 ? t : nonPwa.length > 0 ? nonPwa : c;
        }
        return c.length > 0 ? c[0].id : null;
    }

    // Short code of a layout for the bar: "French (BEPO, AFNOR)" -> fr, "English (Australia)" -> au
    function shortName(name) {
        const m = name.match(/\((Australian|Australia|US|UK)/);
        if (m)
            return { Australian: "au", Australia: "au", US: "us", UK: "gb" }[m[1]];
        return name.slice(0, 2).toLowerCase();
    }
    function setLayout(i) {
        if (i !== layout) {
            previousLayout = layout;
            layout = i;
        }
    }
    function selectLayout(i) {
        action("switch-layout", String(i));
    }

    // Temporary numbers (numbered workspaces, Settings > Workspaces): the pinned workspaces are 1..pinnedMax (written
    // by fili-app-output, 0 = numbering off: nothing is touched). Any other workspace with a window gets the lowest free number above
    // them (up to 9) as its niri name, so that its key (Mod+N) reaches it; a name above pinnedMax goes away when the
    // workspace empties. fili-app-output move-to creates such a workspace by name.
    property int pinnedMax: 0
    // ids whose name was just set or removed and not yet confirmed by niri: id -> sent action
    property var tempSent: ({})
    FileView {
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/filigrane/numbered-max"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: niri.pinnedMax = parseInt(text()) || 0
        onLoadFailed: niri.pinnedMax = 0
    }
    function ipc(actions) {
        if (FiliTheme.testing) {
            FiliTheme.ran = FiliTheme.ran.concat(actions.map(a => "niri ipc " + JSON.stringify(a)));
            return;
        }
        Quickshell.execDetached(["sh", "-c", "for a; do printf '%s\\n' \"$a\"; done | socat - \"UNIX-CONNECT:$NIRI_SOCKET\" > /dev/null", "sh"].concat(actions.map(a => JSON.stringify({ Action: a }))));
    }
    // One screen only: the workspaces are kept to the minimum. An empty one that is not shown loses its name, pinned or
    // not, and niri removes it; a minimized window that came from it keeps it (it goes back there).
    readonly property bool singleScreen: workspaces.length > 0 && workspaces.every(w => w.output === workspaces[0].output)
    property var minimizedFrom: [] // ids of those workspaces (TaskbarMinimized)
    // A second screen again: niri re-reads its config, which brings the pinned workspaces back on their monitors
    onSingleScreenChanged: if (!singleScreen && workspaces.length > 0 && pinnedMax > 0) action("load-config-file")
    function tempNumbering() {
        const ws = workspaces, sent = {};
        const hasWin = id => Object.values(windows).some(x => x.workspace_id === id);
        const max = pinnedMax;
        if (max === 0)
            return; // numbering off: names are the user's
        const single = ws.length > 0 && ws.every(w => w.output === ws[0].output);
        const num = w => /^[0-9]+$/.test(w.name ?? "") ? parseInt(w.name) : 0;
        const acts = [], used = new Set(ws.filter(w => w.name).map(w => w.name));
        for (const w of ws) {
            const n = num(w);
            // Before the first list of windows every workspace looks empty: the pinned ones wait for it
            if (n > max || (n > 0 && single && seeded)) {
                if (!hasWin(w.id) && !w.is_active && !(single && minimizedFrom.indexOf(w.id) >= 0) && tempSent[w.id] !== "unset") {
                    sent[w.id] = "unset";
                    used.delete(w.name);
                    acts.push({ UnsetWorkspaceName: { reference: { Id: w.id } } });
                }
            } else if (max > 0 && !w.name && hasWin(w.id)) {
                if (tempSent[w.id] !== undefined && tempSent[w.id] !== "unset") {
                    sent[w.id] = tempSent[w.id];
                    continue;
                }
                // One screen: after the numbers shown above it, so they stay few and in order
                let k = 1 + (single ? Math.max(0, ...ws.filter(o => o.idx < w.idx && (hasWin(o.id) || o.is_active)).map(num)) : max);
                while (k <= 9 && used.has(String(k)))
                    k++;
                if (k > 9)
                    continue;
                used.add(String(k));
                sent[w.id] = String(k);
                acts.push({ SetWorkspaceName: { name: String(k), workspace: { Id: w.id } } });
            }
        }
        if (JSON.stringify(sent) !== JSON.stringify(tempSent))
            tempSent = sent;
        if (acts.length > 0)
            ipc(acts);
    }
    // Go to a window; a minimized one comes back to its place first (its hidden workspace is never shown)
    function focusWindow(id) {
        if (workspaces.find(w => w.id === windows[id]?.workspace_id)?.name === "minimized")
            FiliTheme.run(FiliTheme.bin + "/fili-window restore " + Number(id));
        else
            action("focus-window", "--id", String(id));
    }
    // No empty workspace stays on screen: arriving on one (the one niri keeps at the bottom, "minimized") or closing the
    // last window of one goes to the nearest in use. With several screens only "minimized" is left that way.
    function leaveEmpty() {
        if (!seeded)
            return;
        const hasWin = id => Object.values(windows).some(x => x.workspace_id === id);
        for (const w of workspaces.filter(x => x.is_active)) {
            if (w.name !== "minimized" && !(singleScreen && !hasWin(w.id)))
                continue;
            const near = workspaces.filter(o => o.output === w.output && o.name !== "minimized" && hasWin(o.id))
                .sort((a, b) => Math.abs(a.idx - w.idx) - Math.abs(b.idx - w.idx) || a.idx - b.idx)[0];
            if (near)
                ipc([{ FocusWorkspace: { reference: { Id: near.id } } }]);
        }
    }
    // After a moment: an application that swaps its window (splash screen) does not send the view away
    Timer {
        id: leave
        interval: 300
        onTriggered: niri.leaveEmpty()
    }
    onSeededChanged: tempNumbering()
    onMinimizedFromChanged: tempNumbering()
    onWorkspacesChanged: {
        tempNumbering();
        leave.restart();
    }
    onWindowsChanged: {
        tempNumbering();
        leave.restart();
    }

    function setWindows(m) {
        windows = m;
    }
    // A window starts or stops asking for attention: niri says it in its own event, not with the window
    function setUrgent(id, urgent) {
        const w = windows[id];
        if (!w || !!w.is_urgent === urgent)
            return;
        const m = Object.assign({}, windows);
        m[id] = Object.assign({}, w, { is_urgent: urgent });
        setWindows(m);
    }
    // Fields of a window read by the bar: niri sends the whole window at every move or resize
    // (layout), without changing anything that is displayed
    function same(a, b) {
        return a && a.title === b.title && a.app_id === b.app_id && a.workspace_id === b.workspace_id
            && a.is_urgent === b.is_urgent && a.is_floating === b.is_floating && a.tall === b.tall;
    }

    // Event stream read directly from the niri socket ("EventStream" request), without a `niri msg` process
    Socket {
        id: stream
        path: Quickshell.env("NIRI_SOCKET") ?? ""
        connected: path !== ""
        onConnectedChanged: {
            if (connected) {
                write('"EventStream"\n');
                flush();
            } else {
                // niri restarted or stream cut: reconnect
                restart.start();
            }
        }
        parser: SplitParser {
            onRead: line => {
                let ev;
                try {
                    ev = JSON.parse(line);
                } catch (e) {
                    return;
                }
                if (ev.WorkspacesChanged) {
                    niri.workspaces = ev.WorkspacesChanged.workspaces.slice().sort((a, b) => a.output === b.output ? a.idx - b.idx : a.output.localeCompare(b.output));
                } else if (ev.WorkspaceActivated) {
                    const id = ev.WorkspaceActivated.id;
                    const out = (niri.workspaces.find(w => w.id === id) || {}).output;
                    niri.workspaces = niri.workspaces.map(w => w.output === out ? Object.assign({}, w, { is_active: w.id === id }) : w);
                } else if (ev.WindowsChanged) {
                    const m = {};
                    const seen = ev.WindowsChanged.windows.slice().sort((a, b) => ((a.focus_timestamp?.secs ?? 0) - (b.focus_timestamp?.secs ?? 0)) || ((a.focus_timestamp?.nanos ?? 0) - (b.focus_timestamp?.nanos ?? 0)));
                    for (const w of seen)
                        niri.focusSeq[w.id] = ++niri.focusClock;
                    for (const w of ev.WindowsChanged.windows) {
                        w.tall = niri.isTall(w, w.layout);
                        m[w.id] = w;
                        if (w.is_focused)
                            niri.setFocused(w.id);
                    }
                    niri.setWindows(m);
                    niri.seeded = true;
                } else if (ev.WindowOpenedOrChanged) {
                    const w = ev.WindowOpenedOrChanged.window;
                    w.tall = niri.isTall(w, w.layout);
                    const opened = niri.seeded && niri.windows[w.id] === undefined;
                    if (niri.same(niri.windows[w.id], w)) {
                        niri.windows[w.id] = w;
                    } else {
                        const m = Object.assign({}, niri.windows);
                        m[w.id] = w;
                        niri.setWindows(m);
                    }
                    if (w.is_focused)
                        niri.setFocused(w.id);
                    if (opened)
                        niri.windowOpened(w);
                } else if (ev.WindowLayoutsChanged) {
                    // Position of a window in its workspace (taskbar order): the rest of the layout changes at every
                    // move or resize and is not worth a new model, so only a new column / row, or a change of height class (tabbed or not), republishes
                    let m = null;
                    for (const [id, layout] of ev.WindowLayoutsChanged.changes) {
                        const w = niri.windows[id];
                        if (!w)
                            continue;
                        const tall = niri.isTall(w, layout);
                        if (JSON.stringify(w.layout?.pos_in_scrolling_layout) !== JSON.stringify(layout?.pos_in_scrolling_layout) || w.tall !== tall) {
                            m = m ?? Object.assign({}, niri.windows);
                            m[id] = Object.assign({}, w, { layout: layout, tall: tall });
                        } else {
                            w.layout = layout;
                        }
                    }
                    if (m)
                        niri.setWindows(m);
                } else if (ev.WindowUrgencyChanged) {
                    niri.setUrgent(ev.WindowUrgencyChanged.id, ev.WindowUrgencyChanged.urgent);
                } else if (ev.WindowClosed) {
                    const m = Object.assign({}, niri.windows);
                    delete m[ev.WindowClosed.id];
                    niri.setWindows(m);
                } else if (ev.WindowFocusChanged) {
                    niri.setFocused(ev.WindowFocusChanged.id);
                } else if (ev.KeyboardLayoutsChanged) {
                    niri.layouts = ev.KeyboardLayoutsChanged.keyboard_layouts.names;
                    niri.layout = ev.KeyboardLayoutsChanged.keyboard_layouts.current_idx;
                    niri.previousLayout = -1;
                } else if (ev.KeyboardLayoutSwitched) {
                    niri.setLayout(ev.KeyboardLayoutSwitched.idx);
                }
            }
        }
    }
    Timer {
        id: restart
        interval: 1000
        onTriggered: stream.connected = stream.path !== ""
    }

    // One-off request (e.g. "Outputs") on a second connection: callback with the reply (Ok field, or null on
    // error); requests go one by one, the connection closes when there are no more
    property var pending: []
    function request(name, done) {
        pending = pending.concat([{ name: name, done: done }]);
        if (!req.connected)
            req.connected = req.path !== "";
        else if (pending.length === 1)
            req.send();
    }
    Socket {
        id: req
        path: stream.path
        function send() {
            write(JSON.stringify(niri.pending[0].name) + "\n");
            flush();
        }
        onConnectedChanged: if (connected && niri.pending.length) send()
        parser: SplitParser {
            onRead: line => {
                const p = niri.pending[0];
                niri.pending = niri.pending.slice(1);
                let r = null;
                try {
                    r = JSON.parse(line).Ok ?? null;
                } catch (e) {}
                // A callback in error (requester destroyed in the meantime) does not block the queue
                try {
                    if (p)
                        p.done(r ? r[p.name] ?? r : null);
                } catch (e) {}
                if (niri.pending.length)
                    req.send();
                else
                    req.connected = false;
            }
        }
    }
}
