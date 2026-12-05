// Settings page "Appearance" (fili-settings): the named theme (docs/themes.md: the distribution's and the user's, from
// `fili-theme list --json`, a card each drawn from its own colours), the interface font of the system, the accent colour
// and the headers of the fili-* windows.
// Both are written into ~/.config/filigrane/theme.toml by `fili-theme font` and `fili-theme header` (the file can be
// edited by hand: [theme] font, [window] header); the shell, GTK, Chrome and the fili-* applications follow it live.
import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import qs.controls

ColumnLayout {
    id: view
    spacing: FiliTheme.space1
    // Families offered by `fili-theme fonts` (Latin text fonts); the current font is always in the list
    property var families: []
    readonly property string defaultFont: "Jost"
    readonly property var fontModel: {
        const names = families.slice();
        for (const n of [defaultFont, FiliTheme.font])
            if (!names.includes(n))
                names.push(n);
        names.sort((a, b) => a.localeCompare(b));
        return names.map(n => ({ label: n === defaultFont ? n + " (" + FiliI18n.tr("default") + ")" : n, value: n }));
    }

    function pickFont(name) {
        FiliTheme.run(FiliTheme.bin + "/fili-theme font " + (name === defaultFont ? "default" : "'" + name + "'"));
    }
    function pickIcons(which) {
        FiliTheme.run(FiliTheme.bin + "/fili-theme icons " + which);
    }
    function setHeaders(on) {
        FiliTheme.run(FiliTheme.bin + "/fili-theme header " + (on ? "on" : "off"));
    }
    function setAttentions(on) {
        FiliTheme.run(FiliTheme.bin + "/fili-theme attention " + (on ? "on" : "off"));
    }
    function setFooters(on) {
        FiliTheme.run(FiliTheme.bin + "/fili-theme footer " + (on ? "on" : "off"));
    }

    // Themes offered (`fili-theme list --json`): the distribution's and the user's (~/.config/filigrane/themes/), each with
    // the swatches of both modes; the one in use is FiliTheme.baseId (re-read from theme.toml)
    property var themes: []
    readonly property string themesDir: FiliTheme.configDir + "/themes"
    function pickTheme(id) {
        FiliTheme.run(FiliTheme.bin + "/fili-theme use '" + id + "'");
    }
    function listThemes() {
        themeList.running = false;
        themeList.running = !FiliTheme.testing;
    }
    Process {
        id: themeList
        running: !FiliTheme.testing
        command: [FiliTheme.bin + "/fili-theme", "list", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    view.themes = JSON.parse(text);
                } catch (e) {
                    view.themes = [];
                }
            }
        }
    }
    // A theme added or removed by hand shows up the next time the page is opened, or after "Open the folder"
    Connections {
        target: FiliTheme
        function onBaseIdChanged() { view.listThemes(); }
    }

    Process {
        running: !FiliTheme.testing
        command: [FiliTheme.bin + "/fili-theme", "fonts"]
        stdout: StdioCollector {
            onStreamFinished: view.families = text.split("\n").map(l => l.trim()).filter(l => l)
        }
    }

    Text {
        text: FiliI18n.tr("Appearance")
        color: FiliTheme.voile
        font { family: FiliTheme.font; pixelSize: FiliTheme.size; weight: FiliTheme.weightAccent }
    }
    Text {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: FiliI18n.tr("The look of the system and its applications: theme, font, accent colour, and how windows are drawn (header and footer).")
        color: FiliTheme.brume2
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }

    PanelSection { divided: false; text: FiliI18n.tr("THEME") }
    Flow {
        id: themeGrid
        objectName: "themes"
        Layout.fillWidth: true
        spacing: FiliTheme.space2
        readonly property int cols: Math.max(1, Math.floor((width + spacing) / (132 + spacing)))
        readonly property real cell: (width - (cols - 1) * spacing) / cols
        Repeater {
            model: view.themes
            Rectangle {
                id: card
                required property var modelData
                readonly property bool on: modelData.id === FiliTheme.baseId || (modelData.id === "filigrane" && !FiliTheme.baseFound)
                // The swatches of the mode in use (a theme that does not draw it shows the reference colours)
                readonly property var sw: (FiliTheme.light ? modelData.light : modelData.dark) || ({})
                width: themeGrid.cell
                height: preview.height + label.implicitHeight + FiliTheme.space2 * 2
                radius: FiliTheme.radiusControl
                color: area.containsMouse ? FiliTheme.nuit3 : "transparent"
                border { width: on ? 2 : 0; color: FiliTheme.voile }
                activeFocusOnTab: true
                Keys.onReturnPressed: view.pickTheme(modelData.id)
                Keys.onSpacePressed: view.pickTheme(modelData.id)
                Accessible.role: Accessible.RadioButton
                Accessible.checked: on
                Accessible.name: modelData.name
                Accessible.description: modelData.description
                // A miniature window in the theme's own colours: sidebar, two lines of text, a selected row, the accent button
                Rectangle {
                    id: preview
                    anchors { top: parent.top; left: parent.left; right: parent.right; margins: FiliTheme.space2 }
                    height: width * 0.62
                    radius: FiliTheme.radiusControl
                    color: card.sw.background || FiliTheme.nuit
                    border { width: 1; color: card.sw.border || FiliTheme.border }
                    clip: true
                    Rectangle {
                        anchors { top: parent.top; bottom: parent.bottom; left: parent.left; margins: 1 }
                        width: parent.width * 0.3
                        radius: FiliTheme.radiusControl - 1
                        color: card.sw.surface || FiliTheme.nuit2
                    }
                    Column {
                        x: parent.width * 0.3 + FiliTheme.space2
                        y: FiliTheme.space2
                        width: parent.width * 0.7 - FiliTheme.space2 * 2
                        spacing: FiliTheme.space1
                        Rectangle { width: parent.width * 0.8; height: 4; radius: 2; color: card.sw.text || FiliTheme.brume }
                        Rectangle { width: parent.width * 0.55; height: 4; radius: 2; color: card.sw.text || FiliTheme.brume; opacity: 0.55 }
                        Rectangle { width: parent.width; height: 8; radius: 2; color: card.sw.text || FiliTheme.brume; opacity: 0.12 }
                    }
                    Rectangle {
                        anchors { right: parent.right; bottom: parent.bottom; margins: FiliTheme.space2 }
                        width: parent.width * 0.26
                        height: 9
                        radius: 4
                        color: card.sw.accent || FiliTheme.voile
                    }
                }
                Text {
                    id: label
                    anchors { top: preview.bottom; topMargin: FiliTheme.space1; left: parent.left; right: parent.right; leftMargin: FiliTheme.space2; rightMargin: FiliTheme.space2 }
                    text: card.modelData.name + (card.modelData.user ? "  ·  " + FiliI18n.tr("Yours") : "")
                    color: card.on ? FiliTheme.brume : FiliTheme.brume2
                    elide: Text.ElideRight
                    font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall; weight: card.on ? FiliTheme.weightAccent : Font.Normal }
                }
                FocusRing { shown: card.activeFocus }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: view.pickTheme(card.modelData.id)
                }
            }
        }
    }
    Text {
        objectName: "theme-missing"
        visible: !FiliTheme.baseFound
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: FiliI18n.tr("The theme %1 cannot be found: the Filigrane look is used.", FiliTheme.baseId)
        color: FiliTheme.sable
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
    Text {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: FiliI18n.tr("A theme sets the colours, the accent, the fonts and the corners of the whole system. Your own changes in theme.toml stay on top of it. Put your themes in the folder below (fili-theme new NAME makes a copy to edit).")
        color: FiliTheme.brume2
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
    PanelButton {
        objectName: "theme-folder"
        label: FiliI18n.tr("Open the folder of your themes")
        onClicked: {
            FiliTheme.run("mkdir -p '" + view.themesDir + "' && xdg-open '" + view.themesDir + "'");
            view.listThemes();
        }
    }
    PanelButton {
        objectName: "theme-edit"
        label: FiliI18n.tr("Edit my changes…")
        onClicked: FiliTheme.run("mkdir -p '" + FiliTheme.configDir + "' && touch '" + FiliTheme.configDir + "/theme.toml' && xdg-open '" + FiliTheme.configDir + "/theme.toml'")
    }
    PanelButton {
        objectName: "theme-reset"
        label: FiliI18n.tr("Reset my changes")
        onClicked: FiliTheme.run(FiliTheme.bin + "/fili-theme reset")
    }

    PanelSection { text: FiliI18n.tr("APPLICATION ICONS") }
    PanelSelect {
        objectName: "app-icons"
        Layout.fillWidth: true
        model: [{ label: FiliI18n.tr("Original icons"), value: "original" }, { label: FiliI18n.tr("In the colours of the theme"), value: "theme" }]
        current: FiliTheme.parsed.icons?.apps === "theme" ? "theme" : "original"
        onPicked: v => view.pickIcons(v)
    }
    Text {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: FiliI18n.tr("In the bar, the launcher, the window switcher and notifications. The applications' own icons are not changed.")
        color: FiliTheme.brume2
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }

    PanelSection { text: FiliI18n.tr("SYSTEM FONT") }
    PanelSelect {
        objectName: "font"
        Layout.fillWidth: true
        model: view.fontModel
        current: FiliTheme.font
        onPicked: v => view.pickFont(v)
    }
    Text {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: FiliI18n.tr("The font of the shell, the bar, the Filigrane apps, GTK apps and Chrome's interface. Apps already open keep the old one until they are reopened.")
        color: FiliTheme.brume2
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }

    // Accent colour (fili-theme accent): niri window focus, selections in the shell and fili-file
    PanelSection { text: FiliI18n.tr("ACCENT COLOR") }
    Row {
        id: accents
        objectName: "accent"
        spacing: FiliTheme.space2
        // Those of the theme in use (FiliTheme.accentNames)
        readonly property var names: FiliTheme.accentNames
        readonly property var labels: ({ or: FiliI18n.tr("Gold"), argent: FiliI18n.tr("Silver"), cuivre: FiliI18n.tr("Copper"), bleu: FiliI18n.tr("Blue"), jaune: FiliI18n.tr("Yellow"), voile: FiliI18n.tr("Veil"), ardoise: FiliI18n.tr("Slate"), sauge: FiliI18n.tr("Sage"), sable: FiliI18n.tr("Sand"), cendre: FiliI18n.tr("Ash"), brume: FiliI18n.tr("Mist") })
        property int cursor: Math.max(0, names.indexOf(FiliTheme.accentName))
        function pick(n) {
            FiliTheme.accent = n;
            FiliTheme.run(FiliTheme.bin + "/fili-theme accent " + n);
        }
        activeFocusOnTab: true
        Keys.onLeftPressed: e => { if (e.modifiers & Qt.ShiftModifier) { e.accepted = false; return; } FiliShell.keyNav = true; cursor = Math.max(0, cursor - 1); }
        Keys.onRightPressed: e => { if (e.modifiers & Qt.ShiftModifier) { e.accepted = false; return; } FiliShell.keyNav = true; cursor = Math.min(names.length - 1, cursor + 1); }
        Keys.onReturnPressed: pick(names[cursor])
        Keys.onSpacePressed: pick(names[cursor])
        Repeater {
            model: accents.names
            Rectangle {
                id: dot
                required property string modelData
                required property int index
                readonly property bool on: modelData === FiliTheme.accentName
                width: 22
                height: 22
                radius: width / 2
                color: "transparent"
                border.width: on ? 2 : 0
                border.color: FiliTheme.brume
                Rectangle {
                    anchors.centerIn: parent
                    width: 14
                    height: 14
                    radius: 7
                    color: (FiliTheme.accentTones[dot.modelData] || FiliTheme.tone)[FiliTheme.light ? 2 : 0]
                }
                FocusRing {
                    shown: accents.activeFocus && accents.cursor === dot.index
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: accents.pick(dot.modelData)
                }
            }
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: accents.labels[FiliTheme.accentName] || FiliTheme.accentName.charAt(0).toUpperCase() + FiliTheme.accentName.slice(1)
            color: FiliTheme.brume2
            font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
        }
    }

    PanelSection { text: FiliI18n.tr("WINDOWS") }
    RowLayout {
        Layout.fillWidth: true
        Text {
            Layout.fillWidth: true
            text: FiliI18n.tr("Show application headers")
            color: FiliTheme.brume
            font { family: FiliTheme.font; pixelSize: FiliTheme.size }
        }
        PanelSwitch {
            objectName: "headers"
            checked: FiliTheme.headers
            onToggled: view.setHeaders(!FiliTheme.headers)
        }
    }
    Text {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: FiliI18n.tr("Off: the Filigrane apps open without their header (navigation, title, search and window buttons) to give the content the whole window. Everything stays reachable from the keyboard and the menu of the bar; Ctrl+F shows the search. An app can also be launched with --no-header or --header.")
        color: FiliTheme.brume2
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: FiliTheme.space2
        Text {
            Layout.fillWidth: true
            text: FiliI18n.tr("Show application status bars")
            color: FiliTheme.brume
            font { family: FiliTheme.font; pixelSize: FiliTheme.size }
        }
        PanelSwitch {
            objectName: "footers"
            checked: FiliTheme.footers
            onToggled: view.setFooters(!FiliTheme.footers)
        }
    }
    Text {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: FiliI18n.tr("Off: the status bar at the bottom of the Filigrane apps (place, counts) is hidden. It still appears while it has something to say: an operation in progress, an error or a notice. An app can also be launched with --no-footer or --footer.")
        color: FiliTheme.brume2
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: FiliTheme.space2
        Text {
            Layout.fillWidth: true
            text: FiliI18n.tr("Highlight apps that need me")
            color: FiliTheme.brume
            font { family: FiliTheme.font; pixelSize: FiliTheme.size }
        }
        PanelSwitch {
            objectName: "attentions"
            checked: FiliTheme.attentions
            onToggled: view.setAttentions(!FiliTheme.attentions)
        }
    }
    Text {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: FiliI18n.tr("On: the header and the status bar of a Filigrane app take the accent colour when it waits for you (a new message, a new mail, a question from the assistant) until you come back to it. Off: no colour change.")
        color: FiliTheme.brume2
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
}
