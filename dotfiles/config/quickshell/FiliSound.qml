pragma Singleton
// fili-sound: sounds of the fili-shell (notification: brand/sound/notification.wav; charger: freedesktop theme; pw-play): new notification (FiliNotification) and
// charger plugged in (kernel events on power_supply, read by bar-stats: nothing polls).
// Each one is turned on and off in the fili-notification-center and in Settings > Notifications; setting kept in
// ~/.local/state/fili-sound/ (one file per sound, "off" = muted; absent = on).
// Per application (Settings > Notifications): shown or not, and its sound, in ~/.config/filigrane/notifications.toml:
//   [sound]            default = "notification"
//   [apps."Name"]      enabled = false, sound = "bell" | "none" | a file of ~/.config/filigrane/sounds
// Listed there: the senders declared in notify-senders.toml that are installed, and every application that has sent
// a notification (remembered in ~/.local/state/filigrane/notifications/apps).
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: snd
    property bool notify: true
    property bool plug: true
    // Charger plugged in (read from /sys/class/power_supply/*/online)
    property bool ac: false
    readonly property string dir: Quickshell.env("HOME") + "/.local/state/fili-sound"
    readonly property string brandDir: Quickshell.env("HOME") + "/.local/share/filigrane/sound"
    readonly property string themeDir: "/usr/share/sounds/freedesktop/stereo/"

    readonly property string config: Quickshell.env("HOME") + "/.config/filigrane/notifications.toml"
    readonly property string userDir: Quickshell.env("HOME") + "/.config/filigrane/sounds"
    readonly property string seenFile: Quickshell.env("HOME") + "/.local/state/filigrane/notifications/apps"
    property string defaultSound: "notification"
    // name -> { enabled, sound } ("" = the default sound)
    property var apps: ({})
    // Applications that have sent a notification, sorted
    property var seen: []
    // Declared senders (notify-senders.toml): name -> { label, command, group, always }
    property var senders: ({})
    // Those whose program is installed
    property var installed: []
    // The sounds to choose from: [{ value, label }], listed when the settings page opens
    property var sounds: []

    // A name as written in the file and in the list
    function appKey(app) {
        return String(app || "").replace(/["\\\n\r]/g, "").trim();
    }
    function declare(text) {
        const p = FiliTheme.parseToml(text), out = {};
        for (const sec in p)
            out[sec.replace(/^"|"$/g, "")] = p[sec];
        senders = out;
        refresh();
    }
    function title(app) {
        const label = senders[app]?.label;
        return label ? FiliI18n.tr(label) : app;
    }
    // Lines of the settings page: group "apps" or "system", sorted by the name shown
    function listOf(group) {
        const declared = Object.keys(senders).filter(a => !senders[a].command || installed.indexOf(a) >= 0);
        return Array.from(new Set(declared.concat(seen)))
            .filter(a => (senders[a]?.group === "system" ? "system" : "apps") === group)
            .sort((a, b) => title(a).localeCompare(title(b)));
    }
    function locked(app) {
        return senders[appKey(app)]?.always === "true";
    }
    function enabledFor(app) {
        return locked(app) || apps[appKey(app)]?.enabled !== false;
    }
    // The sound chosen for the application, "" when it has none of its own
    function chosenFor(app) {
        return apps[appKey(app)]?.sound || "";
    }
    function soundOf(app) {
        return chosenFor(app) || (silentApps.indexOf(app) >= 0 ? "none" : defaultSound);
    }
    function saw(app) {
        const k = appKey(app);
        if (!k || seen.indexOf(k) >= 0)
            return;
        seen = seen.concat([k]).sort((a, b) => a.localeCompare(b));
        if (!FiliTheme.testing)
            Quickshell.execDetached(["sh", "-c", 'mkdir -p "${1%/*}" && f=$1 && shift && printf "%s\\n" "$@" > "$f"', "sh", seenFile].concat(seen));
    }
    function setApp(app, key, value) {
        const all = Object.assign({}, apps), k = appKey(app);
        all[k] = Object.assign({ enabled: true, sound: "" }, all[k]);
        all[k][key] = value;
        apps = all;
        save();
    }
    function setDefault(name) {
        defaultSound = name;
        save();
    }
    function toml() {
        let out = "# Written by Settings > Notifications\n[sound]\ndefault = \"" + defaultSound + "\"\n";
        for (const k of Object.keys(apps).sort()) {
            const a = apps[k];
            if (a.enabled !== false && !a.sound)
                continue;
            out += "\n[apps.\"" + k + "\"]\n";
            if (a.enabled === false)
                out += "enabled = false\n";
            if (a.sound)
                out += "sound = \"" + a.sound + "\"\n";
        }
        return out;
    }
    function read(text) {
        const p = FiliTheme.parseToml(text), all = {};
        for (const sec in p) {
            const m = /^apps\."(.*)"$/.exec(sec);
            if (m)
                all[m[1]] = { enabled: p[sec].enabled !== "false", sound: p[sec].sound || "" };
        }
        apps = all;
        defaultSound = p.sound?.default || "notification";
    }
    function save() {
        if (!FiliTheme.testing)
            Quickshell.execDetached(["sh", "-c", 'mkdir -p "${1%/*}" && printf "%s" "$2" > "$1"', "sh", config, toml()]);
    }
    // "double-knock" -> "Double knock"; a file of the user keeps its name without the extension
    function label(id) {
        if (id === "notification")
            return "Filigrane";
        const own = id.lastIndexOf(".");
        if (own > 0)
            return id.slice(0, own);
        return FiliI18n.tr(id.charAt(0).toUpperCase() + id.slice(1).replace(/-/g, " "));
    }
    // Files of `ls`: distribution ids without extension, then the files of the user
    // Calls waiting for the sounds to be listed (fili-shell notification settings): the folders are listed again first
    property var waiting: []
    function whenListed(fn) {
        if (FiliTheme.testing)
            return fn();
        waiting = waiting.concat([fn]);
        refresh();
    }
    function listed(text) {
        const done = waiting;
        waiting = [];
        Qt.callLater(() => done.forEach(fn => fn()));
        const parts = text.split("@\n");
        const dist = parts[0].split("\n").filter(f => f.endsWith(".wav")).map(f => f.slice(0, -4));
        const own = (parts[1] || "").split("\n").filter(f => /\.(wav|ogg|oga|flac|mp3|opus)$/i.test(f));
        sounds = ["notification"].concat(dist, own).map(id => ({ value: id, label: label(id) }));
    }
    function refresh() {
        if (FiliTheme.testing)
            return;
        lister.running = true;
        finder.command = ["sh", "-c", 'while [ $# -gt 1 ]; do command -v "$2" >/dev/null && echo "$1"; shift 2; done', "sh"]
            .concat(Object.keys(senders).filter(a => senders[a].command).reduce((args, a) => args.concat([a, senders[a].command]), []));
        finder.running = true;
    }

    // A file of the user, an alert or a brand sound (brand/sound, linked into ~/.local/share/filigrane/sound) or,
    // failing that, one of the freedesktop theme. Bounded: a stuck audio device must not pile up players.
    function play(name) {
        if (FiliTheme.testing)
            FiliTheme.ran = FiliTheme.ran.concat(["sound " + name]);
        else
            Quickshell.execDetached(["sh", "-c", 'for f in "$4/$2" "$1/alerts/$2.wav" "$1/$2.wav" "$3$2.oga"; do [ -f "$f" ] && exec timeout 15 pw-play "$f"; done', "sh", brandDir, name, themeDir, userDir]);
    }
    // Applications silent unless a sound is chosen for them (niri: "Screenshot captured", of no interest)
    readonly property var silentApps: ["niri"]
    // A new notification: one sound, not one per notification of a burst
    function notified(app) {
        const sound = soundOf(app);
        if (!notify || quiet.running || sound === "none")
            return;
        play(sound);
        quiet.start();
    }
    function set(which, on) {
        if (which === "notify")
            notify = on;
        else
            plug = on;
        if (!FiliTheme.testing)
            Quickshell.execDetached(["sh", "-c", 'mkdir -p "$1" && echo "$3" > "$1/$2"', "sh", dir, which, on ? "on" : "off"]);
    }
    // New state of the charger: sound only when plugged in
    function acEvent(online) {
        const plugged = online && !ac;
        ac = online;
        if (plugged && plug)
            play("power-plug");
    }

    Timer {
        id: quiet
        interval: 1000
    }

    Process {
        id: finder
        stdout: StdioCollector {
            onStreamFinished: snd.installed = text.split("\n").filter(a => a)
        }
    }
    FileView {
        path: Qt.resolvedUrl("notify-senders.toml").toString().replace("file://", "")
        printErrors: false
        onLoaded: snd.declare(text())
    }
    Process {
        id: lister
        command: ["sh", "-c", 'ls -1 "$1/alerts" 2>/dev/null; echo @; ls -1 "$2" 2>/dev/null', "sh", snd.brandDir, snd.userDir]
        stdout: StdioCollector {
            onStreamFinished: snd.listed(text)
        }
    }
    FileView {
        path: FiliTheme.testing ? "" : snd.config
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: snd.read(text())
    }
    FileView {
        path: FiliTheme.testing ? "" : snd.seenFile
        printErrors: false
        onLoaded: snd.seen = text().split("\n").filter(a => a)
    }

    // Settings read at start, without a process (missing file: on)
    FileView {
        path: FiliTheme.testing ? "" : snd.dir + "/notify"
        printErrors: false
        onLoaded: snd.notify = text().trim() !== "off"
    }
    FileView {
        path: FiliTheme.testing ? "" : snd.dir + "/plug"
        printErrors: false
        onLoaded: snd.plug = text().trim() !== "off"
    }
    // State of the charger (`ac 0|1` of bar-stats, see FiliShell): at start (silent), then at every change
    property bool acKnown: false
    Connections {
        target: FiliShell
        enabled: !FiliTheme.testing
        function onCommand(target, action, args) {
            if (target !== "ac")
                return;
            if (snd.acKnown)
                snd.acEvent(action === "1");
            else
                snd.ac = action === "1";
            snd.acKnown = true;
        }
    }
}
