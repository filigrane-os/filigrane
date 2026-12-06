// "TROUBLESHOOTING" block at the bottom of a fili-panel: button to restart the service behind the panel, with the
// service name and a line on what happens (fili-service-restart <service>, which notifies the result).
// service: wifi, bluetooth or audio; label: button text; unit: the service restarted; hint: its effect.
import QtQuick
import QtQuick.Layouts
import qs

ColumnLayout {
    id: blk
    property string service
    property string label
    property string unit
    property string hint
    Layout.fillWidth: true
    spacing: 2

    PanelSection { text: FiliI18n.tr("TROUBLESHOOTING") }
    PanelButton {
        objectName: "restart-service"
        glyph: ""
        label: blk.label
        detail: blk.unit
        onClicked: {
            FiliPanel.close();
            FiliTheme.run("setsid -f " + FiliTheme.bin + "/fili-service-restart " + blk.service);
        }
    }
    Text {
        text: blk.hint
        color: FiliTheme.ardoise
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
        Layout.leftMargin: FiliTheme.space2
        Layout.rightMargin: FiliTheme.space2
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeList }
    }
}
