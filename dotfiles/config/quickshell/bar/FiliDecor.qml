// Decor of the desktop, one per screen, drawn only when the theme in use has it ([decor] of its file, docs/themes.md): `bar`
// hangs from the fili-bar, `taskbar` stands on the bottom edge (on the taskbar when it is there). Nothing here takes the
// pointer; both take some room, so that windows neither pass under the bulbs nor hide the landscape.
// Still pictures only, drawn once: a theme costs nothing while the desktop is at rest (no Timer, no animation here;
// tests/fili-shell/check-decor-still.sh).
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs

Scope {
    id: decor
    required property var modelData
    readonly property var slots: FiliTheme.decor

    component Layer: PanelWindow {
        screen: decor.modelData
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        color: "transparent"
        mask: Region {}
    }

    // Under a bar on the top edge, in the gap above the windows
    Layer {
        id: hanging
        visible: !!decor.slots.bar && FiliTheme.barEdge === "top" && !FiliTheme.testing
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "fili-decor-bar"
        anchors { top: true; left: true; right: true }
        exclusionMode: ExclusionMode.Normal
        exclusiveZone: Math.max(0, garland.implicitHeight - 14)
        implicitHeight: Math.max(1, garland.implicitHeight)
        FiliOrnament { id: garland; slot: "bar"; tiled: true; width: parent.width }
    }

    // On the bottom edge, behind the windows
    Layer {
        visible: !!decor.slots.taskbar && FiliTheme.barEdge !== "bottom" && !FiliTheme.testing
        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.namespace: "fili-decor-ground"
        anchors { bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Normal
        exclusiveZone: Math.max(0, ground.implicitHeight / 2 - 10)
        implicitHeight: Math.max(1, ground.implicitHeight)
        FiliOrnament { id: ground; slot: "taskbar"; tiled: true; width: parent.width }
    }
}
