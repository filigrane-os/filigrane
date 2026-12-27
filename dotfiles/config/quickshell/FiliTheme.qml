pragma Singleton
// Filigrane (brand.md): night background, mist text, voile accent; no other bright colour, desaturated states.
// Light mode (fili-theme light, chosen in the displays fili-panel): the names keep their role of the dark mode
// (nuit = background, brume = text, voile = accent) and take the light shades: paper background, nuit text, dark
// ardoise accent, darkened states (contrast ≥ 4.8:1 on paper)
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: theme
    // "dark" (default) or "light", read from the fili-theme state and re-read as soon as it changes (the tests set it)
    property string mode: "dark"
    readonly property bool light: mode === "light"
    // Accent colour (name), read from the fili-theme state like the mode
    property string accent: "default"
    readonly property string stateFile: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/filigrane/theme"
    FileView {
        path: theme.testing ? "" : theme.stateFile
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: theme.mode = text().trim() === "light" ? "light" : "dark"
        onLoadFailed: theme.mode = "dark"
    }
    FileView {
        path: theme.testing ? "" : theme.stateFile.replace(/theme$/, "accent")
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: theme.accent = text().trim()
        onLoadFailed: theme.accent = "default"
    }
    // Application icons in the colours of the theme (`fili-theme icons theme`, docs/themes.md): fili-app-icons draws them
    // and lists them here, "icon name<TAB>file" per line; an empty file means the original icons
    property var themedIcons: ({})
    FileView {
        path: theme.testing ? "" : theme.stateFile.replace(/theme$/, "app-icons")
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: theme.themedIcons = theme.parseIcons(text())
        onLoadFailed: theme.themedIcons = ({})
    }
    function parseIcons(text) {
        const out = {};
        for (const line of text.split("\n")) {
            const [name, file] = line.split("\t");
            if (file)
                out[name] = file;
        }
        return out;
    }
    // Picture of an application: `name` is the Icon= of its launcher (a theme icon name or a path); "" when it has none
    function icon(name) {
        if (!name)
            return "";
        if (themedIcons.hasOwnProperty(name))
            return "file://" + themedIcons[name];
        return name.startsWith("/") ? "file://" + name : Quickshell.iconPath(name, true);
    }

    // Optional global settings: ~/.config/filigrane/theme.toml (sections [theme], [theme.dark], [theme.light],
    // [theme.accents]; keys in English, see fili-ui's themes/filigrane.toml). Re-read as soon as they change; the values
    // below are the defaults (a test keeps them identical to themes/filigrane.toml); an invalid value is ignored.
    readonly property string configDir: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/filigrane"
    property var parsed: ({})
    FileView {
        path: theme.testing ? "" : theme.configDir + "/theme.toml"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            theme.parsed = theme.parseToml(text());
            theme.parsedLoaded = true;
        }
        onLoadFailed: theme.parsed = ({})
    }
    // Named theme in use ([theme] base of theme.toml, `fili-theme use`, docs/themes.md): a layer between the user's file
    // and the defaults below. Searched like fili_ui::theme: the user's themes, then the distribution's, as <id>.toml or
    // <id>/theme.toml. A theme changes the look only (lookKeys); a mode it does not draw keeps the defaults.
    readonly property string baseId: {
        const b = parsed.theme?.base;
        return typeof b === "string" && /^[A-Za-z0-9_-]{1,64}$/.test(b) ? b : "filigrane";
    }
    readonly property var baseCandidates: {
        const data = (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share");
        const sys = (Quickshell.env("XDG_DATA_DIRS") || "/usr/local/share:/usr/share").split(":").filter(d => d);
        const out = [];
        for (const d of [configDir + "/themes", data + "/filigrane/themes"].concat(sys.map(s => s + "/filigrane/themes")))
            out.push(d + "/" + baseId + ".toml", d + "/" + baseId + "/theme.toml");
        return out;
    }
    property int baseIndex: 0
    onBaseIdChanged: baseIndex = 0
    // With `folder`, where the file is: both change at once, else the images of a theme are asked in the folder of another
    property var baseParsed: ({})
    // False when [theme] base names a theme that cannot be found (Settings says so; the defaults are used)
    property bool baseFound: true
    FileView {
        path: theme.testing || theme.baseIndex >= theme.baseCandidates.length ? "" : theme.baseCandidates[theme.baseIndex]
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            theme.baseParsed = Object.assign(theme.parseToml(text()), {
                folder: String(path).replace(/[^/]*$/, "")
            });
            theme.baseFound = true;
        }
        // A path set from inside this handler is never loaded (FileView stays silent): step to the next one later
        onLoadFailed: Qt.callLater(theme.nextBase, path)
    }
    function nextBase(failed) {
        if (failed !== baseCandidates[baseIndex])
            return; // the theme changed meanwhile
        if (baseIndex + 1 < baseCandidates.length) {
            baseIndex++;
            return;
        }
        baseParsed = ({});
        baseFound = baseId === "filigrane";
    }
    readonly property string baseName: baseParsed.meta?.name || (baseId === "filigrane" ? "Filigrane" : baseId)
    readonly property var baseModes: {
        const m = baseParsed.meta?.modes;
        return Array.isArray(m) && m.length ? m : ["dark", "light"];
    }
    // Ornaments of the theme in use ([decor], [decor.dark], [decor.light]; same rules as fili_ui::theme): slot -> address of an
    // image of the theme's folder, or a number. Empty for most themes
    readonly property var decorFiles: ["card_top", "card_corner", "bar", "taskbar"]
    readonly property var decor: {
        const mode = light ? "light" : "dark", out = {};
        if (baseModes.indexOf(mode) < 0)
            return out;
        const all = Object.assign({}, baseParsed["decor"], baseParsed["decor." + mode]);
        for (const k of decorFiles)
            if (typeof all[k] === "string" && /^[^/].*\.(svg|png)$/.test(all[k]) && all[k].indexOf("..") < 0)
                out[k] = "file://" + encodeURI((baseParsed.folder || "") + all[k]).replace(/#/g, "%23").replace(/\?/g, "%3F");
        if (/^\d+$/.test(all.card_top_slice) && Number(all.card_top_slice) <= 64)
            out.card_top_slice = Number(all.card_top_slice);
        return out;
    }
    // Keys a named theme may set (fili_ui::theme::is_look): colours, fonts, type sizes, weight, radii, border width
    readonly property var lookKeys: ["background", "background_deep", "surface", "surface_hover", "surface_active", "border", "muted", "text_secondary", "text", "warning", "danger", "success", "accent", "accent_bright", "font", "mono", "size", "size_list", "size_small", "size_label", "size_title", "weight_accent", "radius_mark", "radius_control", "radius_window", "border_width"]
    readonly property var user: {
        const out = {};
        if (baseModes.indexOf(light ? "light" : "dark") >= 0) {
            const b = resolve(baseParsed, light);
            for (const k of lookKeys)
                if (k in b)
                    out[k] = b[k];
        }
        const u = resolve(parsed, light);
        for (const k in u)
            out[k] = u[k];
        return out;
    }
    function stripComment(line) {
        let q = false;
        for (let i = 0; i < line.length; i++) {
            if (line[i] === '"')
                q = !q;
            else if (line[i] === "#" && !q)
                return line.slice(0, i);
        }
        return line;
    }
    function parseToml(text) {
        const out = {};
        let sec = "";
        const lines = text.split("\n");
        for (let n = 0; n < lines.length; n++) {
            const line = stripComment(lines[n]).trim();
            const h = /^\[(.+)\]$/.exec(line);
            if (h) {
                sec = h[1].trim();
                continue;
            }
            const i = line.indexOf("=");
            if (i < 0)
                continue;
            const k = line.slice(0, i).trim();
            let v = line.slice(i + 1).trim();
            // An array can span several lines: gather them up to the closing bracket
            while (v.startsWith("[") && !v.endsWith("]") && n + 1 < lines.length)
                v += " " + stripComment(lines[++n]).trim();
            if (!out[sec])
                out[sec] = {};
            out[sec][k] = v.startsWith("[") && v.endsWith("]") ? v.slice(1, -1).split(",").map(x => x.trim().replace(/^"|"$/g, "").trim()).filter(x => x) : v.replace(/^"|"$/g, "").trim();
        }
        return out;
    }
    // Keys valid for the mode: [theme.<mode>] takes precedence over [theme]
    function resolve(p, isLight) {
        const out = {};
        for (const sec of ["theme", isLight ? "theme.light" : "theme.dark"])
            for (const k in (p[sec] || {}))
                out[k] = p[sec][k];
        return out;
    }
    // Value of the user for the key, else def; the type of def decides what is valid (integer, colour, text)
    // Roles of a theme, whose value may name one of its hues (`danger = "red"`, same rule as fili_ui::theme)
    readonly property var hueNames: ["red", "orange", "yellow", "green", "cyan", "blue", "magenta"]
    readonly property var roleKeys: ["accent", "accent_bright", "secondary", "info", "success", "warning", "danger"]
    function ov(key, def) {
        let v = user[key];
        if (roleKeys.indexOf(key) >= 0 && hueNames.indexOf(v) >= 0)
            v = user[v];
        if (typeof v !== "string")
            return def;
        if (typeof def === "number")
            return /^\d+$/.test(v) ? Number(v) : def;
        if (typeof def === "string" && def.charAt(0) === "#")
            return /^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(v) ? v : def;
        return v ? v : def;
    }
    // Accent shades: those of the theme's [theme.accents] (4 valid colours) complete or replace the defaults, its
    // [meta] accent becomes `default`, then the user's [theme.accents] (same order as fili_ui::theme)
    function tones(base) {
        const out = {};
        for (const k in base)
            out[k] = base[k];
        const add = extra => {
            for (const k in extra || {})
                if (Array.isArray(extra[k]) && extra[k].length === 4 && extra[k].every(c => /^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(c)))
                    out[k] = extra[k];
        };
        add(baseParsed["theme.accents"]);
        if (baseAccent && out[baseAccent])
            out["default"] = out[baseAccent];
        add(parsed["theme.accents"]);
        return out;
    }
    readonly property string baseAccent: typeof baseParsed.meta?.accent === "string" ? baseParsed.meta.accent : ""
    // FileView does not see a file appear in a missing folder
    Component.onCompleted: if (!testing) Quickshell.execDetached(["mkdir", "-p", stateFile.replace(/\/[^/]*$/, "")])

    readonly property color nuit: ov("background", light ? "#f3f1ec" : "#1c222b")
    readonly property color nuitProfond: ov("background_deep", light ? "#f8f7f3" : "#181d25")
    readonly property color nuit2: ov("surface", light ? "#e9e6df" : "#232b36")
    readonly property color nuit3: ov("surface_hover", light ? "#dfdbd2" : "#2d3744")
    readonly property color nuit4: ov("surface_active", light ? "#cdc8bd" : "#3c4858")
    readonly property color ardoise: ov("muted", "#5f7894")
    readonly property color border: ov("border", light ? "#cdc8bd" : "#3c4858")
    readonly property color brume2: ov("text_secondary", light ? "#4f5e70" : "#a9b8c8")
    // Accent colour (fili-theme accent): [dark, vivid dark, light, vivid light]; default = the theme's, else sable in dark, ardoise in light
    readonly property var accentTones: tones({ default: ["#d2bf92", "#e0d1ab", "#4f6884", "#3d5470"], voile: ["#9dbbd6", "#b9d0e4", "#3f5a78", "#2f4a66"], ardoise: ["#7f9ab6", "#9ab2ca", "#4f6884", "#3d5470"], sauge: ["#a3bfa8", "#bcd3c0", "#4a7354", "#385a42"], sable: ["#d2bf92", "#e0d1ab", "#80662b", "#654f1f"], cendre: ["#c98f93", "#d9a8ab", "#9a4f55", "#7d3c42"], brume: ["#dbe7f4", "#f3f1ec", "#4f5e70", "#1c222b"] })
    // Accents offered by the theme in use (`default` apart): its own, or the reference ones when it has none, then the
    // user's (same rule as fili-theme-resolve)
    readonly property var accentNames: {
        const keys = extra => Object.keys(extra || {}).filter(n => n !== "default" && accentTones[n]);
        const own = keys(baseParsed["theme.accents"]);
        const names = own.length ? own : ["voile", "ardoise", "sauge", "sable", "cendre", "brume"];
        return names.concat(keys(parsed["theme.accents"]).filter(n => names.indexOf(n) < 0));
    }
    readonly property bool accentChosen: accentNames.indexOf(accent) >= 0
    readonly property var tone: accentChosen ? accentTones[accent] : accentTones.default
    // Name of the colour actually shown: without a choice (or an unknown name), sable in dark, ardoise in light
    readonly property string accentName: accentChosen ? accent : baseAccent && baseAccent !== "default" && accentTones[baseAccent] ? baseAccent : (light ? "ardoise" : "sable")
    readonly property color voile: ov("accent", light ? tone[2] : tone[0])
    readonly property color voileVif: ov("accent_bright", light ? tone[3] : tone[1])
    readonly property color brume: ov("text", light ? "#1c222b" : "#dbe7f4")
    readonly property color sable: ov("warning", light ? "#80662b" : "#d2bf92")
    readonly property color cendre: ov("danger", light ? "#9a4f55" : "#c98f93")
    readonly property color sauge: ov("success", light ? "#4a7354" : "#a3bfa8")
    // Colour c with opacity a (translucent veils)
    function alpha(c, a) {
        return Qt.rgba(c.r, c.g, c.b, a);
    }

    readonly property string font: ov("font", "Jost")
    // Third-party applications (GTK, Chrome, fontconfig) follow: fili-theme regenerates their settings
    onFontChanged: if (!testing && parsedLoaded) Quickshell.execDetached(["fili-theme", "font"])
    property bool parsedLoaded: false
    // Headers of the fili-* windows ([window] header of theme.toml, `fili-theme header on|off`); false = headless apps
    readonly property bool headers: (parsed.window?.header ?? "true") !== "false"
    // Footer (status bar) of the fili-* windows ([window] footer, `fili-theme footer on|off`); false = shown only when it has something to say
    // Header and footer (and the window's icon in the taskbar) take the accent colour while an application needs the user ([window] attention, `fili-theme attention on|off`)
    readonly property bool attentions: (parsed.window?.attention ?? "true") !== "false"
    readonly property bool footers: (parsed.window?.footer ?? "true") !== "false"
    readonly property string mono: ov("mono", "JetBrains Mono")
    // Type scale (tokens.md): system 14, view (lists) 13, small (secondary, tooltips, subheadings) 12,
    // label 11; title ≥ 18 (the only step where Light is allowed); accent = Jost SemiBold 600
    readonly property int size: ov("size", 14)
    readonly property int sizeList: ov("size_list", 13)
    readonly property int sizeSmall: ov("size_small", 12)
    readonly property int sizeLabel: ov("size_label", 11)
    readonly property int sizeTitle: ov("size_title", 18)
    readonly property int weightAccent: ov("weight_accent", Font.DemiBold)
    // Radii: marks and gauges 2, controls / rows / cards 6, layer windows 10
    readonly property int borderWidth: ov("border_width", 1)
    readonly property int radiusMark: ov("radius_mark", 2)
    readonly property int radiusControl: ov("radius_control", 6)
    readonly property int radiusWindow: ov("radius_window", 10)
    // Spacing: related items 4, between controls 8, between groups 12, tab edge 16, panel margin 20, alert 24
    readonly property int space1: ov("space_1", 4)
    readonly property int space2: ov("space_2", 8)
    readonly property int space3: ov("space_3", 12)
    readonly property int space4: ov("space_4", 16)
    readonly property int space5: ov("space_5", 20)
    readonly property int space6: ov("space_6", 24)
    readonly property int barHeight: ov("bar_height", 24)
    // Edge of the screen the fili-bar sits on: "top" (default) | "bottom" | "left" | "right" (set by BarLayout from
    // [bar] edge of fili-bar.toml). On the left and the right the bar is a narrow column (barWidth): the modules stack.
    property string barEdge: "top"
    readonly property bool barVertical: barEdge === "left" || barEdge === "right"
    readonly property int barWidth: ov("bar_width", 56)
    // Vertical margin of a module in a column (the stacked modules are many: tighter than the side margin of a row)
    readonly property int barPadV: ov("pad_v", 2)
    // Taskbar, Quai (fili-taskbar, FiliTaskbar.qml): a row listing every window by workspace, on the "bottom" or "top" edge ("" =
    // none; set by TaskbarLayout from [taskbar] of fili-bar.toml). Its thickness is part of barMargin.
    property string taskbarEdge: ""
    // Text over a see-through bar: the fili-bar and the Quai are "theme" (the colours of the theme, solid background) or, when
    // their background lets the wallpaper show, "dark" or "light" (the colour of the text that reads on what is behind
    // them: BarLayout and TaskbarLayout decide from wallLuma, set by BarTone). The bar tokens below follow that tone.
    property string barTone: "theme"
    property string taskbarTone: "theme"
    // Luminance (0-100) of the wallpaper under each edge of the screen
    property var wallLuma: ({ top: 0, bottom: 0, left: 0, right: 0 })
    readonly property var toneColors: ({
        text: [brume, "#1c222b", "#dbe7f4"],
        text2: [brume2, "#3f4d5e", "#a9b8c8"],
        muted: [ardoise, "#4b5d73", "#8ea2b8"],
        accent: [voile, tone[2], tone[0]],
        hover: [nuit3, "#261c222b", "#26dbe7f4"],
        warn: [sable, "#6d561f", "#d2bf92"]
    })
    function toned(which, role) {
        const c = toneColors[role];
        return which === "dark" ? c[1] : which === "light" ? c[2] : c[0];
    }
    // Text on a fill of this colour (an element in accent because it asks for the user): dark or white by luminance
    function onFill(c) { return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b > 0.55 ? "#1c222b" : "#ffffff"; }
    readonly property color barText: toned(barTone, "text")
    readonly property color barText2: toned(barTone, "text2")
    readonly property color barMuted: toned(barTone, "muted")
    readonly property color barAccent: toned(barTone, "accent")
    readonly property color barHover: toned(barTone, "hover")
    readonly property color barWarn: toned(barTone, "warn")
    // Size of the Quai ([taskbar] scale, percent, 80-160: set by TaskbarLayout): its thickness, its text and its icons follow
    property real taskbarScale: 1
    function tb(px) { return Math.round(px * taskbarScale); }
    readonly property int taskbarHeight: tb(ov("taskbar_height", 32))
    readonly property int tbSmall: tb(sizeSmall)
    readonly property int tbList: tb(sizeList)
    readonly property int tbLabel: tb(sizeLabel)
    readonly property int tbIcon: tb(16)
    readonly property int taskbarWidth: taskbarHeight
    // Thickness of the Quai: its height on the top or the bottom, its width on the left or the right
    readonly property int taskbarThickness: taskbarEdge === "left" || taskbarEdge === "right" ? taskbarWidth : taskbarHeight
    readonly property int barThickness: barVertical ? barWidth : barHeight
    // Margin to leave on `side` of a full-screen window so that it starts beside the bar (0 on the other sides)
    function barMargin(side) {
        return (barEdge === side ? barThickness : 0) + (taskbarEdge === side ? taskbarThickness : 0);
    }
    // Gap (px) of a popup from the bar, on the side the bar is on only
    function barGap(side, px) {
        return barEdge === side ? px : 0;
    }
    // anchor.margins of a popup opened beside an item of the bar on `edge` (the taskbar passes its own), `px` away from it.
    // Quickshell removes the margins from the anchor rect: only a negative margin on the side the popup opens on moves it
    // away (a positive one on the bar's side changes nothing, the popup then touches the bar)
    function popupGap(side, edge, px) {
        return ({ top: "bottom", bottom: "top", left: "right", right: "left" })[edge] === side ? -px : 0;
    }
    // Gap (px) between a popup of the bar and the bar, the same as the fili-panels (FiliPanel)
    readonly property int popupSpace: 6
    // Edges and gravity of a popup opened beside an item of the bar (or of the taskbar: edge = its edge): away from it
    function popupEdgesFor(edge) {
        return edge === "top" ? Edges.Bottom : edge === "bottom" ? Edges.Top : edge === "left" ? Edges.Right : Edges.Left;
    }
    // Edges and gravity of a popup opened beside a bar item: away from the bar
    readonly property int popupEdges: barEdge === "top" ? Edges.Bottom : barEdge === "bottom" ? Edges.Top : barEdge === "left" ? Edges.Right : Edges.Left
    // fili-bar rhythm, a single one for all the modules (no gap of its own for groups): margin of each module
    // (the gap between two texts is therefore 2 × pad), minimum cell of a lone icon (its stroke is ~10 px: same
    // visible margin), space between the label (CPU, RAM) and its value
    readonly property int pad: ov("pad", 7)
    readonly property int iconCell: ov("icon_cell", 24)
    readonly property int labelGap: ov("label_gap", 5)
    // Text reduced to a single icon (private-use code point of Nerd Font / Fili Icons)
    function isIcon(t) {
        return /^([\uE000-\uF8FF]|[\uDB80-\uDBBF][\uDC00-\uDFFF])$/.test(t);
    }

    // fili-bar rule: icon (or label) in slate before the value in white. "<icon> value" is split here;
    // a state (sable, cendre, voile...) colours the whole module, only the neutral (brume, brume2) greys the icon.
    function glyph(t) {
        const m = /^([\uE000-\uF8FF]|[\uDB80-\uDBBF][\uDC00-\uDFFF]) (.+)$/.exec(t);
        return m ? m[1] : "";
    }
    function value(t) {
        const m = /^([\uE000-\uF8FF]|[\uDB80-\uDBBF][\uDC00-\uDFFF]) (.+)$/.exec(t);
        return m ? m[2] : t;
    }
    function iconColor(c) {
        return Qt.colorEqual(c, brume) || Qt.colorEqual(c, brume2) ? ardoise : c;
    }

    // Icon of an audio output from its PipeWire properties: headset (wired or Bluetooth), Bluetooth speaker,
    // display (HDMI, DisplayPort); "" for loudspeakers (the caller keeps the icon graded by volume)
    function sinkGlyph(p) {
        if (!p)
            return "";
        const s = [p["device.form-factor"], p["device.icon-name"], p["device.icon_name"], p["device.profile.name"],
                   p["node.name"], p["alsa.name"]].join(" ").toLowerCase();
        const head = /head(phone|set)|hands-?free|earbud/.test(s);
        if (p["device.api"] === "bluez5" || s.indexOf("bluez") >= 0 || s.indexOf("bluetooth") >= 0)
            return String.fromCodePoint(/speaker|car|portable/.test(s) && !head ? 0xf09a2 : 0xf0970);
        if (head)
            return String.fromCodePoint(0xf025);
        if (/hdmi|displayport/.test(s))
            return String.fromCodePoint(0xf0379);
        return "";
    }

    // Scripts and binaries of the distribution (~/.local/bin; FILI_BIN for the tests)
    readonly property string bin: Quickshell.env("FILI_BIN") || Quickshell.env("HOME") + "/.local/bin"

    // A program installed by a package (/usr/bin, e.g. fili-appmenu, fili-ai-session): found through PATH, never
    // in ~/.local/bin (FILI_BIN still overrides for the tests)
    function tool(name) {
        const b = Quickshell.env("FILI_BIN");
        return b ? b + "/" + name : name;
    }

    // Test mode (tests/fili-shell/run.sh): windows hidden, commands recorded instead of run
    readonly property bool testing: Quickshell.env("FILI_TEST") === "1"
    property var ran: []

    // Run a detached shell command (actions of the clicks), from $HOME: a deleted current directory would make
    // foot and others fail ("failed to get current working directory"). Command, output and errors in
    // $XDG_RUNTIME_DIR/fili-shell-run.log (tmpfs) to understand a click that runs nothing
    function run(cmd) {
        if (!cmd)
            return;
        if (testing) {
            ran = ran.concat([cmd]);
            return;
        }
        Quickshell.execDetached(["sh", "-c", 'cd "$HOME" 2>/dev/null; l="${XDG_RUNTIME_DIR:-/tmp}/fili-shell-run.log"; echo "$(date +%T) $1" >> "$l"; sh -c "$1" >> "$l" 2>&1 || echo "  -> code $?" >> "$l"', "sh", cmd]);
    }
}
