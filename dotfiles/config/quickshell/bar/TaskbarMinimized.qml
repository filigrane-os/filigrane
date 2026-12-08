pragma Singleton
// Where the minimized windows were (fili-window writes ~/.local/state/filigrane/minimized.json: { "<window id>": { ws, col, row } }),
// so that the taskbar keeps their icon at its place, dimmed, instead of moving it to the end.
import QtQuick
import Quickshell
import Quickshell.Io
import qs

Singleton {
    id: mz
    // { id: { ws: workspace id, col, row: place in its columns (null for a floating window) } }
    property var map: ({})
    // Their workspaces are not removed while they are away (Niri)
    onMapChanged: Niri.minimizedFrom = Object.keys(map).filter(id => Niri.windows[id]).map(id => map[id].ws)
    // The file is replaced by fili-window (a new file, which the watch of the old one does not see) before the window moves:
    // read it again when the windows change, once the burst of events is over
    Connections {
        target: Niri
        function onWindowsChanged() { reread.restart(); }
    }
    Timer { id: reread; interval: 80; onTriggered: store.reload() }
    FileView {
        id: store
        path: FiliTheme.testing ? "" : (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/filigrane/minimized.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                mz.map = JSON.parse(text());
            } catch (e) {
                mz.map = ({});
            }
        }
        onLoadFailed: mz.map = ({})
    }
}
