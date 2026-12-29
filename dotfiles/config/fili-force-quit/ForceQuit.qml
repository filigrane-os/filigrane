pragma Singleton
// State of fili-force-quit: the running applications (one row per process that owns windows, read from niri's IPC, so
// that it works when the fili-shell is frozen), the fili-shell itself (Quickshell: it restarts by itself, see niri's
// spawn-at-startup loop), the row waiting for a confirmation, the theme and the translations.
// Self-contained on purpose: no module of the fili-shell and no fili-ui kit, so it opens even when they are broken.
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: fq
    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/filigrane"

    property var windows: []
    property int shellPid: 0
    property int current: 0
    // Application chosen by the user: the selection follows it when the list is sorted again (0 = none yet, first row)
    property int chosenPid: 0
    // Windows whose application left niri's ping unanswered (fili-niri only; empty with another niri)
    property var hungWindows: []
    // The row waiting for the confirmation (null = list mode)
    property var confirming: null
    // Commands run (kill), for the tests
    property var ran: []

    // One row per process owning windows, sorted by name, then the fili-shell; those that no longer respond come first
    readonly property var apps: {
        // Read again once the desktop entries are scanned (asynchronous): names and icons
        void DesktopEntries.applications.values.length;
        const byPid = {};
        const hung = {};
        for (const w of windows)
            if (hungWindows.includes(w.id))
                hung[w.pid] = true;
        for (const w of windows) {
            if (!w.pid || w.pid === shellPid)
                continue;
            const a = byPid[w.pid] ?? (byPid[w.pid] = { pid: w.pid, appId: w.app_id ?? "", windows: 0, title: w.title ?? "" });
            a.windows += 1;
        }
        const list = Object.values(byPid).map(a => {
            const e = a.appId ? DesktopEntries.heuristicLookup(a.appId) : null;
            return {
                pid: a.pid,
                name: e?.name || a.appId || a.title || String(a.pid),
                icon: e?.icon ? (e.icon.startsWith("/") ? "file://" + e.icon : Quickshell.iconPath(e.icon, true)) : "",
                detail: hung[a.pid] ? tr("not responding") : a.windows > 1 ? tr("%1 windows", a.windows) : "",
                hung: hung[a.pid] === true,
                shell: false
            };
        });
        list.sort((x, y) => x.name.localeCompare(y.name));
        if (shellPid > 0)
            list.push({ pid: shellPid, name: tr("Filigrane shell"), icon: "", detail: hung[shellPid] ? tr("not responding") : tr("restarts by itself"), hung: hung[shellPid] === true, shell: true });
        return list.filter(a => a.hung).concat(list.filter(a => !a.hung));
    }
    onAppsChanged: {
        const i = chosenPid ? apps.findIndex(a => a.pid === chosenPid) : 0;
        current = Math.max(0, i >= 0 ? i : Math.min(current, apps.length - 1));
    }

    // Windows from niri (the compositor answers even when the fili-shell does not)
    Process {
        running: true
        command: ["niri", "msg", "--json", "windows"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    fq.windows = JSON.parse(text);
                } catch (e) {
                    fq.windows = [];
                }
            }
        }
    }
    // Which applications no longer respond: niri pings them all and answers at once when they all do, else after 2 s.
    // Asked again while the window is open; not with a niri that lacks the request (its answer is not a list)
    Process {
        id: ping
        running: true
        command: ["niri", "msg", "--json", "unresponsive-windows"]
        stderr: StdioCollector {}
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const ids = JSON.parse(text);
                    if (JSON.stringify(ids) !== JSON.stringify(fq.hungWindows))
                        fq.hungWindows = ids;
                    pingAgain.start();
                } catch (e) {}
            }
        }
    }
    Timer {
        id: pingAgain
        interval: 1000
        onTriggered: ping.running = true
    }
    // The fili-shell: the Quickshell started with no argument (niri's loop); fili-lock and this one have -p
    Process {
        running: true
        command: ["pgrep", "-xf", "quickshell"]
        stdout: StdioCollector {
            onStreamFinished: fq.shellPid = parseInt(text) || 0
        }
    }

    function select(i) {
        current = i;
        chosenPid = apps[i].pid;
    }
    function move(d) {
        if (confirming === null && apps.length > 0)
            select((current + d + apps.length) % apps.length);
    }
    // First step: ask; second step (confirm()): kill
    function ask(i) {
        if (i >= 0 && i < apps.length) {
            select(i);
            confirming = apps[i];
        }
    }
    function confirm() {
        const a = confirming;
        if (!a)
            return;
        // SIGKILL, like the Mac: a frozen application does not answer a SIGTERM
        const cmd = ["kill", "-KILL", String(a.pid)];
        ran = ran.concat([cmd.join(" ")]);
        Quickshell.execDetached(cmd);
        close();
    }
    function enter() {
        if (confirming !== null)
            confirm();
        else
            ask(current);
    }
    function back() {
        if (confirming !== null)
            confirming = null;
        else
            close();
    }
    signal closed()
    function close() {
        confirming = null;
        closed();
    }

    // Theme: dark or light (fili-theme), accent; the values of the fili-shell's FiliTheme.qml (brand.md)
    property bool light: false
    property string accent: "default"
    FileView {
        path: fq.stateDir + "/theme"
        blockLoading: true
        printErrors: false
        onLoaded: fq.light = text().trim() === "light"
    }
    FileView {
        path: fq.stateDir + "/accent"
        blockLoading: true
        printErrors: false
        onLoaded: fq.accent = text().trim()
    }
    readonly property var tones: ({ voile: ["#9dbbd6", "#3f5a78"], ardoise: ["#7f9ab6", "#4f6884"], sauge: ["#a3bfa8", "#4a7354"], sable: ["#d2bf92", "#80662b"], cendre: ["#c98f93", "#9a4f55"], brume: ["#dbe7f4", "#4f5e70"] })
    readonly property color voile: (tones[accent] ?? (light ? tones.ardoise : tones.sable))[light ? 1 : 0]
    readonly property color nuit: light ? "#f3f1ec" : "#1c222b"
    readonly property color nuitProfond: light ? "#f8f7f3" : "#181d25"
    readonly property color nuit3: light ? "#dfdbd2" : "#2d3744"
    readonly property color border: light ? "#cdc8bd" : "#3c4858"
    readonly property color brume: light ? "#1c222b" : "#dbe7f4"
    readonly property color brume2: light ? "#4f5e70" : "#a9b8c8"
    readonly property color cendre: light ? "#9a4f55" : "#c98f93"
    readonly property string font: "Jost"

    // Translations: i18n/<lang>.json next to this file, keyed by the English text; language as in the fili-shell
    // (FILI_LANG, fili-lang's choice, then the locale)
    property var strings: ({})
    property string choice: ""
    FileView {
        path: fq.stateDir + "/locale"
        blockLoading: true
        printErrors: false
        onLoaded: fq.choice = text().trim()
    }
    readonly property string lang: (Quickshell.env("FILI_LANG") || choice || Quickshell.env("LC_ALL") || Quickshell.env("LC_MESSAGES") || Quickshell.env("LANG") || "en").slice(0, 2)
    FileView {
        path: Qt.resolvedUrl("i18n/" + fq.lang + ".json").toString().replace(/^file:\/\//, "")
        blockLoading: true
        printErrors: false
        onLoaded: {
            try {
                fq.strings = JSON.parse(text());
            } catch (e) {
                fq.strings = {};
            }
        }
    }
    function tr(s, ...args) {
        let t = strings[s] ?? s;
        args.forEach((a, i) => t = t.replace("%" + (i + 1), a));
        return t;
    }
}
