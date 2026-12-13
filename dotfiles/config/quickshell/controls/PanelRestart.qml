// "TROUBLESHOOTING" block at the bottom of a fili-panel: button to restart the service behind the panel, with the
// service name and a line on what happens. The panel stays open and the button says where the restart is, in place of
// the service name (ServiceRestart).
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
    readonly property string state: ServiceRestart.state(service)
    Layout.fillWidth: true
    spacing: 2

    PanelSection { text: FiliI18n.tr("TROUBLESHOOTING") }
    PanelButton {
        objectName: "restart-service"
        glyph: ""
        label: blk.label
        detail: blk.state ? ServiceRestart.text(blk.service, blk.state) : blk.unit
        detailColor: blk.state === "failed" || blk.state === "offline" ? FiliTheme.sable : FiliTheme.ardoise
        onClicked: ServiceRestart.start(blk.service)
    }
    Timer {
        interval: 6000
        running: blk.state === "ready"
        onTriggered: ServiceRestart.forget(blk.service)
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
