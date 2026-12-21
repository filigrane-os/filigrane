// Tests of the fili-shell, loaded in place of shell.qml by tests/fili-shell/run.sh (FILI_TEST=1: windows hidden,
// commands of the clicks recorded in FiliTheme.ran instead of being run). TAP output: "ok N - ..." /
// "not ok N - ...", then "# end: X failure(s)".
// Covers: the clicks of every fili-bar module, the fili-shell channel (bar refresh, notification, launcher),
// fili-launcher (line splitting, filter, replies), fili-notification (bubbles, cross, history),
// fili-tooltip, FiliInfo and fili-about.
//@ pragma Env QT_QUICK_BACKEND=software
import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import qs
import qs.bar
import qs.controls
import qs.bar.modules.alert
import qs.bar.modules.agent
import qs.bar.modules.appmenu
import qs.bar.modules.mail

ShellRoot {
    id: t
    // Pure functions of the agent module (state of the bar item)
    AgentState { id: probeAgent }
    property int count: 0
    property int failures: 0
    property var steps: []
    property int stepIndex: 0
    property var waitFor: null
    property real waitUntil: 0
    property var refreshed: []
    readonly property var bar: bars.instances[0] ?? null
    Component { id: alertComp; AlertModule {} }
    // Stands in for a request of polkit (an AuthFlow) in the fili-polkit check
    Component {
        id: polkitFlowComp
        QtObject {
            property string message: "Change the firewall"
            property bool isResponseRequired: true
            property string inputPrompt: "Password:"
            property bool failed: false
            property string supplementaryMessage: ""
            property bool supplementaryIsError: false
            property bool responseVisible: false
            property var selectedIdentity: ({ displayName: "thomas" })
            property string got: ""
            function submit(v) { got = v; }
            function cancelAuthenticationRequest() { got = "cancelled"; }
        }
    }
    Component { id: mailComp; MailModule {} }
    // A password field with its eye (Wi-Fi of the network panel, fili-polkit)
    Component {
        id: passwordEyeComp
        Item {
            property alias input: pwInput
            property alias eye: pwEye
            TextInput { id: pwInput; text: "hunter2"; echoMode: pwEye.revealed ? TextInput.Normal : TextInput.Password }
            PasswordEye { id: pwEye; field: pwInput }
        }
    }
    readonly property string bin: FiliTheme.bin

    function ok(cond, name, detail) {
        count++;
        if (cond)
            console.log("ok " + count + " - " + name);
        else {
            failures++;
            console.log("not ok " + count + " - " + name + (detail !== undefined ? " # " + detail : ""));
        }
    }
    function findAll(item, name, out) {
        out = out ?? [];
        if (!item)
            return out;
        if (item.objectName === name)
            out.push(item);
        for (const c of item.children ?? [])
            findAll(c, name, out);
        return out;
    }
    function find(item, name) {
        if (!item)
            return null;
        if (item.objectName === name)
            return item;
        for (const c of item.children ?? []) {
            const r = find(c, name);
            if (r)
                return r;
        }
        return null;
    }
    // Commands run by a click (button) or the wheel (up/down) on a fili-bar module
    function act(name, how) {
        FiliTheme.ran = [];
        const it = find(bar.contentItem, name);
        if (!it)
            return null;
        const h = it.hover ?? it;
        if (how === "up" || how === "down")
            h.roll(how === "up");
        else
            h.press(how);
        return FiliTheme.ran.join("\n");
    }
    function expectClick(name, how, needle) {
        const r = act(name, how);
        const label = { [Qt.LeftButton]: "clic", [Qt.RightButton]: "clic droit", [Qt.MiddleButton]: "clic milieu", up: "molette haut", down: "molette bas" }[how];
        ok(r !== null && r.indexOf(needle) >= 0, "fili-bar " + name + ", " + label + " -> " + needle, r === null ? "module introuvable" : JSON.stringify(r));
    }

    // Right click on a module: its menu opens as a panel; it holds the command (or function) needle, the first row being the
    // application when app is true
    function expectMenu(name, needle, app) {
        act(name, Qt.RightButton);
        const items = FiliPanel.view === "ctxmenu" ? FiliPanel.ctxItems : null;
        const hit = items !== null && items.some(i => (i.cmd ?? i.text).indexOf(needle) >= 0);
        ok(hit && (!app || items[0].app === true), "fili-bar " + name + ", right click -> menu with " + needle, items === null ? "no menu: " + FiliPanel.view : JSON.stringify(items.map(i => i.text)));
        FiliPanel.close();
    }

    // Test shell command (fili-shell client, fili-net...), output and exit code collected
    property var shellOut: null
    property var niriWas: []
    // Values kept between two steps (restarts of the bar-stats reader...)
    property var mark: ({})
    Process {
        id: sh
        property string out: ""
        stdout: StdioCollector { onStreamFinished: sh.out = text }
        onExited: code => t.shellOut = { code: code, out: sh.out }
    }
    function shell(cmd) {
        shellOut = null;
        sh.out = "";
        sh.command = ["sh", "-c", cmd];
        sh.running = true;
    }

    Variants {
        id: bars
        model: [Quickshell.screens[0]]
        FiliBar {}
    }
    Variants {
        id: taskbars
        model: [Quickshell.screens[0]]
        FiliTaskbar {}
    }
    readonly property var taskbar: taskbars.instances[0] ?? null
    property var cards: ({})
    // French catalog of the fili-shell (FiliI18n test)
    property var frCatalog: ({})
    FileView {
        path: Quickshell.shellDir + "/i18n/fr.json"
        blockLoading: true
        onLoaded: t.frCatalog = JSON.parse(text())
    }
    Connections {
        target: FiliInfo
        function onReady(topic, card) {
            t.cards[topic] = card;
        }
    }
    Connections {
        target: FiliShell
        function onRefresh(n) {
            t.refreshed = t.refreshed.concat([n]);
        }
    }

    // Steps: a synchronous function, or { run, until, timeout } that waits for a condition
    function wait(run, until, timeout) {
        return { run: run, until: until, timeout: timeout ?? 5000 };
    }
    Timer {
        id: tick
        interval: 50
        repeat: true
        onTriggered: t.advance()
    }
    function advance() {
        if (waitFor) {
            if (!waitFor.until() && Date.now() < waitUntil)
                return;
            if (!waitFor.until())
                ok(false, "waiting for: " + (waitFor.name ?? "condition"), "timed out");
            if (waitFor.after)
                waitFor.after();
            waitFor = null;
        }
        while (stepIndex < steps.length) {
            const s = steps[stepIndex++];
            if (typeof s === "function") {
                try {
                    s();
                } catch (e) {
                    ok(false, "exception", e + " " + (e.stack ?? ""));
                }
            } else {
                s.run();
                waitFor = s;
                waitUntil = Date.now() + s.timeout;
                return;
            }
        }
        tick.stop();
        console.log("# end: " + failures + " failure(s) out of " + count);
        Qt.callLater(() => Qt.exit(failures ? 1 : 0));
    }

    Component.onCompleted: {
        FiliNotification.dnd;
        FiliLauncher.open;
        FiliShell.fifo;
        const L = Qt.LeftButton, R = Qt.RightButton, M = Qt.MiddleButton;
        steps = [
            wait(() => {}, () => t.bar && t.find(t.bar.contentItem, "network") !== null, 5000),
            // ───── fili-bar: one click per module ─────
            () => {
                expectClick("logo", L, "/menu");
                expectClick("logo", R, "fili-terminal");
                expectClick("recorder", M, "fili-recorder toggle");
                expectClick("air", L, "bar-toggle air");
                expectClick("update", L, "bar-update run");
                expectClick("backup", L, "bar-backup run");
                // Clock: the click pins the calendar, it no longer opens a calendar web app
                const clk = act("clock", L);
                ok(clk === "", "fili-bar clock, click -> no command (calendar pinned)", JSON.stringify(clk));
                act("clock", L);
                const card = t.find(t.bar.contentItem, "clock").parent.card;
                ok(card.title && card.rows.length >= 3 && card.rows.every(r => r[0] && r[1]), "horloge: fiche (date, heure, fuseau, semaine)", JSON.stringify(card));
                // Resources, sound, Bluetooth, network, battery: click = fili-panel (view open, then closed)
                for (const [name, view] of [["cpu", "monitor"], ["temp", "monitor"], ["mem", "monitor"], ["disk", "monitor"],
                                            ["volume", "audio"], ["recorder", "recorder"], ["keyboard", "keyboard"], ["display", "display"], ["bluetooth", "bluetooth"], ["network", "network"], ["power", "power"], ["ai", "agent"], ["tray-handle", "tray"]]) {
                    act(name, L);
                    ok(FiliPanel.view === view, "fili-bar " + name + ", click -> fili-panel " + view, FiliPanel.view);
                    FiliPanel.close();
                }
                // Agent panel: one row per session (click = its window), message of the request, actions
                FiliPanel.view = "agent";
                FiliPanel.loaded.agent.aiData = { sessions: [{ id: "a1", state: "waiting", attention: true, window: 7, message: "Bash?", cwd: "/x/proj" }, { id: "b2", state: "idle", cwd: "/x/other" }] };
                const ag = FiliPanel.loaded;
                FiliTheme.ran = [];
                ok(t.findAll(ag, "agent-session").length === 2 && t.find(ag, "agent-message").visible && t.find(ag, "agent-message").text === "Bash?", "fili-panel agent: sessions and request message");
                t.findAll(ag, "agent-session")[0].press(L);
                ok(FiliTheme.ran.join("\n").indexOf("fili-ai-session focus a1") >= 0 && FiliPanel.view === "", "fili-panel agent: click on a session -> its window, panel closed", JSON.stringify(FiliTheme.ran));
                expectMenu("volume", "wiremix --tab output", true);
                expectClick("keyboard", M, "switch-layout next");
                expectClick("display", "up", "brightnessctl -q set 3%+");
                expectClick("display", "down", "brightnessctl -q set 3%-");
                expectClick("network", R, "menu network");
                expectClick("power", R, "menu system");
                // AI agent: click = panel (above), middle and Super+click = what waits (terminal session or fili-ai), right = choose the agent
                expectClick("ai", M, "fili-ai-session focus");
                t.find(t.bar.contentItem, "ai").hover.meta = true;
                expectClick("ai", L, "fili-ai-session focus");
                t.find(t.bar.contentItem, "ai").hover.meta = false;
                expectMenu("ai", "fili-ai pick", false);
                const aiMod = t.find(t.bar.contentItem, "ai");
                const bare = aiMod.implicitWidth;
                aiMod.apply({ text: "x", stack: [["5h", "34%", false], ["7d", "12%", false]] });
                const lines = t.find(aiMod, "stack");
                lines.forceLayout();
                lines.parent.forceLayout();
                ok(lines.visible && lines.implicitHeight <= FiliTheme.barHeight && aiMod.implicitWidth > bare, "fili-bar script module: two stacked lines fit in the bar", lines.implicitHeight + " " + aiMod.implicitWidth);
                aiMod.apply(aiMod.value);
                expectMenu("recorder", "fili-recorder", true);
                expectMenu("baladeur", "fili-music", true);
                // Global theme (~/.config/filigrane/theme.toml): the mode takes precedence over [theme], invalid value ignored, # inside quotes
                const keep = FiliTheme.parsed;
                const was0 = FiliTheme.mode;
                FiliTheme.mode = "dark";
                FiliTheme.parsed = FiliTheme.parseToml("[theme]\nradius_control = 9 # px\nsize = big\ntext = \"#fff\"\n[theme.dark]\nradius_control = 3\n[theme.accents]\nsauge = [\"#111111\", \"#222222\", \"#333333\", \"#444444\"]\n");
                ok(FiliTheme.radiusControl === 3 && FiliTheme.size === 14 && FiliTheme.brume.toString() === "#ffffff" && FiliTheme.accentTones.sauge[0] === "#111111",
                   "global theme: mode wins over [theme], invalid value ignored, accents merged", FiliTheme.radiusControl + " " + FiliTheme.size + " " + FiliTheme.brume);
                // Named theme ([theme] base, docs/themes.md): between the user's file and the defaults; the user's keys win,
                // layout keys of the theme are ignored, its accent becomes the default one, a mode it does not draw keeps the defaults
                FiliTheme.baseParsed = FiliTheme.parseToml("[meta]\nmodes = [\"dark\"]\naccent = \"bleu\"\n[theme]\nradius_control = 4\nbar_height = 40\nfont = \"Inter\"\n[theme.dark]\nbackground = \"#1e1f22\"\n[theme.accents]\nbleu = [\"#8ab4f8\", \"#a8c7fa\", \"#2f5fb3\", \"#244c91\"]\n");
                const acc0 = FiliTheme.accent;
                FiliTheme.accent = "default";
                ok(FiliTheme.radiusControl === 3 && FiliTheme.font === "Inter" && Qt.colorEqual(FiliTheme.nuit, "#1e1f22") && FiliTheme.barHeight === 24
                   && Qt.colorEqual(FiliTheme.voile, "#8ab4f8") && FiliTheme.accentName === "bleu",
                   "named theme: under the user's file, look only, its accent by default",
                   FiliTheme.radiusControl + " " + FiliTheme.font + " " + FiliTheme.nuit + " " + FiliTheme.barHeight + " " + FiliTheme.voile + " " + FiliTheme.accentName);
                FiliTheme.mode = "light";
                ok(Qt.colorEqual(FiliTheme.nuit, "#f3f1ec") && FiliTheme.font === "Jost", "named theme: a mode it does not draw keeps the defaults", FiliTheme.nuit + " " + FiliTheme.font);
                FiliTheme.baseParsed = ({});
                FiliTheme.accent = acc0;
                FiliTheme.parsed = keep;
                FiliTheme.mode = was0;
                ok(FiliTheme.radiusControl === 6, "global theme: without a file, the defaults return");
                // Bell: click = fili-notification-center, right click = do not disturb (put back as it was)
                const was = FiliNotification.dnd;
                act("notifications", L);
                ok(FiliNotification.centerOpen, "fili-bar notifications, click -> fili-notification-center open");
                const sw = ["center-dnd", "center-fullscreen", "sound-notify", "sound-plug"].map(n => find(FiliNotification.centerContent, n));
                ok(sw.every(s => s) && new Set(sw.map(s => s.parent.parent)).size === 1, "fili-notification-center: the four switches share one grid");
                act("notifications", L);
                act("notifications", R);
                ok(FiliNotification.dnd !== was, "fili-bar notifications, right click -> do not disturb");
                FiliNotification.dnd = was;
                FiliTheme.ran = [];
            },
            // The commands of the clicks exist (scripts of the repository)
            wait(() => t.shell('for f in menu bar-alert bar-toggle bar-update bar-timer bar-backup bar-tui webapp focus-or-run fili-shell bar-stats; do [ -x "' + t.bin + '/$f" ] || echo "$f"; done'),
                 () => t.shellOut !== null),
            () => ok(t.shellOut.out.trim() === "", "scripts called by the fili-bar present in " + t.bin, t.shellOut.out.trim()),
            // impala, bluetui, wiremix... installed
            wait(() => t.shell('for c in impala bluetui wiremix htop foot brightnessctl niri jq; do command -v $c >/dev/null || echo $c; done'),
                 () => t.shellOut !== null),
            () => ok(t.shellOut.out.trim() === "", "programs launched by the fili-bar installed", t.shellOut.out.trim()),

            // ───── fili-shell channel ─────
            wait(() => t.shell(t.bin + "/fili-shell bar refresh 20 21"), () => t.refreshed.indexOf(20) >= 0 && t.refreshed.indexOf(21) >= 0),
            () => ok(true, "fili-shell bar refresh 20 21 -> signals received"),
            wait(() => t.shell(t.bin + "/fili-shell notification dnd on"), () => FiliNotification.dnd === true),
            () => ok(true, "fili-shell notification dnd on"),
            wait(() => t.shell(t.bin + "/fili-shell notification dnd off"), () => FiliNotification.dnd === false),
            () => ok(true, "fili-shell notification dnd off"),
            // bar-stats: pipe reader and modules written without a script (stat NAME JSON)
            wait(() => {}, () => FiliShell.stats.cpu !== undefined && FiliShell.stats.net !== undefined && FiliShell.stats.air !== undefined),
            () => {
                const cpu = t.find(t.bar.contentItem, "cpu");
                ok(cpu && /^\d+%$/.test(cpu.text), "bar-stats: module cpu rempli (stat cpu)", cpu ? cpu.text : "module introuvable");
                ok(t.find(t.bar.contentItem, "network").text !== "", "bar-stats: network module filled (stat net)");
                // Niri: event stream read from the niri socket
                ok(Niri.workspaces.length > 0, "niri: workspaces received over the socket", Niri.workspaces.length);
                // Window of an MPRIS player (right click on the media)
                const mw = { 1: { id: 1, pid: 50, app_id: "chrome", title: "Autre onglet" }, 2: { id: 2, pid: 50, app_id: "chrome", title: "Chanson - YouTube" }, 4: { id: 4, pid: 70, app_id: "chrome-mail.x__-Default", title: "Mail" }, 5: { id: 5, pid: 70, app_id: "google-chrome", title: "Page" }, 3: { id: 3, pid: 60, app_id: "Spotify", title: "Spotify" } };
                ok(Niri.playerWindow(mw, "org.mpris.MediaPlayer2.chromium.instance50", "", "Chanson") === 2, "niri: browser player -> window of the pid whose title contains the track");
                ok(Niri.playerWindow(mw, "org.mpris.MediaPlayer2.chromium.instance50", "", "") === 1, "niri: browser player without a track -> first window of the pid");
                ok(Niri.playerWindow(mw, "org.mpris.MediaPlayer2.chromium.instance70", "", "Vidéo en fond") === 5, "niri: track in a background tab -> browser window, not the PWA");
                ok(Niri.playerWindow(mw, "org.mpris.MediaPlayer2.spotify", "spotify", "x") === 3, "niri: player by desktop entry");
                ok(Niri.playerWindow(mw, "org.mpris.MediaPlayer2.mpv", "mpv", "x") === null, "niri: player without a window -> null");
            },
            // ───── Every element of the fili-bar, the modules shipped by the applications included (BarLayout.report) ─────
            () => {
                const r = BarLayout.report();
                const bad = r.modules.filter(m => m.problem !== "");
                ok(r.modules.length > 0 && bad.length === 0, "fili-bar: every module loaded, fed and not empty (" + r.modules.map(m => m.name).join(" ") + ")", JSON.stringify(bad.map(m => m.name + ": " + m.problem)));
                const names = r.modules.map(m => m.name);
                const lost = [...BarLayout.left, ...BarLayout.right].filter(n => names.indexOf(n) < 0);
                ok(lost.length === 0, "fili-bar: every module of the rows is in the bar", lost.join(" "));
                const apps = names.filter(n => BarLayout.manifests[n] && ["mail", "agent", "messages", "recorder", "baladeur"].indexOf(n) >= 0);
                ok(apps.length > 0, "fili-bar: the modules of the pinned applications are in the bar", names.join(" "));
                ok(r.feed.age >= 0 && !r.feed.stale, "fili-bar: feed of bar-stats fresh", JSON.stringify(r.feed));
                const net = r.modules.find(m => m.name === "network");
                ok(net && net.shown && net.width > 0 && net.text !== "", "fili-bar: network module shown with its text", JSON.stringify(net));
            },
            wait(() => t.shell(t.bin + "/fili-shell bar check"), () => t.shellOut !== null, 8000),
            () => {
                let j = null;
                try {
                    j = JSON.parse(t.shellOut.out);
                } catch (e) {}
                ok(t.shellOut.code === 0 && j && j.modules.length > 0, "fili-shell bar check: state of the bar as JSON", t.shellOut.out.slice(0, 300));
            },
            wait(() => t.shell(t.bin + "/fili-bar check"), () => t.shellOut !== null, 10000),
            () => ok(t.shellOut.code === 0, "fili-bar check: the running bar passes", t.shellOut.out),
            // bar-stats lost (it vanished from the session on 2026-11-30: no Wi-Fi, no CPU, no fili-shell command): the
            // reader comes back by itself and fills the network module again
            wait(() => {
                t.mark = { restarts: FiliShell.restarts, at: Date.now() };
                t.shell("pkill -f 'bar-stats " + FiliShell.fifo + "'");
            }, () => FiliShell.restarts > t.mark.restarts && FiliShell.lastStat > t.mark.at && FiliShell.stats.net !== undefined, 15000),
            () => ok(t.find(t.bar.contentItem, "network").text !== "", "bar-stats killed: reader restarted, network module filled again", FiliShell.restarts),
            // bar-stats silent (alive but saying nothing): the watchdog restarts it
            wait(() => {
                t.mark = { restarts: FiliShell.restarts, at: Date.now() };
                FiliShell.lastStat = Date.now() - FiliShell.staleAfter - 1000;
                FiliShell.watch();
            }, () => FiliShell.restarts > t.mark.restarts && FiliShell.lastStat > t.mark.at, 15000),
            () => ok(BarLayout.report().feed.stale === false, "bar-stats silent: watchdog restarted the reader", JSON.stringify(BarLayout.report().feed)),
            // AppMenu (global menu): fallback per application (pid 0 = no AT-SPI request), then simulated AT-SPI menus
            () => {
                Niri.setWindows({ 7: { id: 7, pid: 0, app_id: "foot", title: "foot" } });
                Niri.focusedId = 7;
            },
            wait(() => {}, () => AppMenu.appId === "foot" && AppMenu.source === "fallback" && AppMenu.menus.length === 5),
            () => {
                const labels = AppMenu.menus.map(m => m.label);
                ok(labels.join(",") === "Terminal,Shell,Go,Help,Window", "appmenu: foot -> application, fallback menus, Window", labels.join(","));
                ok(AppMenu.menus[0].children[0].label === "Ask Lia…" && AppMenu.menus[0].children[1].label === "Add to Note…" && AppMenu.menus[0].children[3].label === "Quit %1", "appmenu: application menu -> Ask Lia…, Add to Note…, then Quit");
                const title = t.find(t.bar.contentItem, "appmenu-1");
                const host = t.find(t.bar.contentItem, "appmenu");
                ok(title && host && host.visible && host.shown, "appmenu: menu titles in the fili-bar", host ? host.visible : "not found");
                ok(host && host.wanted > 0 && host.wanted >= host.implicitWidth - 1 && BarLayout.menuWant > BarLayout.menuMin, "appmenu: asks for the width of all its titles (wanted), so the bar squeezes its right row to leave it", host ? host.wanted + "/" + host.implicitWidth : "absent");
                // A bind that runs foot (Mod+Return opens Aéroport in the real config), whatever the user layer says
                const localBinds = AppMenu.bindsLocal;
                AppMenu.bindsLocal = Object.assign({}, localBinds, { "exec:foot": "Super+Return" });
                AppMenu.openAt(1, title, t.bar);
                ok(AppMenu.open && AppMenu.levels.length === 1 && AppMenu.levels[0][0].label === "New terminal", "appmenu: click on a title -> menu open");
                ok(AppMenu.levels[0][0].keys === "Super+Return", "appmenu: shortcut of a fallback entry = niri bind of the same command", AppMenu.levels[0][0].keys);
                ok(AppMenu.menus[0].children[3].keys === "Super+Q", "appmenu: Quit -> shortcut of close-window", AppMenu.menus[0].children[3].keys);
                ok(AppMenu.menus[0].children[0].keys === "Super+Ctrl+Y", "appmenu: Ask Lia… -> shortcut of the niri bind of fili-ai here", AppMenu.menus[0].children[0].keys);
                AppMenu.bindsLocal = localBinds;
                const pb = AppMenu.parseBinds('binds {\n    // Mod+X { nope; }\n    Mod+Ctrl+W hotkey-overlay-title="a" { spawn-sh "$HOME/.local/bin/bar-tui impala"; }\n    Mod+V       { toggle-window-floating; }\n    Mod+1 { focus-workspace 1; }\n    Mod+B { spawn "foot" "-e" "btop"; }\n}\nlayout { Mod+Z { x; } }\n');
                ok(pb["exec:bar-tui impala"] === "Super+Ctrl+W" && pb["niri:toggle-window-floating"] === "Super+V" && pb["niri:focus-workspace 1"] === "Super+1" && pb["exec:foot -e btop"] === "Super+B" && Object.keys(pb).length === 4, "appmenu: reading the niri binds (spawn, spawn-sh, actions, arguments, comments)", JSON.stringify(pb));
                FiliTheme.ran = [];
                AppMenu.activate(AppMenu.levels[0][0]);
                ok(!AppMenu.open && FiliTheme.ran.join() === "foot", "appmenu: entry -> command run, menu closed", FiliTheme.ran.join());
                AppMenu.openAt(4, title, t.bar);
                const win = AppMenu.levels[0];
                ok(win[0].label === "Close window" && win[1].kind === "sep", "appmenu: Window menu -> niri actions, separators");
                FiliTheme.ran = [];
                AppMenu.activate(win[0]);
                ok(FiliTheme.ran.join() === "niri msg action close-window", "appmenu: action niri", FiliTheme.ran.join());
                // Keyboard: fili-shell appmenu opens the first menu from the keyboard, a second call closes it
                AppMenu.summon("toggle");
                ok(AppMenu.open && AppMenu.keyboard && AppMenu.openIndex === 0 && AppMenu.sel[0] === 0, "appmenu keyboard: fili-shell appmenu -> first menu, first item selected", JSON.stringify(AppMenu.sel));
                AppMenu.summon("toggle");
                ok(!AppMenu.open && !AppMenu.keyboard, "appmenu clavier: second appel -> fermeture");
                // Other applications: fallback file by app-id, otherwise the common menus
                Niri.setWindows({ 8: { id: 8, pid: 0, app_id: "google-chrome", title: "Page" } });
                Niri.focusedId = 8;
            },
            wait(() => {}, () => AppMenu.appId === "google-chrome" && AppMenu.menus.length === 6),
            () => {
                ok(AppMenu.menus[0].label === "Chrome" && AppMenu.menus[1].children[0].exec === "google-chrome-stable --new-window", "appmenu: Chrome -> liens utiles", AppMenu.menus.map(m => m.label).join(","));
                Niri.setWindows({ 10: { id: 10, pid: 4242, app_id: "fili-file", title: "user" } });
                Niri.focusedId = 10;
            },
            wait(() => {}, () => AppMenu.appId === "fili-file" && AppMenu.menus.length === 6),
            () => {
                ok(AppMenu.source === "fallback" && AppMenu.noMenu["fili-file"] === undefined, "appmenu: a fallback file takes precedence over AT-SPI (no request)", AppMenu.source);
                ok(AppMenu.menus.map(m => m.label).join() === "Casier,File,Edit,View,Go,Window" && AppMenu.menus[1].children[0].keys === "Super+E", "appmenu: fili-file -> bar menus, shortcut from the niri bind", AppMenu.menus.map(m => m.label).join());
                const copy = AppMenu.menus[2].children[3];
                ok(copy.label === "Copy" && copy.keys === "Ctrl+C", "appmenu: fili-file -> Copy with its shortcut", copy.label + " " + copy.keys);
                ok(copy.enabled === true, "appmenu: fili-file -> Copy enabled by default");
                // The application publishes the impossible commands (nothing selected): the bar greys them out, then re-enables them
                AppMenu.onState(JSON.stringify({ disabled: ["copy", "cut", "trash"] }));
                const grey = AppMenu.menus[2].children;
                ok(grey[3].label === "Copy" && grey[3].enabled === false && grey[2].enabled === false && grey[4].label === "Paste" && grey[4].enabled === true, "appmenu: fili-file -> impossible commands greyed out (Cut, Copy), the others enabled (Paste)", grey.map(g => g.enabled).join());
                AppMenu.onState("pas du json");
                ok(AppMenu.menus[2].children[3].enabled === true, "appmenu: unreadable state -> everything enabled");
                FiliTheme.ran = [];
                AppMenu.openAt(2, t.find(t.bar.contentItem, "appmenu-2"), t.bar);
                AppMenu.activate(copy);
                ok(FiliTheme.ran.join() === "fili-file ctl --pid 4242 action copy", "appmenu: control command targeting the window process (%pid)", FiliTheme.ran.join());
                ok(AppMenu.menus[4].children.some(c => c.exec === 'fili-file ctl --pid %pid goto "$HOME/Documents"'), "appmenu: fili-file -> go to a folder through fili-file ctl goto");
                // "…": the menus that do not fit in the free space go into a title, as submenus
                const h = t.find(t.bar.contentItem, "appmenu");
                h.maxWidth = 200;
                ok(h.fit >= 1 && h.fit < 6 && h.overflow && h.titleAt(h.fit) === t.find(t.bar.contentItem, "appmenu-more"), "appmenu: reduced room -> first titles and \u201c…\u201d", "fit " + h.fit);
                AppMenu.openAt(h.fit, h.titleAt(h.fit), t.bar, h);
                ok(AppMenu.more && AppMenu.levels[0].length === 6 - h.fit && AppMenu.levels[0][0].label === AppMenu.menus[h.fit].label, "appmenu: \u201c…\u201d -> list of the remaining menus", AppMenu.levels[0].length);
                AppMenu.enter(0, AppMenu.levels[0][0], 0, 0);
                ok(AppMenu.levels.length === 2 && AppMenu.levels[1] === AppMenu.menus[h.fit].children || AppMenu.levels[1].length === AppMenu.menus[h.fit].children.length, "appmenu: \u201c…\u201d -> a menu opens as a submenu");
                AppMenu.close();
                ok(!AppMenu.more, "appmenu: \u201c…\u201d closed again");
                h.maxWidth = 100000;
                ok(!h.overflow && h.fit === 6 && h.titleAt(6) === null, "appmenu: enough room -> all the titles, no \u201c…\u201d", "fit " + h.fit);
                Niri.setWindows({ 9: { id: 9, pid: 0, app_id: "org.exemple.Inconnu", title: "x" } });
                Niri.focusedId = 9;
            },
            wait(() => {}, () => AppMenu.appId === "org.exemple.Inconnu" && AppMenu.menus.length === 2),
            () => {
                ok(AppMenu.menus.map(m => m.label).join() === "Inconnu,Window", "appmenu: unknown application -> name taken from the app-id, Window menu", AppMenu.menus.map(m => m.label).join());
                // Answer of fili-appmenu: lazy GTK3 menu, AT-SPI entry
                AppMenu.pending = true;
                AppMenu.onMenu(AppMenu.gen, JSON.stringify({ items: [
                    { label: "File", kind: "sub", enabled: true, check: 0, svc: ":1.2", path: "/m/1", children: [] },
                    { label: "Edit", kind: "sub", enabled: true, check: 0, svc: ":1.2", path: "/m/2", children: [
                        { label: "Copy", kind: "item", enabled: true, check: 0, keys: "Ctrl+C", svc: ":1.2", path: "/m/3", children: [] },
                        { label: "", kind: "sep", enabled: true, check: 0, svc: ":1.2", path: "/m/4", children: [] },
                        { label: "Wrap", kind: "item", enabled: false, check: 2, svc: ":1.2", path: "/m/5", children: [] },
                        { label: "Find", kind: "sub", enabled: true, check: 0, svc: ":1.2", path: "/m/6", children: [
                            { label: "Next", kind: "item", enabled: true, check: 0, svc: ":1.2", path: "/m/7", children: [] }] }] }] }));
                ok(AppMenu.source === "atspi" && AppMenu.menus.map(m => m.label).join() === "Inconnu,File,Edit,Window", "appmenu: AT-SPI menus -> between the application menu and Window", AppMenu.menus.map(m => m.label).join());
                AppMenu.openAt(2, t.find(t.bar.contentItem, "appmenu-2"), t.bar);
                const edit = AppMenu.levels[0];
                ok(edit.length === 4 && edit[1].kind === "sep" && edit[2].check === 2 && !edit[2].enabled && edit[3].kind === "sub", "appmenu: AT-SPI menu -> separator, checked box, greyed-out entry, submenu");
                ok(edit[0].keys === "Ctrl+C" && edit[2].keys === "", "appmenu: shortcut of an AT-SPI entry kept", edit[0].keys);
                FiliTheme.ran = [];
                AppMenu.activate(edit[2]);
                ok(AppMenu.open && FiliTheme.ran.length === 0, "appmenu: greyed-out entry -> nothing");
                AppMenu.activate(edit[0]);
                ok(FiliTheme.ran.join() === FiliTheme.bin + "/fili-appmenu do :1.2 /m/3", "appmenu: AT-SPI entry -> fili-appmenu do", FiliTheme.ran.join());
                // Keyboard: ↑/↓ skips separators and greyed-out entries, → opens the submenu, ← closes it
                AppMenu.close();
                AppMenu.openAt(2, t.find(t.bar.contentItem, "appmenu-2"), t.bar);
                AppMenu.keyboard = true;
                AppMenu.keyMove(1);
                ok(AppMenu.sel[0] === 0, "appmenu keyboard: ↓ -> first entry", JSON.stringify(AppMenu.sel));
                AppMenu.keyMove(1);
                ok(AppMenu.sel[0] === 3, "appmenu keyboard: ↓ skips the separator and the greyed-out entry", JSON.stringify(AppMenu.sel));
                AppMenu.keyMove(1);
                ok(AppMenu.sel[0] === 0, "appmenu keyboard: ↓ wraps to the first entry", JSON.stringify(AppMenu.sel));
                AppMenu.keyMove(-1);
                ok(AppMenu.sel[0] === 3, "appmenu keyboard: ↑ goes back to the last entry", JSON.stringify(AppMenu.sel));
                AppMenu.keyRight();
                ok(AppMenu.levels.length === 2 && AppMenu.levels[1][0].label === "Next" && AppMenu.sel[1] === 0, "appmenu keyboard: → opens the submenu, first item selected", JSON.stringify(AppMenu.sel));
                AppMenu.keyLeft();
                ok(AppMenu.levels.length === 1 && AppMenu.openIndex === 2, "appmenu keyboard: ← closes the submenu", AppMenu.levels.length);
                AppMenu.keyLeft();
                ok(AppMenu.openIndex === 1 && AppMenu.keyboard, "appmenu keyboard: ← at the first level -> previous menu (stays in keyboard mode)", AppMenu.openIndex);
                AppMenu.keyRight();
                ok(AppMenu.openIndex === 2, "appmenu keyboard: → on a plain entry -> next menu", AppMenu.openIndex);
                AppMenu.close();
                ok(!AppMenu.open && AppMenu.levels.length === 0 && !AppMenu.keyboard, "appmenu: fermeture");
            },
            // BarState: states read from their files (agenda, timer, drawer), without a script
            () => {
                const now = 1000000;
                // AlertModule (the mail, chat and calendar plugins are instances of it)
                const mk = props => alertComp.createObject(null, props);
                const mail = mk({ kind: "mail", title: "Mail", glyph: "\uf0e0", url: "https://mail.example.org" });
                const m = mail.build("Alice\tBonjour\nBob\tSalut\n", null, now);
                ok(m.text === "\uf0e0 2" && m["class"] === "active" && m.tooltip.title === "Mail" && m.tooltip.rows[0][0] === "Alice" && m.tooltip.rows[0][1] === "Bonjour" && m.tooltip.rows[1][0] === "Bob", "AlertModule: alerte mail", JSON.stringify(m));
                const cal = mk({ kind: "cal", title: "Calendar", glyph: "\uf073", render: (rows, n) => {
                    const live = rows.filter(x => Number(x[0]) >= n - 300).sort((x, y) => Number(x[0]) - Number(y[0]));
                    return live.length ? { text: live[0][2] + " " + live[0][1], rows: live.map(x => [x[1], x[2] ?? ""]) } : null;
                } });
                const c = cal.build((now - 400) + "\t10:00\tVieux\n" + (now + 600) + "\t11:00\tRéunion\n", null, now);
                ok(c.text === "\uf073 Réunion 11:00" && JSON.stringify(c.tooltip).indexOf("Vieux") < 0, "AlertModule: render (agenda), past event ignored", JSON.stringify(c));
                ok(cal.build((now - 400) + "\t10:00\tVieux\n", null, now).text === "", "AlertModule: expired agenda hidden");
                const wa = mk({ kind: "chat", title: "Chat", glyph: "W" });
                const w = wa.build("", "3\n", now);
                ok(w.text === "W 3" && w.tooltip.title === "Chat" && w.tooltip.rows[0][1] === "3", "AlertModule: unread counter takes priority", JSON.stringify(w));
                ok(wa.build("x\ty\n", "0", now).text === "", "AlertModule: counter at 0 hides the alert");
                ok(mail.objectName === "mail" && mail.idleGlyph === "\uf0e0", "AlertModule: objectName = kind, drawer icon = icon");
                // Displayed value (BarScript.value): the alert while there is one, else nothing (drawer folded)
                const live = mk({ kind: "zzz-test", title: "Test", glyph: "T" });
                ok(live.value.text === "" && live.shown.text === "", "AlertModule: without a file, nothing to show", JSON.stringify(live.value));
                live.destroy();
                FiliTheme.ran = [];
                mail.hover.press(Qt.LeftButton);
                ok(FiliTheme.ran.join("\n").indexOf("bar-alert open mail 'https://mail.example.org'") >= 0, "AlertModule: click -> bar-alert open mail URL", JSON.stringify(FiliTheme.ran));
                mail.destroy();
                // The Facteur mail module: an alert of kind "mail" fed by `fili-mail daemon`, click opens the application
                const facteur = mailComp.createObject(null, {});
                const fm = facteur.build("Alice\tBonjour\n", "4\n", now);
                ok(facteur.objectName === "mail" && fm.text === "\uf0e0 4" && fm.tooltip.rows[1][0] === "Alice", "mail module: counter and recent messages", JSON.stringify(fm));
                FiliTheme.ran = [];
                facteur.hover.press(Qt.LeftButton);
                ok(FiliTheme.ran.join("\n").indexOf("fili-mail") >= 0, "mail module: click -> fili-mail", JSON.stringify(FiliTheme.ran));
                facteur.destroy();
                cal.destroy();
                wa.destroy();
                ok(BarState.timerFor("S", now - 65, now).text === " 01:05", "BarState: stopwatch", BarState.timerFor("S", now - 65, now).text);
                const r = BarState.timerFor("T", now + 3700, now);
                ok(r.text === " 1:01:40" && r["class"] === "active", "BarState: minuteur (heures)", r.text);
                ok(BarState.timerFor("T", now - 1, now)["class"] === "done" && BarState.timerFor("", 0, now)["class"] === "idle", "BarState: timer elapsed / idle");
                // AI agent (fili-ai-session): rest, working, question waiting, turn finished without being looked at
                ok(probeAgent.aiFor({ sessions: [] }, null, {})["class"] === "off", "BarState: AI agent without a session");
                const lim = { five_hour: { used_percentage: 34.4, resets_at: now + 3600 }, seven_day: { used_percentage: 12 }, seen: now };
                const busy = probeAgent.aiFor({ sessions: [{ id: "a", state: "working", window: 7, title: "Icône IA", ctx: 42.6, cost: 1.5, model: "Opus" }], limits: lim }, null, { 7: { title: "✳ Icône IA" } }, now);
                ok(busy["class"] === "working" && busy.tooltip.rows[0][0] === "Icône IA" && busy.tooltip.rows[0][1].indexOf("context 43 %") >= 0
                   && busy.tooltip.rows.some(r => r[0] === "5-hour limit" && r[1].startsWith("34 %") && Math.abs(r[2].value - 0.344) < 1e-6 && Math.abs(r[2].mark - 0.8) < 0.01), "BarState: AI agent working, card (title, context, limits and gauges)", JSON.stringify(busy));
                const ask = probeAgent.aiFor({ sessions: [{ id: "a", state: "waiting", attention: true, window: 7, message: "Bash?" }] }, null, {});
                ok(ask.text.endsWith(" ASK") && ask["class"] === "waiting" && ask.tooltip.rows.some(r => r[1] === "Bash?"), "BarState: AI agent waiting (ASK)", JSON.stringify(ask));
                // From the version of Lia that shows the plan limits next to the icon (none in the older pinned ones)
                if (probeAgent.aiStack) {
                    const plan = probeAgent.aiStack({ five_hour: { used_percentage: 93.4, resets_at: 2000 }, seven_day: { used_percentage: 12, resets_at: 500 } }, 1000);
                    ok(JSON.stringify(plan) === JSON.stringify([["5h", "93%", true], ["7d", "0%", false]]), "BarState: AI agent, both plan limits next to the icon (warning at 90, window over = 0)", JSON.stringify(plan));
                }
                ok(probeAgent.aiFor({ sessions: [{ id: "a", state: "waiting", attention: true, window: 7 }] }, 7, {})["class"] === "idle", "BarState: AI agent looked at, no longer highlighted");
                ok(probeAgent.aiFor({ sessions: [{ id: "a", state: "done", attention: true, window: 7 }, { id: "b", state: "idle" }] }, null, {}).text.endsWith(" DONE"), "BarState: AI agent, turn finished (DONE)");
                // From the version of Lia where DONE and ASK fade and leave the plan limits visible
                if (probeAgent.doneSeconds !== undefined) {
                    const calling = (state, age) => probeAgent.aiFor({ sessions: [{ id: "a", state: state, attention: true, window: 7, updated: now - age }], limits: lim }, null, {}, now);
                    const fresh = calling("done", 10);
                    ok(fresh.text.endsWith(" DONE") && fresh.stack.length === 2, "BarState: AI agent, DONE keeps the plan limits", JSON.stringify(fresh));
                    ok(calling("done", 300)["class"] === "idle", "BarState: AI agent, DONE fades after 2 minutes");
                    const asking = calling("waiting", 300);
                    ok(asking.text.endsWith(" ASK") && asking.stack.length === 2, "BarState: AI agent, ASK keeps the plan limits", JSON.stringify(asking));
                    ok(calling("waiting", 700)["class"] === "idle", "BarState: AI agent, an old ASK fades after 10 minutes");
                }
            },
            wait(() => t.shell('echo "S $(( $(date +%s) - 65 ))" > "$XDG_RUNTIME_DIR/bar-timer"'),
                 () => BarState.timerFile.kind === "S"),
            () => {
                // At once, before any tick: the second is read again when the file changes
                ok(/ 01:0[3-9]$/.test(BarState.timer.text), "BarState: stopwatch read from bar-timer (FileView), from the current second", BarState.timer.text);
                const h = t.find(t.bar.contentItem, "tray-handle");
                // Text actually displayed by the module (a Text child), not only its property
                const shown = item => (item.children ?? []).some(c => (typeof c.text === "string" && c.text.indexOf("") >= 0) || shown(c));
                ok(shown(h), "BarState: drawer chevron shown by BarScript (value)");
                FiliTheme.ran = [];
            },
            wait(() => t.shell('echo "T $(( $(date +%s) - 1 ))" > "$XDG_RUNTIME_DIR/bar-timer"'), () => FiliTheme.ran.join("\n").indexOf("bar-timer expire") >= 0),
            () => ok(BarState.timer["class"] === "done", "BarState: timer elapsed -> bar-timer expires", FiliTheme.ran.join(" ")),
            wait(() => t.shell('rm -f "$XDG_RUNTIME_DIR/bar-timer"'), () => BarState.timerFile.kind === ""),
            () => ok(BarState.timer["class"] === "idle", "BarState: files removed -> idle"),
            // Bluetooth: number of connected devices (or OFF / SHARE), no more ON; icon alone without an adapter (CI)
            () => {
                const bt = t.find(t.bar.contentItem, "bluetooth");
                ok(/^[^ ]+( (OFF|SHARE|\d+))?$/.test(bt.text) && (bt.adapter ? bt.text.indexOf(" ") > 0 : bt.text.indexOf(" ") < 0), "fili-bar bluetooth: number of connected devices (icon alone without an adapter)", bt.text);
            },
            // Backup running: blinks through a Timer (opacity toggled every second), not through an animation
            () => BarState.setBackup({ text: "", class: "active", tooltip: "test" }),
            wait(() => {}, () => {
                const row = t.find(t.bar.contentItem, "backup").children.find(c => c.spacing !== undefined);
                return row && row.opacity < 1;
            }, 3000),
            () => {
                const row = t.find(t.bar.contentItem, "backup").children.find(c => c.spacing !== undefined);
                ok(row.opacity === 0.35, "fili-bar backup running: blinks", row.opacity);
                BarState.setBackup({ text: "" });
            },
            wait(() => {}, () => t.find(t.bar.contentItem, "backup").children.find(c => c.spacing !== undefined).opacity === 1, 3000),
            () => ok(true, "fili-bar backup: opacity restored when the blinking stops"),

            // ───── fili-launcher ─────
            () => {
                const p = FiliLauncher.parse("  Applications ›  ‹Mod+D›");
                ok(p.glyph === "" && p.text === "Applications" && p.sub && p.key === "Mod+D", "fili-launcher splits glyph / label / submenu / key", JSON.stringify(p));
                const q = FiliLauncher.parse("Google Chrome");
                ok(q.glyph === "" && q.text === "Google Chrome" && !q.sub && q.key === "", "fili-launcher plain line", JSON.stringify(q));
                ok(FiliLauncher.match("Night light", ["nig"]) !== null && FiliLauncher.match("Night light", ["xyz"]) === null, "fili-launcher match");
                ok(FiliLauncher.match("Réglages", ["regl"]) !== null && FiliLauncher.match("Réglages", ["regl"]).hits.join() === "0,1,2,3" && FiliLauncher.fold("Éé À") === "ee a", "fili-launcher accents ignored (regl -> Réglages)");
                ok(FiliLauncher.match("Casier", ["file"], " files fichiers file ") !== null && FiliLauncher.match("Casier", ["file"], "") === null
                    && FiliLauncher.match("Lia", ["ia"], " ai assistant ia chat ") !== null && FiliLauncher.match("Lia", ["xyz"], " ai assistant ia chat ") === null, "fili-launcher keywords (Casier <- file, Lia <- ia)");
            },
            wait(() => t.shell("printf 'Alpha\\nBeta app\\nGamma › sous\\n' | " + t.bin + "/fili-shell launcher --prompt 'Style › '; echo \"rc=$?\""),
                 () => FiliLauncher.open && FiliLauncher.entries.length === 3),
            () => {
                ok(FiliLauncher.crumb === "STYLE", "fili-launcher fil d'Ariane", FiliLauncher.crumb);
                FiliLauncher.current = 1;
                FiliLauncher.accept();
            },
            wait(() => {}, () => t.shellOut !== null),
            () => ok(t.shellOut.out.trim() === "Beta app\nrc=0", "fili-launcher choice -> output and code 0", JSON.stringify(t.shellOut.out)),
            // Two requests in a row: the second keeps nothing of the first (old asynchronous read bug)
            wait(() => t.shell("printf 'Un\\nDeux\\n' | " + t.bin + "/fili-shell launcher --prompt 'Test › '; echo \"rc=$?\""),
                 () => FiliLauncher.open && FiliLauncher.entries.length === 2 && FiliLauncher.entries[0].text === "Un"),
            () => FiliLauncher.finish(10, ""),
            wait(() => {}, () => t.shellOut !== null),
            () => ok(t.shellOut.out.trim() === "rc=10", "fili-launcher Shift+Backspace -> code 10", JSON.stringify(t.shellOut.out)),
            wait(() => t.shell("printf 'X\\n' | " + t.bin + "/fili-shell launcher --prompt 'T › '; echo \"rc=$?\""), () => FiliLauncher.open),
            () => {
                FiliLauncher.query = "texte libre";
                ok(FiliLauncher.shown.length === 0, "fili-launcher filter with no result");
                FiliLauncher.accept();
            },
            wait(() => {}, () => t.shellOut !== null),
            () => ok(t.shellOut.out.trim() === "texte libre\nrc=0", "fili-launcher typed text without a match", JSON.stringify(t.shellOut.out)),
            wait(() => t.shell("printf 'X\\n' | " + t.bin + "/fili-shell launcher --prompt 'T › ' & sleep 0.5; " + t.bin + "/fili-shell launcher close; echo \"close=$?\"; wait"),
                 () => t.shellOut !== null),
            () => ok(t.shellOut.out.indexOf("close=0") >= 0 && !FiliLauncher.open, "fili-shell launcher close closes the fili-launcher", JSON.stringify(t.shellOut.out)),
            // The caller's example of what to type shows in the empty field (bar-event: how to write a reminder)
            wait(() => t.shell(t.bin + "/fili-shell launcher --prompt-only 'Event: ' --placeholder '+30m Bread'; echo \"rc=$?\""), () => FiliLauncher.open),
            () => {
                ok(FiliLauncher.req?.placeholder === "+30m Bread" && FiliLauncher.req?.promptOnly === true, "fili-launcher --placeholder reaches the field", JSON.stringify(FiliLauncher.req));
                FiliLauncher.query = "+30m Bread";
                FiliLauncher.accept();
            },
            wait(() => {}, () => t.shellOut !== null),

            // ───── fili-notification ─────
            wait(() => t.shell("notify-send -a test 'Résumé test' 'Corps du test'"), () => FiliNotification.popups.length === 1),
            () => ok(FiliNotification.popups[0].n.summary === "Résumé test", "fili-notification bubble received"),
            () => ok(FiliTheme.ran.filter(c => c === "sound notification").length === 1, "fili-sound: one sound on the received notification", JSON.stringify(FiliTheme.ran.slice(-3))),
            wait(() => t.shell(t.bin + "/fili-shell notification dismiss 'Résumé test'"), () => FiliNotification.popups.length === 0),
            () => ok(FiliNotification.history.length === 1 && FiliNotification.history[0].summary === "Résumé test", "fili-notification closed -> history"),
            () => ok(typeof FiliNotification.history[0].icon === "string", "fili-notification history: icon kept (string, empty without an icon)"),
            wait(() => t.shell(t.bin + "/fili-shell notification history"), () => t.shellOut !== null),
            () => {
                let h = [];
                try {
                    h = JSON.parse(t.shellOut.out);
                } catch (e) {}
                ok(h.length === 1 && h[0].summary === "Résumé test", "fili-shell notification history (JSON)", t.shellOut.out);
            },
            // Settings of the notifications, for Réglages: read as JSON, changed one key at a time, a bad value refused
            wait(() => t.shell(t.bin + "/fili-shell notification settings"), () => t.shellOut !== null),
            () => {
                let st = {};
                try {
                    st = JSON.parse(t.shellOut.out);
                } catch (e) {}
                ok(st.dnd === false && st.sound === true && typeof st.default_sound === "string" && st.apps.some(a => a.name === "test" && a.enabled), "fili-shell notification settings (JSON)", t.shellOut.out);
            },
            wait(() => t.shell(t.bin + "/fili-shell notification set app-enabled off test"), () => t.shellOut !== null),
            () => ok(t.shellOut.code === 0 && !FiliSound.enabledFor("test"), "fili-shell notification set app-enabled off APP", JSON.stringify(t.shellOut)),
            wait(() => t.shell(t.bin + "/fili-shell notification set app-enabled on test"), () => t.shellOut !== null),
            wait(() => t.shell(t.bin + "/fili-shell notification set fullscreen maybe"), () => t.shellOut !== null),
            () => ok(t.shellOut.code === 1 && FiliNotification.quietFullscreen && FiliSound.enabledFor("test"), "fili-shell notification set: bad value refused, code 1", JSON.stringify(t.shellOut)),
            wait(() => t.shell("notify-send -a test 'Deux' 'b'; notify-send -a test 'Trois' 'c'"), () => FiliNotification.popups.length === 2),
            wait(() => t.shell(t.bin + "/fili-shell notification dismiss-all"), () => FiliNotification.popups.length === 0),
            // Fullscreen: no bubble except critical ones, the others go to the history
            () => {
                const s = Quickshell.screens[0];
                t.niriWas = [Niri.workspaces, Niri.windows, Niri.focusedId, FiliNotification.history];
                const full = h => {
                    Niri.workspaces = [{ id: 1, idx: 1, output: s.name, is_active: true }];
                    Niri.windows = { 7: { id: 7, workspace_id: 1, layout: { window_size: [s.width, h] } } };
                    Niri.focusedId = 7;
                    return Niri.fullscreen();
                };
                ok(!full(s.height - 40), "niri: a maximized window is not fullscreen");
                ok(full(s.height), "niri: a window covering its screen is fullscreen");
            },
            wait(() => t.shell("notify-send -a test 'Muette' 'b'; notify-send -a test -u critical 'Urgente' 'c'"), () => FiliNotification.popups.some(p => p.n.summary === "Urgente")),
            () => ok(FiliNotification.popups.length === 1 && FiliNotification.history.some(h => h.summary === "Muette"), "fili-notification fullscreen: only the critical one gets a bubble, the other goes to the history"),
            () => {
                FiliNotification.setQuietFullscreen(false);
            },
            wait(() => t.shell("notify-send -a test 'Visible' 'b'"), () => FiliNotification.popups.some(p => p.n.summary === "Visible")),
            () => {
                ok(true, "fili-notification fullscreen: the switch off brings the bubbles back");
                FiliNotification.setQuietFullscreen(true);
                FiliNotification.dismissAll();
                [Niri.workspaces, Niri.windows, Niri.focusedId, FiliNotification.history] = t.niriWas;
            },
            // niri screenshot: the file comes as a file:// URL (app_icon from niri, image-path from notify-send -i); a click opens it in Épreuve (fili-preview)
            wait(() => t.shell("notify-send -a niri -i 'file:///tmp/Shot%20it%27s.png' 'Screenshot captured' 'b'"), () => FiliNotification.popups.length === 1),
            () => {
                FiliTheme.ran = [];
                FiliNotification.activate(FiliNotification.popups[0].n);
                const cmd = FiliTheme.ran.join("\n");
                ok(cmd === "xdg-open '/tmp/Shot it'\\''s.png'" && FiliNotification.popups.length === 0, "fili-notification: click on a niri screenshot -> its default application", JSON.stringify(FiliTheme.ran));
            },
            // The screenshot bubble has Open and Edit buttons: Edit opens fili-photocraft; the usual delay, not 60 s
            wait(() => t.shell("notify-send -a niri -i 'file:///tmp/Shot2.png' 'Screenshot captured' 'b'"), () => FiliNotification.popups.length === 1),
            () => {
                const n = FiliNotification.popups[0].n;
                const b = FiliNotification.buttons(n).map(x => x.identifier).join(",");
                ok(b === "shot-open,shot-edit" && FiliNotification.timeout(n) <= 10000, "fili-notification: screenshot with Open and Edit buttons", b + " " + FiliNotification.timeout(n));
                FiliTheme.ran = [];
                FiliNotification.answer(n, "shot-edit");
                const cmd = FiliTheme.ran.join("\n");
                ok(/\/fili-defaults edit '\/tmp\/Shot2.png'$/.test(cmd) && FiliNotification.popups.length === 0, "fili-notification: Edit goes to the editor of Settings (fili-defaults edit)", JSON.stringify(FiliTheme.ran));
            },
            // Verification codes: a Copy button when the text speaks of a code; years, times and plain numbers left alone
            () => {
                const c = (a, b) => FiliNotification.codeOf(a, b);
                ok(c("Google", "G-482913 is your verification code") === "482913" && c("Votre code de connexion", "Code : 123-456") === "123456"
                   && c("Sign-in code", "<b>4821</b>") === "4821", "fili-notification: verification codes found", [c("Google", "G-482913 is your verification code"), c("Votre code de connexion", "Code : 123-456"), c("Sign-in code", "<b>4821</b>")].join(" "));
                ok(c("Réunion", "Salle 123456 à 11:00") === "" && c("Your code review", "Merged in 2026") === "" && c("Login", "at 10:30, 2 new") === "",
                   "fili-notification: no code in ordinary text", [c("Réunion", "Salle 123456 à 11:00"), c("Your code review", "Merged in 2026"), c("Login", "at 10:30, 2 new")].join("|"));
            },
            wait(() => t.shell("notify-send -a bank 'Code de vérification' 'Votre code : 905172'"), () => FiliNotification.popups.length === 1),
            () => {
                const n = FiliNotification.popups[0].n;
                const b = FiliNotification.buttons(n);
                ok(b.length === 1 && b[0].identifier === "copy-code" && b[0].text.indexOf("905172") >= 0, "fili-notification: Copy button for a verification code", JSON.stringify(b.map(x => x.text)));
                FiliTheme.ran = [];
                FiliNotification.answer(n, "copy-code");
                ok(FiliTheme.ran.indexOf("wl-copy 905172") >= 0 && FiliNotification.popups.length === 0, "fili-notification: Copy puts the code in the clipboard", JSON.stringify(FiliTheme.ran));
                FiliNotification.history = FiliNotification.history.slice(1);
            },
            // Mod+Alt+B (fili-shell notification act): the newest bubble, its code copied
            wait(() => t.shell("notify-send -a a 'Old' 'x'; notify-send -a bank 'Sign-in code' '771204'"), () => FiliNotification.popups.length === 2),
            wait(() => {
                FiliTheme.ran = [];
                t.shell(t.bin + "/fili-shell notification act");
            }, () => FiliNotification.popups.length === 1),
            () => {
                ok(FiliTheme.ran.indexOf("wl-copy 771204") >= 0 && FiliNotification.popups[0].n.summary === "Old", "fili-shell notification act: newest bubble, code copied", JSON.stringify(FiliTheme.ran));
                FiliNotification.dismissAll();
                FiliNotification.history = FiliNotification.history.slice(2);
            },
            () => ok(FiliNotification.history.length === 3, "fili-shell notification dismiss-all"),
            // A notification naming a panel hangs under its module and opens it on its argument. The bubble goes to the screen
            // that has the focus and the bench has a bar on the first one only: the focus is put there
            wait(() => {
                t.niriWas = Niri.workspaces;
                Niri.workspaces = Niri.workspaces.map(w => Object.assign({}, w, { output: Quickshell.screens[0].name }));
                t.shell("notify-send -a test --hint=string:x-fili-panel:network --hint=string:x-fili-panel-arg:7 'Anchored' 'b'");
            }, () => FiliNotification.anchor !== null),
            () => ok(FiliNotification.anchor.panel === "network" && FiliNotification.groups(true).length === 1 && FiliNotification.groups(false).every(g => g.items.every(p => p.n.summary !== "Anchored")), "fili-notification hangs under the module of its panel", JSON.stringify(FiliNotification.anchor?.panel)),
            () => {
                FiliNotification.activate(FiliNotification.popups.find(p => p.n.summary === "Anchored").n);
                ok(FiliPanel.view === "network" && FiliPanel.arg === "7" && !FiliNotification.popups.some(p => p.n.summary === "Anchored"), "fili-notification: a click opens the panel on the argument", FiliPanel.view + " " + FiliPanel.arg);
                FiliPanel.close();
                Niri.workspaces = t.niriWas;
                // The history is counted by the next checks
                FiliNotification.history = FiliNotification.history.slice(1);
            },
            wait(() => {
                FiliNotification.dnd = true;
                t.shell("notify-send -a test 'Silence' 'd'");
            }, () => t.shellOut !== null && FiliNotification.history.length === 4),
            () => {
                ok(FiliNotification.popups.length === 0, "fili-notification do not disturb: no bubble, entry in the history");
                ok(FiliTheme.ran.filter(c => c === "sound notification").length <= 2, "fili-sound: no sound in do not disturb", FiliTheme.ran.filter(c => c.indexOf("sound") === 0).length);
                FiliNotification.dnd = false;
            },
            // Action buttons (notify-send -A): the answer goes back to the app, the bubble stays 60 s to leave time
            wait(() => t.shell("notify-send -a test -t 30000 -A allow=Autoriser -A deny=Refuser 'Question' 'Autoriser ?'"), () => FiliNotification.popups.length === 1),
            () => {
                const n = FiliNotification.popups[0].n;
                ok(FiliNotification.buttons(n).map(a => a.identifier).join() === "allow,deny", "fili-notification: deux boutons d'action", JSON.stringify(FiliNotification.buttons(n).map(a => a.identifier)));
                ok(FiliNotification.timeout(n) === 30000, "fili-notification: a bubble with buttons stays for the requested delay (30 s)", String(FiliNotification.timeout(n)));
                FiliNotification.answer(n, "deny");
            },
            wait(() => {}, () => t.shellOut !== null),
            () => ok(t.shellOut.out.trim() === "deny" && FiliNotification.popups.length === 0, "fili-notification: the reply goes back to notify-send and closes the bubble", JSON.stringify(t.shellOut.out)),
            // fili-sound: charger plugged in (sound only when plugged in), mute settings
            () => {
                FiliTheme.ran = [];
                FiliSound.ac = false;
                FiliSound.acEvent(true);
                ok(FiliTheme.ran.length === 1 && FiliTheme.ran[0] === "sound power-plug", "fili-sound: sound when the charger is plugged in", JSON.stringify(FiliTheme.ran));
                FiliSound.acEvent(true);
                FiliSound.acEvent(false);
                ok(FiliTheme.ran.length === 1, "fili-sound: no repeat and no sound on unplugging", JSON.stringify(FiliTheme.ran));
                FiliSound.set("plug", false);
                FiliSound.acEvent(true);
                ok(FiliTheme.ran.length === 1 && !FiliSound.plug, "fili-sound: charger sound muted", JSON.stringify(FiliTheme.ran));
                FiliSound.set("plug", true);
                FiliSound.set("notify", false);
                FiliSound.notified();
                ok(FiliTheme.ran.length === 1 && !FiliSound.notify, "fili-sound: notification sound muted", JSON.stringify(FiliTheme.ran));
                FiliSound.set("notify", true);
                FiliTheme.ran = [];
                FiliSound.notified("niri");
                ok(FiliTheme.ran.length === 0, "fili-sound: no sound for the screenshot (niri)", JSON.stringify(FiliTheme.ran));
            },

            // ───── fili-tooltip ─────
            () => {
                const c = FiliTooltip.normalize("<tt>CPU &amp; mémoire</tt>");
                ok(c.text === "CPU & mémoire" && c.mono === true, "fili-tooltip Pango text -> plain monospaced text", JSON.stringify(c));
                ok(FiliTooltip.empty({}) && !FiliTooltip.empty({ title: "x" }), "fili-tooltip fiche vide");
            },

            // ───── FiliInfo: cards requested from bar-stats (standard input) or composed (displays, niri socket) ─────
            wait(() => {
                t.cards = {};
                for (const x of ["network", "traffic", "power", "display", "monitor"])
                    FiliInfo.request(x);
            }, () => ["network", "traffic", "power", "display", "monitor"].every(x => t.cards[x]), 10000),
            () => {
                for (const topic of ["network", "traffic", "power", "display"]) {
                    const c = t.cards[topic];
                    ok(c && c.title && Array.isArray(c.rows) && c.hint, "FiliInfo " + topic + ": title, rows, hint", JSON.stringify(c));
                }
                ok(t.cards.monitor.title === "System" && t.cards.monitor.rows.length > 4, "FiliInfo monitor: fiche", JSON.stringify(t.cards.monitor));
                ok(t.cards.display.rows.length > 0, "FiliInfo display: sorties de niri", JSON.stringify(t.cards.display));
                const tr = t.cards.traffic.rows;
                ok(tr.length > 0 && tr.every(r => r[1] !== ""), "FiliInfo traffic: throughput per application", JSON.stringify(t.cards.traffic));
                const net = t.find(t.bar.contentItem, "network");
                ok(net && net.tipInfo === "traffic" && net.tipEvery > 0, "network tooltip: throughput per application, refreshed while hovered", net ? net.tipInfo + " " + net.tipEvery : "no module");
            },

            // ───── fili-panel: every view loads without an error, then fili-net ─────
            () => {
                for (const v of ["network", "audio", "recorder", "bluetooth", "power", "monitor", "keyboard", "display"]) {
                    FiliPanel.view = v;
                    ok(FiliPanel.loaded !== null, "fili-panel " + v + ": view loaded");
                    FiliPanel.close();
                    ok(FiliPanel.loaded === null, "fili-panel " + v + ": view released on close");
                }
            },
            // fili-settings display: fixture of two outputs, snapping, niri commands, confirmation and rollback
            () => {
                FiliSettings.show("display");
                const d = FiliSettings.loaded;
                const mode = (w, h, r) => ({ width: w, height: h, refresh_rate: r, is_preferred: false });
                const out = (name, x, scale, modes) => ({ name, make: "T", model: name, logical: { x, y: 0, width: Math.round(modes[0].width / scale), height: Math.round(modes[0].height / scale), scale, transform: "Normal" }, modes, current_mode: 0, vrr_supported: true, vrr_enabled: false });
                d.outputs = [out("A-1", 0, 2, [mode(2560, 1600, 60001), mode(1920, 1200, 60000), mode(1920, 1200, 120000)]), out("B-1", 1280, 1, [mode(1920, 1080, 60000)])];
                d.sel = "A-1";
                ok(d.active.length === 2 && d.resolutions.length === 2, "fili-settings display: outputs and resolutions", d.resolutions.length);
                ok(d.refreshes.length === 1, "fili-settings display: a single refresh rate, no choice", d.refreshes.length);
                const b = d.outputs[1];
                const p = d.snapPos(b, 1300, 30);
                ok(p.x === 1280 && p.y === 0, "fili-settings display: snapping to the neighbouring edge", JSON.stringify(p));
                const g = d.snapPos(b, 1400, 900);
                ok(g.x === 1400 && g.y === 800 || g.x === 1280, "fili-settings display: never a gap between two outputs (edge to edge)", JSON.stringify(g));
                FiliTheme.ran = [];
                d.setResolution(d.outputs[0], d.resolutions[1]);
                ok(FiliTheme.ran[0] === "niri msg output 'A-1' mode 1920x1200@120.000", "fili-settings display: resolution -> highest refresh rate", JSON.stringify(FiliTheme.ran));
                ok(d.snap !== null && d.secs === 15, "fili-settings display: change to confirm", d.secs);
                d.setTransform(d.outputs[0], "90");
                ok(d.snap.name === "A-1" && d.snap.current_mode === 0, "fili-settings display: the previous state stays the first one", d.snap.current_mode);
                FiliTheme.ran = [];
                d.revert();
                ok(d.snap === null && FiliTheme.ran[0].indexOf("mode 2560x1600@60.001") > 0 && FiliTheme.ran[0].indexOf("position set 0 0") > 0 && FiliTheme.ran[0].indexOf("scale 2") > 0, "fili-settings display: cancel -> previous state", JSON.stringify(FiliTheme.ran));
                FiliTheme.ran = [];
                d.move(b, 1290, 5);
                ok(FiliTheme.ran.length === 0 && !d.dirty, "fili-settings display: position already in place, nothing pending", JSON.stringify(FiliTheme.ran));
                d.move(b, 1500, 400);
                ok(FiliTheme.ran.length === 0 && d.dirty, "fili-settings display: the move is only pending", JSON.stringify(d.pending));
                d.applyLayout();
                ok(FiliTheme.ran[0] === "niri msg output 'A-1' position set 0 0; niri msg output 'B-1' position set 1280 400", "fili-settings display: Apply pins the position of every output (niri re-places the others)", JSON.stringify(FiliTheme.ran));
                ok(!d.dirty && d.snap === null, "fili-settings display: nothing pending after Apply");
                // Two outputs 67 px apart: Apply closes the gap
                d.outputs = [out("A-1", 0, 2, [mode(2560, 1600, 60001)]), out("B-1", 1347, 1, [mode(1920, 1080, 60000)])];
                ok(d.dirty && d.gapped.length === 2, "fili-settings display: gap detected, Apply enabled", JSON.stringify(d.gapped));
                FiliTheme.ran = [];
                d.applyLayout();
                ok(FiliTheme.ran[0] === "niri msg output 'A-1' position set 67 0; niri msg output 'B-1' position set 1347 0", "fili-settings display: Apply closes the gap (A-1 snaps back to B-1)", JSON.stringify(FiliTheme.ran));
                d.outputs = [out("A-1", 0, 2, [mode(2560, 1600, 60001), mode(1920, 1200, 60000), mode(1920, 1200, 120000)]), out("B-1", 1280, 1, [mode(1920, 1080, 60000)])];
                FiliTheme.ran = [];
                d.resetLayout();
                ok(FiliTheme.ran[0] === "niri msg output 'A-1' position set 0 0; niri msg output 'B-1' position set 1280 0", "fili-settings display: Reset aligns the outputs", JSON.stringify(FiliTheme.ran));
                FiliTheme.ran = [];
                d.setScale(d.outputs[0], 1.5);
                ok(FiliTheme.ran[0] === "niri msg output 'A-1' scale 1.5" && d.snap === null, "fili-settings display: scale without confirmation", JSON.stringify(FiliTheme.ran));
                d.keep();
                ok(d.snap === null, "fili-settings display: keep");
                // Profiles: state of the connected screens, update after an applied change, removal
                d.readProfiles('{"state":"changed","profiles":[{"file":"a.conf","screens":["T A-1","T B-1"],"current":true}]}');
                ok(d.profileState === "changed" && d.profiles.length === 1, "fili-settings display: profile state read", d.profileState);
                const mm = d.miniature([{ x: -1000, y: 0, w: 1000, h: 500 }, { x: 0, y: 0, w: 1000, h: 500 }], 400, 50);
                ok(mm.w === 200 && mm.h === 50 && mm.rects[0].x === 0 && mm.rects[1].x === 100 && mm.rects[1].w === 100, "fili-settings display: saved layout scaled to its box", JSON.stringify(mm));
                FiliTheme.ran = [];
                d.updateProfile();
                ok(FiliTheme.ran[0] === d.saveTool + " update", "fili-settings display: an applied change updates the profile", JSON.stringify(FiliTheme.ran));
                d.setTransform(d.outputs[0], "90");
                FiliTheme.ran = [];
                d.updateProfile();
                ok(FiliTheme.ran.length === 0, "fili-settings display: nothing saved while a change waits to be confirmed", JSON.stringify(FiliTheme.ran));
                d.revert();
                FiliTheme.ran = [];
                d.removeProfile("a.conf");
                ok(FiliTheme.ran[0] === d.saveTool + " remove 'a.conf'", "fili-settings display: remove a profile", JSON.stringify(FiliTheme.ran));
                d.readProfiles("");
                ok(d.profileState === "" && d.profiles.length === 0, "fili-settings display: no status, no list");
                d.setTablet("mirror");
                const mirrored = FiliTheme.ran.indexOf("fili-sidecar on --mirror") >= 0 && d.tablet.on && d.tablet.mirror;
                d.setTablet("off");
                ok(mirrored && FiliTheme.ran.indexOf("fili-sidecar off") >= 0 && !d.tablet.on, "fili-settings display: tablet mirrored, then off", JSON.stringify(FiliTheme.ran));
                // Map: screens named by their model, moved from the keyboard to a side of the others
                ok(d.screenName({ name: "A-1", make: "Maker", model: "Panel" }) === "Panel" && d.screenName({ name: "A-1", make: "Maker", model: "Unknown" }) === "Maker" && d.screenName({ name: "A-1", make: "Unknown", model: null }) === "A-1", "fili-settings display: screen named by model, maker or connector");
                d.pending = ({});
                d.placeSide(d.outputs[1], "left");
                ok(d.pending["B-1"] && d.pending["B-1"].x === -1920 && d.pending["B-1"].y === 0, "fili-settings display: arrow left -> left of the others", JSON.stringify(d.pending));
                d.placeSide(d.outputs[1], "down");
                ok(d.pending["B-1"].x === 0 && d.pending["B-1"].y === d.outputs[0].logical.height, "fili-settings display: arrow down -> below", JSON.stringify(d.pending));
                d.placeSide(d.outputs[1], "right");
                ok(!d.pending["B-1"], "fili-settings display: back in place, nothing pending", JSON.stringify(d.pending));
                // Connected without a niri output (no graphics pipe left): listed, and it can be turned on
                d.undetected = ["A-1", "C-9"];
                d.sel = "C-9";
                ok(d.undetectedNames.length === 1 && d.undetectedNames[0] === "C-9" && d.cur === null, "fili-settings display: a connected output without niri output is listed", JSON.stringify(d.undetectedNames));
                FiliTheme.ran = [];
                d.turnOnUndetected("C-9");
                ok(FiliTheme.ran[0] === "niri msg output 'C-9' on" && d.enabling === "C-9", "fili-settings display: an output without niri output can be turned on", JSON.stringify(FiliTheme.ran));
                d.undetected = [];
                d.enabling = "";
                FiliSettings.close();
            },
            // The workspaces module is on by default: its numbers are always in sight
            wait(() => {}, () => BarLayout.left.indexOf("workspaces") >= 0, 5000),
            // fili-settings workspaces: numbering across the displays (left to right), open workspaces, applications
            () => {
                FiliSettings.show("workspaces");
                const d = FiliSettings.loaded;
                const out = (name, x, serial) => ({ name, make: "T", model: "M", serial, logical: { x, y: 0, width: 1920, height: 1080, scale: 1, transform: "Normal" } });
                // B-1 is on the left: it comes first
                d.outputs = [out("A-1", 1920, "a"), out("B-1", 0, "b"), Object.assign(out("C-1", 0, "c"), { logical: null })];
                ok(d.active.map(o => o.name).join() === "B-1,A-1", "fili-settings workspaces: displays that are on, left to right", d.active.map(o => o.name).join());
                FiliTheme.ran = [];
                d.setNumbering(true);
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-app-output numbered 3 'T M b' 3 'T M a'", "fili-settings workspaces: numbering on, 3 per display from the left", JSON.stringify(FiliTheme.ran));
                d.conf = { apps: [], workspaces: [1, 2, 3].map(n => ({ name: String(n), output: "T M b" })).concat([4, 5, 6].map(n => ({ name: String(n), output: "T M a" }))) };
                ok(d.numberedOn && d.countOf(d.active[1]) === 3 && d.rangeOf(d.active[1]) === "4–6", "fili-settings workspaces: counts and range of a display", d.rangeOf(d.active[1]));
                FiliTheme.ran = [];
                d.setCount(d.active[0], 2);
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-app-output numbered 2 'T M b' 3 'T M a'", "fili-settings workspaces: count of one display", JSON.stringify(FiliTheme.ran));
                FiliTheme.ran = [];
                d.setNumbering(false);
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-app-output numbered", "fili-settings workspaces: numbering off", JSON.stringify(FiliTheme.ran));
                // Applications: targets, change, removal, picker of the open windows
                d.conf = { apps: [{ app: "foot", output: "T M z" }, { app: "it's", workspace: "4" }], workspaces: [{ name: "4", output: "T M a" }] };
                const tg = d.targets(d.conf.apps[0]).map(x => x.value);
                ok(tg.join() === "w:4,o:T M z" && d.targetOf(d.conf.apps[1]) === "w:4", "fili-settings workspaces: displays, named workspaces first, then the display already chosen (numbering on)", tg.join());
                // Numbering on: workspaces only (a display stays listed for an application still set on it); labels are models
                const conf0 = d.conf;
                d.conf = { apps: [{ app: "foot", output: "T M z" }, { app: "mpv", output: "T M a" }], workspaces: [{ name: "1", output: "T M b" }, { name: "2", output: "T M a" }] };
                ok(d.targets(d.conf.apps[0]).map(x => x.value).join() === "w:1,w:2,o:T M z" && d.targets(d.conf.apps[1]).map(x => x.value).join() === "w:1,w:2,o:T M a" && d.targets({ app: "x" }).map(x => x.label).join() === "Workspace 1,Workspace 2", "fili-settings workspaces: numbering on lists workspaces, not displays", d.targets({ app: "x" }).map(x => x.label).join());
                ok(d.modelLabel(d.active[0]) === "T M", "fili-settings workspaces: display labelled by its model, not the connector", d.modelLabel(d.active[0]));
                d.conf = conf0;
                // Target of an application: drop-down (PanelSelect), the current one shown, a choice applied
                const sel = t.find(d, "target-foot");
                ok(sel && sel.text === d.displayLabel("T M z") && !sel.opened, "fili-settings workspaces: target as a drop-down showing the current choice", sel ? sel.text : "none");
                sel.open();
                ok(sel.opened && sel.cursor === 1, "fili-settings workspaces: drop-down opens on the current choice", sel.cursor);
                FiliTheme.ran = [];
                sel.move(-1);
                sel.pick(sel.cursor);
                ok(!sel.opened && FiliTheme.ran[0] === FiliTheme.bin + "/fili-app-output set-workspace 'foot' '4'", "fili-settings workspaces: choice in the drop-down applied", JSON.stringify(FiliTheme.ran));
                // Placement buttons next to the drop-down; a second click on the chosen one goes back to tiled
                FiliTheme.ran = [];
                t.find(d, "layout-foot-left").click();
                d.conf = { apps: [{ app: "foot", output: "T M z", layout: "left" }, { app: "mpv", layout: "float" }], workspaces: [] };
                const lf = t.find(d, "layout-foot-left");
                lf.click();
                ok(FiliTheme.ran.join("|") === FiliTheme.bin + "/fili-app-output layout 'foot' left|" + FiliTheme.bin + "/fili-app-output layout 'foot' none" && lf.on, "fili-settings workspaces: placement buttons (left, then back to tiled)", JSON.stringify(FiliTheme.ran));
                ok(t.find(d, "target-mpv").current === "" && t.find(d, "target-mpv").text === FiliI18n.tr("Display that has the focus") && t.find(d, "layout-mpv-float").on, "fili-settings workspaces: an application with only a placement", t.find(d, "target-mpv").text);
                FiliTheme.ran = [];
                d.setTarget("it's", "o:T M a");
                d.setTarget("foot", "w:4");
                d.forget("foot");
                ok(FiliTheme.ran.join("|") === FiliTheme.bin + "/fili-app-output set 'it'\\''s' 'T M a'|" + FiliTheme.bin + "/fili-app-output set-workspace 'foot' '4'|" + FiliTheme.bin + "/fili-app-output forget 'foot'", "fili-settings workspaces: set, set-workspace, forget (quoted)", JSON.stringify(FiliTheme.ran));
                Niri.workspaces = [{ id: 1, idx: 1, name: "1", output: "B-1", is_active: true }, { id: 2, idx: 1, output: "A-1", is_active: true }];
                Niri.setWindows({ 11: { id: 11, pid: 0, app_id: "foot", title: "x", workspace_id: 2 }, 12: { id: 12, pid: 0, app_id: "zed", title: "y", workspace_id: 2 } });
                ok(d.candidates.length === 1 && d.candidates[0].app === "zed" && d.candidates[0].output === "A-1", "fili-settings workspaces: picker lists the open windows not saved yet", JSON.stringify(d.candidates));
                FiliTheme.ran = [];
                d.adding = true;
                d.add("zed", "A-1");
                ok(!d.adding && FiliTheme.ran[0] === FiliTheme.bin + "/fili-app-output set 'zed' 'T M a'", "fili-settings workspaces: added on the display of its window", JSON.stringify(FiliTheme.ran));
                // Left / right: the shell moves the column of a new focused window to the first or last place
                FiliPlacement.columns = FiliPlacement.parse("zed\tleft\nfoot\tright\nmpv\tfloat\n");
                FiliTheme.ran = [];
                FiliPlacement.place({ id: 50, app_id: "zed", is_focused: true, is_floating: false });
                FiliPlacement.place({ id: 51, app_id: "foot", is_focused: true, is_floating: false });
                FiliPlacement.place({ id: 52, app_id: "zed", is_focused: false, is_floating: false });
                FiliPlacement.place({ id: 53, app_id: "mpv", is_focused: true, is_floating: true });
                ok(FiliTheme.ran.join("|") === "niri msg action move-column-to-first|niri msg action move-column-to-last", "fili-placement: new window to the first or last column (focused, tiled only)", JSON.stringify(FiliTheme.ran));
                FiliPlacement.columns = {};
                // Add dialog: open windows first, then installed applications (hidden and saved ones left out), typed app-id last
                d.conf = { apps: [{ app: "foot", output: "T M a" }], workspaces: [] };
                const ents = [{ id: "org.gnome.Calculator", name: "Calculator", startupClass: "", noDisplay: false }, { id: "zed", name: "Zed", noDisplay: false },
                    { id: "hidden", name: "Hidden", noDisplay: true }, { id: "foot", name: "Foot", noDisplay: false }];
                ok(d.pickList("", ents).map(x => x.app).join() === "zed,org.gnome.Calculator", "fili-settings workspaces: dialog lists open windows then installed applications", JSON.stringify(d.pickList("", ents)));
                const pk = d.pickList("calc", ents);
                ok(pk.map(x => x.app).join() === "org.gnome.Calculator,calc" && pk[1].typed, "fili-settings workspaces: search by name, typed app-id offered last", JSON.stringify(pk));
                ok(d.pickList("zed", ents).length === 1, "fili-settings workspaces: no typed entry when the app-id exists");
                // Bar: numbered workspaces show their name; the empty unnamed one niri adds on each display is hidden
                // (its local index "2" clashed with workspace "2" of another display) unless active or holding a window;
                // a click acts on the display of the bar
                const so = t.bar.screen.name, wm = t.bar.contentItem;
                Niri.setWindows({ 13: { id: 13, pid: 0, app_id: "foot", title: "x", workspace_id: 92 } });
                Niri.workspaces = [{ id: 90, idx: 1, name: "2", output: so, is_active: true }, { id: 91, idx: 2, output: so, is_active: false },
                    { id: 92, idx: 3, output: so, is_active: false }, { id: 93, idx: 1, name: "1", output: "Z-9", is_active: true }];
                ok(t.find(wm, "ws-90").text === "2" && t.find(wm, "ws-91") === null && t.find(wm, "ws-92").text === "\u2022" && t.find(wm, "ws-93") === null,
                    "workspaces: numbered -> names, empty unnamed hidden, unnamed with a window = dot", JSON.stringify(Niri.workspaces));
                Niri.pinnedMax = 2;
                Niri.tempNumbering();
                // Temporary number: the unnamed workspace with a window gets the lowest free number (3), sent once
                ok(FiliTheme.ran.filter(r => r.indexOf('"SetWorkspaceName":{"name":"3","workspace":{"Id":92}}') >= 0).length === 1,
                    "workspaces: numbered -> unnamed workspace with a window gets a temporary number above the pinned ones", JSON.stringify(FiliTheme.ran));
                FiliTheme.ran = [];
                Niri.workspaces = Niri.workspaces.map(w => w.id === 92 ? Object.assign({}, w, { name: "3" }) : w);
                ok(FiliTheme.ran.length === 0, "workspaces: temporary number confirmed by niri -> nothing more sent", JSON.stringify(FiliTheme.ran));
                Niri.setWindows({});
                ok(FiliTheme.ran.length === 1 && FiliTheme.ran[0].indexOf('"UnsetWorkspaceName":{"reference":{"Id":92}}') >= 0,
                    "workspaces: temporary number removed when the workspace empties", JSON.stringify(FiliTheme.ran));
                FiliTheme.ran = [];
                t.find(wm, "ws-90").hover.press(Qt.LeftButton);
                ok(FiliTheme.ran[0] === "niri msg action focus-monitor '" + so + "' && niri msg action focus-workspace 1", "workspaces: click -> focus the display of the bar, then its workspace", JSON.stringify(FiliTheme.ran));
                Niri.workspaces = [{ id: 94, idx: 1, output: so, is_active: true }, { id: 95, idx: 2, output: so, is_active: false }];
                ok(t.find(wm, "ws-94").text === "1" && t.find(wm, "ws-95").text === "2", "workspaces: without numbering -> index of the display, empty one shown");
                Niri.workspaces = [{ id: 94, idx: 1, output: so, is_active: true }, { id: 96, idx: 2, name: "minimized", output: so, is_active: false }];
                ok(t.find(wm, "ws-94") !== null && t.find(wm, "ws-96") === null, "workspaces: the workspace of minimized windows is never shown");
                // One screen: the empty workspaces that are not shown go, the pinned ones too
                const one = (id, idx, name, active) => ({ id: id, idx: idx, name: name, output: so, is_active: active });
                const sent = (kind, id) => FiliTheme.ran.some(r => r.indexOf(kind) >= 0 && r.indexOf('"Id":' + id + "}") >= 0);
                Niri.seeded = false;
                Niri.pinnedMax = 3;
                Niri.setWindows({ 1: { id: 1, workspace_id: 97, app_id: "foot", layout: {} }, 2: { id: 2, workspace_id: 99, app_id: "foot", layout: {} } });
                FiliTheme.ran = [];
                Niri.workspaces = [one(96, 1, "1", false), one(97, 2, "2", true), one(98, 3, "3", false), one(99, 4, null, false)];
                ok(!sent("UnsetWorkspaceName", 96), "workspaces: one screen -> nothing removed before the windows are known", JSON.stringify(FiliTheme.ran));
                FiliTheme.ran = [];
                Niri.tempSent = ({});
                Niri.seeded = true;
                Niri.tempNumbering();
                ok(sent("UnsetWorkspaceName", 96) && sent("UnsetWorkspaceName", 98) && !sent("UnsetWorkspaceName", 97),
                    "workspaces: one screen -> the empty pinned ones are removed", JSON.stringify(FiliTheme.ran));
                ok(FiliTheme.ran.some(r => r.indexOf('"SetWorkspaceName":{"name":"3","workspace":{"Id":99}}') >= 0),
                    "workspaces: one screen -> a new one takes the next number after those in use", JSON.stringify(FiliTheme.ran));
                FiliTheme.ran = [];
                Niri.tempSent = ({});
                Niri.minimizedFrom = [96];
                ok(!sent("UnsetWorkspaceName", 96), "workspaces: one screen -> kept while a minimized window came from it", JSON.stringify(FiliTheme.ran));
                Niri.minimizedFrom = [];
                // No empty workspace stays on screen
                const went = id => FiliTheme.ran.some(r => r.indexOf('"FocusWorkspace":{"reference":{"Id":' + id + "}") >= 0);
                Niri.workspaces = [one(95, 1, "minimized", false), one(97, 2, "2", false), one(99, 3, "3", false), one(101, 4, null, true)];
                FiliTheme.ran = [];
                Niri.leaveEmpty();
                ok(went(99), "workspaces: arriving on the empty one at the bottom -> back to the nearest in use", JSON.stringify(FiliTheme.ran));
                Niri.workspaces = Niri.workspaces.map(w => Object.assign({}, w, { is_active: w.id === 95 }));
                FiliTheme.ran = [];
                Niri.leaveEmpty();
                ok(went(97), "workspaces: the hidden minimized workspace is not left on screen", JSON.stringify(FiliTheme.ran));
                Niri.workspaces = Niri.workspaces.map(w => Object.assign({}, w, { is_active: w.id === 97 }));
                FiliTheme.ran = [];
                Niri.leaveEmpty();
                ok(FiliTheme.ran.length === 0, "workspaces: a workspace in use stays", JSON.stringify(FiliTheme.ran));
                FiliTheme.ran = [];
                Niri.workspaces = [one(97, 1, "2", true), { id: 100, idx: 1, name: "9", output: "Z-9", is_active: true }];
                ok(FiliTheme.ran.indexOf("niri msg action load-config-file") >= 0, "workspaces: a second screen -> the pinned workspaces come back", JSON.stringify(FiliTheme.ran));
                Niri.setWindows({});
                Niri.workspaces = [];
                Niri.pinnedMax = 0;
                BarLayout.parsed = ({});
                FiliSettings.close();
            },
            // fili-window: the "minimized" workspace comes last in the taskbar groups, flagged, even when its name sorts first
            () => {
                const w = (id, ws) => ({ id: id, app_id: "foot", title: "t" + id, workspace_id: ws, layout: {} });
                const wss = [{ id: 1, idx: 1, name: "minimized", output: "X", is_active: false }, { id: 2, idx: 2, name: "2", output: "X", is_active: true }];
                const g = TaskbarLayout.groups("X", wss, { 1: w(1, 1), 2: w(2, 2) }, 2, 0);
                ok(g.length === 2 && g[0].id === 2 && !g[0].minimized && g[1].id === 1 && g[1].minimized, "taskbar: minimized windows -> last group, flagged",
                    JSON.stringify(g.map(x => [x.id, x.minimized])));
                // A minimized window whose place is known stays in its workspace, before the column it left, flagged
                TaskbarMinimized.map = { 5: { ws: 2, col: 2, row: 1 } };
                const at = (id, col) => ({ id: id, app_id: "foot", title: "t" + id, workspace_id: 2, layout: { pos_in_scrolling_layout: [col, 1] } });
                const g2 = TaskbarLayout.groups("X", wss, { 3: at(3, 1), 4: at(4, 2), 5: Object.assign(at(5, 1), { workspace_id: 1 }) }, 3, 0);
                const ids = (g2.find(x => x.id === 2)?.wins ?? []).map(x => x.id).join();
                ok(ids === "3,5,4" && g2.find(x => x.id === 2).entries[1].minimized === true && !g2.some(x => x.id === 1), "taskbar: minimized window keeps its place in its workspace", ids);
                TaskbarMinimized.map = ({});
            },
            // fili-taskbar: the windows of a screen by workspace, in niri's order, and the squeeze levels
            () => {
                const tb = t.taskbar, so = tb.modelData.name, tr = tb.contentItem;
                const mk = (id, ws, app, col, extra) => Object.assign({ id: id, pid: 0, app_id: app, title: "t" + id, workspace_id: ws, layout: { pos_in_scrolling_layout: col ? [col, 1] : null } }, extra ?? {});
                Niri.workspaces = [{ id: 71, idx: 1, name: "1", output: so, is_active: true }, { id: 72, idx: 2, name: "2", output: so, is_active: false },
                    { id: 73, idx: 3, output: so, is_active: false }, { id: 74, idx: 1, name: "9", output: "Z-9", is_active: true }];
                Niri.setWindows({ 1: mk(1, 71, "foot", 2), 2: mk(2, 71, "firefox", 1), 3: mk(3, 71, "foot", 3), 4: mk(4, 72, "foot", 1), 5: mk(5, 74, "foot", 1), 6: mk(6, 71, "float", 0) });
                Niri.focusedId = 1;
                const g0 = TaskbarLayout.groups(so, Niri.workspaces, Niri.windows, 1, 0);
                ok(g0.map(g => g.label).join() === "1,2", "taskbar: workspaces of the screen with a window (or active), the empty unnamed one and other screens left out", g0.map(g => g.label).join());
                ok(g0[0].entries.map(e => e.key).join() === "w2,w1,w3,w6", "taskbar: windows in niri's order (columns left to right, floating last)", g0[0].entries.map(e => e.key).join());
                ok(g0[0].entries.every(e => e.title !== ""), "taskbar: level 0 shows every title");
                const g1 = TaskbarLayout.groups(so, Niri.workspaces, Niri.windows, 1, 1);
                ok(g1[0].entries.map(e => e.key + ":" + e.wins.length).join() === "a71/firefox:1,a71/foot:2,a71/float:1", "taskbar: level 1 merges the windows of one application", g1[0].entries.map(e => e.key + ":" + e.wins.length).join());
                ok(g1[0].entries.map(e => e.title !== "").join() === "true,false,true", "taskbar: level 1 keeps the titles of the lone windows, none on a merged icon", JSON.stringify(g1[0].entries.map(e => e.title)));
                const g2 = TaskbarLayout.groups(so, Niri.workspaces, Niri.windows, 1, 2);
                ok(g2[0].entries.length === 3 && g2[0].entries.filter(e => e.title !== "").length <= 1, "taskbar: level 2 keeps the title of the focused window only", JSON.stringify(g2[0].entries.map(e => e.title)));
                const gh = TaskbarLayout.groups(so, Niri.workspaces, Niri.windows, 1, 1, true);
                ok(gh[0].entries.map(e => e.key).join() === "w2,w1,w3,w6" && gh[0].entries.filter(e => e.title !== "").map(e => e.key).join() === "w1", "taskbar: hint mode never merges, focused title only", JSON.stringify(gh[0].entries.map(e => e.key + ":" + e.title)));
                const g3 = TaskbarLayout.groups(so, Niri.workspaces, Niri.windows, 1, 3);
                ok(!g3[0].folded && g3[1].folded && g3[1].count === 1, "taskbar: level 3 folds the workspaces that are not shown", JSON.stringify(g3.map(g => g.folded)));
                // Tabbed column: two tall windows in one column; the active tab is the last focused one
                Niri.focusSeq = ({ 1: 1, 2: 2, 3: 3 });
                const tw = [{ id: 1, tall: true, layout: { pos_in_scrolling_layout: [2, 1] } }, { id: 2, tall: true, layout: { pos_in_scrolling_layout: [2, 2] } },
                    { id: 3, tall: true, layout: { pos_in_scrolling_layout: [3, 1] } }, { id: 4, tall: false, layout: { pos_in_scrolling_layout: [4, 1] } }, { id: 5, tall: false, layout: { pos_in_scrolling_layout: [4, 2] } }];
                const tt = TaskbarLayout.tabbed(tw);
                ok(Object.keys(tt).join() === "1,2" && tt[1].index === 1 && tt[2].count === 2 && !tt[1].active && tt[2].active, "taskbar: tabs = tall windows sharing a column, active one = last focused (a lone or stacked window has none)", JSON.stringify(tt));
                ok(TaskbarLayout.nextLevel(0, 100, 150, []) === 1 && TaskbarLayout.nextLevel(3, 100, 150, []) === 3 && TaskbarLayout.nextLevel(1, 300, 150, [100]) === 0 && TaskbarLayout.nextLevel(1, 120, 150, [100]) === 2 && TaskbarLayout.nextLevel(1, 200, 150, [190]) === 1,
                    "taskbar: squeeze goes up while the row does not fit, back down when the level below fits, stops at the last level");
                ok(TaskbarLayout.nextLevel(3, 1500, 300, []) === 2 && TaskbarLayout.nextLevel(3, 1500, 300, [1600, 1600, 1600]) === 3 && TaskbarLayout.nextLevel(3, 1500, 1495, []) === 3 && TaskbarLayout.nextLevel(0, 1500, 300, []) === 0,
                    "taskbar: stale widths forgotten -> try the level below when there is room, hold when the known width does not fit");
                ok(TaskbarLayout.edge === "bottom" && FiliTheme.taskbarEdge === "bottom" && FiliTheme.barMargin("bottom") === FiliTheme.taskbarHeight && FiliTheme.barMargin("top") === FiliTheme.barThickness,
                    "taskbar: bottom edge, its height added to the margin of the full-screen windows", TaskbarLayout.edge + " " + FiliTheme.barMargin("bottom"));
                // The bar itself
                tb.level = 0;
                ok(t.find(tr, "task-w1") !== null && t.find(tr, "task-w5") === null, "taskbar: one cell per window of its screen");
                FiliTheme.ran = [];
                t.find(tr, "task-w2").hover.press(Qt.LeftButton);
                ok(FiliTheme.ran[0] === "niri msg action focus-window --id 2", "taskbar: click -> focus the window, whatever the workspace", JSON.stringify(FiliTheme.ran));
                FiliTheme.ran = [];
                t.find(tr, "task-w2").hover.press(Qt.MiddleButton);
                ok(FiliTheme.ran[0] === "niri msg action close-window --id 2", "taskbar: middle click -> close the window", JSON.stringify(FiliTheme.ran));
                tb.level = 1;
                const merged = t.find(tr, "task-a71/foot");
                ok(merged !== null && t.find(tr, "task-w1") === null && t.find(tr, "task-a71/firefox") !== null, "taskbar: level 1 -> one icon for the windows of an application, the lone ones keep theirs");
                FiliTheme.ran = [];
                merged.hover.press(Qt.LeftButton);
                ok(tb.listWins.map(w => w.id).join() === "1,3" && FiliTheme.ran.length === 0, "taskbar: click on a merged icon opens the list of its windows", JSON.stringify(tb.listWins.map(w => w.id)));
                tb.focusWindow(3);
                ok(tb.listWins.length === 0 && FiliTheme.ran[0] === "niri msg action focus-window --id 3", "taskbar: a choice in the list focuses the window and closes it", JSON.stringify(FiliTheme.ran));
                tb.level = 3;
                ok(t.find(tr, "task-w4") === null && t.find(tr, "taskbar-label-72").hover !== undefined, "taskbar: level 3 -> the folded workspace has no icons");
                tb.openList(t.find(tr, "taskbar-label-72"), TaskbarLayout.groups(so, Niri.workspaces, Niri.windows, 1, 3)[1].wins);
                Niri.focusedId = 4;
                ok(tb.listWins.length === 0, "taskbar: the list closes when the focus changes");
                // The menu takes the keyboard: niri then reports no focused window, which must not close it
                tb.openList(t.find(tr, "taskbar-label-72"), TaskbarLayout.groups(so, Niri.workspaces, Niri.windows, 1, 3)[1].wins);
                Niri.focusedId = null;
                ok(tb.listWins.length > 0, "taskbar: the list stays open when it takes the focus itself");
                tb.closeList();
                // Workspace numbers: every workspace of the screen (empty ones too), click goes there, right click opens the menu
                Niri.focusedId = 1;
                ok(t.find(tr, "taskbar-ws-71") !== null && t.find(tr, "taskbar-ws-73") !== null && t.find(tr, "taskbar-ws-74") === null,
                    "taskbar: a button per workspace of the screen, the empty one too, none for another screen");
                ok(t.find(t.find(tr, "taskbar-group-71"), "taskbar-ws-71") !== null && t.find(t.find(tr, "taskbar-group-71"), "task-a71/foot") !== null && t.find(t.find(tr, "taskbar-group-71"), "taskbar-ws-72") === null,
                    "taskbar: the number of a workspace sits with its own windows");
                ok(t.find(t.find(tr, "taskbar-group-71"), "taskbar-ground-ws").color.a > 0 && t.find(t.find(tr, "taskbar-group-72"), "taskbar-ground-ws").color.a === 0,
                    "taskbar: only the active workspace has a ground");
                const rest = t.find(tr, "taskbar-rest"), shownWs = Niri.workspaces;
                ok(rest.ws.id === 73 && rest.width === Math.max(0, rest.parent.width - rest.x) && rest.color.a === 0, "taskbar: the last workspace takes the room left", rest.ws.id + " " + rest.x + " " + rest.width);
                Niri.workspaces = shownWs.map(w => Object.assign({}, w, { is_active: w.id === 73 || w.id === 74 }));
                ok(rest.color.a > 0, "taskbar: the room left has the ground of the active last workspace");
                // One screen: the empty workspace that is not shown has no button
                Niri.workspaces = shownWs.filter(w => w.output === so);
                ok(t.find(tr, "taskbar-ws-73") === null && t.find(tr, "taskbar-ws-72") !== null, "taskbar: one screen -> only the workspaces in use");
                Niri.workspaces = shownWs;
                FiliTheme.ran = [];
                tb.openMenu(t.find(tr, "taskbar-ws-72"), Niri.workspaces.find(w => w.id === 72));
                const mt = tb.menuItems.map(i => i.text);
                ok(mt[0] === "Go to the workspace" && mt.indexOf("Move the focused window here") === 1 && mt.indexOf("Move up") > 1 && mt.indexOf("Move down") > 1,
                    "taskbar menu: go there, move the focused window here, move up, move down", mt.join("|"));
                ok(tb.menuItems[1].cmd === "move-window-to-workspace --window-id 1 2" && tb.menuItems.find(i => i.text === "Move up").cmd === "focus-workspace 2 && niri msg action move-workspace-up",
                    "taskbar menu: the commands name the workspace (focus first for the ones that act on the focused workspace)", JSON.stringify(tb.menuItems.map(i => i.cmd)));
                tb.openMenu(t.find(tr, "taskbar-ws-71"), Niri.workspaces.find(w => w.id === 71));
                ok(tb.menuItems.every(i => i.text !== "Move the focused window here"), "taskbar menu: no move of the focused window to the workspace it is already in");
                ok(FiliShell.identify && t.find(tr, "taskbar-screen-name") !== null && t.find(tr, "taskbar-screen-name").text !== "", "taskbar: a menu open -> the name of the screen shows far right of the taskbars");
                tb.closeList();
                ok(tb.menuItems.length === 0, "taskbar menu: closes with the list");
                ok(!FiliShell.identify, "taskbar: the screen name goes away with the menu");
                // Menu of a task: always open the application on a given screen (fili-app-output set), forget it
                tb.openTaskMenu(t.find(tr, "task-w1"), { app_id: "org.example.app", wins: [Niri.windows[1]] });
                const tk = tb.menuItems.map(i => i.text);
                ok(tk.some(x => x.indexOf("Always open on") === 0) && tk.every(x => x !== "Open wherever niri decides"),
                    "taskbar task menu: always open on a screen, no forget entry without a saved screen", tk.join("|"));
                ok(tb.menuItems.find(i => i.text.indexOf("Always open on") === 0).sh.indexOf("fili-app-output set 'org.example.app'") > 0,
                    "taskbar task menu: the choice is saved by fili-app-output set");
                ok(tb.menuItems[tb.menuItems.length - 1].sh === "niri msg action close-window --id 1",
                    "taskbar task menu: close is the last entry and closes the window of the icon", JSON.stringify(tb.menuItems.map(i => i.text)));
                tb.openTaskMenu(t.find(tr, "task-w1"), { app_id: "foot", wins: [Niri.windows[1], Niri.windows[3]] });
                const cl = tb.menuItems.slice(-2);
                ok(cl[0].sh === "niri msg action close-window --id 1; niri msg action close-window --id 3" && cl[1].sh.split("; ").length === 4,
                    "taskbar task menu: a merged icon closes its windows, and every window of the application on request", JSON.stringify(cl));
                tb.closeList();
                tb.level = 0;
                // A window asking for attention (niri's WindowUrgencyChanged): its cell takes the accent
                Niri.setUrgent(2, true);
                const fill = () => t.find(tr, "task-fill-w2").color;
                ok(Niri.windows[2].is_urgent && Qt.colorEqual(fill(), FiliTheme.toned(FiliTheme.taskbarTone, "accent")),
                    "taskbar attention: the cell of an urgent window takes the accent", String(fill()));
                Niri.setUrgent(2, false);
                ok(!Qt.colorEqual(fill(), FiliTheme.toned(FiliTheme.taskbarTone, "accent")), "taskbar attention: the accent goes when the window stops asking", String(fill()));
                Niri.setWindows({});
                Niri.workspaces = [];
                Niri.focusedId = null;
            },
            // fili-taskbar numbers and hint mode: a stable number per window, shown in the bar; type it holding Mod+Shift, release to go there
            () => {
                const tb = t.taskbar, so = tb.modelData.name, tr = tb.contentItem;
                const mk = (id, ws, app, col) => ({ id: id, pid: 0, app_id: app, title: "t" + id, workspace_id: ws, layout: { pos_in_scrolling_layout: [col, 1] } });
                Niri.workspaces = [{ id: 71, idx: 1, name: "1", output: so, is_active: true }, { id: 72, idx: 2, name: "2", output: so, is_active: false }];
                Niri.setWindows({ 11: mk(11, 71, "foot", 2), 12: mk(12, 71, "firefox", 1), 13: mk(13, 71, "foot", 3), 14: mk(14, 72, "foot", 1) });
                Niri.focusedId = 11;
                ok(TaskbarNumbers.numberOf(11) === 1 && TaskbarNumbers.numberOf(12) === 2 && TaskbarNumbers.numberOf(14) === 4, "taskbar numbers: the lowest free number, across the workspaces", JSON.stringify(TaskbarNumbers.map));
                Niri.setWindows({ 11: mk(11, 71, "foot", 2), 13: mk(13, 71, "foot", 3), 14: mk(14, 72, "foot", 1) });
                ok(TaskbarNumbers.numberOf(13) === 3 && TaskbarNumbers.numberOf(14) === 4 && TaskbarNumbers.windowOf(2) === null, "taskbar numbers: a window keeps its number when another closes", JSON.stringify(TaskbarNumbers.map));
                Niri.setWindows({ 11: mk(11, 71, "foot", 2), 13: mk(13, 71, "foot", 3), 14: mk(14, 72, "foot", 1), 15: mk(15, 72, "foot", 2) });
                ok(TaskbarNumbers.numberOf(15) === 2 && TaskbarNumbers.windowOf(2) === 15, "taskbar numbers: a new window takes the freed number", JSON.stringify(TaskbarNumbers.map));
                tb.level = 0;
                ok(t.find(tr, "task-num-w13").text === "3" && t.find(tr, "task-num-w15").text === "2", "taskbar: every window has its number", t.find(tr, "task-num-w13").text);
                ok(!t.find(tr, "task-num-w13").visible && !t.find(tr, "task-num-w15").visible, "taskbar: no number at rest");
                TaskbarHint.begin();
                ok(t.find(tr, "task-num-w13").visible && t.find(tr, "task-num-w15").visible, "taskbar: the hint mode shows the numbers");
                TaskbarHint.cancel();
                const wsNum = id => t.find(t.find(tr, "taskbar-group-" + id), "taskbar-ws-num").opacity;
                ok(wsNum(71) === 0 && wsNum(72) === 0, "taskbar: no workspace number at rest");
                TaskbarHint.held = "mod";
                ok(wsNum(71) === 1 && wsNum(72) === 1 && !t.find(tr, "task-num-w13").visible, "taskbar: holding Mod shows the workspace numbers, not the window ones");
                TaskbarHint.held = "numbers";
                ok(wsNum(71) === 0 && t.find(tr, "task-num-w13").visible, "taskbar: holding Mod+Shift shows the window numbers alone");
                TaskbarHint.held = "";
                tb.level = 2;
                ok(t.find(tr, "task-num-a71/foot").text === "1+1", "taskbar: a merged icon shows the first number and the others", t.find(tr, "task-num-a71/foot").text);
                tb.level = 3;
                TaskbarHint.begin();
                ok(TaskbarHint.active && TaskbarHint.output === so, "taskbar hint: the mode starts on the display that has the focus", TaskbarHint.output);
                ok(tb.groups.every(g => !g.folded) && tb.groups[0].entries.every(e => e.wins.length === 1), "taskbar hint: one icon per window, nothing merged or folded even on a squeezed bar");
                FiliTheme.ran = [];
                TaskbarHint.type("x");
                TaskbarHint.type("1");
                ok(TaskbarHint.typed === "1" && TaskbarHint.matches(1) && !TaskbarHint.matches(3), "taskbar hint: digits only, the other numbers are dimmed", TaskbarHint.typed);
                TaskbarHint.commit();
                ok(!TaskbarHint.active && FiliTheme.ran[0] === "niri msg action focus-window --id 11", "taskbar hint: the number goes to its window, mode left", JSON.stringify(FiliTheme.ran));
                FiliTheme.ran = [];
                TaskbarHint.type("4");
                ok(TaskbarHint.active && TaskbarHint.typed === "4", "taskbar hint: a digit starts the mode (Mod+Shift+digit)");
                TaskbarHint.commit();
                ok(FiliTheme.ran[0] === "niri msg action focus-window --id 14", "taskbar hint: another number, another workspace", JSON.stringify(FiliTheme.ran));
                // A number of several digits: the whole number is waited for (a window numbered 12)
                const many = {};
                for (let i = 20; i < 32; i++)
                    many[i] = mk(i, 71, "foot", i);
                Niri.setWindows(many);
                FiliTheme.ran = [];
                TaskbarHint.type("1");
                TaskbarHint.type("2");
                TaskbarHint.commit();
                ok(FiliTheme.ran[0] === "niri msg action focus-window --id " + TaskbarNumbers.windowOf(12), "taskbar hint: two digits make one number", JSON.stringify(FiliTheme.ran));
                FiliTheme.ran = [];
                TaskbarHint.type("9");
                TaskbarHint.type("9");
                TaskbarHint.commit();
                ok(!TaskbarHint.active && FiliTheme.ran.length === 0, "taskbar hint: a number nobody has does nothing", JSON.stringify(FiliTheme.ran));
                TaskbarHint.begin();
                TaskbarHint.type("1");
                TaskbarHint.type("3");
                TaskbarHint.erase();
                ok(TaskbarHint.typed === "1", "taskbar hint: backspace erases the last digit");
                TaskbarHint.cancel();
                ok(!TaskbarHint.active && TaskbarHint.typed === "" && TaskbarHint.resolve("") === null, "taskbar hint: Esc cancels");
                tb.level = 0;
                Niri.setWindows({});
                Niri.workspaces = [];
                Niri.focusedId = null;
            },
            // fili-settings language: the choices of fili-lang list, a choice runs fili-lang set
            () => {
                FiliSettings.show("language");
                const d = FiliSettings.loaded;
                d.languages = [{ code: "en", name: "English", available: true }, { code: "fr", name: "Français", available: false }];
                ok(t.find(d, "language").model.length === 2, "fili-settings language: choices", t.find(d, "language").model.length);
                FiliTheme.ran = [];
                d.pick("fr");
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-lang set fr", "fili-settings language: fili-lang set", JSON.stringify(FiliTheme.ran));
                FiliSettings.close();
            },
            // fili-settings assistant: the agents, a choice runs fili-assistant set, install and sign in open a terminal
            () => {
                FiliSettings.show("assistant");
                const d = FiliSettings.loaded;
                d.status = { agent: "claude", model: "", agent_model: "sonnet", models: [], agents: [
                    { id: "claude", desc: "Claude Code (Anthropic)", installed: true, signed_in: false },
                    { id: "ollama", desc: "Ollama", installed: false, signed_in: true },
                    { id: "none", desc: "No assistant", installed: true, signed_in: true }] };
                ok(t.find(d, "agent").model.length === 3 && t.find(d, "agent").model[0].label === "Claude", "fili-settings assistant: the agents", JSON.stringify(t.find(d, "agent").model));
                ok(t.find(d, "agent-state").text === "Installed · Not signed in", "fili-settings assistant: the state is said in words", t.find(d, "agent-state").text);
                ok(t.find(d, "agent-login").visible && !t.find(d, "agent-install").visible, "fili-settings assistant: Sign in is offered, not Install");
                ok(d.modelChoices.length === 4 && d.modelChoices[1].value === "sonnet", "fili-settings assistant: the models of claude");
                FiliTheme.ran = [];
                d.set("agent", "ollama");
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-assistant set agent ollama" && d.status.agent === "ollama", "fili-settings assistant: set agent", JSON.stringify(FiliTheme.ran));
                ok(t.find(d, "agent-install").visible && !t.find(d, "agent-login").visible, "fili-settings assistant: Install is offered for an agent that is not installed");
                FiliTheme.ran = [];
                d.set("model", "");
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-assistant set model ''", "fili-settings assistant: an empty model is quoted", JSON.stringify(FiliTheme.ran));
                // All the agents, side by side: each one with its state and its own options
                d.status = { agent: "claude", model: "", agent_model: "", models: [], agents: [
                    { id: "claude", desc: "Claude Code (Anthropic)", installed: true, signed_in: true, args: "--add-dir ~" },
                    { id: "codex", desc: "Codex CLI (OpenAI)", installed: false, signed_in: false, args: "" },
                    { id: "ollama", desc: "Ollama", installed: false, signed_in: true, args: "" },
                    { id: "none", desc: "No assistant", installed: true, signed_in: true, args: "" }] };
                ok(t.find(d, "args-claude") && t.find(d, "args-claude").text === "--add-dir ~", "fili-settings assistant: the options of each agent", t.find(d, "args-claude") ? t.find(d, "args-claude").text : "missing");
                ok(!t.find(d, "args-none") && t.find(d, "row-state-codex").text === "Not installed: downloaded when it first starts", "fili-settings assistant: every agent but none, its state in words", t.find(d, "row-state-codex").text);
                ok(t.find(d, "row-install-codex").visible && !t.find(d, "row-install-claude").visible, "fili-settings assistant: Install on the row of an agent that is not installed");
                FiliTheme.ran = [];
                ok(d.setArgs("codex", "--sandbox read-only") && FiliTheme.ran[0] === FiliTheme.bin + "/fili-assistant set args codex '--sandbox read-only'", "fili-settings assistant: set args of one agent", JSON.stringify(FiliTheme.ran));
                ok(d.status.agents[2].args === "--sandbox read-only" && d.status.agents[0].args === "--add-dir ~", "fili-settings assistant: codex and ollama share their options, the others keep theirs");
                FiliTheme.ran = [];
                ok(!d.setArgs("claude", "$(id)") && !d.setArgs("claude", "a; b") && FiliTheme.ran.length === 0, "fili-settings assistant: options with shell characters are refused", JSON.stringify(FiliTheme.ran));
                FiliSettings.close();
            },
            // fili-settings region: the choices (the language first), a choice runs fili-region set, the example follows the region
            () => {
                FiliSettings.show("region");
                const d = FiliSettings.loaded;
                d.regions = [{ locale: "fr_CH.UTF-8", code: "fr_CH", current: false }, { locale: "en_GB.UTF-8", code: "en_GB", current: false }];
                const sel = t.find(d, "region");
                ok(sel.model.length === 3 && sel.model[0].value === "language" && sel.model[1].value === "fr_CH", "fili-settings region: choices", JSON.stringify(sel.model));
                ok(sel.current === "language", "fili-settings region: follows the language by default", String(sel.current));
                FiliTheme.ran = [];
                d.pick("fr_CH");
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-region set fr_CH", "fili-settings region: fili-region set", JSON.stringify(FiliTheme.ran));
                ok(t.find(d, "region-sample").text.indexOf("Example") === 0, "fili-settings region: example line", t.find(d, "region-sample").text);
                FiliTheme.ran = [];
                d.choosingZone = true;
                d.setZone("Asia/Tokyo");
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-region zone-set Asia/Tokyo" && d.zone === "Asia/Tokyo" && !d.choosingZone, "fili-settings region: the time zone is changed", JSON.stringify(FiliTheme.ran));
                // Date and time: automatic time zone hides the manual choice, network time off shows the date and time fields
                FiliTheme.ran = [];
                t.find(d, "auto-zone").press();
                ok(FiliTheme.ran[0] === "auto on" && d.autoZone && !t.find(d, "zone-change").visible, "fili-settings region: automatic time zone", JSON.stringify(FiliTheme.ran));
                d.autoZone = false;
                d.ntp = true;
                ok(!t.find(d, "manual-date").visible, "fili-settings region: no date fields while network time is on");
                FiliTheme.ran = [];
                t.find(d, "ntp").press();
                ok(FiliTheme.ran[0] === "ntp off", "fili-settings region: network time switched off", JSON.stringify(FiliTheme.ran));
                d.ntp = false;
                ok(t.find(d, "manual-date").visible && /^\d{4}-\d{2}-\d{2}$/.test(t.find(d, "manual-date").text), "fili-settings region: date fields filled with now", t.find(d, "manual-date").text);
                t.find(d, "manual-date").text = "2026-12-24";
                t.find(d, "manual-time").text = "9:05";
                FiliTheme.ran = [];
                d.setManual();
                ok(FiliTheme.ran[0] === "time-set 2026-12-24 09:05", "fili-settings region: time-set with the typed date", JSON.stringify(FiliTheme.ran));
                t.find(d, "manual-time").text = "later";
                FiliTheme.ran = [];
                d.setManual();
                ok(FiliTheme.ran.length === 0, "fili-settings region: a wrong time is not sent", JSON.stringify(FiliTheme.ran));
                d.ntp = true;
                FiliSettings.close();
            },
            // fili-settings default applications: a choice runs fili-defaults set and the page shows it at once
            () => {
                FiliSettings.show("defaults");
                const d = FiliSettings.loaded;
                d.categories = [{ id: "mail", name: "Mail", current: "a.desktop" }, { id: "files", name: "Folders", current: "" }];
                FiliTheme.ran = [];
                d.pick("mail", "facteur.desktop");
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-defaults set mail facteur.desktop", "fili-settings defaults: fili-defaults set", JSON.stringify(FiliTheme.ran));
                ok(d.categories[0].current === "facteur.desktop" && d.categories[1].current === "", "fili-settings defaults: the page follows the choice");
                FiliTheme.ran = [];
                d.pick("files", "__command__");
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-defaults ask files", "fili-settings defaults: Command… asks for a program", JSON.stringify(FiliTheme.ran));
                d.pick("files", "__other__");
                ok(d.pickerFor === "files", "fili-settings defaults: Other… opens the picker of every application");
                FiliTheme.ran = [];
                d.pickAny("files", "gimp.desktop");
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-defaults set files gimp.desktop --any" && d.pickerFor === "" && d.categories[1].current === "gimp.desktop", "fili-settings defaults: an application picked among all is set with --any", JSON.stringify(FiliTheme.ran));
                // Edit with: editors are registered once, from the picker of every application or from a command
                d.editors = [];
                FiliTheme.ran = [];
                d.pickerFor = d.editorKey;
                d.addEditor("gimp.desktop");
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-defaults editor-add gimp.desktop" && d.editors.length === 1 && d.pickerFor === "", "fili-settings defaults: an editor is added once", JSON.stringify(FiliTheme.ran));
                d.addEditor("gimp.desktop");
                ok(d.editors.length === 1, "fili-settings defaults: the same editor is not listed twice");
                FiliTheme.ran = [];
                d.removeEditor("gimp.desktop");
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-defaults editor-rm gimp.desktop" && d.editors.length === 0, "fili-settings defaults: an editor is removed", JSON.stringify(FiliTheme.ran));
                FiliSettings.close();
            },
            // fili-settings wallpaper: a click on an image runs `wallpaper IMAGE`
            () => {
                FiliSettings.show("wallpaper");
                const d = FiliSettings.loaded;
                d.images = ["/w/a.png", "/w/it's.jpg"];
                ok(t.find(d, "wallpapers") !== null, "fili-settings wallpaper: grid", "");
                FiliTheme.ran = [];
                d.pick("/w/it's.jpg");
                ok(FiliTheme.ran[0] === "'" + FiliTheme.bin + "/wallpaper' '/w/it'\\''s.jpg'" && d.current === "/w/it's.jpg", "fili-settings wallpaper: runs wallpaper", JSON.stringify(FiliTheme.ran));
                FiliSettings.close();
            },
            // fili-settings Aéroport: the keyboard preset runs fili-term keymap NAME
            () => {
                FiliSettings.show("term");
                const d = FiliSettings.loaded;
                ok(d !== null && d.keymap === "default" && t.find(d, "keymap") !== null && t.find(d, "keys-file") !== null, "fili-settings aeroport: presets, default", d ? d.keymap : "null");
                FiliTheme.ran = [];
                d.setKeymap("tmux");
                ok(FiliTheme.ran[0] === "/usr/bin/fili-term keymap tmux" && d.keymap === "tmux", "fili-settings aeroport: keymap runs fili-term keymap", JSON.stringify(FiliTheme.ran));
                FiliSettings.close();
            },
            // fili-settings Casier: the resident mode switch runs fili-file spare on / off
            () => {
                FiliSettings.show("files");
                const d = FiliSettings.loaded;
                ok(d !== null && d.resident === false && t.find(d, "resident") !== null, "fili-settings casier: switch, off by default", d ? d.resident : "null");
                FiliTheme.ran = [];
                d.setResident(true);
                ok(FiliTheme.ran[0] === "/usr/bin/fili-file spare on" && d.resident, "fili-settings casier: spare on", JSON.stringify(FiliTheme.ran));
                d.setResident(false);
                ok(FiliTheme.ran[1] === "/usr/bin/fili-file spare off" && !d.resident, "fili-settings casier: spare off", JSON.stringify(FiliTheme.ran));
                FiliSettings.close();
            },
            // fili-settings Bar: modules of the manifests, switch, move up / down and to the other side by fili-bar
            // Settings > Notifications: per application, shown or not and which sound
            () => {
                FiliSound.read('[sound]\ndefault = "bell"\n[apps."Facteur"]\nsound = "drop"\n[apps."Bavard"]\nenabled = false\n');
                ok(FiliSound.soundOf("Facteur") === "drop" && FiliSound.soundOf("Other") === "bell" && FiliSound.soundOf("niri") === "none"
                    && !FiliSound.enabledFor("Bavard") && FiliSound.enabledFor("Facteur"), "notifications.toml: default sound, sound and switch per application", FiliSound.toml());
                const written = FiliSound.toml();
                FiliSound.read(written);
                ok(FiliSound.toml() === written, "notifications.toml: written as read", written);
                FiliSound.seen = [];
                FiliSound.saw("Facteur");
                FiliSound.saw("Bavard");
                FiliSound.saw("Facteur");
                FiliSound.declare('["Facteur"]\ncommand = "fili-mail"\n["Absent"]\ncommand = "nope"\n["fili-battery"]\nlabel = "Battery"\ngroup = "system"\nalways = "true"\n');
                FiliSound.installed = ["Facteur"];
                ok(FiliSound.listOf("apps").join() === "Bavard,Facteur" && FiliSound.listOf("system").join() === "fili-battery",
                    "notifications: installed senders listed before their first notification, system apart", FiliSound.listOf("apps").join());
                FiliSound.setApp("fili-battery", "enabled", false);
                ok(FiliSound.enabledFor("fili-battery"), "notifications: the battery warnings cannot be turned off");
                FiliSound.listed("bell.wav\ndrop.wav\n@\nmine.ogg\nnotes.txt\n");
                ok(FiliSound.seen.join() === "Bavard,Facteur" && FiliSound.sounds.map(s => s.value).join() === "notification,bell,drop,mine.ogg",
                    "notifications: applications remembered, sounds of the distribution and of the user", JSON.stringify(FiliSound.sounds));
                ok(FiliSettings.pages.length * FiliSettings.rowHeight <= 560 - 2 * FiliTheme.space3, "fili-settings: every page fits in the list", FiliSettings.pages.length);
                FiliSettings.show("notifications");
            },
            () => {
                const d = FiliSettings.loaded;
                const pick = t.find(d, "sound-of-Facteur"), sw = t.find(d, "enable-Bavard");
                ok(pick !== null && sw !== null && pick.current === "drop" && !sw.checked, "fili-settings notifications: one line per application", pick ? pick.current : "null");
                FiliTheme.ran = [];
                pick.pick(pick.model.findIndex(m => m.value === "mine.ogg"));
                sw.press();
                ok(FiliSound.soundOf("Facteur") === "mine.ogg" && FiliSound.enabledFor("Bavard") && FiliTheme.ran.join() === "sound mine.ogg",
                    "fili-settings notifications: choosing a sound plays it, the switch turns the application on", JSON.stringify(FiliTheme.ran));
                FiliSound.read("");
                FiliSound.seen = [];
                FiliSound.declare("");
                FiliSettings.close();
            },
            () => {
                FiliSettings.show("bar");
                const d = FiliSettings.loaded;
                ok(d !== null && d.entries("left").map(e => e.name).join() === "logo,workspaces,appmenu" && t.find(d, "show-logo") !== null, "fili-settings bar: left modules, in order", d ? d.entries("left").map(e => e.name).join() : "null");
                FiliTheme.ran = [];
                d.toggle("logo");
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-bar disable logo", "fili-settings bar: switch = fili-bar disable", JSON.stringify(FiliTheme.ran));
                FiliTheme.ran = [];
                d.shift("left", "workspaces", -1);
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-bar move workspaces left 10 && " + FiliTheme.bin + "/fili-bar move logo left 20", "fili-settings bar: moving up renumbers the row", JSON.stringify(FiliTheme.ran));
                FiliTheme.ran = [];
                d.shift("left", "logo", -1);
                ok(FiliTheme.ran.length === 0, "fili-settings bar: first module, moving up does nothing");
                d.flip("left", "appmenu");
                ok(FiliTheme.ran[0].indexOf("fili-bar move appmenu right ") > 0, "fili-settings bar: switch sides", JSON.stringify(FiliTheme.ran));
                FiliSettings.close();
            },
            // Quai (taskbar) and fili-bar settings: automatic hiding, background, the page that writes them through fili-bar
            () => {
                const tb = t.taskbar, so = tb.modelData.name;
                ok(!TaskbarLayout.autohide && tb.shown && tb.implicitHeight === FiliTheme.taskbarHeight && BarLayout.alpha === 1 && TaskbarLayout.alpha === 1,
                    "quai: by default always shown and solid", tb.implicitHeight + " " + BarLayout.alpha);
                BarLayout.parsed = FiliTheme.parseToml('[bar]\nbackground = "translucent"\n[taskbar]\nautohide = true\nbackground = "transparent"\n');
                ok(BarLayout.background === "translucent" && BarLayout.alpha > 0 && BarLayout.alpha < 1 && TaskbarLayout.background === "transparent" && TaskbarLayout.alpha === 0,
                    "quai: backgrounds of the fili-bar and of the Quai", BarLayout.background + " " + TaskbarLayout.background);
                ok(TaskbarLayout.autohide && !tb.shown && tb.implicitHeight === 2 && FiliTheme.taskbarEdge === "" && FiliTheme.barMargin("bottom") === 0,
                    "quai: autohide -> a thin strip, no room taken", tb.implicitHeight + " " + FiliTheme.barMargin("bottom"));
                Niri.setWindows({ 1: { id: 1, pid: 0, app_id: "foot", title: "a", workspace_id: 71 } });
                Niri.workspaces = [{ id: 71, idx: 1, name: "1", output: so, is_active: true }];
                TaskbarHint.begin();
                ok(tb.shown && tb.implicitHeight === FiliTheme.taskbarHeight, "quai: autohide -> shown while the hint mode waits for a number");
                TaskbarHint.cancel();
                tb.openMenu(tb.contentItem, Niri.workspaces[0]);
                ok(tb.shown, "quai: autohide -> shown while a menu is open");
                tb.closeList();
                Niri.setWindows({});
                Niri.workspaces = [];
                BarLayout.parsed = FiliTheme.parseToml('[taskbar]\nbackground = "bogus"\n');
                ok(TaskbarLayout.background === "solid" && TaskbarLayout.alpha === 1 && !TaskbarLayout.autohide, "quai: an unknown background falls back to solid");
                // Workspaces left to right in alphanumeric order, whatever niri's order
                const nm = ["10", "2", "b", "a", "1", "A2"].sort(TaskbarLayout.naturalCompare);
                ok(nm.join() === "1,2,10,A2,a,b" || nm.join() === "1,2,10,a,A2,b" || nm.join() === "1,2,10,a,b,A2", "taskbar: natural order of names (2 before 10)", nm.join());
                const wo = [{ id: 1, idx: 1, name: "3" }, { id: 2, idx: 2 }, { id: 3, idx: 3, name: "1" }, { id: 4, idx: 4, name: "10" }, { id: 5, idx: 5, name: "2" }].sort(TaskbarLayout.wsOrder);
                ok(wo.map(w => w.id).join() === "3,5,1,4,2", "taskbar: workspaces sorted by name, the unnamed ones last", wo.map(w => w.name ?? "-").join());
                // Titles share the room: the cap goes down before any title is dropped, and back up
                const tm = t.taskbar.titleMin;
                ok(t.taskbar.capFor([300, 300, 300], 2000, tm) === t.taskbar.titleMax && t.taskbar.capFor([300, 300, 300], 360, tm) === 120 && t.taskbar.capFor([300, 40, 300], 400, tm) === 180 && t.taskbar.capFor([300, 300], 10, tm) === tm,
                    "taskbar: titles shrink to share the room (cap), at most titleMax, at least titleMin", [t.taskbar.capFor([300, 300, 300], 360, tm), t.taskbar.capFor([300, 40, 300], 400, tm)].join());
                ok(t.taskbar.titleFloor(0) === t.taskbar.titleMerge && t.taskbar.titleFloor(1) === tm && t.taskbar.capFor([300, 300], 10, t.taskbar.titleFloor(0)) === t.taskbar.titleMerge,
                    "taskbar: at level 0 the titles stop shrinking at titleMerge (the windows of an application merge next), at level 1 at titleMin");
                // No line on the inner edge of a transparent bar
                BarLayout.parsed = FiliTheme.parseToml('[bar]\nbackground = "transparent"\n[taskbar]\nbackground = "transparent"\n');
                ok(BarLayout.background === "transparent" && TaskbarLayout.background === "transparent", "quai: transparent background read for both bars");
                BarLayout.parsed = ({});
                // Four edges: left and right make a column, the edge of the fili-bar is never shared
                BarLayout.parsed = FiliTheme.parseToml('[bar]\nedge = "top"\n[taskbar]\nedge = "left"\n');
                ok(TaskbarLayout.edge === "left" && TaskbarLayout.vertical && t.taskbar.vertical && FiliTheme.taskbarThickness === FiliTheme.taskbarHeight && FiliTheme.taskbarWidth === FiliTheme.taskbarHeight && FiliTheme.barMargin("left") === FiliTheme.taskbarHeight,
                    "quai: left -> a column, its width in the margin of the full-screen windows", TaskbarLayout.edge + " " + FiliTheme.barMargin("left"));
                BarLayout.parsed = FiliTheme.parseToml('[bar]\nedge = "right"\n[taskbar]\nedge = "right"\n');
                ok(TaskbarLayout.edge === "left", "quai: the edge of the fili-bar is not shared (the opposite one)", TaskbarLayout.edge);
                BarLayout.parsed = FiliTheme.parseToml('[taskbar]\nedge = "left"\n');
                Niri.workspaces = [{ id: 71, idx: 1, name: "1", output: t.taskbar.modelData.name, is_active: true }];
                Niri.setWindows({ 1: { id: 1, pid: 0, app_id: "foot", title: "a", workspace_id: 71 } });
                ok(t.find(t.taskbar.contentItem, "task-w1") !== null && t.find(t.taskbar.contentItem, "task-w1").height === FiliTheme.taskbarWidth && t.find(t.taskbar.contentItem, "task-w1").width === FiliTheme.taskbarWidth,
                    "quai: a column shows one square icon per window");
                ok(!t.find(t.taskbar.contentItem, "task-num-w1").visible && t.find(t.find(t.taskbar.contentItem, "taskbar-ws-71"), "taskbar-ws-num").opacity === 0, "quai: no number at rest on a column either");
                // Right click on the Quai: the same panel as on the fili-bar (edge, background, hiding, screens), hanging from the Quai
                FiliPanel.openBarMenu(t.taskbar, 5, 5, "taskbar");
                ok(FiliPanel.view === "barmenu" && FiliPanel.hang === "left" && FiliPanel.hangEdge === "left" && t.find(FiliPanel.loaded, "quai-edge") !== null && t.find(FiliPanel.loaded, "quai-background") !== null
                    && t.find(FiliPanel.loaded, "quai-autohide") !== null && t.find(FiliPanel.loaded, "quai-screens") !== null && FiliPanel.loaded?.settingsPage === "quai",
                    "quai: right click -> the bar panel with the edge, background, hiding and screens of the Quai, gear to its page", FiliPanel.view + " " + FiliPanel.hang);
                FiliPanel.close();
                FiliPanel.openBarMenu(t.bar, 5, 5, "bar");
                ok(FiliPanel.view === "barmenu" && FiliPanel.hang === "" && FiliPanel.menuTarget === "bar" && FiliPanel.hangEdge === FiliTheme.barEdge,
                    "fili-bar: right click -> the same panel, hanging from the fili-bar", FiliPanel.view + " " + FiliPanel.hang);
                FiliPanel.close();
                t.taskbar.closeList();
                Niri.setWindows({});
                Niri.workspaces = [];
                BarLayout.parsed = ({});
                FiliSettings.show("bar");
                FiliTheme.ran = [];
                t.find(FiliSettings.loaded, "bar-background").picked("transparent");
                FiliSettings.show("quai");
                const d = FiliSettings.loaded;
                ok(d !== null && FiliSettings.current.id === "quai" && t.find(d, "bar-background") === null && t.find(FiliSettings.loaded, "quai-edge") !== null, "fili-settings: the Quai has its own page");
                t.find(d, "quai-background").picked("translucent");
                t.find(d, "quai-edge").picked("top");
                t.find(d, "quai-screens").picked("all");
                t.find(d, "quai-autohide").toggled();
                t.find(d, "quai-enabled").toggled();
                const b = FiliTheme.bin + "/fili-bar";
                ok(FiliTheme.ran.join("|") === [b + " background transparent", b + " taskbar background translucent", b + " taskbar edge top", b + " taskbar screens all", b + " taskbar autohide true", b + " taskbar enabled false"].join("|"),
                    "fili-settings bar: background, Quai edge, background, screens, autohide and switch go through fili-bar", JSON.stringify(FiliTheme.ran));
                FiliSettings.close();
            },
            // fili-settings About: named in the language of the session, aka fili-settings
            () => {
                FiliSettings.show("about");
                const d = FiliSettings.loaded;
                ok(d !== null && d.name === "Settings" && d.aka === "fili-settings", "fili-settings about: name Settings in English, aka fili-settings", d ? d.name : "null");
                ok(d.rows[0][0] === "Also known as" && d.rows.every(r => r[1] !== ""), "fili-settings about: aka row and no empty value");
                FiliSettings.close();
            },
            // fili-settings power: idle delays, a choice writes the three delays with bar-toggle idle set
            () => {
                FiliSettings.show("power");
                const d = FiliSettings.loaded;
                ok(d !== null && d.lock === 300 && d.screenOff === 600 && d.sleep === 0, "fili-settings power: default delays", d ? [d.lock, d.screenOff, d.sleep].join(" ") : "null");
                ok(d.lockChoices.some(c => c.value === 0) && d.sleepChoices[0].value === 900, "fili-settings power: never and minutes", JSON.stringify(d.sleepChoices));
                FiliTheme.ran = [];
                d.apply(d.lock, 120, 1800);
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/bar-toggle idle set ac 300 120 1800" && d.screenOff === 120 && d.sleep === 1800, "fili-settings power: bar-toggle idle set ac", JSON.stringify(FiliTheme.ran));
                // Two sets of delays: without a battery the source choice is hidden; on battery a choice writes the battery set
                ok(d.source === "ac" && !d.hasBattery && d.sourceChoices.length === 2, "fili-settings power: plugged in by default, no battery: no source choice");
                d.hasBattery = true;
                d.source = "battery";
                FiliTheme.ran = [];
                d.apply(60, 120, 0);
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/bar-toggle idle set battery 60 120 0", "fili-settings power: bar-toggle idle set battery", JSON.stringify(FiliTheme.ran));
                FiliSettings.close();
            },
            // fili-settings lock: a sign drawn twice is stored by fili-lock-auth (never in the command line), two different
            // drawings start over, the switches go through fili-lock-auth enable|disable
            () => {
                FiliSettings.show("lock");
                const d = FiliSettings.loaded;
                ok(d !== null && FiliSettings.pages.some(p => p.id === "lock"), "fili-settings lock: page listed");
                d.loadStatus('{"sign":{"enabled":false,"set":false},"fingerprint":{"enabled":false,"pam":false},"password":"restart","failures":0,"max_failures":5}');
                ok(!d.signSet && !d.signOn && d.ready, "fili-settings lock: status read");
                ok(d.passwordReason === "restart", "fili-settings lock: password required since the restart, said on the page", d.passwordReason);
                d.startRecording();
                d.drawn("1478");
                ok(d.recording === 2, "fili-settings lock: first drawing, then the confirmation", d.recording);
                d.drawn("1235");
                ok(d.recording === 1 && d.firstSign === "", "fili-settings lock: two different signs start over", d.recording);
                FiliTheme.ran = [];
                d.drawn("1478");
                d.drawn("1478");
                ok(d.recording === 0 && d.signSet && d.signOn && FiliTheme.ran.length === 1 && FiliTheme.ran[0].endsWith("fili-lock-auth sign set"), "fili-settings lock: sign stored without being in the command", JSON.stringify(FiliTheme.ran));
                FiliTheme.ran = [];
                d.setWay("sign", false);
                ok(FiliTheme.ran[0].endsWith("fili-lock-auth disable sign") && !d.signOn, "fili-settings lock: switch off the sign", JSON.stringify(FiliTheme.ran));
                // Fingerprint: fprintd missing, no reader, a reader with a finger; Touch ID of a T2 Mac said
                d.loadFingers("t2\nnofprintd\n");
                ok(!d.hasFprintd && d.macT2, "fili-settings lock: no fprintd, T2 Mac");
                d.loadFingers("-\nNo devices available\n");
                ok(d.hasFprintd && !d.hasReader, "fili-settings lock: no reader");
                d.loadFingers("-\nFingerprints for user t on Goodix (press):\n - #0: right-index-finger\n");
                ok(d.hasReader && d.fingers.length === 1 && d.nextFinger === "left-index-finger", "fili-settings lock: one finger enrolled", JSON.stringify(d.fingers));
                FiliSettings.close();
            },
            // fili-settings firewall: settings read from firewall.toml, every change goes through fili-firewall
            () => {
                FiliSettings.show("firewall");
                const d = FiliSettings.loaded;
                d.load("");
                ok(d.enabled && d.presets.ping && d.presets.mdns && d.presets.localsend && d.ports.length === 0, "fili-settings firewall: defaults without a file", JSON.stringify(d.presets));
                d.load('enabled = true\nping = false\nmdns = true\nlocalsend = true\nports = ["tcp:8080:lan", "udp:5000:any"]\n');
                ok(d.enabled && d.presets.ping === false && d.presets.mdns && d.ports.length === 2 && d.ports[0].port === "8080" && d.ports[1].scope === "any", "fili-settings firewall: settings read from the file", JSON.stringify(d.ports));
                FiliTheme.ran = [];
                d.setEnabled(false);
                d.setPreset("ping", true);
                d.setPreset("mdns", false);
                ok(FiliTheme.ran.join("|") === [FiliTheme.bin + "/fili-firewall off", FiliTheme.bin + "/fili-firewall allow ping", FiliTheme.bin + "/fili-firewall block mdns"].join("|"), "fili-settings firewall: switch and presets run fili-firewall", JSON.stringify(FiliTheme.ran));
                d.newPort = "abc";
                ok(!d.canAdd, "fili-settings firewall: a port must be a number");
                d.newPort = "70000";
                ok(!d.canAdd, "fili-settings firewall: a port above 65535 is refused");
                d.newPort = "5000";
                d.newProto = "udp";
                d.newScope = "any";
                FiliTheme.ran = [];
                d.add();
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-firewall open udp 5000 any" && d.newPort === "", "fili-settings firewall: open runs fili-firewall, form cleared", JSON.stringify(FiliTheme.ran));
                FiliTheme.ran = [];
                d.remove(d.ports[0]);
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-firewall close tcp 8080", "fili-settings firewall: remove closes the port", JSON.stringify(FiliTheme.ran));
                ok(d.scopeLabel("lan") === "Local network" && d.scopeLabel("any") === "Anywhere", "fili-settings firewall: scope in words");
                // A name says why a port is open: read from the file, shown, quoted for the shell, refused when it breaks the file
                d.load('ports = ["tcp:3000:lan:Dev server: API", "udp:5000:any"]\n');
                ok(d.ports[0].name === "Dev server: API" && d.ports[1].name === "" && d.portLabel(d.ports[0]) === "TCP 3000", "fili-settings firewall: the name of a port is read from the file", JSON.stringify(d.ports));
                d.newPort = "3000";
                d.newName = "It's mine";
                FiliTheme.ran = [];
                d.add();
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-firewall open udp 3000 any 'It'\\''s mine'" && d.newName === "", "fili-settings firewall: open passes the name, quoted", JSON.stringify(FiliTheme.ran));
                d.newPort = "3000";
                for (const bad of ["a,b", "a#b", 'a"b', "a\\b", "a[b", "x".repeat(61)]) {
                    d.newName = bad;
                    ok(d.nameBad && !d.canAdd, "fili-settings firewall: name refused: " + bad.slice(0, 8));
                }
                d.newName = "";
                // Douane (outgoing): hidden when not installed; rules read from the engine, every change goes through fili-firewall
                d.loadStatus("");
                ok(d.douane === null && !t.find(d, "douane-state").visible, "fili-settings firewall: no outgoing section without Douane");
                d.loadStatus('{"loaded":false,"mode":"light","rules":1,"missing":[]}');
                ok(t.find(d, "douane-state").visible && t.find(d, "douane-state").color === FiliTheme.cendre, "fili-settings firewall: Douane not running is shown as an alert");
                d.loadRules('{"mode":"light","rules":[{"program":"/usr/bin/epreuve","name":"Épreuve","allow":"none","note":"no reason","origin":"written","date":"2026-12-15","found":true},{"program":"/opt/gone","name":"gone","allow":"lan","note":"","origin":"written","date":"2026-12-15","found":false}]}');
                ok(d.outRules.length === 2 && d.outMode === "light" && d.ruleDetail(d.outRules[0]) === "/usr/bin/epreuve · no reason" && d.ruleDetail(d.outRules[1]).indexOf("/opt/gone") > 0, "fili-settings firewall: Douane rules read from the engine", JSON.stringify(d.outRules));
                FiliTheme.ran = [];
                d.setRule(d.outRules[0], "none");
                d.setRule(d.outRules[0], "lan");
                d.removeRule(d.outRules[1]);
                d.addRule({ id: "org.example.App", name: "App" });
                d.setMode("light");
                d.setMode("medium");
                ok(FiliTheme.ran.join("|") === [FiliTheme.bin + "/fili-firewall rule set '/usr/bin/epreuve' lan", FiliTheme.bin + "/fili-firewall rule rm '/opt/gone'", FiliTheme.bin + "/fili-firewall rule add 'org.example.App' none", FiliTheme.bin + "/fili-firewall mode medium"].join("|") && !d.addingRule, "fili-settings firewall: Douane changes run fili-firewall, unchanged values do not", JSON.stringify(FiliTheme.ran));
                ok(d.ruleApps.every(a => a.name !== "Épreuve"), "fili-settings firewall: an application with a rule is not offered again");
                d.loadRules("not json");
                ok(d.outRules.length === 0, "fili-settings firewall: a broken answer empties the rules");
                d.loadStatus("");
                FiliSettings.close();
            },
            // fili-polkit: the authentication window follows the request of polkit (a fake request stands in for the agent)
            () => {
                ok(!FiliPolkit.open, "fili-polkit: no window without a request");
                const f = polkitFlowComp.createObject(null, {});
                FiliPolkit.testFlow = f;
                ok(FiliPolkit.open && FiliPolkit.account === "thomas", "fili-polkit: a request opens the window, the account is said", FiliPolkit.account);
                FiliPolkit.submit("secret");
                ok(f.got === "secret", "fili-polkit: the answer goes to polkit", f.got);
                f.isResponseRequired = false;
                f.got = "";
                FiliPolkit.submit("ignored");
                ok(f.got === "", "fili-polkit: nothing is sent when PAM waits for something else (fingerprint)");
                FiliPolkit.cancel();
                ok(f.got === "cancelled", "fili-polkit: cancel refuses the request", f.got);
                FiliPolkit.testFlow = null;
                ok(!FiliPolkit.open, "fili-polkit: the window closes with the request");
                f.destroy();
            },
            // Password fields of the bar (Wi-Fi, fili-polkit): the eye shows and hides what was typed, hidden again when it goes away
            () => {
                const p = passwordEyeComp.createObject(null, {});
                ok(p.input.echoMode === TextInput.Password && !p.eye.revealed, "password eye: hidden at first");
                p.eye.toggle();
                ok(p.eye.revealed && p.input.echoMode === TextInput.Normal, "password eye: a click shows the password");
                p.eye.toggle();
                ok(p.input.echoMode === TextInput.Password, "password eye: a second click hides it");
                p.eye.toggle();
                p.eye.visible = false;
                ok(!p.eye.revealed && p.input.echoMode === TextInput.Password, "password eye: hidden again when the field closes");
                p.destroy();
            },
            // fili-settings login: items read from login.toml, switch, remove and add go through fili-login
            () => {
                FiliSettings.show("login");
                const d = FiliSettings.loaded;
                d.load('[items.proton-bridge]\nname = "Proton Bridge"\ncommand = "protonmail-bridge --noninteractive"\nenabled = true\n\n[items.sync]\nname = "Sync"\ncommand = "rclone mount x y"\nenabled = false\n');
                ok(d.items.length === 2 && d.items[0].id === "proton-bridge" && d.items[0].enabled && !d.items[1].enabled, "fili-settings login: items read from login.toml", JSON.stringify(d.items));
                FiliTheme.ran = [];
                d.toggle(d.items[0]);
                d.toggle(d.items[1]);
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-login disable proton-bridge" && FiliTheme.ran[1] === FiliTheme.bin + "/fili-login enable sync", "fili-settings login: the switch enables or disables", JSON.stringify(FiliTheme.ran));
                FiliTheme.ran = [];
                d.remove(d.items[1]);
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-login remove sync", "fili-settings login: remove", JSON.stringify(FiliTheme.ran));
                FiliTheme.ran = [];
                d.newName = "It's mine";
                d.newCommand = "";
                d.add();
                ok(FiliTheme.ran.length === 0 && !d.canAdd, "fili-settings login: no add without a command", JSON.stringify(FiliTheme.ran));
                d.newCommand = "echo 'a b'";
                d.add();
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-login add 'It'\\''s mine' 'echo '\\''a b'\\'''" && d.newName === "" && d.newCommand === "", "fili-settings login: add quotes the name and the command, form cleared", JSON.stringify(FiliTheme.ran));
                d.newName = "x";
                d.newCommand = 'echo "hi"';
                ok(d.badChars && !d.canAdd, "fili-settings login: a double quote is refused", String(d.badChars));
                // Edit: the form takes the item, Save runs fili-login edit with the quoted name and command, then closes
                d.load('[items.sync]\nname = "Sync"\ncommand = "rclone mount x y"\nenabled = true\n');
                d.startEdit(d.items[0]);
                ok(d.editId === "sync" && d.editName === "Sync" && d.editCommand === "rclone mount x y" && d.canSave, "fili-settings login: edit starts from the item", d.editId);
                d.editCommand = "rclone mount 'a b' y";
                FiliTheme.ran = [];
                d.save();
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-login edit sync 'Sync' 'rclone mount '\\''a b'\\'' y'" && d.editId === "", "fili-settings login: save runs fili-login edit", JSON.stringify(FiliTheme.ran));
                d.startEdit(d.items[0]);
                d.editCommand = 'echo "x"';
                FiliTheme.ran = [];
                d.save();
                ok(FiliTheme.ran.length === 0 && d.editBad && !d.canSave && d.editId === "sync", "fili-settings login: a double quote cannot be saved", JSON.stringify(FiliTheme.ran));
                d.load("");
                ok(d.editId === "", "fili-settings login: the item edited is gone, form closed", d.editId);
                // Applications: command of a desktop entry, entries that cannot start by themselves, already added ones left out
                const app = (id, name, command, extra) => Object.assign({ id, name, command, icon: "", noDisplay: false, runInTerminal: false }, extra || {});
                ok(d.appCommand(app("a", "A", ["mpv", "--player-operation-mode=pseudo-gui"])) === "mpv --player-operation-mode=pseudo-gui", "fili-settings login: command of an application", d.appCommand(app("a", "A", ["mpv", "--player-operation-mode=pseudo-gui"])));
                ok(d.appCommand(app("b", "B", ["sh", "-c", "run it"])) === "sh -c 'run it'", "fili-settings login: an argument with a space is quoted", d.appCommand(app("b", "B", ["sh", "-c", "run it"])));
                ok(d.appCommand(app("c", "C", ["htop"], { runInTerminal: true })) === "" && d.appCommand(app("d", "D", ["x"], { noDisplay: true })) === "" && d.appCommand(app("e", "E", [])) === "", "fili-settings login: no command for a terminal, hidden or empty entry");
                ok(d.appCommand(app("f", "F", ["sh", "-c", 'echo "q"'])) === "", "fili-settings login: no command with a double quote");
                d.load('[items.mpv]\nname = "mpv"\ncommand = "mpv"\nenabled = true\n');
                const list = d.appList([app("z", "Zed", ["zed"]), app("m", "mpv", ["mpv"]), app("a", "Alpha", ["/usr/bin/alpha", "--x"])], d.items);
                ok(list.map(e => e.name).join() === "Alpha,Zed" && list[0].detail === "alpha", "fili-settings login: applications by name, the ones already added left out", JSON.stringify(list.map(e => e.name)));
                FiliTheme.ran = [];
                d.addApp(list[1]);
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-login add 'Zed' 'zed'" && !d.adding, "fili-settings login: picking an application adds it", JSON.stringify(FiliTheme.ran));
                d.load("");
                ok(d.items.length === 0, "fili-settings login: empty file, no item", JSON.stringify(d.items));
                FiliSettings.close();
            },
            // fili-settings: page list, page loaded on opening and freed on closing, foot of the display panel
            () => {
                FiliPanel.view = "display";
                FiliTheme.ran = [];
                FiliPanel.gearButton.press(Qt.LeftButton);
                ok(FiliTheme.ran[0] === '"' + FiliTheme.bin + '/fili-shell" settings display' && !FiliPanel.open, "fili-settings: the gear of the display panel goes through fili-shell settings display (Réglages when installed), panel closed", JSON.stringify(FiliTheme.ran));
                FiliSettings.show("display");
                ok(FiliSettings.open && FiliSettings.page === "display", "fili-settings: show opens the Display page of the shell window", FiliSettings.page);
                ok(FiliSettings.loaded !== null && FiliSettings.pages.length > 0 && FiliSettings.pages.every(p => p.label !== ""), "fili-settings: page loaded, pages named");
                FiliSettings.show("inconnue");
                ok(FiliSettings.page === "display", "fili-settings: unknown page ignored", FiliSettings.page);
                FiliShell.popupOpened("about");
                ok(!FiliSettings.open && FiliSettings.loaded === null, "fili-settings: closed by another window, page released");
                FiliSettings.toggle("display");
                ok(FiliSettings.open, "fili-settings: toggle opens");
                FiliSettings.toggle();
                ok(!FiliSettings.open, "fili-settings: toggle closes");
            },
            // Restart button of a panel: the panel stays open and the button says where the restart is
            () => {
                FiliPanel.view = "bluetooth";
                const button = t.find(FiliPanel.loaded, "restart-service");
                FiliTheme.ran = [];
                button.press(Qt.LeftButton);
                button.press(Qt.LeftButton);
                ok(FiliTheme.ran.length === 1 && FiliTheme.ran[0] === FiliTheme.bin + "/fili-service-restart --progress bluetooth", "fili-panel restart: one command, a second click ignored while busy", JSON.stringify(FiliTheme.ran));
                ok(FiliPanel.view === "bluetooth" && button.detail === FiliI18n.tr("Restarting…"), "fili-panel restart: panel open, state next to the button", button.detail);
                ServiceRestart.report("bluetooth", "waiting", "Bluetooth");
                ok(button.detail === FiliI18n.tr("Starting…"), "fili-panel restart: waiting for the service", button.detail);
                ServiceRestart.report("bluetooth", "ready", "Bluetooth");
                ok(button.detail === FiliI18n.tr("Ready") && FiliTheme.ran.length === 1, "fili-panel restart: ready, no notification while a panel is open", button.detail);
                ServiceRestart.forget("bluetooth");
                ok(button.detail === "bluetoothd", "fili-panel restart: ready goes away", button.detail);
                button.press(Qt.LeftButton);
                FiliPanel.close();
                FiliTheme.ran = [];
                ServiceRestart.report("bluetooth", "failed", "Bluetooth");
                ok(FiliTheme.ran.join("").indexOf("notify-send -a fili-service -u critical 'Bluetooth'") === 0, "fili-panel restart: panel closed, result notified", JSON.stringify(FiliTheme.ran));
                ServiceRestart.set("bluetooth", "");
            },
            // fili-panel Bluetooth, sharing: protocols greyed out if unavailable, same interface, send command
            () => {
                FiliPanel.view = "bluetooth";
                const bt = FiliPanel.loaded;
                bt.protocols = [{ id: "airdrop", label: "AirDrop", available: false, why: "omdrop non installé" },
                                { id: "bluetooth", label: "Bluetooth", available: true, why: "" },
                                { id: "localsend", label: "LocalSend", available: false, why: "non installé" }];
                bt.proto = "airdrop";
                ok(!bt.shareOk && !t.find(bt, "share-receive").switchable, "fili-panel bluetooth: protocol unavailable, receive greyed out");
                const chips = t.find(bt, "share-protocols");
                chips.pick(2);
                ok(bt.proto === "airdrop", "fili-panel bluetooth: a greyed-out protocol cannot be chosen", bt.proto);
                chips.pick(1);
                ok(bt.proto === "bluetooth" && bt.shareOk && t.find(bt, "share-receive").switchable, "fili-panel bluetooth: protocole disponible choisi", bt.proto);
                FiliTheme.ran = [];
                bt.setReceiving(true);
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-share receive bluetooth on", "fili-panel bluetooth: receive -> fili-share receive", JSON.stringify(FiliTheme.ran));
                FiliTheme.ran = [];
                bt.sendTo({ id: "AA:BB:CC:DD:EE:FF", name: "Tel d'Alex" });
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-share send bluetooth 'AA:BB:CC:DD:EE:FF' 'Tel d'\\''Alex'", "fili-panel bluetooth: send -> fili-share send (names quoted)", JSON.stringify(FiliTheme.ran));
                // Pairing a new device goes through fili-bt-pair (BlueZ agent), once at a time
                FiliPanel.view = "bluetooth";
                const bt2 = FiliPanel.loaded;
                bt2.pairDevice("AA:BB:CC:DD:EE:01");
                // Click handler on fake devices: right branch for each state, no exception
                bt2.pairing = false;
                const log = [];
                const dev = o => Object.assign({ address: "AA:BB:CC:DD:EE:02", pairing: false, state: 0, connected: false, paired: true,
                    connect: () => log.push("connect"), disconnect: () => log.push("disconnect"), forget: () => log.push("forget") }, o);
                bt2.activate(dev({}), Qt.LeftButton);
                bt2.activate(dev({ connected: true }), Qt.LeftButton);
                bt2.activate(dev({}), Qt.RightButton);
                bt2.activate(dev({ state: BluetoothDeviceState.Connecting }), Qt.LeftButton);
                ok(JSON.stringify(log) === '["connect","disconnect","forget"]', "fili-panel bluetooth: click -> connect / disconnect / forget, ignored when busy", JSON.stringify(log));
                ok(JSON.stringify(bt2.pairCommand) === JSON.stringify([FiliTheme.bin + "/fili-bt-pair", "AA:BB:CC:DD:EE:01"]), "fili-panel bluetooth: appairage -> fili-bt-pair", JSON.stringify(bt2.pairCommand));
                FiliPanel.close();
            },
            // fili-panel keyboard: viewer (keys from fili-keymap, wtype typing) and emoji (copy + typing)
            () => {
                FiliPanel.view = "keyboard";
                ok(FiliPanel.loaded && !FiliPanel.loaded.passive, "fili-panel keyboard: layouts page with focus");
                const kbd = FiliPanel.loaded;
                if (kbd.keys >= 0) {
                    FiliTheme.ran = [];
                    t.find(kbd, "keys").moved(0.5);
                    ok(FiliTheme.ran.some(c => c.indexOf("kbd_backlight' set 50%") > 0), "fili-panel keyboard: backlight slider", JSON.stringify(FiliTheme.ran));
                }
                t.find(kbd, "open-hotkeys").press(Qt.LeftButton);
                ok(FiliHotkeys.open && !FiliPanel.open, "fili-panel keyboard: Keyboard Shortcuts link -> shortcuts window, panel closed");
                FiliHotkeys.close();
                FiliPanel.view = "keyboard";
                FiliPanel.loaded.page = "viewer";
                ok(FiliPanel.loaded.passive, "fili-panel keyboard: the viewer does not take focus");
            },
            wait(() => {}, () => FiliPanel.loaded.rows.length === 4),
            () => {
                const kb = FiliPanel.loaded;
                ok(kb.rows.length === 4 && kb.rows[0].length >= 12, "fili-panel keyboard: fili-keymap, 4 rows", JSON.stringify(kb.rows).slice(0, 80));
                FiliTheme.ran = [];
                kb.typeKey("eacute");
                ok(FiliTheme.ran.indexOf("wtype -k eacute") >= 0, "fili-panel keyboard: key click -> wtype -k", JSON.stringify(FiliTheme.ran));
                kb.page = "emoji";
            },
            wait(() => {}, () => FiliPanel.loaded.emojis.length > 100),
            () => {
                const kb = FiliPanel.loaded;
                ok(kb.emojis.length > 100, "fili-panel keyboard: emoji list loaded", kb.emojis.length);
                kb.query = "grinning face";
                ok(kb.found.length > 0 && kb.found.length <= 48, "fili-panel clavier: recherche d'emoji", kb.found.length);
                FiliTheme.ran = [];
                kb.pickEmoji(kb.found[0].c);
                ok(FiliTheme.ran.some(c => c.indexOf("wl-copy") >= 0 && c.indexOf("wtype") >= 0), "fili-panel keyboard: emoji copied and typed", JSON.stringify(FiliTheme.ran));
                ok(FiliPanel.view === "", "fili-panel keyboard: choosing an emoji closes the panel");
            },
            // Icon of the audio output by type (PipeWire properties)
            () => {
                const g = p => FiliTheme.sinkGlyph(p).codePointAt(0) ?? 0;
                ok(g({ "device.icon_name": "audio-headphones", "device.profile.name": "HiFi: Headphones: sink" }) === 0xf025, "sound: wired headset");
                ok(g({ "node.name": "alsa_output.pci.analog-stereo", "device.form-factor": "headset" }) === 0xf025, "sound: USB headset");
                ok(g({ "device.api": "bluez5", "node.name": "bluez_output.AA_BB.1", "device.form-factor": "headphone" }) === 0xf0970, "sound: Bluetooth headset");
                ok(g({ "device.api": "bluez5", "node.name": "bluez_output.AA_BB.1", "device.form-factor": "speaker" }) === 0xf09a2, "sound: Bluetooth speaker");
                ok(g({ "node.name": "alsa_output.pci-0000_00_1f.3.hdmi-stereo" }) === 0xf0379, "sound: HDMI display");
                ok(g({ "node.name": "audio_effect.t2-speakers", "device.icon-name": "audio-speakers" }) === 0, "sound: speakers (graded icon)");
                ok(g(null) === 0, "sound: output missing");
            },
            // No fili-tooltip while a fili-panel is open
            () => {
                const it = t.find(t.bar.contentItem, "volume");
                FiliPanel.summon("audio");
                FiliTooltip.show(it, { title: "x" });
                ok(FiliTooltip.target === null, "fili-tooltip: hidden while a fili-panel is open");
                FiliPanel.close();
                FiliTooltip.show(it, { title: "x" });
                ok(FiliTooltip.target === null, "fili-tooltip: no card right after a panel closes");
                FiliShell.panelClosedAt = Date.now() - 5000;
                FiliTooltip.show(it, { title: "x" });
                ok(FiliTooltip.target === it, "fili-tooltip: allowed again after the grace period");
                FiliTooltip.hide();
                // Same thing with the notification center open
                FiliShell.panelClosedAt = Date.now() - 5000;
                FiliNotification.centerOpen = true;
                FiliTooltip.show(it, { title: "x" });
                ok(FiliTooltip.target === null, "fili-tooltip: hidden while the notification centre is open");
                FiliNotification.centerOpen = false;
                FiliTooltip.show(it, { title: "x" });
                ok(FiliTooltip.target === null, "fili-tooltip: grace period also after the notification centre closes");
                FiliShell.panelClosedAt = Date.now() - 5000;
                FiliTooltip.hide();
            },
            // Switches right of the title (Wi-Fi, Bluetooth): present, Bluetooth greyed out without an adapter
            () => {
                for (const [v, name] of [["network", "wifi-power"], ["bluetooth", "power"], ["display", "night"], ["power", "caffeine"]]) {
                    FiliPanel.view = v;
                    const sw = t.find(FiliPanel.loaded, name);
                    ok(sw && sw.hasOwnProperty("checked"), "fili-panel " + v + ": switch to the right of the title", sw ? "" : "not found");
                }
                FiliPanel.close();
            },
            // fili-panel power: Option (Alt) held turns Reboot into Reboot to Firmware, only when the firmware allows it
            () => {
                FiliPanel.view = "power";
                const pv = FiliPanel.loaded;
                const reboot = () => t.findAll(pv, "system").find(b => b.modelData[2].startsWith("Reboot"));
                pv.firmwareSetup = false;
                FiliShell.optionHeld = true;
                ok(reboot().modelData[2] === "Reboot", "fili-panel power: Option without firmware setup keeps Reboot", reboot().label);
                pv.firmwareSetup = true;
                ok(reboot().modelData[2] === "Reboot to firmware", "fili-panel power: Option shows Reboot to Firmware", reboot().label);
                FiliTheme.ran = [];
                reboot().press(Qt.LeftButton);
                ok(FiliTheme.ran.join("\n").indexOf("menu system 'Reboot to firmware'") >= 0, "fili-panel power: Reboot to Firmware runs the menu action", JSON.stringify(FiliTheme.ran));
                ok(!FiliShell.optionHeld, "fili-panel power: Option forgotten when the panel closes");
                FiliPanel.view = "power";
                FiliPanel.loaded.firmwareSetup = true;
                ok(t.findAll(FiliPanel.loaded, "system").some(b => b.modelData[2] === "Reboot"), "fili-panel power: Reboot again without Option");
                // Power mode: three choices, hidden when the machine offers none; a choice runs fili-power-profile set
                const pm = t.find(FiliPanel.loaded, "power-mode");
                FiliPanel.loaded.powerProfile = "";
                ok(pm && !pm.visible, "fili-panel power: no power mode section when the machine offers none");
                FiliPanel.loaded.powerProfile = "balanced";
                ok(pm.visible && pm.model.map(m => m.value).join() === "power-saver,balanced,performance" && pm.current === "balanced", "fili-panel power: power-saver, balanced, performance, current one marked", pm.current);
                FiliTheme.ran = [];
                pm.pick(2);
                ok(FiliTheme.ran[0] === FiliTheme.bin + "/fili-power-profile set performance" && pm.current === "performance", "fili-panel power: a power mode is applied at once", JSON.stringify(FiliTheme.ran));
                FiliPanel.close();
            },
            // Captive portal (captive-portal check writes $XDG_RUNTIME_DIR/captive-portal): network icon turns to a warning,
            // the network panel offers the login page; gone once the file is removed (signed in)
            wait(() => t.shell('echo http://portal.example/login > "$XDG_RUNTIME_DIR/captive-portal"'), () => BarState.portal !== ""),
            () => {
                const n = t.find(t.bar.contentItem, "network");
                ok(n.cls === "portal" && n.text === "\uf071" && n.tipInfo === "", "fili-bar network: captive portal shown as a warning", n.cls + " " + n.text);
                FiliPanel.view = "network";
                const b = t.find(FiliPanel.loaded, "captive-portal");
                ok(b && b.visible, "fili-panel network: Sign in to the network offered");
                FiliTheme.ran = [];
                b.press(Qt.LeftButton);
                ok(FiliTheme.ran.join("\n").indexOf("captive-portal open") >= 0 && FiliPanel.view === "", "fili-panel network: sign in opens the login page", JSON.stringify(FiliTheme.ran));
            },
            wait(() => t.shell('rm -f "$XDG_RUNTIME_DIR/captive-portal"'), () => BarState.portal === ""),
            () => {
                const n = t.find(t.bar.contentItem, "network");
                ok(n.cls !== "portal" && n.tipInfo === "traffic", "fili-bar network: back to normal after the sign-in", n.cls);
            },
            // fili-panel displays, appearance: dark by default, "Light" turns the shell to paper and runs fili-theme
            () => {
                FiliPanel.view = "display";
                const chips = t.find(FiliPanel.loaded, "theme");
                ok(chips && chips.current === "dark" && Qt.colorEqual(FiliTheme.nuit, "#1c222b"), "fili-panel displays: dark mode by default", chips ? chips.current : "not found");
                FiliTheme.ran = [];
                chips.pick(1);
                ok(FiliTheme.light && Qt.colorEqual(FiliTheme.nuit, "#f3f1ec") && Qt.colorEqual(FiliTheme.brume, "#1c222b"), "fili-panel displays: light mode, paper background and night text", FiliTheme.mode);
                ok(FiliTheme.ran.length === 1 && /\/fili-theme light$/.test(FiliTheme.ran[0]), "fili-panel displays: fili-theme light run", JSON.stringify(FiliTheme.ran));
                chips.pick(0);
                ok(FiliTheme.mode === "dark" && /\/fili-theme dark$/.test(FiliTheme.ran[1]), "fili-panel displays: back to dark", JSON.stringify(FiliTheme.ran));
                FiliPanel.close();
            },
            // fili-panel displays, extended display (fili-sidecar, faked by run.sh from $XDG_RUNTIME_DIR/sidecar.json):
            // switch -> fili-sidecar on; waiting = QR code and address without the pairing code; device -> Disconnect
            wait(() => {
                t.shell('echo \'{"on":false}\' > "$XDG_RUNTIME_DIR/sidecar.json"');
                FiliPanel.view = "display";
            }, () => FiliPanel.loaded && FiliPanel.loaded.sidecarAvailable),
            () => {
                const sw = t.find(FiliPanel.loaded, "sidecar");
                ok(sw && sw.visible && !sw.checked, "fili-panel displays: extended display switch, off", sw ? "" : "not found");
                FiliTheme.ran = [];
                sw.toggled();
                ok(FiliTheme.ran.indexOf("fili-sidecar on") >= 0, "fili-panel displays: the switch runs fili-sidecar on", JSON.stringify(FiliTheme.ran));
                FiliPanel.loaded.setMirror(true);
                ok(FiliTheme.ran.indexOf("fili-sidecar on --mirror") >= 0 && FiliPanel.loaded.sidecarMirror, "fili-panel displays: Mirror restarts it as a copy", JSON.stringify(FiliTheme.ran));
                FiliPanel.loaded.setMirror(false);
            },
            // An Android device on USB: a button runs fili-sidecar adb, even while the display is off
            wait(() => t.shell('echo \'{"on":false,"android":"Pixel 7"}\' > "$XDG_RUNTIME_DIR/sidecar.json"'),
                 () => FiliPanel.loaded.sidecar.android === "Pixel 7"),
            () => {
                const btn = t.find(FiliPanel.loaded, "sidecar-android");
                ok(btn && btn.visible && btn.label === "Pixel 7", "fili-panel displays: Android on USB button", btn ? btn.label : "not found");
                FiliTheme.ran = [];
                btn.press(Qt.LeftButton);
                ok(FiliTheme.ran.indexOf("fili-sidecar adb") >= 0, "fili-panel displays: the Android button runs fili-sidecar adb", JSON.stringify(FiliTheme.ran));
            },
            wait(() => t.shell('printf \'{"on":true,"url":"http://192.0.2.1:7300/#secret","qr":"%s/qr.svg","client":null}\\n\' "$XDG_RUNTIME_DIR" > "$XDG_RUNTIME_DIR/sidecar.json"'),
                 () => FiliPanel.loaded.sidecar.url !== undefined),
            () => {
                const url = t.find(FiliPanel.loaded, "sidecar-url");
                const qr = t.find(FiliPanel.loaded, "sidecar-qr");
                ok(url && url.visible && url.text === "http://192.0.2.1:7300/", "fili-panel displays: address shown without the pairing code", url ? url.text : "not found");
                ok(qr && qr.visible && /qr\.svg$/.test(qr.source), "fili-panel displays: QR code shown while waiting", qr ? String(qr.source) : "not found");
                ok(!t.find(FiliPanel.loaded, "sidecar-device").visible, "fili-panel displays: no device yet");
                const pv = FiliPanel.loaded;
                ok(pv.blocks("enabled on\nping on\n", "7300") && pv.blocks("enabled on\nport tcp:7300:lan:Sidecar\n", "7300")
                   && !pv.blocks("enabled on\nport tcp:7300:lan:Sidecar\nport udp:7300:lan:Sidecar\n", "7300")
                   && !pv.blocks("enabled off\n", "7300") && !pv.blocks("", "7300"), "fili-panel displays: firewall blocks unless TCP and UDP are open");
                pv.firewallBlocks = true;
                const fw = t.find(pv, "sidecar-firewall");
                FiliTheme.ran = [];
                fw.press(Qt.LeftButton);
                ok(fw.visible && FiliTheme.ran[0] === "fili-firewall open tcp 7300 lan Sidecar && fili-firewall open udp 7300 lan Sidecar", "fili-panel displays: Allow opens the port to the local network", JSON.stringify(FiliTheme.ran));
                pv.firewallBlocks = false;
            },
            wait(() => t.shell('echo \'{"on":true,"url":"http://192.0.2.1:7300/#s","client":{"name":"iPad","address":"192.0.2.9","connected":true}}\' > "$XDG_RUNTIME_DIR/sidecar.json"'),
                 () => FiliPanel.loaded.sidecarClient !== null),
            () => {
                const dev = t.find(FiliPanel.loaded, "sidecar-device");
                ok(dev.visible && dev.label === "iPad" && !t.find(FiliPanel.loaded, "sidecar-qr").visible, "fili-panel displays: connected device instead of the QR code", dev.label);
                ok(!t.find(FiliPanel.loaded, "sidecar-android").visible, "fili-panel displays: no Android button with a device connected");
                FiliTheme.ran = [];
                dev.press(Qt.LeftButton);
                ok(FiliTheme.ran.indexOf("fili-sidecar disconnect") >= 0, "fili-panel displays: Disconnect runs fili-sidecar disconnect", JSON.stringify(FiliTheme.ran));
                FiliPanel.close();
            },
            // fili-panel from the keyboard: on the screen niri has the focus on, not the first screen (a virtual output of
            // fili-sidecar can come first in the list)
            () => {
                const saved = Niri.workspaces;
                const last = Quickshell.screens[Quickshell.screens.length - 1];
                Niri.workspaces = [{ id: 1, idx: 1, output: last.name, is_active: true, is_focused: true }];
                FiliPanel.close();
                FiliPanel.screen = null;
                FiliPanel.openKeyed("display");
                ok(FiliPanel.screen === last, "fili-panel: opened from the keyboard on the focused screen", FiliPanel.screen ? FiliPanel.screen.name : "none");
                FiliPanel.close();
                Niri.workspaces = saved;
            },
            // fili-panel on a screen that goes away (fili-sidecar off): closed, and that screen's modules forgotten
            () => {
                FiliPanel.screen = { name: "SIDECAR-GONE" };
                FiliPanel.modules["SIDECAR-GONE"] = { display: {} };
                FiliPanel.view = "display";
                FiliPanel.screensChanged();
                ok(FiliPanel.view === "" && FiliPanel.screen === null && FiliPanel.modules["SIDECAR-GONE"] === undefined,
                   "fili-panel: a panel on a removed screen closes", FiliPanel.view);
            },
            // fili-settings appearance, accent colour: sable by default, the choice changes the accent of the shell and runs fili-theme accent
            () => {
                FiliSettings.show("appearance");
                const acc = t.find(FiliSettings.loaded, "accent");
                ok(acc && FiliTheme.accent === "default" && Qt.colorEqual(FiliTheme.voile, "#d2bf92"), "fili-settings appearance: default accent: sand in dark mode", acc ? FiliTheme.accent : "not found");
                ok(acc.names.indexOf("default") < 0 && FiliTheme.accentName === "sable" && acc.names[acc.cursor] === "sable", "fili-settings appearance: no Default entry, sand is the colour chosen by default", FiliTheme.accentName);
                FiliTheme.ran = [];
                acc.pick("sable");
                ok(Qt.colorEqual(FiliTheme.voile, "#d2bf92") && Qt.colorEqual(FiliTheme.voileVif, "#e0d1ab"), "fili-settings appearance: sand accent in the shell", String(FiliTheme.voile));
                ok(FiliTheme.ran.length === 1 && /\/fili-theme accent sable$/.test(FiliTheme.ran[0]), "fili-settings appearance: fili-theme accent sable run", JSON.stringify(FiliTheme.ran));
                FiliTheme.mode = "light";
                ok(Qt.colorEqual(FiliTheme.voile, "#80662b"), "accent sable en mode clair", String(FiliTheme.voile));
                FiliTheme.mode = "dark";
                FiliTheme.mode = "light";
                FiliTheme.accent = "default";
                ok(Qt.colorEqual(FiliTheme.voile, "#4f6884"), "default accent in light mode: slate", String(FiliTheme.voile));
                ok(FiliTheme.accentName === "ardoise", "default accent in light mode: slate is the chosen swatch", FiliTheme.accentName);
                FiliTheme.mode = "dark";
                FiliTheme.accent = "inconnu";
                ok(Qt.colorEqual(FiliTheme.voile, "#d2bf92"), "unknown accent: fall back to the default", String(FiliTheme.voile));
                FiliTheme.accent = "default";
                // Theme picker: a card per theme of `fili-theme list --json` (the distribution's and the user's), drawn in its
                // own colours; the one in use is outlined; a click runs fili-theme use
                const grid = t.find(FiliSettings.loaded, "themes");
                ok(grid, "fili-settings appearance: theme picker present");
                const sw = { background: "#1e1f22", surface: "#26272b", text: "#e6e7ea", accent: "#8ab4f8", border: "#3d3f45" };
                grid.parent.themes = [
                    { id: "filigrane", name: "Filigrane", description: "", modes: ["dark", "light"], user: false, current: true, dark: sw, light: sw },
                    { id: "mine", name: "Mine", description: "", modes: ["dark"], user: true, current: false, dark: sw, light: sw }
                ];
                const cards = grid.children.filter(c => c.modelData !== undefined);
                ok(cards.length === 2 && cards[0].on && !cards[1].on && Qt.colorEqual(cards[1].sw.background, "#1e1f22"),
                   "fili-settings appearance: one card per theme, the one in use outlined", cards.length);
                FiliTheme.ran = [];
                grid.parent.pickTheme("mine");
                ok(FiliTheme.ran.length === 1 && /\/fili-theme use 'mine'$/.test(FiliTheme.ran[0]), "fili-settings appearance: picking a theme runs fili-theme use", JSON.stringify(FiliTheme.ran));
                ok(!t.find(FiliSettings.loaded, "theme-missing").visible, "fili-settings appearance: no missing-theme notice for Filigrane");
                // Application icons: original by default; the themed ones come from the index fili-app-icons writes
                const appIcons = t.find(FiliSettings.loaded, "app-icons");
                ok(appIcons && appIcons.current === "original", "fili-settings appearance: original application icons by default", appIcons ? appIcons.current : "not found");
                FiliTheme.ran = [];
                appIcons.picked("theme");
                ok(FiliTheme.ran.length === 1 && /\/fili-theme icons theme$/.test(FiliTheme.ran[0]), "fili-settings appearance: themed icons run fili-theme icons theme", JSON.stringify(FiliTheme.ran));
                FiliTheme.themedIcons = FiliTheme.parseIcons("firefox\t/tmp/i/1.png\n/opt/app.png\t/tmp/i/2.png\n\n");
                ok(FiliTheme.icon("firefox") === "file:///tmp/i/1.png" && FiliTheme.icon("/opt/app.png") === "file:///tmp/i/2.png" && FiliTheme.icon("/opt/other.png") === "file:///opt/other.png" && FiliTheme.icon("") === "",
                   "application icons: the themed picture, else the original", FiliTheme.icon("firefox"));
                FiliTheme.themedIcons = ({});
                // Accents belong to the theme: its own ones only, a foreign one falls back to the theme's
                const former = FiliTheme.baseParsed, chosen = FiliTheme.accent;
                FiliTheme.baseParsed = FiliTheme.parseToml('[meta]\naccent = "or"\n[theme.accents]\nor = ["#c8ad7a","#dcc79c","#7d5f2b","#654c21"]\nargent = ["#b8bbbe","#d0d2d4","#5d6166","#4a4e52"]');
                FiliTheme.accent = "sable";
                ok(JSON.stringify(FiliTheme.accentNames) === '["or","argent"]' && FiliTheme.accentName === "or" && Qt.colorEqual(FiliTheme.tone[0], "#c8ad7a"),
                   "accents: only those of the theme in use", JSON.stringify(FiliTheme.accentNames) + " " + FiliTheme.accentName);
                FiliTheme.baseParsed = former;
                FiliTheme.accent = chosen;
                const mine = FiliTheme.parsed;
                FiliTheme.parsed = ({ theme: { danger: "orange", orange: "#aa5500" } });
                ok(Qt.colorEqual(FiliTheme.ov("danger", "#000000"), "#aa5500"), "theme: a role may name a hue", String(FiliTheme.ov("danger", "#000000")));
                FiliTheme.parsed = mine;
                FiliSettings.close();
            },
            // fili-settings appearance, system font and headless apps: the choices run fili-theme (written to theme.toml)
            () => {
                FiliSettings.show("appearance");
                const font = t.find(FiliSettings.loaded, "font");
                const headers = t.find(FiliSettings.loaded, "headers");
                ok(font && headers, "fili-settings appearance: font choice and headers switch present", font ? "no switch" : "no font choice");
                ok(font.currentIndex >= 0 && font.model.some(m => m.value === "Jost"), "fili-settings appearance: current font and Jost (default) are offered", JSON.stringify(font.model));
                ok(FiliTheme.headers === true && headers.checked, "fili-settings appearance: headers shown by default", String(FiliTheme.headers));
                FiliTheme.ran = [];
                font.picked("Inter");
                headers.toggled();
                font.picked("Jost");
                ok(FiliTheme.ran.length === 3 && /\/fili-theme font 'Inter'$/.test(FiliTheme.ran[0]) && /\/fili-theme header off$/.test(FiliTheme.ran[1]) && /\/fili-theme font default$/.test(FiliTheme.ran[2]), "fili-settings appearance: fili-theme font and header run", JSON.stringify(FiliTheme.ran));
                FiliTheme.parsed = ({ window: { header: "false" } });
                ok(FiliTheme.headers === false && !headers.checked && FiliTheme.footers === true, "fili-settings appearance: header = false in theme.toml means headless, the footer stays", String(FiliTheme.headers));
                const footers = t.find(FiliSettings.loaded, "footers");
                FiliTheme.ran = [];
                footers.toggled();
                ok(FiliTheme.ran.length === 1 && /\/fili-theme footer off$/.test(FiliTheme.ran[0]), "fili-settings appearance: fili-theme footer off run", JSON.stringify(FiliTheme.ran));
                FiliTheme.parsed = ({ window: { footer: "false" } });
                ok(FiliTheme.footers === false && !footers.checked && FiliTheme.headers === true, "fili-settings appearance: footer = false in theme.toml hides the status bars only", String(FiliTheme.footers));
                FiliTheme.parsed = ({});
                FiliSettings.close();
            },
            // Panel open: the action of a module fires on press (a single click), not twice on release
            () => {
                const logo = t.find(t.bar.contentItem, "logo");
                const area = logo.hover ?? logo;
                FiliPanel.summon("audio");
                FiliTheme.ran = [];
                area.down(Qt.LeftButton);
                ok(FiliTheme.ran.length === 1, "fili-bar: panel open, action on press", JSON.stringify(FiliTheme.ran));
                area.up(Qt.LeftButton);
                ok(FiliTheme.ran.length === 1, "fili-bar: panel open, no second trigger on release", JSON.stringify(FiliTheme.ran));
                FiliPanel.close();
                FiliTheme.ran = [];
                area.down(Qt.LeftButton);
                ok(FiliTheme.ran.length === 0, "fili-bar: panel closed, nothing on press");
                area.up(Qt.LeftButton);
                ok(FiliTheme.ran.length === 1, "fili-bar: panel closed, action on release", JSON.stringify(FiliTheme.ran));
            },
            // fili-panel network: the icon follows the signal strength (steps of 25)
            () => {
                FiliPanel.view = "network";
                const g = s => FiliPanel.loaded.signalGlyph(s).codePointAt(0);
                ok(g(100) === 0xF0928 && g(75) === 0xF0928 && g(50) === 0xF0925 && g(25) === 0xF0922 && g(0) === 0xF091F, "fili-panel network: icon according to the signal strength", [g(100), g(50), g(25), g(0)].map(x => x.toString(16)).join(","));
                FiliPanel.close();
            },
            // fili-panel: a rule separates the sections (the first visible subheading has none)
            () => FiliPanel.view = "display",
            wait(() => {}, () => FiliPanel.loaded && FiliPanel.loaded.children.filter(c => c.isSection === true && c.visible).length > 1 && FiliPanel.loaded.children.filter(c => c.isSection === true && c.first).length === 1),
            () => {
                const secs = FiliPanel.loaded.children.filter(c => c.isSection === true && c.visible);
                ok(secs.length > 1 && secs[0].first && secs.slice(1).every(s => !s.first), "fili-panel: rule between sections, not before the first", secs.map(s => s.first).join(","));
                FiliPanel.close();
            },
            // Clock: `fili-shell clock` (new time zone) takes the time again at once; an all-day event of the calendar is
            // labelled in the text font and as wide as its label (it was cut to 40 px, under the title)
            () => {
                const clk = t.find(t.bar.contentItem, "clock").parent;
                clk.now = new Date(2000, 0, 1);
                FiliShell.command("clock", "sync", []);
                ok(clk.now.getFullYear() > 2000, "clock: fili-shell clock takes the time again", String(clk.now));
                clk.now = new Date(2000, 0, 1);
                clk.sync();
                ok(clk.now.getFullYear() > 2000, "clock: the check every 10 s catches a stale minute (after a sleep)", String(clk.now));
                const c = t.find(t.bar.contentItem, "clock").calendar;
                const key = c.iso(c.selectedDay);
                c.byDay = { [key]: [{ id: "e1", all_day: true, title: "Birthday", start: key }] };
                const when = t.find(c.contentItem, "event-when");
                ok(when !== null && when.text === FiliI18n.tr("All day") && when.font.family !== FiliTheme.mono && when.width >= when.implicitWidth - 0.5, "fili-calendar: all-day label in the text font, not cut", when ? when.font.family + " " + when.width + "/" + when.implicitWidth : "missing");
                c.byDay = {};
            },
            // World clock of the calendar ([modules.clock] world): labels, day and gap with the local time
            () => {
                const c = t.find(t.bar.contentItem, "clock").calendar;
                const now = new Date(2026, 11, 1, 22, 0);
                const off = -now.getTimezoneOffset();
                const fmt = m => (m < 0 ? "-" : "+") + String(Math.floor(Math.abs(m) / 60)).padStart(2, "0") + String(Math.abs(m) % 60).padStart(2, "0");
                BarLayout.parsed = Object.assign({}, BarLayout.parsed, { "modules.clock": { world: ["Asia/Tokyo", "America/St_Johns=St. John's", "bad zone"] } });
                ok(c.worldZones.length === 2, "fili-calendar world clock: zones from fili-bar.toml, invalid one left out", JSON.stringify(c.worldZones));
                const rows = c.worldRows("Asia/Tokyo|07:00|" + fmt(off + 540) + "|2026-12-02\nAmerica/St_Johns|17:30|" + fmt(off - 270) + "|2026-12-01\njunk\n", now);
                ok(rows.length === 2 && rows[0].label === "Tokyo" && rows[0].time === "07:00" && rows[0].detail === "Tomorrow · +9 h"
                   && rows[1].label === "St. John's" && rows[1].detail === "\u22124 h 30", "fili-calendar world clock: rows (label, tomorrow, gap)", JSON.stringify(rows));
                BarLayout.parsed = Object.assign({}, BarLayout.parsed, { "modules.clock": {} });
            },
            // Popups of the bar: a gap from the bar (Quickshell removes anchor.margins from the anchor rect: only a negative
            // margin on the side the popup opens on moves it away); `fili-shell clock calendar` opens and closes the calendar;
            // the rounded card of the calendar is filled again under its corners (slit at a fractional scale)
            () => {
                ok(FiliTheme.popupGap("bottom", "top", 6) === -6 && FiliTheme.popupGap("top", "top", 6) === 0
                   && FiliTheme.popupGap("left", "right", 6) === -6 && FiliTheme.popupGap("right", "right", 6) === 0,
                   "popups of the bar: negative margin on the side away from the bar only");
                const c = t.find(t.bar.contentItem, "clock").calendar;
                const away = ({ top: "bottom", bottom: "top", left: "right", right: "left" })[FiliTheme.barEdge];
                ok(c.anchor.margins[away] === -FiliTheme.popupSpace && c.anchor.margins[FiliTheme.barEdge] === 0,
                   "fili-calendar: opens " + FiliTheme.popupSpace + " px away from the bar", JSON.stringify([c.anchor.margins.top, c.anchor.margins.bottom]));
                const tip = FiliTooltip.children.find(w => w.anchor !== undefined);
                ok(!tip || tip.anchor.margins[away] === -FiliTheme.popupSpace, "fili-tooltip: opens away from the bar");
                c.pinned = false;
                c.visible = false;
                FiliShell.command("clock", "calendar", []);
                // (pinned: the popup itself is not mapped on the bench)
                const opened = c.pinned;
                FiliShell.command("clock", "calendar", []);
                ok(opened && !c.pinned && !c.visible, "fili-shell clock calendar: opens then closes the calendar", String(opened) + " " + c.pinned);
                ok(t.find(c.contentItem, "corner-fill") !== null, "fili-calendar: the cross under the rounded corners is painted again");
            },
            // A single open panel: panel, pinned calendar and notification center close each other
            () => {
                const cal = t.find(t.bar.contentItem, "clock");
                FiliPanel.summon("audio");
                FiliNotification.toggleCenter();
                ok(FiliNotification.centerOpen && FiliPanel.view === "", "a single panel: the notification centre closes the fili-panel", FiliPanel.view);
                FiliPanel.summon("audio");
                ok(FiliPanel.view === "audio" && !FiliNotification.centerOpen, "a single panel: the fili-panel closes the notification centre");
                cal.press(Qt.RightButton);
                ok(FiliPanel.view === "", "a single panel: the pinned calendar closes the fili-panel", FiliPanel.view);
                cal.press(Qt.RightButton);
                FiliPanel.close();
            },
            // ───── keyboard navigation (Mod+A, ←/→, Enter...) ─────
            () => {
                FiliPanel.last = "monitor";
                FiliPanel.summon("toggle");
                ok(FiliPanel.view === "monitor" && FiliShell.keyNav, "keyboard: Mod+A opens the last panel, outlines active", FiliPanel.view);
                FiliPanel.step(1);
                ok(FiliPanel.view === "agent", "keyboard: → neighbouring panel (AI agent)", FiliPanel.view);
                FiliPanel.step(1);
                ok(FiliPanel.view === "audio", "keyboard: → again (sound)", FiliPanel.view);
                FiliPanel.step(-1);
                FiliPanel.step(-1);
                FiliPanel.step(-1);
                ok(FiliPanel.view === "tray", "keyboard: ← to the drawer panel, the first of the ring", FiliPanel.view);
                FiliPanel.step(-1);
                ok(FiliPanel.view === "power", "keyboard: ← from the first wraps to the last (power)", FiliPanel.view);
                FiliPanel.step(-1);
                ok(FiliPanel.view === "" && FiliNotification.centerOpen && FiliShell.keyNav, "keyboard: ← to the notification centre", FiliPanel.view);
                FiliPanel.step(-1);
                ok(FiliPanel.view === "messages" && !FiliNotification.centerOpen, "keyboard: ← from the centre -> messages", FiliPanel.view);
                FiliPanel.summon("toggle");
                ok(!FiliPanel.open && !FiliShell.keyNav, "keyboard: Mod+A closes, outlines forgotten");
                FiliPanel.summon("toggle");
                ok(FiliPanel.view === "messages", "keyboard: Mod+A reopens the last panel (messages)", FiliPanel.view);
                const m = FiliPanel.modules[Quickshell.screens[0].name] ?? {};
                ok(FiliPanel.ring().every(n => m[n]), "keyboard: every panel knows its bar module", Object.keys(m).join(","));
                FiliPanel.close();
            },
            () => FiliPanel.summon("keyboard"),
            wait(() => {}, () => FiliPanel.loaded && t.find(FiliPanel.loaded, "open-emoji")),
            () => {
                const kb = FiliPanel.loaded;
                t.find(kb, "open-emoji").key({ modifiers: 0 });
                ok(kb.page === "emoji", "keyboard: Enter on a button = click", kb.page);
                kb.page = "layouts";
                FiliPanel.close();
            },
            () => FiliSettings.show("display"),
            wait(() => {}, () => FiliSettings.loaded && t.find(FiliSettings.loaded, "scale")),
            () => {
                const chips = t.find(FiliSettings.loaded, "scale");
                const values = chips.model.filter(c => !c.off);
                if (values.length > 1) {
                    chips.cursor = chips.model.indexOf(values[0]);
                    chips.move(1);
                    FiliTheme.ran = [];
                    ok(chips.cursor === chips.model.indexOf(values[1]) && FiliTheme.ran.length === 0, "keyboard: → in a row of choices moves the cursor without applying", chips.cursor);
                }
                FiliSettings.close();
                FiliPanel.summon("display");
                const d = FiliPanel.loaded;
                const sl = t.find(d, "screen");
                if (sl.visible) {
                    FiliTheme.ran = [];
                    const e = { modifiers: Qt.ShiftModifier, accepted: true };
                    sl.nudge(e, 0.05);
                    ok(!e.accepted && FiliTheme.ran.length === 0, "keyboard: Shift+→ on a slider left to the panel (neighbour)");
                    sl.nudge({ modifiers: 0 }, 0.05);
                    ok(FiliTheme.ran.join(" ").indexOf("brightnessctl -q set") >= 0, "keyboard: → on the brightness slider = +5 %", FiliTheme.ran.join(" "));
                }
                FiliPanel.close();
                FiliTheme.ran = [];
                FiliNotification.centerOpen = true;
                FiliNotification.copy({ summary: "test copie", body: "" });
                ok(FiliTheme.ran[0] === "wl-copy test copie" && !FiliNotification.centerOpen, "keyboard: Enter on a notification of the centre = copy and close", JSON.stringify(FiliTheme.ran));
            },
            // fili-about: middle click on the logo, card read by fili-about, text copy, `about toggle` channel
            () => {
                act("logo", Qt.MiddleButton);
                ok(FiliAbout.open, "fili-bar logo, middle click -> About window");
            },
            wait(() => {}, () => FiliAbout.card.sections.length > 0, 10000),
            () => {
                const c = FiliAbout.card;
                const names = c.sections.map(s => s.name);
                ok(typeof c.host === "string" && ["System", "Machine"].every(n => names.includes(n)), "fili-about: JSON { host, sections System/Machine }", JSON.stringify(names));
                ok(c.sections.every(s => s.rows.every(r => r.length === 2 && r[1] !== "")), "fili-about: [label, value] rows not empty");
                FiliTheme.ran = [];
                FiliAbout.copy();
                ok(FiliTheme.ran[0]?.startsWith("wl-copy Filigrane · ") && FiliTheme.ran[0].indexOf("Kernel: ") > 0 && !FiliAbout.open, "fili-about: C copies the card as text and closes", JSON.stringify(FiliTheme.ran));
                FiliAbout.toggle();
                ok(FiliAbout.open, "fili-about: toggle rouvre");
                FiliShell.popupOpened("panel");
                ok(!FiliAbout.open, "fili-about: closed when another panel opens");
            },
            // fili-switcher (Mod+Tab): most recently used first, the first press picks the previous window, presses walk on,
            // fili-osd: coarse step by default, fine with Alt; the printed level is shown, a bad line is ignored
            () => {
                const up = FiliOsd.script("volume", "up", false), fine = FiliOsd.script("volume", "down", true);
                ok(up.indexOf("10%+") > 0 && fine.indexOf("2%-") > 0 && FiliOsd.script("brightness", "up", false).indexOf("set 8%+") > 0
                    && FiliOsd.script("keyboard", "down", true).indexOf("set 5%-") > 0, "fili-osd: coarse steps, fine steps with Alt", up + " | " + fine);
                FiliOsd.show("brightness 42 0");
                ok(FiliOsd.kind === "brightness" && FiliOsd.level === 42 && !FiliOsd.muted, "fili-osd: shows the level read back");
                FiliOsd.show("volume 30 1");
                ok(FiliOsd.muted, "fili-osd: muted volume");
                FiliOsd.show("garbage");
                ok(FiliOsd.level === 30, "fili-osd: ignores a bad line");
            },
            // the commit focuses the chosen window; "app" keeps the current application; Escape and other popups close it
            () => {
                const saved = Niri.windows, savedFocus = Niri.focusedId;
                Niri.setWindows({ 1: { id: 1, app_id: "a.app", title: "one" }, 2: { id: 2, app_id: "b.app", title: "two" },
                    3: { id: 3, app_id: "a.app", title: "three" } });
                Niri.setFocused(1);
                Niri.setFocused(3);
                Niri.setFocused(2);
                FiliSwitcher.step("next", false);
                ok(FiliSwitcher.open && FiliSwitcher.items.map(i => i.id).join() === "2,3,1" && FiliSwitcher.current === 1,
                    "fili-switcher: windows by recent use, first press on the previous one", JSON.stringify(FiliSwitcher.items.map(i => i.id)));
                FiliSwitcher.step("next", false);
                FiliSwitcher.step("next", false);
                ok(FiliSwitcher.current === 0, "fili-switcher: presses walk on and wrap around");
                FiliSwitcher.step("prev", false);
                FiliTheme.ran = [];
                FiliSwitcher.commit();
                ok(!FiliSwitcher.open && FiliTheme.ran[0] === "niri msg action focus-window --id 1", "fili-switcher: commit focuses the chosen window", JSON.stringify(FiliTheme.ran));
                // A minimized window is listed (flagged) and chosen = restored to its workspace and column, not focused on the hidden workspace
                const savedWs = Niri.workspaces;
                Niri.workspaces = [{ id: 9, idx: 1, name: "minimized", output: "X", is_active: false }];
                Niri.setWindows({ 1: { id: 1, app_id: "a.app", title: "one", workspace_id: 9 }, 2: { id: 2, app_id: "b.app", title: "two", workspace_id: 8 } });
                Niri.setFocused(2);
                FiliSwitcher.step("next", false);
                ok(FiliSwitcher.items.find(i => i.id === 1)?.minimized === true && !FiliSwitcher.items.find(i => i.id === 2).minimized, "fili-switcher: minimized windows stay listed, flagged");
                FiliTheme.ran = [];
                FiliSwitcher.commit();
                ok(FiliTheme.ran.length === 1 && FiliTheme.ran[0].endsWith("/fili-window restore 1"), "fili-switcher: choosing a minimized window restores it", JSON.stringify(FiliTheme.ran));
                Niri.workspaces = savedWs;
                Niri.setWindows({ 1: { id: 1, app_id: "a.app", title: "one" }, 2: { id: 2, app_id: "b.app", title: "two" }, 3: { id: 3, app_id: "a.app", title: "three" } });
                Niri.setFocused(3);
                FiliSwitcher.step("next", true);
                ok(FiliSwitcher.items.map(i => i.id).join() === "3,1", "fili-switcher: app keeps the windows of the current application", JSON.stringify(FiliSwitcher.items.map(i => i.id)));
                FiliTheme.ran = [];
                FiliSwitcher.close();
                ok(!FiliSwitcher.open && FiliTheme.ran.length === 0, "fili-switcher: Escape closes without switching");
                // Quick tap: bar-stats says Mod / Alt is up (`info mods`) -> go at once; held or unknown -> stay open
                FiliSwitcher.step("next", false);
                FiliShell.info("mods", { held: true });
                FiliShell.info("mods", { held: null });
                ok(FiliSwitcher.open, "fili-switcher: stays open while the keys are held or unknown");
                FiliTheme.ran = [];
                FiliShell.info("mods", { held: false });
                ok(!FiliSwitcher.open && FiliTheme.ran[0] === "niri msg action focus-window --id 2", "fili-switcher: keys up (quick tap) -> goes to the previous window", JSON.stringify(FiliTheme.ran));
                FiliSwitcher.step("next", false);
                FiliShell.popupOpened("panel");
                ok(!FiliSwitcher.open, "fili-switcher: closed when another panel opens");
                Niri.setWindows(saved);
                Niri.setFocused(savedFocus);
            },
            // Disposition: opens on the current layout with the history, completes names, → / ↓ separate, Tab walks the
            // matches, and fili-arrange receives windows by id and applications by name
            () => {
                const state = { current: "Facteur | Google Chrome", undo: true,
                    windows: [{ id: 4, name: "Google Chrome", app_id: "google-chrome", title: "Berceuse", icon: "", here: true, minimized: false },
                        { id: 5, name: "Facteur", app_id: "fili-mail", title: "Inbox", icon: "", here: true, minimized: false },
                        { id: 6, name: "Google Chrome", app_id: "google-chrome", title: "Docs", icon: "", here: false, minimized: true }],
                    apps: [{ name: "Google Chrome", icon: "", uses: 9 }, { name: "Aiguillage", icon: "", uses: 3 }, { name: "Facteur", icon: "", uses: 2 }],
                    history: ["Facteur | Google Chrome", "Aiguillage / Facteur"] };
                const arrange = FiliTheme.bin + "/fili-arrange -- ";
                FiliArrange.toggle();
                FiliArrange.load(state);
                ok(FiliArrange.open && FiliArrange.untouched && FiliArrange.text === "Facteur | Google Chrome" && !FiliArrange.listing && FiliArrange.matches === null
                    && FiliArrange.cursor === FiliArrange.text.length
                    && JSON.stringify(FiliArrange.history) === '["Aiguillage / Facteur"]', "disposition: opens on the windows on screen, cursor at the end");
                FiliArrange.separate("/");
                ok(FiliArrange.text === "Facteur | Google Chrome / " && !FiliArrange.untouched, "disposition: ↓ starts below the windows on screen", FiliArrange.text);
                FiliArrange.setText("");
                FiliTheme.ran = [];
                FiliArrange.move(1);
                FiliArrange.apply();
                ok(!FiliArrange.open && FiliTheme.ran[0] === arrange + "'Aiguillage / Facteur'", "disposition: empty line, ↓ Enter applies a recent layout", JSON.stringify(FiliTheme.ran));

                FiliArrange.toggle();
                FiliArrange.load(state);
                FiliArrange.setText("ch");
                ok(!FiliArrange.listing && FiliArrange.ghost === "  Google Chrome  ·  Berceuse", "disposition: grey name and title of the best match", FiliArrange.ghost);
                FiliArrange.separate("|");
                FiliArrange.setText(FiliArrange.text + "ai");
                ok(FiliArrange.ghost === "guillage", "disposition: grey rest of a name the text starts", FiliArrange.ghost);
                FiliArrange.separate("/");
                FiliArrange.setText(FiliArrange.text + "fct");
                ok(FiliArrange.text === "Google Chrome | Aiguillage / fct" && FiliArrange.parsed.columns.length === 2
                    && FiliArrange.resolved.map(r => r.kind).join() === "window,app,window", "disposition: → completes and starts a column, ↓ a row", FiliArrange.text);
                ok(FiliArrange.submitText() === "Google Chrome#4 | Aiguillage / Facteur#5", "disposition: windows sent by id, applications by name", FiliArrange.submitText());

                FiliArrange.setText("ch | ch");
                ok(FiliArrange.resolved.map(r => r.id).join() === "4,6", "disposition: each window once, the most recent first");
                FiliArrange.cycle(1);
                ok(FiliArrange.resolved[1].kind === "app", "disposition: Tab offers to open a new window", JSON.stringify(FiliArrange.resolved[1]));
                FiliArrange.cycle(1);
                ok(FiliArrange.resolved[1].id === 6, "disposition: Tab wraps around");
                FiliArrange.cycle(1);
                FiliArrange.separate("|");
                ok(FiliArrange.text === "ch | Google Chrome | " && FiliArrange.resolved[1].kind === "app", "disposition: the Tab choice survives the completion", JSON.stringify(FiliArrange.resolved));
                FiliArrange.setText("ch");
                ok(FiliArrange.matches && FiliArrange.matches.list.map(c => c.id ?? c.kind).join() === "4,6,app" && FiliArrange.matches.at === 0,
                    "disposition: every window of the name is listed, then a new one", JSON.stringify(FiliArrange.matches));
                FiliArrange.choose(1);
                ok(FiliArrange.resolved[0].id === 6 && FiliArrange.matches.at === 1, "disposition: a click in the list chooses the window");
                FiliArrange.setText("aig");
                ok(FiliArrange.matches === null, "disposition: no list when there is no choice");
                FiliArrange.setText('Google Chrome:"docs"');
                ok(FiliArrange.resolved[0].id === 6, "disposition: a quoted title picks the window");

                FiliArrange.setText("ch | ch");
                FiliArrange.cycle(1);
                const before = FiliArrange.resolved.map(r => r.id ?? r.kind);
                FiliArrange.moveToken(1, { col: 0, row: 0, newCol: true });
                ok(FiliArrange.text === "Google Chrome | Google Chrome" && FiliArrange.resolved.map(r => r.id ?? r.kind).join() === [before[1], before[0]].join(),
                    "disposition: a tile dragged to a new column rewrites the line, each keeps its window", FiliArrange.text + " " + JSON.stringify(FiliArrange.resolved));
                FiliArrange.setText("ch | aig / fa");
                FiliArrange.moveToken(2, { col: 0, row: 1, newCol: false });
                ok(FiliArrange.text === "Google Chrome / Facteur | Aiguillage", "disposition: a tile dropped under another stacks with it", FiliArrange.text);
                FiliArrange.moveToken(0, { col: 2, row: 0, newCol: true });
                ok(FiliArrange.text === "Facteur | Aiguillage | Google Chrome", "disposition: a tile dropped right of the last column", FiliArrange.text);
                const d1 = FiliArrange.dropAt(10, 100, 620, 200, 10), d2 = FiliArrange.dropAt(195, 100, 620, 200, 10), d3 = FiliArrange.dropAt(100, 150, 620, 200, 10);
                ok(d1.newCol && d1.col === 0 && d2.newCol && d2.col === 1 && !d3.newCol && d3.col === 0 && d3.row === 1,
                    "disposition: column edges make a column, the middle stacks", JSON.stringify([d1, d2, d3]));
                FiliArrange.focusToken(1);
                ok(FiliArrange.active === 1, "disposition: a click on a tile edits that name");

                FiliArrange.setText("ch");
                FiliTheme.ran = [];
                FiliArrange.enter();
                ok(FiliArrange.open && FiliArrange.text === "Google Chrome" && FiliArrange.matches === null && FiliTheme.ran.length === 0,
                    "disposition: the first Enter takes the name and closes its list", FiliArrange.text);
                FiliArrange.enter();
                ok(!FiliArrange.open && FiliTheme.ran[0] === arrange + "'Google Chrome#4'", "disposition: the second Enter applies", JSON.stringify(FiliTheme.ran));
                FiliArrange.toggle();
                FiliArrange.load(state);
                FiliArrange.setText("zzz / fa");
                FiliTheme.ran = [];
                FiliArrange.apply();
                ok(FiliArrange.open && FiliTheme.ran.length === 0 && FiliArrange.error.indexOf("zzz") >= 0, "disposition: an unknown name is refused, with a message", FiliArrange.error);
                FiliArrange.setText("fa");
                ok(FiliArrange.error === "", "disposition: typing clears the message");
                FiliArrange.undo();
                ok(!FiliArrange.open && FiliTheme.ran[0] === FiliTheme.bin + "/fili-arrange --undo", "disposition: Ctrl+Z puts back the last layout", JSON.stringify(FiliTheme.ran));

                FiliArrange.toggle();
                FiliArrange.load(state);
                FiliTheme.ran = [];
                FiliArrange.apply();
                ok(!FiliArrange.open && FiliTheme.ran.length === 0, "disposition: Enter on the untouched layout changes nothing");
                FiliArrange.toggle();
                FiliShell.popupOpened("panel");
                ok(!FiliArrange.open, "disposition: closed when another panel opens");
            },
            // Disposition (A4, A5): views after `:`, tabs with +, widths with Alt+arrows or NN%, saved layouts (@name, Ctrl+S)
            () => {
                const views = [{ name: "inbox", label: "Inbox" }, { name: "new", label: "New Message" }];
                const state = { current: "Facteur | Google Chrome", undo: false,
                    windows: [{ id: 4, name: "Google Chrome", app_id: "google-chrome", title: "Berceuse", icon: "", here: true, minimized: false, views: [] },
                        { id: 5, name: "Facteur", app_id: "fili-mail", title: "Inbox", icon: "", here: true, minimized: false, views: views }],
                    apps: [{ name: "Google Chrome", icon: "", uses: 9, views: [] }, { name: "Facteur", icon: "", uses: 2, views: views }],
                    history: ["Facteur / Google Chrome"], saved: [{ name: "Mail", layout: "Facteur | Google Chrome 60%" }] };
                const arrange = FiliTheme.bin + "/fili-arrange -- ";
                FiliArrange.toggle();
                FiliArrange.load(state);
                FiliArrange.setText("fa:");
                ok(FiliArrange.ghost === "inbox  ·  Inbox" && FiliArrange.matches && FiliArrange.matches.views
                    && FiliArrange.matches.list.map(v => v.name).join() === "inbox,new", "disposition: after `:` the views are listed, the first one in grey", FiliArrange.ghost);
                FiliArrange.cycle(1);
                ok(FiliArrange.text === "fa:new" && FiliArrange.matches.at === 1, "disposition: Tab walks the views", FiliArrange.text);
                FiliArrange.cycle(1);
                ok(FiliArrange.text === "fa:inbox", "disposition: Tab wraps around the views", FiliArrange.text);
                FiliArrange.setText("fa:ne");
                ok(FiliArrange.ghost === "w  ·  New Message", "disposition: grey rest of a view the text starts", FiliArrange.ghost);
                FiliArrange.complete();
                ok(FiliArrange.text === "Facteur:new" && FiliArrange.submitText() === "Facteur:new#5", "disposition: a view completed and sent", FiliArrange.submitText());
                FiliArrange.setText("fa:zzz");
                FiliTheme.ran = [];
                FiliArrange.apply();
                ok(FiliArrange.open && FiliTheme.ran.length === 0 && FiliArrange.error.indexOf("zzz") >= 0, "disposition: a view the application lacks is refused", FiliArrange.error);

                FiliArrange.setText("fa");
                FiliArrange.separate("+");
                FiliArrange.setText(FiliArrange.text + "ch");
                ok(FiliArrange.text === "Facteur + ch" && FiliArrange.parsed.columns.length === 1 && FiliArrange.parsed.tabbed[0]
                    && FiliArrange.submitText() === "Facteur#5 + Google Chrome#4", "disposition: + puts the next window in a tab", FiliArrange.submitText());

                FiliArrange.setText("fa | ch");
                FiliArrange.widen(1);
                ok(FiliArrange.text === "Facteur | Google Chrome 60%" && FiliArrange.widths.join() === "40,60" && FiliArrange.active === 1,
                    "disposition: Alt+→ widens the column under the cursor", FiliArrange.text + " " + FiliArrange.widths.join());
                FiliArrange.widen(-1);
                FiliArrange.widen(-1);
                ok(FiliArrange.submitText() === "Facteur#5 | Google Chrome#4 40%", "disposition: Alt+← narrows it, the width is sent", FiliArrange.submitText());
                FiliArrange.setText("fa | ch 60%");
                ok(FiliArrange.ghost === "", "disposition: no grey name after a width", FiliArrange.ghost);
                FiliArrange.separate("/");
                ok(FiliArrange.text === "fa | Google Chrome 60% / ", "disposition: a name completed keeps its width", FiliArrange.text);
                FiliArrange.setText("fa 30% + ch | ch");
                ok(FiliArrange.widths.join() === "30,70" && FiliArrange.parsed.tabbed.join() === "true,false", "disposition: a typed width, the others share the rest", FiliArrange.widths.join());
                FiliArrange.moveToken(2, { col: 0, row: 2, newCol: false });
                ok(FiliArrange.text === "Facteur 30% + Google Chrome + Google Chrome", "disposition: a moved tile keeps the width and tabs of the columns", FiliArrange.text);
                const e = FiliArrange.edges(600, 0);
                ok(Math.round(e[0].w) === 180, "disposition: the sketch draws the widths", JSON.stringify(e));

                FiliArrange.setText("");
                ok(FiliArrange.listing && FiliArrange.rows.map(r => r.name + "=" + r.layout).join() === "Mail=Facteur | Google Chrome 60%,=Facteur / Google Chrome",
                    "disposition: the empty line lists the saved layouts, then the recent ones", JSON.stringify(FiliArrange.rows));
                FiliArrange.move(1);
                FiliTheme.ran = [];
                FiliArrange.apply();
                ok(!FiliArrange.open && FiliTheme.ran[0] === arrange + "'Facteur | Google Chrome 60%'", "disposition: ↓ Enter applies a saved layout", JSON.stringify(FiliTheme.ran));
                FiliArrange.toggle();
                FiliArrange.load(state);
                FiliArrange.setText("@ma");
                ok(FiliArrange.savedRef && FiliArrange.ghost === "il  ·  Facteur | Google Chrome 60%" && FiliArrange.parsed.columns.length === 2 && FiliArrange.active === -1,
                    "disposition: @name shows the saved layout", FiliArrange.ghost);
                FiliTheme.ran = [];
                FiliArrange.enter();
                FiliArrange.enter();
                ok(!FiliArrange.open && FiliTheme.ran[0] === arrange + "'Facteur | Google Chrome 60%'", "disposition: Enter applies @name", JSON.stringify(FiliTheme.ran));
                FiliArrange.toggle();
                FiliArrange.load(state);
                FiliArrange.setText("@zzz");
                FiliTheme.ran = [];
                FiliArrange.apply();
                ok(FiliArrange.open && FiliTheme.ran.length === 0 && FiliArrange.error.indexOf("zzz") >= 0, "disposition: an unknown @name is refused", FiliArrange.error);
                FiliArrange.setText("fa:new | ch 60%");
                FiliArrange.startNaming();
                ok(FiliArrange.naming, "disposition: Ctrl+S asks a name");
                ok(!FiliArrange.saveAs("a|b") && FiliArrange.naming && FiliArrange.error !== "", "disposition: a name with a separator is refused", FiliArrange.error);
                FiliTheme.ran = [];
                ok(FiliArrange.saveAs("Work") && !FiliArrange.naming && FiliTheme.ran[0] === FiliTheme.bin + "/fili-arrange --save 'Work' -- 'Facteur:new | Google Chrome 60%'"
                    && FiliArrange.saved.map(s => s.name).join() === "Mail,Work" && FiliArrange.notice.indexOf("@Work") >= 0,
                    "disposition: the line is saved under the name, applications by name", JSON.stringify(FiliTheme.ran));
                FiliArrange.close();
            },
            // fili-audio-switch: answer keeps or switches, the checkbox remembers the choice per device
            () => {
                const fake = { id: -1, name: "bluez_output.AA", description: "Test headset", properties: { "api.bluez5.address": "AA" } };
                FiliAudioSwitch.candidate = fake;
                ok(FiliAudioSwitch.open, "fili-audio-switch: a candidate output opens the modal");
                FiliAudioSwitch.remember = true;
                FiliAudioSwitch.answer(false);
                ok(!FiliAudioSwitch.open && FiliAudioSwitch.choices["AA"] === "keep", "fili-audio-switch: Keep + checkbox remembers 'keep'", JSON.stringify(FiliAudioSwitch.choices));
                FiliAudioSwitch.candidate = fake;
                FiliAudioSwitch.answer(false);
                ok(!FiliAudioSwitch.open && FiliAudioSwitch.choices["AA"] === "keep", "fili-audio-switch: without the checkbox nothing changes");
            },
            // Unplugged jack (pactl ports): not listed by the sound panel, unless in use
            () => {
                const dev = (name, availability) => ({ name: name, active_port: "p", ports: [{ name: "p", availability: availability }] });
                FiliAudioSwitch.readPorts([dev("jack.out", "not available"), { name: "dsp", ports: [] }], [dev("jack.in", "not available"), dev("mic", "availability unknown")]);
                ok(JSON.stringify(FiliAudioSwitch.unplugged) === '["jack.out","jack.in"]', "audio: unplugged outputs and inputs read from the ports", JSON.stringify(FiliAudioSwitch.unplugged));
                FiliPanel.view = "audio";
                const view = FiliPanel.loaded;
                ok(!view.listed({ id: 1, name: "jack.in" }, { id: 2 }) && view.listed({ id: 2, name: "mic" }, { id: 2 }) && view.listed({ id: 1, name: "jack.in" }, { id: 1 }), "fili-panel audio: unplugged device hidden unless in use");
                FiliPanel.close();
                FiliAudioSwitch.unplugged = [];
            },
            // FiliI18n: tests in English (LANG=C.UTF-8, run.sh); French catalog loaded by hand
            () => {
                ok(FiliI18n.lang === "en" && FiliI18n.tr("Workspace %1", 3) === "Workspace 3" && FiliI18n.num(1.5, 1) === "1.5", "FiliI18n: English without a catalogue, %1 replaced", FiliI18n.lang);
                const saved = FiliI18n.catalog;
                FiliI18n.catalog = t.frCatalog;
                ok(FiliI18n.tr("Workspace %1", 3) === "Espace 3" && FiliI18n.num(1.5, 1) === "1,5" && FiliI18n.tr("not in catalog") === "not in catalog", "FiliI18n: fr.json catalogue (translation, decimal separator, English fallback)", FiliI18n.tr("Workspace %1", 3));
                FiliI18n.catalog = saved;
            },
            // fili-lang: live language change (state in $XDG_STATE_HOME, niri locale.kdl in a test folder)
            wait(() => t.shell('XDG_CONFIG_HOME="$XDG_STATE_HOME/cfg" "$0" set fr && cat "$XDG_STATE_HOME/filigrane/locale" "$XDG_STATE_HOME/cfg/niri/locale.kdl"'.replace('"$0"', t.bin + "/fili-lang")), () => t.shellOut !== null),
            () => ok(t.shellOut.code === 0 && t.shellOut.out.indexOf("fr_") >= 0 && t.shellOut.out.indexOf("Generated by fili-lang") >= 0, "fili-lang set fr: choice saved, niri's locale.kdl written", t.shellOut.out),
            wait(() => {}, () => FiliI18n.lang === "fr", 5000),
            () => ok(FiliI18n.lang === "fr" && FiliI18n.tr("Workspace %1", 3) === "Espace 3", "FiliI18n: suit fili-lang en direct (fr)", FiliI18n.lang),
            wait(() => t.shell(t.bin + "/fili-lang list"), () => t.shellOut !== null),
            () => {
                let l = [];
                try {
                    l = JSON.parse(t.shellOut.out);
                } catch (e) {}
                ok(l.some(x => x.code === "en") && l.some(x => x.code === "fr" && x.current && x.name === "Français"), "fili-lang list: en and fr, fr current", t.shellOut.out);
            },
            wait(() => t.shell('XDG_CONFIG_HOME="$XDG_STATE_HOME/cfg" ' + t.bin + "/fili-lang set system"), () => t.shellOut !== null),
            wait(() => {}, () => FiliI18n.lang === "en", 5000),
            () => ok(FiliI18n.lang === "en" && FiliI18n.tr("Workspace %1", 3) === "Workspace 3", "fili-lang set system: back to the system language (en)", FiliI18n.lang),
            wait(() => t.shell(t.bin + "/fili-net list"), () => t.shellOut !== null, 15000),
            () => {
                let n = null;
                try {
                    n = JSON.parse(t.shellOut.out.trim().split("\n")[0]);
                } catch (e) {}
                ok(n && typeof n.device === "string" && Array.isArray(n.networks), "fili-net list: JSON { device, networks }", t.shellOut.out);
            },
            // fili-bar layout (module.toml manifests, ~/.config/filigrane/fili-bar.toml optional)
            wait(() => {}, () => BarLayout.ready, 5000),
            () => {
                const p = FiliTheme.parseToml('[modules]\nleft = ["logo",\n    "workspaces", # comment\n]\nright = ["power", "clock"]\n');
                ok(JSON.stringify(p.modules.left) === '["logo","workspaces"]' && JSON.stringify(p.modules.right) === '["power","clock"]', "FiliTheme.parseToml: array over several lines", JSON.stringify(p));
                ok(BarLayout.ready && BarLayout.left.join() === "logo,workspaces,appmenu" && BarLayout.right.indexOf("clock") > 0, "BarLayout: without a file, default modules (manifests)", BarLayout.left.join());
                BarLayout.parsed = FiliTheme.parseToml('[modules.clock]\nside = "left"\norder = 5\n[modules.power]\nenabled = false\n');
                ok(BarLayout.left.join() === "clock,logo,workspaces,appmenu", "BarLayout: [modules.<name>] changes side and order", BarLayout.left.join());
                ok(BarLayout.right.indexOf("clock") < 0 && BarLayout.right.indexOf("power") < 0, "BarLayout: enabled = false removes the module", BarLayout.right.join());
                BarLayout.parsed = ({});
                BarLayout.parsed = FiliTheme.parseToml('[modules]\nright = ["my-thing", "..."]\n');
                ok(BarLayout.right.join() === "my-thing," + BarLayout.defaultRight.join(), "BarLayout: ... = the default modules", BarLayout.right.join());
                BarLayout.parsed = FiliTheme.parseToml('[modules]\nleft = ["logo", "logo"]\nright = ["power", "clock", "../etc", "Nope", "ghost"]\n');
                ok(BarLayout.left.join() === "logo" && BarLayout.right.join() === "power,clock,ghost", "BarLayout: invalid names and duplicates ignored", BarLayout.right.join());
            },
            wait(() => {}, () => t.find(t.bar.contentItem, "network") === null && t.find(t.bar.contentItem, "clock") !== null, 5000),
            () => {
                ok(t.find(t.bar.contentItem, "appmenu") === null && t.find(t.bar.contentItem, "power") !== null, "fili-bar: only the modules of the file (menu absent)");
                ok(FiliPanel.ring().join() === "power", "fili-bar: the panel of a removed module is unregistered", FiliPanel.ring().join());
                BarLayout.parsed = ({});
            },
            wait(() => {}, () => t.find(t.bar.contentItem, "network") !== null && t.find(t.bar.contentItem, "appmenu") !== null, 5000),
            () => ok(FiliPanel.ring().length === 11 && FiliPanel.ring().indexOf("status") < 0, "fili-bar: default modules back, panels registered again (status panel only while an indicator is active)", FiliPanel.ring().join()),
            () => {
                const r = t.find(t.bar.contentItem, "remote");
                ok(r && r.display === "both" && r.trayMode === "never" && r.inDrawer, "fili-bar: default display/tray (both, never)", r ? r.display + "/" + r.trayMode : "absent");
                BarLayout.parsed = FiliTheme.parseToml('[modules.status]\ndisplay = "icon"\ntray = "always"\n[modules.bogus]\ndisplay = "x"\n');
            },
            wait(() => {}, () => t.find(t.bar.contentItem, "remote")?.display === "icon", 3000),
            () => {
                const r = t.find(t.bar.contentItem, "remote");
                ok(r && r.display === "icon" && r.trayMode === "always" && !r.inDrawer, "fili-bar: display and tray of a module followed by its items (drawer = not in the bar)", r ? r.display + "/" + r.trayMode + "/" + r.inDrawer : "absent");
                // Either in the bar or in the drawer panel: only the modules that take no place in the bar are listed
                const resting = BarLayout.resting().map(x => x.name);
                ok(resting.indexOf("status") >= 0 && resting.indexOf("clock") < 0, "drawer panel: lists the module resting in the drawer, not one shown in the bar", resting.join());
                ok(BarLayout.choice("bogus", "display", ["both", "icon", "value"], "both") === "both", "BarLayout.choice: invalid value = fallback");
                BarLayout.parsed = ({});
            },
            // Squeezed bar: levels go up one step at a time while the right row does not fit, and come back with room to spare
            () => {
                const seen = [];
                ok(BarLayout.nextLevel(0, 800, 700, seen) === 0, "bar squeeze: fits -> level unchanged");
                ok(BarLayout.nextLevel(0, 600, 700, seen) === 1 && BarLayout.nextLevel(3, 600, 700, seen) === 4, "bar squeeze: overflow -> next level");
                ok(BarLayout.nextLevel(4, 100, 700, seen) === 4, "bar squeeze: last level holds");
                ok(BarLayout.nextLevel(2, 650, 560, [700, 640]) === 2 && BarLayout.nextLevel(2, 660, 560, [700, 640]) === 1, "bar squeeze: back down only when the lower level fits with room to spare");
                ok(BarLayout.nextLevel(1, 900, 500, []) === 1, "bar squeeze: unknown lower width = no step down");
                const r = BarLayout.remember([900, 800], 2, 700);
                ok(r.join() === "900,800,700" && BarLayout.remember(r, 0, 950).join() === "950,800,700", "bar squeeze: widths remembered per level", JSON.stringify(r));
                ok(BarLayout.level("media", "compact_at") === 1 && BarLayout.level("clock", "compact_at") === 2 && BarLayout.level("resources", "drawer_at") === 3 && BarLayout.level("logo", "compact_at") === 0, "bar squeeze: levels of the manifests (media 1, clock 2, resources drawer 3)");
                t.bar.level = 1;
            },
            wait(() => {}, () => t.find(t.bar.contentItem, "media")?.display === "icon", 3000),
            () => {
                const clk = t.find(t.bar.contentItem, "clock").parent;
                ok(!clk.compact && t.find(t.bar.contentItem, "cpu").trayMode === "never", "bar squeeze 1: media icon alone, clock and resources untouched");
                t.bar.level = 2;
            },
            wait(() => {}, () => t.find(t.bar.contentItem, "clock")?.parent.compact === true, 3000),
            () => {
                ok(t.find(t.bar.contentItem, "clock").parent.compact, "bar squeeze 2: clock without the date");
                // BarRow outside any window (the bar windows of the bench are hidden, so nothing has a width there): its
                // size follows its visible children only, a positioner otherwise keeps its last size (gap in the bar)
                const row = Qt.createQmlObject('import QtQuick; import qs.bar; BarRow { property bool shown: true; Rectangle { visible: parent.shown; implicitWidth: 100; implicitHeight: 10 } Rectangle { visible: parent.shown; implicitWidth: 50; implicitHeight: 10 } }', t);
                const before = row.width;
                row.shown = false;
                ok(before === 150 && row.width === 0 && row.height === 0, "fili-bar: a module whose parts are all hidden (folded drawer) leaves no gap", before + " -> " + row.width);
                row.shown = true;
                ok(row.width === 150, "fili-bar: the module takes its room back when its parts show again", row.width);
                row.destroy();
                t.bar.level = 3;
            },
            wait(() => {}, () => t.find(t.bar.contentItem, "cpu")?.trayMode === "always", 3000),
            () => {
                ok(t.find(t.bar.contentItem, "cpu").trayMode === "always" && !t.find(t.bar.contentItem, "cpu").inDrawer, "bar squeeze 3: resources go into the drawer (not in the bar)");
                t.bar.level = BarLayout.maxLevel;
            },
            wait(() => {}, () => t.bar.level === BarLayout.maxLevel, 3000),
            () => {
                const p = t.find(t.bar.contentItem, "power");
                ok(p && p.display !== "icon" && BarLayout.level("power", "compact_at") === 0, "bar squeeze max: the battery keeps its percentage", p ? p.display : "absent");
                t.bar.level = 3;
                BarLayout.parsed = FiliTheme.parseToml('[modules.media]\ndisplay = "value"\n[modules.resources]\ntray = "idle"\n[modules.power]\ndisplay = "icon"\n');
            },
            wait(() => {}, () => t.find(t.bar.contentItem, "cpu")?.trayMode === "idle", 3000),
            () => {
                ok(t.find(t.bar.contentItem, "media").display === "value", "bar squeeze: what the user chose (display, tray) wins over the squeeze");
                ok(t.find(t.bar.contentItem, "power").display === "both", "fili-bar: the battery keeps its percentage even with display = \"icon\"", t.find(t.bar.contentItem, "power").display);
                BarLayout.parsed = ({});
                t.bar.level = 0;
            },
            wait(() => {}, () => t.find(t.bar.contentItem, "cpu")?.trayMode === "never" && t.find(t.bar.contentItem, "media")?.display === "both", 3000),
            // Status indicators merged into one icon: one row per active indicator in the panel
            () => {
                const st = t.find(t.bar.contentItem, "status");
                ok(st && !st.visible, "bar status: nothing active, no icon");
                const upd = t.find(t.bar.contentItem, "update"), air = t.find(t.bar.contentItem, "air");
                upd.apply({ text: String.fromCodePoint(0xf019) + " 3", "class": "" });
                air.apply({ text: String.fromCodePoint(0xf072), "class": "" });
            },
            // bar-stats (real binary, isolated fifo) may send its own "air" state over the applied one: apply again while waiting
            wait(() => {}, () => {
                const air = t.find(t.bar.contentItem, "air");
                if (air.text === "")
                    air.apply({ text: String.fromCodePoint(0xf072), "class": "" });
                return BarState.statusRows.length === 2;
            }, 3000),
            () => {
                const st = t.find(t.bar.contentItem, "status");
                ok(FiliPanel.ring().indexOf("status") >= 0, "bar status: panel in the keyboard ring while an indicator is active");
                ok(st.visible && st.text === String.fromCodePoint(0xf072) + " 2" && st.cls === "air", "bar status: two indicators = one icon with the count, airplane mode before updates", [st.visible, JSON.stringify(st.text), FiliTheme.value(st.text), st.cls].join("/"));
                act("status", L);
                ok(FiliPanel.view === "status", "bar status: click -> status panel", FiliPanel.view);
                const rows = t.findAll(FiliPanel.loaded, "status-air").concat(t.findAll(FiliPanel.loaded, "status-update"));
                ok(rows.length === 2, "fili-panel status: a row per active indicator", rows.length);
                FiliTheme.ran = [];
                rows[0].press(L);
                ok(FiliTheme.ran.join("\n").indexOf("bar-toggle air") >= 0 && FiliPanel.view === "", "fili-panel status: click on a row runs its action and closes the panel", JSON.stringify(FiliTheme.ran));
                t.find(t.bar.contentItem, "update").apply({ text: "" });
                t.find(t.bar.contentItem, "air").apply({ text: "" });
            },
            // Edge of the bar: [bar] edge, a column on the left and the right
            () => {
                BarLayout.parsed = FiliTheme.parseToml('[bar]\nedge = "left"\n');
                const a = t.bar.anchors;
                ok(FiliTheme.barEdge === "left" && FiliTheme.barVertical && a.left && a.top && a.bottom && !a.right, "fili-bar: edge = left -> column anchored on the left", FiliTheme.barEdge);
                BarLayout.parsed = FiliTheme.parseToml('[bar]\nedge = "bottom"\n');
                ok(FiliTheme.barEdge === "bottom" && !FiliTheme.barVertical && a.bottom && a.left && a.right && !a.top, "fili-bar: edge = bottom -> row at the bottom", FiliTheme.barEdge);
                BarLayout.parsed = FiliTheme.parseToml('[bar]\nedge = "nope"\n');
                ok(FiliTheme.barEdge === "top" && a.top, "fili-bar: invalid edge -> top", FiliTheme.barEdge);
                // Screens: all by default, a list picks them, a list that matches nothing gives every screen (never no bar)
                const n = Quickshell.screens.length, first = Quickshell.screens[0].name;
                BarLayout.parsed = ({});
                ok(BarLayout.barScreens.length === n && BarLayout.screensChoice === "all", "fili-bar: default screens = all", BarLayout.barScreens.length + "/" + n);
                BarLayout.parsed = FiliTheme.parseToml('[bar]\nscreens = ["' + first + '"]\n');
                ok(BarLayout.barScreens.length === 1 && BarLayout.barScreens[0].name === first, "fili-bar: screens = [name] -> that output only", BarLayout.barScreens.length);
                BarLayout.parsed = FiliTheme.parseToml('[bar]\nscreens = ["no-such-output"]\n');
                ok(BarLayout.barScreens.length === n, "fili-bar: screens without a known output -> all (never without a bar)", BarLayout.barScreens.length);
                BarLayout.parsed = FiliTheme.parseToml('[bar]\nscreens = "all"\n');
                ok(BarLayout.barScreens.length === n, "fili-bar: screens = \"all\"", BarLayout.barScreens.length);
                BarLayout.parsed = ({});
            },
            // Right click on the bar background: position of the bar and shortcut to the settings
            wait(() => FiliPanel.openBarMenu(t.bar, 100, 10), () => FiliPanel.loaded !== null && t.find(FiliPanel.loaded, "bar-edge") !== null, 5000),
            () => {
                ok(FiliPanel.view === "barmenu" && FiliPanel.gearButton.visible && FiliPanel.gearButton.page === "bar" && t.find(FiliPanel.loaded, "bar-screens") !== null, "fili-bar: right click -> position panel, bar outputs + settings");
                FiliPanel.close();
            },
            // Script plugin: a manifest with a cmd, no QML
            () => {
                const m = Object.assign({}, BarLayout.manifests);
                m.hello = { cmd: "printf '{\"text\":\"hi\",\"tooltip\":\"tip\"}\\n'", side: "right", order: "1", title: "Hello", click: "true", signal: "40" };
                BarLayout.manifests = m;
            },
            wait(() => {}, () => t.find(t.bar.contentItem, "hello")?.text === "hi", 5000),
            () => {
                const h = t.find(t.bar.contentItem, "hello");
                ok(h && h.text === "hi" && h.title === "Hello" && h.signal === 40 && h.click.indexOf("true") > 0 && BarLayout.right[0] === "hello", "fili-bar: script plugin (manifest with cmd, no QML)", h ? h.text + "/" + h.title + "/" + h.signal : "absent");
                ok(h && h.cmd.indexOf("FILI_BAR_OPTIONS='") >= 0 && h.cmd.indexOf("/filigrane/bar/hello.toml") > 0, "fili-bar: plugin script, FILI_BAR_OPTIONS = ~/.config/filigrane/bar/<name>.toml", h ? h.cmd : "absent");
                FiliI18n.catalog = { "Open instantly": "Ouvrir" };
                FiliI18n.pluginCatalog = { "Plugin zzz": "Plugin en français", "Open instantly": "autre" };
                ok(FiliI18n.tr("Plugin zzz") === "Plugin en français" && FiliI18n.tr("Nothing here") === "Nothing here" && FiliI18n.tr("Open instantly") === "Ouvrir", "FiliI18n: a plugin's catalogue, the shell's one wins", FiliI18n.tr("Open instantly"));
                FiliI18n.catalog = ({});
                FiliI18n.pluginCatalog = ({});
                const m = Object.assign({}, BarLayout.manifests);
                delete m.hello;
                BarLayout.manifests = m;
            },
            wait(() => {}, () => t.find(t.bar.contentItem, "hello") === null, 5000),
            () => ok(BarLayout.right.indexOf("hello") < 0, "fili-bar: script plugin removed"),
        ];
        tick.start();
    }
}
