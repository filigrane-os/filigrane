// Base of every fili-bar module (BarItem and BarScript build on it): the bar window the module sits in, and the
// optional fili-panel it opens. A module is a folder under bar/modules/<name>/ with <Name>Module.qml (its root is a
// BarModule, BarItem or BarScript) and, when it has one, its panel next to it. BarLayout loads a module by its file: Quickshell
// only sees the sibling files of a folder that a static import reaches, so a module folder with helper files next to its
// module (AppMenu, FiliCalendar, Equalizer...) is imported in BarLayout.qml. Other modules, including the personal ones
// of a user layer, rely on `qs`, `qs.bar` and `qs.controls` only.
import QtQuick
import qs

Item {
    id: mod
    // fili-bar window of the screen this module lives in (set by FiliBar; null for the items nested in a module)
    property var bar: null
    // Name of the module's panel (FiliPanel), "" for none; it opens under anchorItem
    property string panel: ""
    // QML file of the panel view (next to the module); loaded by FiliPanel when the panel opens
    property url panelSource
    property Item anchorItem: mod
    // Icon of the module in the drawer panel, noted by its BarScript items even while they are hidden
    property string drawerGlyph: ""
    // The panel is only reachable from the keyboard (fili-panel ring) while the anchor item is shown
    property bool panelNeedsVisible: false
    // How the module shows, from its manifest / fili-bar.toml (BarSlot sets them on the module of a row; the items nested
    // in a module follow the nearest module above them). display: "both" | "icon" | "value" (the icon alone, the value
    // alone; a module without icon always shows its value). trayMode: "never" (always in the bar) | "idle" (in the drawer
    // at rest, in the bar while it has something to say) | "always" (only in the drawer panel)
    property string display: inherited("display", "both")
    property string trayMode: inherited("trayMode", "never")
    // Squeezed bar (compact_at of the manifest, set by BarSlot): the module shows its compact form. BarItem and BarScript
    // already follow it through display (icon alone); a module with its own layout reads it (the clock drops the date).
    property bool compact: false
    function inherited(key, def) {
        for (let p = parent; p; p = p.parent)
            if (p[key] !== undefined)
                return p[key];
        return def;
    }
    implicitWidth: FiliTheme.barVertical ? FiliTheme.barWidth : childrenRect.width
    implicitHeight: FiliTheme.barVertical ? childrenRect.height : FiliTheme.barHeight

    // Open or close the panel, under item (default: anchorItem)
    function togglePanel(item) {
        FiliPanel.toggle(item ?? anchorItem, panel, bar);
    }
    // Right click: the commands of the module as a small panel (FiliPanel.openContext); the first one opens the
    // application of the module when it has one ({ app: true })
    function contextMenu(items, item) {
        FiliPanel.openContext(item ?? anchorItem, items, bar);
    }
    Component.onCompleted: if (panel)
        FiliPanel.register(panel, anchorItem, bar, panelSource)
    Component.onDestruction: if (panel)
        FiliPanel.unregister(panel, bar)
}
