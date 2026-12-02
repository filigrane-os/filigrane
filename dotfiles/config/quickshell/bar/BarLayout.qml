pragma Singleton
// Which modules the fili-bar shows, and in which order. Every module folder has a manifest, module.toml (title,
// description, side = "left"|"right", order = position in the row, smaller = more to the left, default 50): the default
// rows are the manifests sorted by order. ~/.config/filigrane/fili-bar.toml is optional and re-read as soon as it changes:
//   [modules]
//   left  = ["logo", "workspaces", "appmenu"]
//   right = ["status", "tray", "media", "resources", "agent", "audio", "keyboard", "display", "bluetooth", "network",
//            "notifications", "clock", "power"]
//   [bar]
//   edge = "top"           # "top" (default) | "bottom" | "left" | "right" (a narrow column: the modules stack)
//   screens = "all"        # "all" (default) or a list of output names, e.g. ["eDP-1", "DP-6"]
// (dotfiles/config/filigrane/fili-bar.toml lists every option with its comment)
//   [modules.clock]        # per-module override of the manifest
//   side = "left"
//   order = 5
//   enabled = false
//   display = "icon"       # "both" (default) | "icon" | "value"
//   tray = "idle"          # drawer: "never" (default) | "idle" (in the drawer at rest) | "always" (only in the drawer panel)
//   show = "always"        # "active" (default: hidden while it has nothing to show) | "always"
// A manifest can also give compact_at = N (squeeze level at which the module shows its compact form: icon alone, clock
// without the date) and drawer_at = N (level at which it moves into the drawer). The bar raises its squeeze level one
// step at a time while the modules of the right row no longer fit next to the left row (see nextLevel).
// A name is a folder of bar/modules/ (<name>/<Name>Module.qml, hyphens make camel case: "my-thing" -> MyThingModule),
// from the distribution or from a user layer. An explicit left / right list gives the exact order of the row; "..."
// stands for the default modules of the row (the ones not listed yet), so a user layer can add its own without restating
// the rest: right = ["mail", "..."]. A module with a manifest joins the default row by itself. Invalid names (anything but
// lowercase letters, digits and hyphens), duplicates and disabled modules are ignored; a module that does not exist
// leaves a loading error in the log and no gap in the bar. A manifest with a `cmd` makes a script plugin (ScriptModule).
// The manifests are read once at start (reload() reads them again).
import QtQuick
import Quickshell
import Quickshell.Io
import qs
// Module folders with helper files next to their module: imported so that Quickshell scans them (see BarModule)
import qs.bar.modules.alert
import qs.bar.modules.appmenu
import qs.bar.modules.audio
import qs.bar.modules.clock

Singleton {
    id: layout
    // Manifests by module name: { side, order, title, description }; ready once they are read (the bar waits for it)
    property var manifests: ({})
    property bool ready: false
    readonly property var defaultLeft: row("left")
    readonly property var defaultRight: row("right")
    property var parsed: ({})
    readonly property var left: pick("left", defaultLeft)
    readonly property var right: pick("right", defaultRight)
    // Edge of the screen: [bar] edge = "top" (default) | "bottom" | "left" | "right"
    readonly property string edge: ["top", "bottom", "left", "right"].indexOf(parsed.bar?.edge) >= 0 ? parsed.bar.edge : "top"
    Binding { target: FiliTheme; property: "barEdge"; value: layout.edge }
    // Background of the bar: [bar] background = "solid" (default) | "translucent" | "transparent" (the taskbar has the same choice)
    readonly property var backgrounds: ({ solid: 1, translucent: 0.7, transparent: 0 })
    readonly property string background: layout.backgrounds[parsed.bar?.background] !== undefined ? parsed.bar.background : "solid"
    readonly property real alpha: layout.backgrounds[layout.background]
    // Colour of the text on a bar of this background and edge: "theme" while it is solid, else "dark" or "light" by the
    // luminance of what shows through (the wallpaper under the edge mixed with the background of the bar)
    function toneFor(edge, alpha) {
        if (alpha >= 1)
            return "theme";
        const behind = (FiliTheme.wallLuma[edge] ?? 0) / 100;
        const mixed = alpha * (FiliTheme.light ? 0.95 : 0.13) + (1 - alpha) * behind;
        return mixed > 0.55 ? "dark" : "light";
    }
    Binding { target: FiliTheme; property: "barTone"; value: layout.toneFor(layout.edge, layout.alpha) }
    // Screens that get a bar: [bar] screens = "all" (default) or a list of output names. A list that matches no connected
    // screen gives a bar on every screen, so the bar never disappears (a screen unplugged, a name mistyped).
    readonly property var wantedScreens: {
        const v = parsed.bar?.screens;
        const list = Array.isArray(v) ? v : (v ? [v] : []);
        return list.indexOf("all") >= 0 ? [] : list;
    }
    readonly property var barScreens: {
        const all = Quickshell.screens;
        const some = all.filter(s => wantedScreens.indexOf(s.name) >= 0);
        return some.length > 0 ? some : all;
    }
    // What the choice shows as selected: "all", or the name when a single screen is asked for
    // (no name matches a connected screen: the bar is on all of them, so "all" is what shows)
    readonly property bool wantedConnected: wantedScreens.some(n => Quickshell.screens.some(sc => sc.name === n))
    readonly property string screensChoice: wantedScreens.length === 0 || !wantedConnected ? "all" : wantedScreens.length === 1 && barScreens.length === 1 ? barScreens[0].name : ""

    Component.onCompleted: reload()
    function reload() {
        scan.running = true;
    }
    Process {
        id: scan
        command: ["sh", "-c", 'for f in "$1"/modules/*/module.toml; do [ -f "$f" ] || continue; printf "@@%s\\n" "$(basename "$(dirname "$f")")"; cat "$f"; echo; done', "sh", Qt.resolvedUrl(".").toString().replace(/^file:\/\//, "").replace(/\/$/, "")]
        stdout: StdioCollector {
            onStreamFinished: layout.load(text)
        }
    }
    // Manifests from the text of scan: "@@name" lines followed by the content of each module.toml
    function load(text) {
        const out = {};
        for (const part of text.split("@@").slice(1)) {
            const nl = part.indexOf("\n");
            const name = part.slice(0, nl).trim();
            if (/^[a-z][a-z0-9-]*$/.test(name))
                out[name] = parseToml(part.slice(nl + 1));
        }
        manifests = out;
        ready = true;
    }
    function parseToml(text) {
        return FiliTheme.parseToml(text)[""] ?? ({});
    }
    // Value of a key for a module: [modules.<name>] of fili-bar.toml, then its manifest, then the fallback
    function setting(name, key, fallback) {
        return parsed["modules." + name]?.[key] ?? manifests[name]?.[key] ?? fallback;
    }
    // A setting restricted to a list of values (anything else gives the fallback)
    function choice(name, key, values, fallback) {
        const v = setting(name, key, fallback);
        return values.indexOf(v) >= 0 ? v : fallback;
    }
    // Squeeze levels: 0 = everything shown; the bar goes up while the right row does not fit (FiliBar), down again when
    // it fits with room to spare. Minimum width kept for the application menu (the left row never gives up its last titles).
    readonly property int maxLevel: 4
    readonly property real menuMin: 200
    // Width the application menu is given before the right row squeezes (all its titles when they fit in it)
    readonly property real menuWant: 480
    // Level at which a module compacts (compactAt) or goes into the drawer (drawerAt): manifest or fili-bar.toml, 0 = never
    function level(name, key) {
        const v = parseInt(String(setting(name, key, "0")));
        return isNaN(v) || v < 0 ? 0 : v;
    }
    // Next level of a bar: `right` = width of its right row at the current level, `avail` = width the row may use,
    // `seen[l]` = width of the right row last measured at level l (to know what a lower level needs before going back)
    // (max: the highest level, the taskbar has fewer)
    // Width of the right row measured at a level, remembered
    function remember(seen, level, right) {
        const s = (seen ?? []).slice();
        s[level] = right;
        return s;
    }
    function nextLevel(level, avail, right, seen, max) {
        if (right > avail && level < (max ?? maxLevel))
            return level + 1;
        if (level > 0 && seen[level - 1] !== undefined && seen[level - 1] + 16 <= avail)
            return level - 1;
        return level;
    }
    function enabled(name) {
        return setting(name, "enabled", "true") !== "false";
    }
    // Default modules of a row: the enabled manifests of that side, by order then name
    function row(side) {
        const order = n => { const v = parseInt(setting(n, "order", "50")); return isNaN(v) ? 50 : v; };
        return Object.keys(manifests)
            .filter(n => enabled(n) && setting(n, "side", "right") === side)
            .sort((x, y) => order(x) - order(y) || (x < y ? -1 : 1));
    }

    FileView {
        path: FiliTheme.testing ? "" : (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/filigrane/fili-bar.toml"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: layout.parsed = FiliTheme.parseToml(text())
        onLoadFailed: layout.parsed = ({})
    }

    function pick(side, def) {
        const v = parsed.modules?.[side];
        if (!Array.isArray(v))
            return def;
        const out = [];
        for (const n of v)
            for (const m of n === "..." ? def : [n])
                if (/^[a-z][a-z0-9-]*$/.test(m) && out.indexOf(m) < 0 && enabled(m))
                    out.push(m);
        return out;
    }
    // A module whose manifest has a cmd is a script plugin (no QML): it runs ScriptModule
    function isScript(name) {
        return manifests[name]?.cmd !== undefined;
    }
    // Folder of a module
    function dir(name) {
        return Qt.resolvedUrl("modules/" + name).toString().replace(/^file:\/\//, "");
    }
    // Options of the user for a module: ~/.config/filigrane/bar/<name>.toml (optional; a QML module reads it with a
    // FileView and FiliTheme.parseToml, a script plugin gets the path in FILI_BAR_OPTIONS)
    function options(name) {
        return (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/filigrane/bar/" + name + ".toml";
    }
    // QML file of a module
    function source(name) {
        if (isScript(name))
            return Qt.resolvedUrl("ScriptModule.qml");
        const type = name.split("-").map(s => s.charAt(0).toUpperCase() + s.slice(1)).join("");
        return Qt.resolvedUrl("modules/" + name + "/" + type + "Module.qml");
    }
    // Live modules, for `fili-bar check` and the tests: every BarSlot of every bar registers here (a plain list, not
    // bound to anything)
    property var slots: []
    function attach(slot) {
        slots.push(slot);
    }
    function detach(slot) {
        const i = slots.indexOf(slot);
        if (i >= 0)
            slots.splice(i, 1);
    }
    // Modules resting in the drawer (tray "idle" or "always") that take no place in the bar, one per name: what the
    // drawer panel lists, so that an element is either in the bar or in the panel
    function resting() {
        const out = {};
        for (const s of slots) {
            const m = s.item;
            if (m && m.trayMode !== "never" && m.implicitWidth <= 0)
                out[s.modelData] = m;
        }
        return Object.keys(out).sort().map(n => ({ name: n, title: setting(n, "title", n), item: out[n] }));
    }
    // What is wrong with one module of a bar ("" = nothing): not loaded, no data from bar-stats, empty while it must
    // show, or a text with no room
    function problem(slot) {
        const m = slot.item;
        if (!m)
            return slot.status === Loader.Loading ? "" : "not loaded (QML error, see the log of the shell)";
        if (m.stat && FiliShell.stats[m.stat] === undefined)
            return "no data from bar-stats (stat " + m.stat + ")";
        if (m.hideEmpty === false && m.text === "" && (m.stat || m.cmd))
            return "empty";
        if (m.visible && typeof m.text === "string" && m.text !== "" && m.implicitWidth <= 0)
            return "no width";
        return "";
    }
    // fili-shell bar check REPLY (fili-bar check)
    Connections {
        target: FiliShell
        function onCommand(target, action, args) {
            if (target === "bar" && action === "check")
                FiliShell.reply(args[0], JSON.stringify(layout.report()));
        }
    }
    // State of every bar: its modules (row, shown, width, text, problem) and the feed of bar-stats
    function report() {
        const now = Date.now();
        const mods = slots.map(s => {
            const m = s.item;
            return {
                screen: s.bar?.screen?.name ?? "",
                name: s.modelData,
                side: left.indexOf(s.modelData) >= 0 ? "left" : "right",
                loaded: !!m,
                shown: !!m && m.visible && m.implicitWidth > 0,
                width: m ? Math.round(m.implicitWidth) : 0,
                text: m && typeof m.text === "string" ? m.text : "",
                tray: m ? m.trayMode : "",
                problem: problem(s)
            };
        });
        return {
            feed: { age: FiliShell.feedAge(now), stale: FiliShell.feedAge(now) > FiliShell.staleAfter, restarts: FiliShell.restarts },
            expected: { left: left, right: right },
            modules: mods
        };
    }
}
