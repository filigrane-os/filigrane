// Drawer: the chevron opens a panel listing what is at rest (TrayPanel), so the bar does not move; the indicators in
// use stay in the bar. An element is either in the bar or in the panel.
import QtQuick
import qs
import qs.bar

BarModule {
    id: mod
    panel: "tray"
    panelSource: Qt.resolvedUrl("TrayPanel.qml")
    anchorItem: handle

    BarRow {
        // restic backup: grey when idle, blinking while running, red on failure; click = back up now
        BarScript {
            objectName: "backup"
            title: FiliI18n.tr("Backup")
            value: BarState.backup
            colors: ({ active: FiliTheme.barText, failed: FiliTheme.cendre }); blinkClass: "active"
            click: FiliTheme.bin + "/bar-backup run"
        }
        // Drawer chevron: click = drawer panel
        BarScript { id: handle; objectName: "tray-handle"; value: BarState.trayHandle; hideEmpty: false; colors: ({ "": FiliTheme.barMuted }); hover.onLeftClicked: mod.togglePanel(handle) }
    }
}
