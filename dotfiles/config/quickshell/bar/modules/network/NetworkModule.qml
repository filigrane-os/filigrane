// Wi-Fi: click = network panel (SSID, connection, IP, ping), right click = network menu; hover = throughput per
// application (bar-stats `info traffic`, averaged over 5 s, refreshed every 5 s while the mouse stays:
// a shorter window made the figures jump)
import QtQuick
import qs
import qs.bar

BarScript {
    objectName: "network"
    panel: "network"
    panelSource: Qt.resolvedUrl("NetworkPanel.qml")
    stat: "net"; hideEmpty: false
    colors: ({ disconnected: FiliTheme.cendre })
    hover.onLeftClicked: togglePanel()
    rclick: "setsid -f " + FiliTheme.bin + "/menu network"
    tipInfo: "traffic"
    tipEvery: 5000
}
