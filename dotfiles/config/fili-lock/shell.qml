// fili-lock: the lock screen (ext-session-lock), started by ~/.local/bin/lock as its own Quickshell instance
// (quickshell -p ~/.config/fili-lock), apart from the fili-shell so that a reload or a crash of the bar never
// touches the lock. Password through PAM (/etc/pam.d/swaylock), keyboard layouts of niri clickable with the mouse
// (and Mod+Alt+Space). Controls of the fili-ui kit (pinned in libs/fili-ui/upstream, linked into ~/.local/share/fili-ui
// by bootstrap.sh, QML_IMPORT_PATH set by ~/.local/bin/lock). Stays dark (tokens.md); no animation, no effect.
// The process quits once unlocked. ~/.local/bin/lock falls back to swaylock if this one does not lock.
//@ pragma Env QT_QUICK_BACKEND=software
//@ pragma Env QSG_RENDER_LOOP=basic
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Fili.UI
import qs

ShellRoot {
    id: root
    // The kit's theme host, before anything reads FiliTheme (README of fili-ui)
    readonly property bool kitReady: {
        FiliHost.backend = LockState.kitHost;
        return true;
    }
    settings.watchFiles: false

    // Written once the compositor confirms the lock: ~/.local/bin/lock waits for it before returning
    FileView {
        id: ready
        path: Quickshell.env("FILI_LOCK_READY") ?? ""
    }
    Connections {
        target: LockState
        function onUnlocked() {
            lock.locked = false;
            quit.start();
        }
    }
    // Quits once unlocked (a Qt.quit() in onLockedChanged did nothing: the process stayed and ~/.local/bin/lock,
    // seeing it alive, no longer locked)
    Timer {
        id: quit
        interval: 100
        onTriggered: Qt.quit()
    }

    WlSessionLock {
        id: lock
        locked: true
        onSecureChanged: {
            if (secure && ready.path !== "")
                ready.setText("locked\n");
        }

        WlSessionLockSurface {
            color: LockState.background
            LockSurface {
                anchors.fill: parent
            }
        }
    }
}
