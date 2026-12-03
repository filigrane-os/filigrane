// Drawer panel: what is not in the bar, never what already shows there. Alert indicators with nothing new, the modules
// resting in the drawer, the backup at rest (click = the panel of the module, else its action), then the system tray
// icons of the applications.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.SystemTray
import qs
import qs.bar
import qs.controls

ColumnLayout {
    id: view
    spacing: FiliTheme.space1

    Text {
        // Nothing to list: say so rather than an empty card
        visible: view.visibleChildren.length === 1
        text: FiliI18n.tr("Nothing at rest")
        color: FiliTheme.ardoise
        font { family: FiliTheme.font; pixelSize: FiliTheme.size }
    }

    Repeater {
        model: Object.keys(BarState.alertItems).filter(k => BarState.alertItems[k].unread === 0).sort()
        PanelButton {
            required property string modelData
            readonly property var item: BarState.alertItems[modelData] ?? null
            objectName: "tray-" + modelData
            glyph: item?.idleGlyph ?? ""
            label: item?.title ?? ""
            detail: FiliI18n.tr("nothing new")
            onClicked: {
                if (modelData in FiliPanel.sources) {
                    FiliPanel.swap(modelData);
                    return;
                }
                const cmd = item.click;
                FiliPanel.close();
                FiliTheme.run(cmd);
            }
        }
    }
    Repeater {
        model: BarLayout.resting().filter(r => !(r.name in BarState.alertItems))
        PanelButton {
            required property var modelData
            objectName: "tray-" + modelData.name
            glyph: modelData.item.drawerGlyph
            label: FiliI18n.tr(modelData.title)
            onClicked: {
                if (modelData.item.panel in FiliPanel.sources) {
                    FiliPanel.swap(modelData.item.panel);
                    return;
                }
                const cmd = modelData.item.click ?? "";
                FiliPanel.close();
                FiliTheme.run(cmd);
            }
        }
    }
    PanelButton {
        objectName: "tray-backup"
        // In the bar while it runs, fails or has just ended
        visible: (BarState.backupRaw.text ?? "") !== "" && (BarState.backup.text ?? "") === ""
        glyph: FiliTheme.isIcon(BarState.backupRaw.text ?? "") ? BarState.backupRaw.text : FiliTheme.glyph(BarState.backupRaw.text ?? "")
        label: FiliI18n.tr("Backup")
        detail: FiliI18n.tr("at rest")
        onClicked: {
            FiliPanel.close();
            FiliTheme.run(FiliTheme.bin + "/bar-backup run");
        }
    }

    PanelSection {
        visible: SystemTray.items.values.length > 0
        text: FiliI18n.tr("APPLICATIONS")
    }
    Repeater {
        model: SystemTray.items
        PanelButton {
            id: row
            required property var modelData
            icon: modelData.icon
            label: modelData.tooltipTitle || modelData.title || modelData.id
            onClicked: button => {
                if (button === Qt.RightButton || modelData.onlyMenu) {
                    if (modelData.hasMenu)
                        menu.open();
                } else {
                    modelData.activate();
                    FiliPanel.close();
                }
            }
            QsMenuAnchor {
                id: menu
                menu: row.modelData.menu
                anchor.item: row
                anchor.edges: FiliTheme.popupEdges
                anchor.gravity: FiliTheme.popupEdges
            }
        }
    }
}
