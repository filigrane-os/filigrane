pragma Singleton
// State of fili-lock shared by the surfaces of every screen: password and PAM, the other ways to unlock (a sign, a
// fingerprint: fili-lock-auth, Settings > Lock Screen), keyboard layouts of niri, wallpaper, theme host of the fili-ui
// kit, translations.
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
                // The password was typed: the sign and the fingerprint are allowed again for 48 hours
                Quickshell.execDetached(root.auth(["password-ok"]));
                root.unlock();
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

    // --- Other ways to unlock (fili-lock-auth): a sign, a fingerprint. The password always works; it is the only way
    // after a restart, after 5 failures and 48 hours after it was last typed (`password`: why, "" = not required).
    // fili-lock-auth: ~/.local/bin (bootstrap) or /usr/bin (package)
    function auth(args) {
        return ["sh", "-c", 'PATH="$HOME/.local/bin:$PATH" exec fili-lock-auth "$@"', "fili-lock-auth"].concat(args);
    }
    property bool signOn: false
    property bool fingerprintOn: false
    property string passwordReason: ""
    // Some other way is set up but the password is required now
    property bool otherWaysOff: false
    // The fingerprint reader is waiting for a finger
    property bool fingerprintWaiting: false
    property bool signChecking: false
    readonly property string hint: signOn && fingerprintOn ? tr("Draw your sign, touch the reader or type your password")
        : signOn ? tr("Draw your sign or type your password")
        : fingerprintOn ? tr("Touch the fingerprint reader or type your password")
        : otherWaysOff ? reasonText(passwordReason) : ""
    function reasonText(reason) {
        return reason === "restart" ? tr("Your password is required after a restart")
            : reason === "failures" ? tr("Your password is required after too many attempts")
            : reason === "time" ? tr("Your password is required every 48 hours")
            : tr("Type your password");
    }

    // Read when the lock starts, and read again whenever it may have changed: after each sign or fingerprint, when a
    // screen is added (a new surface: docked after a resume), after a suspend (the lock often spans one: the state
    // read before the lid closed is stale, and a read cut by the suspend left the sign hidden until the next lock) and
    // every minute (the 48 hours run out while locked). A read that fails is tried again.
    property int authTries: 0
    Process {
        id: authStatus
        running: true
        command: root.auth(["status"])
        onExited: {
            if (root.authAgain) {
                root.authAgain = false;
                Qt.callLater(root.refreshAuth);
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                let st, sign, finger, allowed;
                try {
                    st = JSON.parse(text);
                    allowed = st.password === "";
                    sign = !!(st.sign.enabled && st.sign.set);
                    finger = !!(st.fingerprint.enabled && st.fingerprint.pam);
                } catch (e) {
                    if (root.authTries < 10) {
                        root.authTries++;
                        authRetry.start();
                    }
                    return;
                }
                root.authTries = 0;
                root.passwordReason = st.password;
                root.signOn = sign && allowed;
                root.otherWaysOff = (sign || finger) && !allowed;
                const fp = finger && allowed;
                if (fp !== root.fingerprintOn) {
                    root.fingerprintOn = fp;
                    if (fp)
                        root.startFingerprint();
                    else if (fprint.active)
                        fprint.abort();
                } else if (fp) {
                    root.startFingerprint();
                }
            }
        }
    }
    Timer {
        id: authRetry
        interval: 1000
        onTriggered: root.refreshAuth()
    }
    // A read under way is not cut (a cut read failed and used up the tries): the next one starts after it
    property bool authAgain: false
    function refreshAuth() {
        if (root.done)
            return;
        if (authStatus.running)
            root.authAgain = true;
        else
            authStatus.running = true;
    }
    // Resume from a suspend: the wall clock jumped ahead of this timer (it does not run while suspended)
    property double lastTick: Date.now()
    property int authTicks: 0
    signal resumed()
    Timer {
        interval: 2000
        running: !root.done
        repeat: true
        onTriggered: {
            const now = Date.now();
            const gap = now - root.lastTick;
            root.lastTick = now;
            if (gap > 15000)
                root.resumed();
            if (gap > 15000 || ++root.authTicks >= 30) {
                root.authTicks = 0;
                root.authTries = 0;
                root.refreshAuth();
            }
        }
    }

    // Sign: fili-lock-auth compares it (it keeps only a hash) and counts the failures; the sign goes through the
    // environment, private to the user, not the arguments
    signal signRefused()
    Process {
        id: signCheck
        property string sign: ""
        command: root.auth(["sign", "check"])
        environment: ({ FILI_LOCK_SIGN: signCheck.sign })
        stdout: StdioCollector { id: signOut }
        onExited: code => {
            root.signChecking = false;
            signCheck.sign = "";
            if (code === 0) {
                root.unlock();
                return;
            }
            const out = signOut.text.trim();
            const left = parseInt(out);
            // 3: the password is required now (out: why, or 0 after the last wrong sign), not a wrong sign
            root.error = code === 3 ? (isNaN(left) ? root.reasonText(out) : root.tr("Your password is required after too many attempts"))
                : code === 1 && left > 0 ? (left === 1 ? root.tr("Wrong sign, 1 attempt left") : root.tr("Wrong sign, %1 attempts left").replace("%1", left))
                : root.tr("Wrong sign");
            root.signRefused();
            root.refreshAuth();
        }
    }
    function checkSign(sign) {
        if (root.signChecking || root.checking)
            return;
        root.error = "";
        root.signChecking = true;
        signCheck.sign = sign;
        signCheck.running = true;
    }

    // Fingerprint: PAM with its own service (pam/fili-lock-fingerprint next to this file: pam_fprintd only, one try,
    // 60 s), restarted after a timeout; a finger that does not match counts one failure in fili-lock-auth
    readonly property int fingerprintTimeout: 60
    property double fingerprintSince: 0
    PamContext {
        id: fprint
        config: "fili-lock-fingerprint"
        configDirectory: Qt.resolvedUrl("pam").toString().replace(/^file:\/\//, "")
        onActiveChanged: root.fingerprintWaiting = active
        onCompleted: result => {
            if (result === PamResult.Success) {
                Quickshell.execDetached(root.auth(["fingerprint-ok"]));
                root.unlock();
                return;
            }
            // Before the timeout: a finger that did not match
            if (Date.now() - root.fingerprintSince < (root.fingerprintTimeout - 2) * 1000) {
                root.error = root.tr("Fingerprint not recognised");
                Quickshell.execDetached(root.auth(["failed"]));
            }
            fingerprintRetry.start();
        }
        // No reader, fprintd missing: the fingerprint stays off until the next lock
        onError: root.fingerprintOn = false
    }
    // Restarted once fili-lock-auth has counted the failure (it may require the password now)
    Timer {
        id: fingerprintRetry
        interval: 700
        onTriggered: {
            root.refreshAuth();
            fingerprintAgain.start();
        }
    }
    Timer {
        id: fingerprintAgain
        interval: 300
        onTriggered: root.startFingerprint()
    }
    // The reader went away with the suspend: wait for a finger again
    onResumed: {
        if (fprint.active) {
            fprint.abort();
            fingerprintAgain.start();
        }
    }
    function startFingerprint() {
        if (!root.fingerprintOn || fprint.active || root.done)
            return;
        root.fingerprintSince = Date.now();
        if (!fprint.start())
            root.fingerprintOn = false;
    }

    // Unlocked by any way: the others stop
    property bool done: false
    function unlock() {
        if (root.done)
            return;
        root.done = true;
        if (fprint.active)
            fprint.abort();
        root.unlocked();
    }
}
