pragma Singleton
// fili-guide: one modal in the middle of the screen, two contents. "welcome": the tour of the desktop and its
// applications, with screenshots (welcome/, demo data), shown at the first session. "tips": a few tips at each later
// session. Once per session (marker in $XDG_RUNTIME_DIR); "Don't show again" writes welcome-off / tips-off in the state
// folder. Reopened by `fili-shell welcome` / `fili-shell tips` or the menu (System). Keys: arrows, Enter, Esc.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.bar
import qs.controls

Singleton {
    id: guide
    // "" (closed), "welcome" or "tips"
    property string mode: ""
    readonly property bool open: mode !== ""
    property int page: 0
    // State of the checkbox of the window in use
    property bool never: false

    readonly property var slides: [
        { image: "passerelle", title: FiliI18n.tr("Welcome: the Gateway"), text: FiliI18n.tr("The bar at the top. On the left, the menu of the application in front; on the right, sound, network, mail, clock and battery. Super+Space finds everything else.") },
        { image: "quai", title: FiliI18n.tr("The Quay: your windows"), text: FiliI18n.tr("The bar at the bottom lists every window, workspace by workspace. Click to go there, right click for more.") },
        { image: "menu", title: FiliI18n.tr("One menu for everything"), text: FiliI18n.tr("Super+Space: type the name of an application, a calculation, or pick from the clipboard history and the emoji.") },
        { image: "casier", title: FiliI18n.tr("Casier: your files"), text: FiliI18n.tr("Tabs, panes, previews, disks and network places. Super+E opens it.") },
        { image: "facteur", title: FiliI18n.tr("Facteur: your mail"), text: FiliI18n.tr("All your accounts in one inbox, with filters, and new mail announced in the bar.") },
        { image: "agenda", title: FiliI18n.tr("Agenda: your calendar"), text: FiliI18n.tr("Day, week, month and list views. Super+Shift+J joins the next video meeting.") },
        { image: "carnet", title: FiliI18n.tr("Carnet: your notes"), text: FiliI18n.tr("Plain Markdown files, edited as blocks. Super+Shift+N captures a thought from anywhere.") },
        { image: "aeroport", title: FiliI18n.tr("Aéroport: your terminal"), text: FiliI18n.tr("Panes and tabs that keep running when the window closes. Super+Return opens it.") },
        { image: "conversations", title: FiliI18n.tr("Conversations: your messages"), text: FiliI18n.tr("Your messaging accounts side by side, with replies from the bar.") },
        { image: "epreuve", title: FiliI18n.tr("Épreuve: read and mark up"), text: FiliI18n.tr("PDFs and pictures: highlight, draw, sign, fill in forms and move pages around.") },
        { image: "media", title: FiliI18n.tr("Baladeur and Cinema"), text: FiliI18n.tr("Baladeur plays your music by album and artist; Cinema plays your videos.") },
        { image: "code", title: FiliI18n.tr("Codes, one click away"), text: FiliI18n.tr("A verification code that arrives in a notification can be copied straight from it. Super+Alt+B does it from the keyboard.") },
        { image: "themes", title: FiliI18n.tr("Make it yours"), text: FiliI18n.tr("Themes, wallpaper, bars and displays are all in Settings.") },
        { image: "lia", title: FiliI18n.tr("Lia: ask your computer"), text: FiliI18n.tr("Super+Y opens the assistant, once you have set up an AI agent. Filigrane works fully without it.") }
    ]
    // Applications and shortcuts mixed: each page has both
    readonly property var tips: [
        { icon: "fili-file", app: FiliI18n.tr("Casier"), key: "Space", text: FiliI18n.tr("Press Space on a file to look at it without opening it.") },
        { icon: "fili-cal", app: FiliI18n.tr("Agenda"), key: "", text: FiliI18n.tr("Type “tomorrow 14:30 Dentist” in the new event field: date and time are understood.") },
        { icon: "", app: FiliI18n.tr("Desktop"), key: "Super+Tab", text: FiliI18n.tr("Hold Super and press Tab to switch windows.") },
        { icon: "fili-term", app: FiliI18n.tr("Aéroport"), key: "Ctrl+Shift+D", text: FiliI18n.tr("Split the terminal to the right; Ctrl+Shift+E splits it downwards.") },
        { icon: "fili-preview", app: FiliI18n.tr("Épreuve"), key: "Ctrl+I", text: FiliI18n.tr("See what a file says about its author: a photo may carry the place where it was taken.") },
        { icon: "", app: FiliI18n.tr("Desktop"), key: "Super+K", text: FiliI18n.tr("All the keyboard shortcuts, at any time.") },
        { icon: "fili-notes", app: FiliI18n.tr("Carnet"), key: "Super+Shift+N", text: FiliI18n.tr("Capture a thought from anywhere. Notes are plain Markdown files, readable by Obsidian.") },
        { icon: "fili-file", app: FiliI18n.tr("Casier"), key: "", text: FiliI18n.tr("Drag a tab out of the window to give it a window of its own.") },
        { icon: "", app: FiliI18n.tr("Desktop"), key: "Super+O", text: FiliI18n.tr("The overview shows every workspace at once.") },
        { icon: "fili-mail", app: FiliI18n.tr("Facteur"), key: "", text: FiliI18n.tr("Tick several messages to archive, star or delete them in one go.") },
        { icon: "fili-preview", app: FiliI18n.tr("Épreuve"), key: "", text: FiliI18n.tr("Drag across the words of a photo or a screenshot to copy them.") },
        { icon: "", app: FiliI18n.tr("Desktop"), key: "Super+G", text: FiliI18n.tr("Lay out the windows of a workspace by typing what you want.") },
        { icon: "fili-contact", app: FiliI18n.tr("Rolodex"), key: "", text: FiliI18n.tr("One address book for mail, messages and calendar. It suggests the duplicates to merge.") },
        { icon: "fili-recorder", app: FiliI18n.tr("Cassette"), key: "", text: FiliI18n.tr("Record a call or a meeting whole: your microphone and what the speakers play.") },
        { icon: "", app: FiliI18n.tr("Desktop"), key: "Shift+Print", text: FiliI18n.tr("Take a screenshot and mark it up.") },
        { icon: "fili-term", app: FiliI18n.tr("Aéroport"), key: "Ctrl+Shift+F", text: FiliI18n.tr("Search the history of the terminal. Ctrl+click opens a link.") },
        { icon: "fili-video", app: FiliI18n.tr("Cinema"), key: ", .", text: FiliI18n.tr("Step through a video frame by frame.") },
        { icon: "", app: FiliI18n.tr("Desktop"), key: "Super+Shift+0…9", text: FiliI18n.tr("Hold Super+Shift to number the windows of the Quay, then type a number.") },
        { icon: "fili-file", app: FiliI18n.tr("Casier"), key: "", text: FiliI18n.tr("Compress and extract archives, passwords included, from the right click menu.") },
        { icon: "fili-ai", app: FiliI18n.tr("Lia"), key: "Super+Ctrl+Y", text: FiliI18n.tr("Ask about the application in front, once an AI agent is set up.") },
        { icon: "", app: FiliI18n.tr("Desktop"), key: "Super+A", text: FiliI18n.tr("Open the panels of the bar from the keyboard.") },
        { icon: "fili-cal", app: FiliI18n.tr("Agenda"), key: "Super+Shift+J", text: FiliI18n.tr("Join the next video meeting.") },
        { icon: "fili-mail", app: FiliI18n.tr("Facteur"), key: "", text: FiliI18n.tr("Remote pictures of a message are only loaded when you ask.") },
        { icon: "", app: FiliI18n.tr("Desktop"), key: FiliI18n.tr("Right click"), text: FiliI18n.tr("On the empty part of the bar or the Quay: its position and settings.") }
    ]
    readonly property int tipsPerPage: 3
    readonly property int pages: mode === "welcome" ? slides.length : Math.ceil(tips.length / tipsPerPage)

    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/filigrane"

    function run(command) {
        if (FiliTheme.testing)
            FiliTheme.ran = FiliTheme.ran.concat([command.join(" ")]);
        else
            Quickshell.execDetached(command);
    }
    function show(what, first) {
        FiliShell.popupOpened("guide");
        FiliPanel.close();
        never = what === "welcome";
        page = first ?? 0;
        mode = what;
        // The box shows the saved choice when the window is reopened by hand
        saved.running = false;
        saved.running = !FiliTheme.testing;
    }
    function close() {
        if (!open)
            return;
        const marker = stateDir + "/" + mode + "-off";
        run(never ? ["sh", "-c", 'mkdir -p "${1%/*}" && : > "$1"', "sh", marker] : ["rm", "-f", marker]);
        mode = "";
    }
    function step(d) {
        page = Math.max(0, Math.min(pages - 1, page + d));
    }
    function next() {
        if (page < pages - 1)
            step(1);
        else
            close();
    }
    // At the start of a session: the tour while it is wanted, else the tips
    function startup() {
        if (!FiliTheme.testing)
            start.running = true;
    }
    Process {
        id: start
        command: ["sh", "-c", 'r="${XDG_RUNTIME_DIR:-/tmp}/fili-guide-shown"; [ -e "$r" ] && exit 0; : > "$r"
            if [ ! -e "$1/welcome-off" ]; then echo welcome
            elif [ ! -e "$1/tips-off" ]; then mkdir -p "$1"; n=$(cat "$1/tips-page" 2>/dev/null); n=$((${n:-0})); echo "$((n + 1))" > "$1/tips-page"; echo "tips $n"; fi', "sh", guide.stateDir]
        stdout: StdioCollector {
            onStreamFinished: {
                const [what, n] = text.trim().split(" ");
                if (what === "welcome")
                    guide.show(what);
                else if (what === "tips")
                    guide.show(what, Number(n) % Math.ceil(guide.tips.length / guide.tipsPerPage));
            }
        }
    }
    Process {
        id: saved
        command: ["test", "-e", guide.stateDir + "/" + guide.mode + "-off"]
        // A first tour keeps its box ticked: only a marker already there, or tips, follow the file
        onExited: code => {
            if (guide.mode === "tips")
                guide.never = code === 0;
        }
    }
    Connections {
        target: FiliShell
        function onPopupOpened(who) {
            if (who !== "guide")
                guide.close();
        }
    }

    PanelWindow {
        visible: guide.open && !FiliTheme.testing
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "fili-guide"
        WlrLayershell.keyboardFocus: guide.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        color: "#99101419"

        // Modal: a click beside the card does nothing
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
        }
        FocusScope {
            anchors.fill: parent
            focus: true
            Keys.onEscapePressed: guide.close()
            Keys.onLeftPressed: guide.step(-1)
            Keys.onRightPressed: guide.step(1)
            Keys.onReturnPressed: guide.next()
            Keys.onEnterPressed: guide.next()
            Rectangle {
                id: card
                readonly property bool tour: guide.mode === "welcome"
                // Height of the screenshot: what the screen leaves once the texts and the buttons are placed
                readonly property real shot: Math.max(160, Math.min((width - 2 * FiliTheme.space6) * 0.625, parent.height - 300))
                anchors.centerIn: parent
                width: Math.min(parent.width - 48, tour ? 860 : 560)
                height: Math.min(parent.height - 48, content.implicitHeight + 2 * FiliTheme.space6)
                color: FiliTheme.nuit
                border { color: FiliTheme.border; width: FiliTheme.borderWidth }
                radius: FiliTheme.radiusWindow
                FiliCardDecor {}
                ColumnLayout {
                    id: content
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: FiliTheme.space6 }
                    spacing: FiliTheme.space3

                    Text {
                        Layout.fillWidth: true
                        text: card.tour ? guide.slides[guide.page]?.title ?? "" : FiliI18n.tr("Tips")
                        wrapMode: Text.WordWrap
                        color: FiliTheme.voile
                        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeTitle; weight: FiliTheme.weightAccent }
                    }
                    Text {
                        visible: !card.tour
                        Layout.fillWidth: true
                        Layout.topMargin: -FiliTheme.space2
                        text: FiliI18n.tr("A few things worth knowing")
                        wrapMode: Text.WordWrap
                        color: FiliTheme.ardoise
                        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeList }
                    }
                    Image {
                        visible: card.tour
                        Layout.fillWidth: true
                        Layout.preferredHeight: card.shot
                        // Loaded only while the tour is open, one picture at a time
                        source: guide.mode === "welcome" ? Qt.resolvedUrl("welcome/" + guide.slides[guide.page].image + ".webp") : ""
                        fillMode: Image.PreserveAspectFit
                        cache: false
                        asynchronous: true
                        smooth: true
                    }
                    Text {
                        visible: card.tour
                        Layout.fillWidth: true
                        // Two lines at least: the buttons do not move from one slide to the next
                        Layout.minimumHeight: 2.6 * FiliTheme.size
                        text: guide.slides[guide.page]?.text ?? ""
                        wrapMode: Text.WordWrap
                        color: FiliTheme.brume
                        font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                    }
                    Column {
                        visible: !card.tour
                        Layout.fillWidth: true
                        Layout.topMargin: FiliTheme.space1
                        Repeater {
                            model: card.tour || !guide.open ? [] : guide.tips.slice(guide.page * guide.tipsPerPage, (guide.page + 1) * guide.tipsPerPage)
                            // One row: icon, name and shortcut on a line, the tip under it
                            Item {
                                id: tip
                                required property var modelData
                                required property int index
                                readonly property string picture: FiliTheme.icon(modelData.icon)
                                width: parent.width
                                // Same height for one or two lines: the card does not jump from page to page
                                height: Math.max(84, words.implicitHeight + 2 * FiliTheme.space4)
                                Rectangle {
                                    visible: tip.index > 0
                                    anchors { left: words.left; right: parent.right; top: parent.top }
                                    height: 1
                                    color: FiliTheme.nuit3
                                }
                                Image {
                                    id: mark
                                    visible: tip.picture !== ""
                                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                    width: 36
                                    height: 36
                                    source: tip.picture
                                    sourceSize: Qt.size(72, 72)
                                    smooth: true
                                }
                                // A tip about the desktop itself
                                Rectangle {
                                    visible: tip.picture === ""
                                    anchors.fill: mark
                                    radius: FiliTheme.radiusWindow
                                    color: FiliTheme.nuit2
                                    Text {
                                        anchors.centerIn: parent
                                        text: "\uf11c"
                                        color: FiliTheme.voile
                                        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeTitle }
                                    }
                                }
                                Column {
                                    id: words
                                    anchors { left: mark.right; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: FiliTheme.space4 }
                                    spacing: FiliTheme.space1
                                    RowLayout {
                                        width: parent.width
                                        height: 22
                                        spacing: FiliTheme.space1
                                        Text {
                                            Layout.fillWidth: true
                                            text: tip.modelData.app
                                            elide: Text.ElideRight
                                            color: FiliTheme.brume
                                            font { family: FiliTheme.font; pixelSize: FiliTheme.size; weight: FiliTheme.weightAccent }
                                        }
                                        Repeater {
                                            model: tip.modelData.key === "" ? [] : tip.modelData.key === ", ." ? [",", "."] : tip.modelData.key.split("+")
                                            Rectangle {
                                                id: keycap
                                                required property string modelData
                                                implicitWidth: Math.max(22, cap.implicitWidth + 12)
                                                implicitHeight: 20
                                                radius: FiliTheme.radiusControl
                                                color: "transparent"
                                                border { color: FiliTheme.nuit4; width: FiliTheme.borderWidth }
                                                Text {
                                                    id: cap
                                                    anchors.centerIn: parent
                                                    text: keycap.modelData
                                                    color: FiliTheme.brume2
                                                    font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
                                                }
                                            }
                                        }
                                    }
                                    Text {
                                        width: parent.width
                                        text: tip.modelData.text
                                        wrapMode: Text.WordWrap
                                        color: FiliTheme.brume2
                                        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeList }
                                    }
                                }
                            }
                        }
                    }
                    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: FiliTheme.nuit4 }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: FiliTheme.space2
                        PanelCheck {
                            label: FiliI18n.tr("Don't show again")
                            checked: guide.never
                            onToggled: guide.never = !guide.never
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: (guide.page + 1) + " / " + guide.pages
                            color: FiliTheme.ardoise
                            font { family: FiliTheme.font; pixelSize: FiliTheme.sizeList }
                        }
                        Repeater {
                            model: [
                                { label: FiliI18n.tr("Previous"), act: -1, shown: guide.page > 0 },
                                { label: guide.page < guide.pages - 1 ? FiliI18n.tr("Next") : FiliI18n.tr("Close"), act: 1, shown: true }
                            ]
                            Rectangle {
                                id: button
                                required property var modelData
                                visible: modelData.shown
                                implicitWidth: word.implicitWidth + 2 * FiliTheme.space4
                                implicitHeight: 28
                                radius: FiliTheme.radiusControl
                                color: modelData.act > 0 ? FiliTheme.voile : over.containsMouse ? FiliTheme.nuit3 : FiliTheme.nuit2
                                activeFocusOnTab: true
                                Keys.onSpacePressed: press()
                                Keys.onReturnPressed: press()
                                Keys.onEnterPressed: press()
                                function press() {
                                    if (modelData.act > 0)
                                        guide.next();
                                    else
                                        guide.step(-1);
                                }
                                FocusRing { gap: 3 }
                                Text {
                                    id: word
                                    anchors.centerIn: parent
                                    text: button.modelData.label
                                    color: button.modelData.act > 0 ? FiliTheme.nuit : FiliTheme.brume
                                    font { family: FiliTheme.font; pixelSize: FiliTheme.sizeList; weight: FiliTheme.weightAccent }
                                }
                                MouseArea {
                                    id: over
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: button.press()
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
