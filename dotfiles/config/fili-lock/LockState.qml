pragma Singleton
// State of fili-lock shared by the surfaces of every screen: password and PAM, keyboard layouts of niri,
// wallpaper, theme host of the fili-ui kit, translations.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam

Singleton {
    id: root
    signal unlocked()
    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state")
    // Shared by the surfaces of every screen; `failed` empties their fields
    signal failed()
    property string password: ""
    property string error: ""
    property bool checking: false
    property var layouts: []
    property int layout: 0
    property string wallpaper: ""
    // Background of the lock surfaces before the kit's theme is read
    readonly property color background: "#1c222b"

    // Backend of the fili-ui kit (docs/host-contract.md of fili-ui): the lock stays dark (tokens.md), accent of
    // fili-theme, tokens from the kit's own defaults (demo/theme.json of the pinned kit, ~/.local/share/fili-ui)
    readonly property QtObject kitHost: QtObject {
        readonly property bool light: false
        property string accent: "default"
        property int settingsRev: 0
        property bool keyNav: false
        // On the wallpaper (the field has no background) the kit's `muted` (placeholder, eye) is unreadable: the
        // lighter `text_secondary` takes its place
        function themeJson() {
            let t;
            try {
                t = JSON.parse(themeFile.text());
            } catch (e) {
                return "{}";
            }
            if (t.dark)
                t.dark.muted = t.dark.text_secondary;
            return JSON.stringify(t);
        }
        function tr(text) {
            return root.tr(text);
        }
    }
    FileView {
        id: themeFile
        path: Quickshell.env("HOME") + "/.local/share/fili-ui/demo/theme.json"
        blockLoading: true
        printErrors: false
    }

    // Translations: i18n/<lang>.json next to this file, keyed by the English source string
    property var strings: ({})
    // Locale of the session (fr_FR.UTF-8 -> fr_FR), for the date
    readonly property string locale: (Quickshell.env("LC_TIME") || Quickshell.env("LANG") || "C").replace(/\..*$/, "")
    function tr(s) {
        return strings[s] ?? s;
    }
    FileView {
        path: Qt.resolvedUrl("i18n/" + (Quickshell.env("LC_ALL") || Quickshell.env("LC_MESSAGES") || Quickshell.env("LANG") || "en").slice(0, 2) + ".json").toString().replace(/^file:\/\//, "")
        printErrors: false
        onLoaded: root.strings = JSON.parse(text())
    }
    FileView {
        path: root.stateDir + "/wallpaper"
        printErrors: false
        onLoaded: root.wallpaper = text().trim()
    }
    FileView {
        path: root.stateDir + "/filigrane/accent"
        printErrors: false
        onLoaded: root.kitHost.accent = text().trim()
    }

    // Keyboard layouts from niri's event stream (first event = current state, then each switch)
    Process {
        running: true
        command: ["niri", "msg", "--json", "event-stream"]
        stdout: SplitParser {
            onRead: line => {
                let ev;
                try {
                    ev = JSON.parse(line);
                } catch (e) {
                    return;
                }
                if (ev.KeyboardLayoutsChanged) {
                    root.layouts = ev.KeyboardLayoutsChanged.keyboard_layouts.names;
                    root.layout = ev.KeyboardLayoutsChanged.keyboard_layouts.current_idx;
                } else if (ev.KeyboardLayoutSwitched) {
                    root.layout = ev.KeyboardLayoutSwitched.idx;
                }
            }
        }
    }
    function selectLayout(i) {
        Quickshell.execDetached(["niri", "msg", "action", "switch-layout", String(i)]);
    }

    PamContext {
        id: pam
        config: "swaylock"
        onPamMessage: {
            if (responseRequired)
                respond(root.password);
        }
        onCompleted: result => {
            root.checking = false;
            if (result === PamResult.Success) {
                root.unlocked();
            } else {
                root.password = "";
                root.error = root.tr("Wrong password");
                root.failed();
            }
        }
        onError: {
            root.checking = false;
            root.password = "";
            root.error = root.tr("Authentication unavailable");
            root.failed();
        }
    }
    function submit(text) {
        root.password = text;
        if (root.checking || root.password === "")
            return;
        root.error = "";
        root.checking = true;
        if (!pam.start()) {
            root.checking = false;
            root.error = root.tr("Authentication unavailable");
        }
    }

}
