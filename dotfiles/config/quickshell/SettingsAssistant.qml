// Settings page "Assistant" (fili-settings): the default agent (Mod+Shift+Y, fili-ai prompt) and its model, then every agent
// with its state and its own options: they all run side by side (fili-ai AGENT, Mod+Ctrl+Shift+Y), the default one is only
// the one started without a name. `fili-assistant status` gives the state, `fili-assistant set agent|model|agent-model` and
// `fili-assistant set args AGENT OPTIONS` write ~/.config/filigrane/ai.env (read when an agent starts), install and sign in
// open a terminal. The login files of the agents are
// never opened: "signed in" only means that the agent's own login file exists.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.controls

ColumnLayout {
    id: view
    spacing: FiliTheme.space1
    // From `fili-assistant status`
    property var status: ({ agent: "", model: "", agent_model: "", agents: [], models: [] })
    readonly property string cli: FiliTheme.bin + "/fili-assistant"
    readonly property var agent: status.agents.find(a => a.id === status.agent) ?? null
    readonly property string home: Quickshell.env("HOME")
    readonly property var names: ({ claude: "Claude", codex: "Codex", ollama: "Ollama", opencode: "opencode", none: FiliI18n.tr("None") })
    // Models offered for the agent (the aliases the agent understands; Ollama: the models that are pulled)
    readonly property var modelChoices: {
        const first = { label: FiliI18n.tr("Default of the agent"), value: "" };
        if (status.agent === "claude")
            return [first, { label: "Sonnet", value: "sonnet" }, { label: "Opus", value: "opus" }, { label: "Haiku", value: "haiku" }];
        if (status.agent === "ollama")
            return [first].concat(status.models.map(m => ({ label: m, value: m })));
        return [first];
    }
    readonly property var quickChoices: [{ label: FiliI18n.tr("Same as the model"), value: "default" }, { label: "Sonnet", value: "sonnet" }, { label: "Opus", value: "opus" }, { label: "Haiku", value: "haiku" }]

    function set(key, value) {
        const s = Object.assign({}, status);
        if (key === "agent")
            s.agent = value;
        else if (key === "model")
            s.model = value;
        else
            s.agent_model = value;
        status = s;
        FiliTheme.run(cli + " set " + key + " " + (value === "" ? "''" : value));
    }
    // Options of an agent: plain options only (fili-ai reads them as shell words), "" = the defaults of the agent
    function validArgs(v) {
        return /^[A-Za-z0-9 ._:\/=~,@+-]*$/.test(v);
    }
    function setArgs(id, v) {
        if (!validArgs(v))
            return false;
        const s = Object.assign({}, status);
        // codex and ollama share their options
        const shared = id === "ollama" || id === "codex" ? ["codex", "ollama"] : [id];
        s.agents = status.agents.map(a => shared.indexOf(a.id) >= 0 ? Object.assign({}, a, { args: v }) : a);
        status = s;
        FiliTheme.run(cli + " set args " + id + " '" + v + "'");
        return true;
    }
    function stateText(a) {
        if (!a.installed)
            return FiliI18n.tr("Not installed: downloaded when it first starts");
        return FiliI18n.tr("Installed") + " · " + (a.id === "ollama" ? FiliI18n.tr("runs on this computer") : a.signed_in ? FiliI18n.tr("Signed in") : FiliI18n.tr("Not signed in"));
    }
    function reload() {
        if (!FiliTheme.testing)
            read.running = true;
    }

    Process {
        id: read
        running: !FiliTheme.testing
        command: [view.cli, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    view.status = JSON.parse(text);
                } catch (e) {}
            }
        }
    }
    FileView {
        path: view.home + "/.config/filigrane/ai.env"
        watchChanges: true
        printErrors: false
        onFileChanged: view.reload()
    }

    Text {
        text: FiliI18n.tr("Assistant")
        color: FiliTheme.voile
        font { family: FiliTheme.font; pixelSize: FiliTheme.size; weight: FiliTheme.weightAccent }
    }
    Text {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: FiliI18n.tr("The default agent answers Lia and opens with Mod+Shift+Y. Every agent can run beside the others: Mod+Ctrl+Shift+Y opens one. Filigrane works without any.")
        color: FiliTheme.brume2
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
    PanelSection { divided: false; text: FiliI18n.tr("DEFAULT AGENT") }
    PanelChips {
        objectName: "agent"
        model: view.status.agents.map(a => ({ label: view.names[a.id] ?? a.id, value: a.id }))
        current: view.status.agent
        onPicked: v => view.set("agent", v)
    }
    Text {
        objectName: "agent-desc"
        visible: view.agent !== null
        Layout.fillWidth: true
        Layout.topMargin: FiliTheme.space1
        wrapMode: Text.WordWrap
        text: view.agent ? view.agent.desc : ""
        color: FiliTheme.brume
        font { family: FiliTheme.font; pixelSize: FiliTheme.size }
    }
    // State in words (colour is never the only signal)
    Text {
        objectName: "agent-state"
        visible: view.agent !== null && view.agent.id !== "none"
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: view.agent ? (view.agent.installed ? FiliI18n.tr("Installed") : FiliI18n.tr("Not installed")) + " · " + (view.agent.id === "ollama" ? FiliI18n.tr("runs on this computer") : view.agent.signed_in ? FiliI18n.tr("Signed in") : FiliI18n.tr("Not signed in")) : ""
        color: view.agent && (!view.agent.installed || !view.agent.signed_in) ? FiliTheme.sable : FiliTheme.brume2
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: FiliTheme.space1
        spacing: FiliTheme.space2
        visible: view.agent !== null && view.agent.id !== "none"
        PanelButton {
            objectName: "agent-install"
            visible: view.agent !== null && !view.agent.installed
            label: FiliI18n.tr("Install…")
            onClicked: FiliTheme.run(view.cli + " install " + view.status.agent)
        }
        PanelButton {
            objectName: "agent-login"
            visible: view.agent !== null && view.agent.installed && !view.agent.signed_in && view.agent.id !== "ollama"
            label: FiliI18n.tr("Sign in…")
            onClicked: FiliTheme.run(view.cli + " login " + view.status.agent)
        }
        PanelButton {
            objectName: "agent-update"
            visible: view.agent !== null && view.agent.installed
            label: FiliI18n.tr("Update…")
            onClicked: FiliTheme.run(view.cli + " install " + view.status.agent)
        }
    }
    PanelSection { visible: view.status.agent !== "none"; text: FiliI18n.tr("MODEL") }
    RowLayout {
        visible: view.status.agent !== "none"
        Layout.fillWidth: true
        Text {
            Layout.fillWidth: true
            text: FiliI18n.tr("Model")
            color: FiliTheme.brume
            font { family: FiliTheme.font; pixelSize: FiliTheme.size }
        }
        PanelSelect {
            objectName: "model"
            Layout.preferredWidth: 200
            model: view.modelChoices
            current: view.status.model
            onPicked: v => view.set("model", v)
        }
    }
    RowLayout {
        visible: view.status.agent === "claude"
        Layout.fillWidth: true
        Layout.topMargin: FiliTheme.space1
        Text {
            Layout.fillWidth: true
            text: FiliI18n.tr("Quick requests")
            color: FiliTheme.brume
            font { family: FiliTheme.font; pixelSize: FiliTheme.size }
        }
        PanelSelect {
            objectName: "agent-model"
            Layout.preferredWidth: 200
            model: view.quickChoices
            current: view.status.agent_model === "" ? "default" : view.status.agent_model
            onPicked: v => view.set("agent-model", v)
        }
    }
    Text {
        visible: view.status.agent === "claude"
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: FiliI18n.tr("Quick requests are the short questions asked from an application (“Ask Lia…”): a lighter model answers faster.")
        color: FiliTheme.brume2
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
    Text {
        visible: view.status.agent === "ollama" && view.status.models.length === 0
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: FiliI18n.tr("No local model yet: run `ollama pull gpt-oss:20b` in a terminal (about 16 GB of memory).")
        color: FiliTheme.sable
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
    // Every agent, side by side: its state and its own options (replacing its defaults: permissions, sandbox)
    PanelSection { text: FiliI18n.tr("ALL AGENTS") }
    Repeater {
        model: view.status.agents.filter(a => a.id !== "none")
        delegate: ColumnLayout {
            id: row
            required property var modelData
            required property int index
            readonly property bool own: modelData.id !== "ollama"
            Layout.fillWidth: true
            Layout.topMargin: index > 0 ? FiliTheme.space3 : 0
            spacing: FiliTheme.space1
            RowLayout {
                Layout.fillWidth: true
                spacing: FiliTheme.space2
                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: row.modelData.desc + (row.modelData.id === view.status.agent ? " · " + FiliI18n.tr("default") : "")
                    color: FiliTheme.brume
                    font { family: FiliTheme.font; pixelSize: FiliTheme.size; weight: FiliTheme.weightAccent }
                }
                PanelButton {
                    objectName: "row-install-" + row.modelData.id
                    visible: !row.modelData.installed
                    label: FiliI18n.tr("Install…")
                    onClicked: FiliTheme.run(view.cli + " install " + row.modelData.id)
                }
                PanelButton {
                    objectName: "row-login-" + row.modelData.id
                    visible: row.modelData.installed && !row.modelData.signed_in && row.modelData.id !== "ollama"
                    label: FiliI18n.tr("Sign in…")
                    onClicked: FiliTheme.run(view.cli + " login " + row.modelData.id)
                }
            }
            // State in words (colour is never the only signal)
            Text {
                objectName: "row-state-" + row.modelData.id
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: view.stateText(row.modelData)
                color: row.modelData.installed && row.modelData.signed_in ? FiliTheme.brume2 : FiliTheme.sable
                font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
            }
            RowLayout {
                visible: row.own
                Layout.fillWidth: true
                Layout.topMargin: FiliTheme.space1
                spacing: FiliTheme.space2
                Text {
                    text: FiliI18n.tr("Options:")
                    color: FiliTheme.brume
                    font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                }
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 30
                    radius: FiliTheme.radiusControl
                    color: FiliTheme.nuit
                    border { width: 1; color: args.activeFocus ? FiliTheme.nuit4 : FiliTheme.nuit3 }
                    TextInput {
                        id: args
                        objectName: "args-" + row.modelData.id
                        property bool bad: false
                        anchors { fill: parent; leftMargin: FiliTheme.space2; rightMargin: FiliTheme.space2 }
                        verticalAlignment: TextInput.AlignVCenter
                        clip: true
                        selectByMouse: true
                        color: FiliTheme.brume
                        selectionColor: FiliTheme.nuit4
                        selectedTextColor: FiliTheme.brume
                        font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                        text: row.modelData.args ?? ""
                        onTextEdited: bad = false
                        // Applied on Enter or when the field is left; a refused value stays in the field, with the help below
                        onEditingFinished: if (text !== (row.modelData.args ?? "")) bad = !view.setArgs(row.modelData.id, text)
                        Keys.onEscapePressed: e => { text = row.modelData.args ?? ""; bad = false; focus = false; e.accepted = true; }
                        Text {
                            // An example, never the only label
                            visible: args.text === "" && !args.activeFocus
                            anchors { fill: parent }
                            verticalAlignment: Text.AlignVCenter
                            elide: Text.ElideRight
                            text: FiliI18n.tr("Defaults of the agent, e.g. %1").arg(row.modelData.id === "claude" ? "--permission-mode plan" : row.modelData.id === "codex" ? "--sandbox read-only" : "--model provider/model")
                            color: FiliTheme.brume2
                            font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                        }
                    }
                }
            }
            Text {
                objectName: "args-error-" + row.modelData.id
                visible: row.own && args.bad
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: FiliI18n.tr("Only plain options: letters, digits, spaces and . _ : / = ~ , @ + -")
                color: FiliTheme.sable
                font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
            }
            Text {
                visible: !row.own
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: FiliI18n.tr("Uses the options of Codex CLI.")
                color: FiliTheme.brume2
                font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
            }
        }
    }
    Text {
        Layout.fillWidth: true
        Layout.topMargin: FiliTheme.space1
        wrapMode: Text.WordWrap
        text: FiliI18n.tr("The change applies to the next conversation. Your sign-in files are never read by this page.")
        color: FiliTheme.brume2
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
}
