// What the theme in use puts on a card of the shell ([decor] card_top along its top edge, card_corner on its left corner).
// First child of the card; `hanging` false when the window ends at the card (a tooltip): nothing is drawn outside it.
import QtQuick

Item {
    id: d
    property bool hanging: true
    anchors.fill: parent
    z: 5
    FiliOrnament {
        slot: "card_top"
        tiled: true
        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: FiliTheme.radiusWindow / 2; rightMargin: FiliTheme.radiusWindow / 2; topMargin: d.hanging ? -6 : -4 }
    }
    FiliOrnament {
        slot: "card_corner"
        visible: present && d.hanging
        anchors { left: parent.left; top: parent.top; leftMargin: -18; topMargin: -28 }
    }
}
