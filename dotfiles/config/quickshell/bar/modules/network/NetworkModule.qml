// Wi-Fi: click = network panel (SSID, connection, IP, ping), right click = network menu; hover = throughput per
// application (bar-stats `info traffic`, averaged over 5 s, refreshed every 5 s while the mouse stays:
// a shorter window made the figures jump). A captive portal (captive-portal check) turns the icon to a warning until
// the sign-in; the panel then offers the login page.
import QtQuick
import qs
import qs.bar

BarScript {
    id: net
    objectName: "network"
    panel: "network"
    panelSource: Qt.resolvedUrl("NetworkPanel.qml")
    stat: "net"; hideEmpty: false
    colors: ({ disconnected: FiliTheme.cendre, portal: FiliTheme.barWarn, stuck: FiliTheme.barWarn })
    hover.onLeftClicked: togglePanel()
    rclick: "setsid -f " + FiliTheme.bin + "/menu network"
    // Throughput card on hover, except during a captive portal or a hung driver (their own card)
    tipInfo: portal || cls === "stuck" ? "" : "traffic"
    tipEvery: 5000

    // Last state from bar-stats, kept to redraw when the portal comes or goes
    property var last: ({})
    readonly property bool portal: BarState.portal !== ""
    onPortalChanged: apply(last)
    function apply(j) {
        last = j;
        if (portal) {
            text = "\uf071";
            cls = "portal";
            tip = { title: FiliI18n.tr("Captive portal"), rows: [[FiliI18n.tr("Network"), FiliI18n.tr("asks you to sign in")]], hint: FiliI18n.tr("click: sign in") };
        } else {
            text = j.text ?? "";
            cls = j["class"] ?? "";
            tip = j.tooltip ?? "";
        }
    }
}
