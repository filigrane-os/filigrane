pragma Singleton
// The one page of settings the shell keeps: drawing the sign of the lock screen and adding a finger (SettingsLock), which
// need the dot grid of fili-lock and the fingerprint reader. Every other setting is in Réglages (fili-settings, a
// dependency of the fili-shell), whose Lock Screen pane opens this window (`fili-shell lock-setup`).
// Opening: `fili-shell lock-setup`. `fili-shell settings [PAGE]` (the gears of the fili-panels, openPane() here, menu >
// System > Settings) opens Réglages on the pane PAGE. Unlike a fili-panel, it is a window: it closes on Esc or with the
// button at the top right, never when it loses focus. The page is loaded when the window opens and freed when it closes.
// Keyboard: Tab / Shift+Tab through the page, Enter acts, Esc closes.
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.bar
import qs.controls

Singleton {
    id: settings
    property bool open: false
    property string page: "lock"
    // Page loaded (tests)
    property alias loaded: loader.item
    // The page (tests: FiliSettings.pages, FiliSettings.current)
    readonly property var pages: [{ id: "lock", label: FiliI18n.tr("Lock Screen"), source: "SettingsLock.qml" }]
    readonly property var current: pages.find(p => p.id === page) ?? pages[0]

    function show(id) {
        FiliShell.popupOpened("settings");
        FiliPanel.close();
        if (id && pages.some(p => p.id === id))
            page = id;
        open = true;
    }
    // The gear of a panel, an item of a context menu: the pane of Réglages (fili-shell settings)
    function openPane(id) {
        FiliPanel.close();
        FiliTheme.run('"' + FiliTheme.bin + '/fili-shell" settings' + (id ? " " + id : ""));
    }
    function toggle(id) {
        if (open)
            close();
        else
            show(id);
    }
    function close() {
        open = false;
    }

    Connections {
        target: FiliShell
        function onPopupOpened(who) {
            if (who !== "settings")
                settings.close();
        }
    }

    PanelWindow {
        id: win
        visible: settings.open && !FiliTheme.testing
        // No anchors: the compositor centres the window
        implicitWidth: card.width
        implicitHeight: card.height
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "fili-settings"
        WlrLayershell.keyboardFocus: settings.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        color: "transparent"

        FocusScope {
            id: scope
            anchors.fill: parent
            focus: true
            Keys.onEscapePressed: settings.close()
            Keys.onTabPressed: FiliPanel.moveFocus(scope, Window.activeFocusItem, true)
            Keys.onBacktabPressed: FiliPanel.moveFocus(scope, Window.activeFocusItem, false)
            Rectangle {
                id: card
                width: 480
                height: Math.min((win.screen?.height ?? 800) - 2 * (FiliTheme.barHeight + 24), 560)
                color: FiliTheme.nuit
                border { color: FiliTheme.border; width: FiliTheme.borderWidth }
                radius: FiliTheme.radiusWindow
                clip: true

                // Page: scrolls when taller than the window
                Flickable {
                    id: flick
                    anchors { fill: parent; margins: FiliTheme.space5; topMargin: 40 }
                    contentWidth: width
                    contentHeight: loader.item ? loader.item.implicitHeight : 0
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true
                    KineticScroll {}
                    Loader {
                        id: loader
                        objectName: "settings-page"
                        width: flick.width
                        source: settings.open ? settings.current.source : ""
                    }
                }
                // Close button (top right); Esc does the same
                Rectangle {
                    id: closeBtn
                    objectName: "settings-close"
                    anchors { top: parent.top; right: parent.right; margins: FiliTheme.space2 }
                    width: 24
                    height: 24
                    radius: 6
                    color: closeHover.containsMouse ? FiliTheme.nuit3 : "transparent"
                    Accessible.role: Accessible.Button
                    Accessible.name: FiliI18n.tr("Close")
                    // A cross drawn with two bars (no glyph: no font dependency)
                    Repeater {
                        model: [45, -45]
                        Rectangle {
                            required property int modelData
                            anchors.centerIn: parent
                            width: 12
                            height: 1.5
                            radius: 1
                            rotation: modelData
                            color: closeHover.containsMouse ? FiliTheme.brume : FiliTheme.ardoise
                        }
                    }
                    MouseArea {
                        id: closeHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: settings.close()
                    }
                }
            }
        }
    }
}
