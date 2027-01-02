// Checkbox with its label: the whole row toggles, Space or Enter from the keyboard
import QtQuick
import QtQuick.Layouts
import qs

Item {
    id: check
    property bool checked: false
    property string label
    signal toggled

    implicitWidth: row.implicitWidth
    implicitHeight: 28
    activeFocusOnTab: true
    Keys.onReturnPressed: key()
    Keys.onEnterPressed: key()
    Keys.onSpacePressed: key()
    function key() {
        FiliShell.keyNav = true;
        press();
    }
    function press() {
        toggled();
    }
    FocusRing { gap: 3 }
    RowLayout {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        spacing: FiliTheme.space2
        Rectangle {
            implicitWidth: 16
            implicitHeight: 16
            radius: 4
            color: check.checked ? FiliTheme.voile : "transparent"
            border { color: check.checked ? FiliTheme.voile : FiliTheme.ardoise; width: 1 }
            Text {
                anchors.centerIn: parent
                visible: check.checked
                text: "✓"
                color: FiliTheme.nuit
                font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall; weight: Font.Bold }
            }
        }
        Text {
            text: check.label
            color: FiliTheme.brume
            font { family: FiliTheme.font; pixelSize: FiliTheme.sizeList }
        }
    }
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: check.press()
    }
}
