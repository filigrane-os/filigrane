pragma Singleton
// State of the services restarted from a panel (PanelRestart), kept here so that it survives the panel being closed:
// "restarting", "waiting", then "ready", "offline" or "failed" (fili-service-restart --progress). A result that nobody
// can see in a panel is notified.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.bar

Singleton {
    id: restarts

    // service -> state, "" or absent when there is nothing to say
    property var states: ({})

    function state(service) {
        return states[service] ?? "";
    }
    function busy(service) {
        return state(service) === "restarting" || state(service) === "waiting";
    }
    function set(service, value) {
        const next = Object.assign({}, states);
        next[service] = value;
        states = next;
    }
    function text(service, value) {
        switch (value) {
        case "restarting": return FiliI18n.tr("Restarting…");
        case "waiting": return service === "audio" || service === "bluetooth" ? FiliI18n.tr("Starting…") : FiliI18n.tr("Reconnecting…");
        case "ready": return FiliI18n.tr("Ready");
        case "offline": return service === "audio" ? FiliI18n.tr("No output") : service === "bluetooth" ? FiliI18n.tr("Adapter off") : FiliI18n.tr("Not connected");
        case "failed": return FiliI18n.tr("Restart failed");
        }
        return "";
    }
    function start(service) {
        if (busy(service))
            return;
        set(service, "restarting");
        const cmd = FiliTheme.bin + "/fili-service-restart --progress " + service;
        if (FiliTheme.testing)
            FiliTheme.run(cmd);
        else
            runner.createObject(restarts, { service: service, command: ["sh", "-c", cmd] });
    }
    // A state read from the command; name: what the notification calls the service
    function report(service, value, name) {
        if (!text(service, value))
            return;
        set(service, value);
        if (!busy(service) && !FiliPanel.open)
            FiliTheme.run("notify-send -a fili-service " + (value === "ready" ? "" : "-u critical ") + "'" + name + "' '" + text(service, value).replace(/'/g, "’") + "'");
    }
    // "Ready" goes away after a while; a problem stays until the next restart
    function forget(service) {
        if (state(service) === "ready")
            set(service, "");
    }

    Component {
        id: runner
        Process {
            id: proc
            property string service
            running: true
            stdout: SplitParser {
                onRead: line => restarts.report(proc.service, line.trim(), proc.service === "audio" ? FiliI18n.tr("Sound") : proc.service === "network" ? FiliI18n.tr("Network") : proc.service === "wifi" ? "Wi-Fi" : "Bluetooth")
            }
            onExited: {
                // Ended without a final state (script missing or killed)
                if (restarts.busy(proc.service))
                    restarts.set(proc.service, "failed");
                proc.destroy();
            }
        }
    }
}
