pragma Singleton
// fili-shell: command channel of the shell. One line per command in the named pipe $XDG_RUNTIME_DIR/fili-shell,
// written by the client ~/.local/bin/fili-shell or by the scripts:
// bar refresh N...                      refreshes the fili-bar modules subscribed to N
// bar check REPLY                      state of every module of every bar, as JSON (BarLayout.report, fili-bar check)
// notification dnd on|off|toggle | dismiss-all | act | dismiss SUMMARY | center | history REPLY
// launcher open OPTIONS.json REPLY | launcher close REPLY      (fili-launcher)
// panel NAME | close                   opens/closes a fili-panel
// appmenu toggle | close               menu of the active application from the keyboard (AppMenu, Mod+F10)
// ai [ACTION]                           forwarded by fili-shell to the assistant (fili-ai act ACTION); the shell no longer handles it
// hotkeys toggle | about toggle         shortcuts window (FiliHotkeys), "About" (FiliAbout)
// welcome | tips                       tour of the desktop, tips (FiliGuide)
// settings                              the lock screen setup window (FiliSettings: draw the sign, add a finger)
// taskbar hint | taskbar DIGIT              hint mode of the taskbar (TaskbarHint): a digit (Mod+Shift+0..9) starts or continues the number of the window to go to
// switcher next|prev [app]               window switcher (FiliSwitcher, Mod+Tab / Alt+Tab, Mod+grave: current application)
// arrange toggle                        Disposition: lay out the workspace from one typed line (FiliArrange, Mod+G)
// osd volume|brightness|keyboard up|down [fine]   changes the level and shows it (FiliOsd); osd volume mute
// lang reload                           re-reads the language chosen with fili-lang (FiliI18n)
// clock sync                            the time zone changed (fili-region): the clock of the bar takes it (ClockModule)
// clock calendar                        opens or closes the calendar of the clock (ClockModule)
// reload
// Read by bar-stats (apps/bar-stats, the only resident process of the shell), which copies these lines and mixes in its own:
// stat NAME JSON                        fili-bar module (cpu, mem, temp, disk, net, remote, air, vpn, backup, display), see BarScript
// ac 0|1                                charger (FiliSound)
// info TOPIC JSON                       card requested by request("info TOPIC") on its standard input (FiliInfo)
// Without bar-stats (apps/ not compiled): a `cat` opened read-write. The replies go to the REPLY pipe.
// The reader is watched: restarted one second after it exits, and also when bar-stats stops talking (it sends the CPU every 10 s;
// a silent reader also drops every command above). bar check REPLY answers the state of the bar (BarLayout.report, fili-bar check).
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: shell
    readonly property string fifo: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/fili-shell"

    // A single fili-bar panel open at a time (fili-panel, fili-calendar, fili-notification-center): the one that
    // opens announces it ("panel", "calendar", "center"), the others close
    signal popupOpened(string who)
    // Screen whose taskbar has a menu open ("" = none) and whether a menu or panel of any taskbar is open: every taskbar then
    // shows the name of its screen (far right), to tell which screen an action is for
    property string identifyBy: ""
    // (set by FiliTaskbar for a menu, by FiliPanel for the menu of the taskbar background)
    readonly property bool identify: identifyBy !== ""
    // A fili-panel is open (set by FiliPanel): the fili-tooltip is not shown
    property bool panelOpen: false
    // Instant of the last closing of a fili-panel (ms): the fili-tooltip waits a little after it, otherwise it pops up
    // at once under the mouse and looks like a bug
    property double panelClosedAt: 0
    // The fili-notification-center is open (set by FiliNotification)
    property bool centerOpen: false
    // A bar panel is open (fili-panel or notification center): neither card nor double click
    readonly property bool anyOpen: panelOpen || centerOpen
    // Panels driven from the keyboard (Mod+A, arrows...): outline of the chosen item (FocusRing); forgotten on closing
    property bool keyNav: false
    // Option (Alt) held in an open panel: menus show their alternate item (Reboot -> Reboot to Firmware), like the
    // Option key of Mac OS X
    property bool optionHeld: false
    onAnyOpenChanged: {
        if (!anyOpen) {
            panelClosedAt = Date.now();
            keyNav = false;
            optionHeld = false;
        }
    }

    // bar refresh N
    signal refresh(int n)
    // notification ..., menu ..., reload: target, action and arguments
    signal command(string target, string action, var args)
    // stat NAME JSON: new state of a module; last state kept for the bars created later (screen plugged in)
    signal stat(string name, var data)
    readonly property var stats: ({})
    // Feed of bar-stats: instant (ms) of its last stat line, 0 before the first one (none with the `cat` fallback, which
    // never sends any: the watchdog then stays quiet); restarts of the reader since the start (tests, fili-bar check)
    property double lastStat: 0
    property int restarts: 0
    // Silence after which bar-stats counts as lost (ms): three periods of the CPU stat
    readonly property int staleAfter: 30000
    function feedAge(now) {
        return lastStat > 0 ? (now ?? Date.now()) - lastStat : -1;
    }
    // info TOPIC JSON: reply to request("info TOPIC")
    signal info(string topic, var data)

    // Request to bar-stats (standard input), without starting a process; ignored without bar-stats
    function request(line) {
        if (reader.running)
            reader.write(line + "\n");
    }

    // Write a reply to the pipe of the request
    function reply(path, text) {
        Quickshell.execDetached(["sh", "-c", 'printf "%s" "$1" > "$2"', "sh", text, path]);
    }

    Process {
        id: reader
        running: true
        // Pipe recreated at every start, reader killed with Quickshell (otherwise an old reader would steal the commands)
        command: ["sh", "-c", 'f="$1"; rm -f "$f"; mkfifo -m 600 "$f" || exit 1; for d in "$2" /usr/bin; do [ -x "$d/bar-stats" ] && exec "$d/bar-stats" "$f"; done; exec setpriv --pdeathsig TERM cat 0<>"$f"',
            "sh", shell.fifo, FiliTheme.bin]
        // Translation catalog of bar-stats: the one of the fili-shell (FiliI18n)
        environment: ({ FILI_I18N: Quickshell.shellDir + "/i18n" })
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                if (line.startsWith("stat ") || line.startsWith("info ")) {
                    const j = line.indexOf(" ");
                    const i = line.indexOf(" ", j + 1);
                    try {
                        const data = JSON.parse(line.slice(i + 1));
                        if (line.startsWith("stat ")) {
                            shell.lastStat = Date.now();
                            shell.stats[line.slice(j + 1, i)] = data;
                            shell.stat(line.slice(j + 1, i), data);
                        } else {
                            shell.info(line.slice(j + 1, i), data);
                        }
                    } catch (e) {}
                    return;
                }
                const parts = line.trim().split(" ");
                const target = parts.shift();
                const action = parts.shift() ?? "";
                if (target === "bar" && action === "refresh")
                    for (const n of parts)
                        shell.refresh(parseInt(n));
                else if (target)
                    shell.command(target, action, parts);
            }
        }
        onExited: again.start()
    }
    Timer {
        id: again
        interval: 1000
        onTriggered: {
            shell.restarts++;
            reader.running = true;
        }
    }
    // Restart the reader (stopped first; the start does not rely on onExited, which a reader lost without a signal never sends)
    function restart(why) {
        console.warn("fili-shell: reader restarted: " + why);
        lastStat = 0;
        reader.running = false;
        again.restart();
    }
    // Watchdog: a reader that stopped without restarting, or a bar-stats that went silent
    function watch(now) {
        if (!reader.running && !again.running)
            restart("not running");
        else if (feedAge(now) > staleAfter)
            restart("bar-stats silent for " + Math.round(feedAge(now) / 1000) + " s");
    }
    Timer {
        interval: 10000
        running: true
        repeat: true
        onTriggered: shell.watch()
    }
    // Language or region change (fili-lang, fili-region): bar-stats restarted (it reads both at start: texts, units and
    // decimal separator), script modules re-read
    Connections {
        target: FiliI18n
        function onLangChanged() {
            shell.relang();
        }
        function onRegionChanged() {
            shell.relang();
        }
    }
    function relang() {
        restart("language or region changed");
        for (let n = 1; n <= 30; n++)
            shell.refresh(n);
    }
}
