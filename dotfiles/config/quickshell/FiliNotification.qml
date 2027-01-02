pragma Singleton
// fili-notification: notification server (replaces mako), bubbles at the top right under the fili-bar, 4 at most,
// duration by urgency (the one requested by the app is ignored), Do Not Disturb (bubbles hidden).
// While the focused window is fullscreen, only critical ones get a bubble (the others go to the history); setting
// kept in ~/.local/state/fili-notification/fullscreen ("off" = bubbles as usual; absent = on).
// fili-notification-center: history of the last 30 (click on the bell of the fili-bar, `fili-shell notification center`).
// Left click on a bubble: default action then focus on the window of the app (notif-focus); cross or right click: close.
// A notification with the hint x-fili-panel=NAME (and x-fili-panel-arg) sits under the fili-bar module of that panel,
// and a click (or its "reply" action) opens the panel on the argument instead of the application.
// The other actions of the notification (notify-send -A id=Text) are buttons under the text, four at most, the
// first highlighted (fili-ai-ask: Allow / Deny, or the options of a question); a bubble with buttons stays 60 s, or the requested delay (notify-send -t), to leave time to answer.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Services.Notifications
import qs.bar
import qs.controls

Singleton {
    id: notifs
    property bool dnd: false
    property bool quietFullscreen: true
    readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/fili-notification"
    function setQuietFullscreen(on) {
        quietFullscreen = on;
        if (!FiliTheme.testing)
            Quickshell.execDetached(["sh", "-c", 'mkdir -p "$1" && echo "$2" > "$1/fullscreen"', "sh", stateDir, on ? "on" : "off"]);
    }
    // `fili-shell notification settings`: what Settings > Notifications shows, for another settings application
    function settings() {
        const app = (a, group) => ({ name: a, title: FiliSound.title(a), group: group, enabled: FiliSound.enabledFor(a), locked: FiliSound.locked(a), sound: FiliSound.chosenFor(a) });
        return {
            dnd: dnd,
            fullscreen: quietFullscreen,
            sound: FiliSound.notify,
            plug: FiliSound.plug,
            default_sound: FiliSound.defaultSound,
            sounds: FiliSound.sounds,
            apps: FiliSound.listOf("apps").map(a => app(a, "apps")).concat(FiliSound.listOf("system").map(a => app(a, "system")))
        };
    }
    // `fili-shell notification set KEY VALUE [APP...]`: "ok", or "error: why"
    function change(words) {
        const key = words[0], value = words[1], target = words.slice(2).join(" ");
        const onOff = value === "on" ? true : value === "off" ? false : null;
        const plain = /^[A-Za-z0-9._ -]+$/.test(value || "") && !/^[.-]/.test(value);
        if (["dnd", "fullscreen", "sound", "plug", "app-enabled"].indexOf(key) >= 0 && onOff === null)
            return "error: " + key + " takes on or off";
        if ((key === "app-enabled" || key === "app-sound") && FiliSound.appKey(target) === "")
            return "error: " + key + " needs the name of an application";
        if (key === "dnd")
            dnd = onOff;
        else if (key === "fullscreen")
            setQuietFullscreen(onOff);
        else if (key === "sound" || key === "plug")
            FiliSound.set(key === "sound" ? "notify" : "plug", onOff);
        else if (key === "default-sound" && plain && value !== "none") {
            FiliSound.setDefault(value);
            // A sound chosen is heard, whether alerts are on or not
            FiliSound.play(value);
        }
        else if (key === "app-enabled") {
            if (FiliSound.locked(target))
                return "error: " + target + " always notifies";
            FiliSound.setApp(target, "enabled", onOff);
        } else if (key === "app-sound" && plain) {
            FiliSound.setApp(target, "sound", value === "default" ? "" : value);
            if (value !== "none")
                FiliSound.play(value === "default" ? FiliSound.defaultSound : value);
        } else
            return "error: unknown setting or bad value: " + words.join(" ");
        return "ok";
    }
    FileView {
        path: FiliTheme.testing ? "" : notifs.stateDir + "/fullscreen"
        printErrors: false
        onLoaded: notifs.quietFullscreen = text().trim() !== "off"
    }
    // Bubbles displayed: { n: Notification, key }
    property var popups: []
    // History (copies, most recent first): { app, icon, summary, body, time }
    property var history: []
    property bool centerOpen: false
    onCenterOpenChanged: FiliShell.centerOpen = centerOpen
    // Content of the center (for the tests)
    readonly property alias centerContent: centerCard
    property int serial: 0
    // Sender stacks: app name -> true when its stack is spread out
    property var expanded: ({})

    // fili-bar panel a notification belongs to ("" when it names none, or one the bar does not have)
    function panelOf(n) {
        const p = String(n.hints?.["x-fili-panel"] ?? "");
        return p !== "" && p in FiliPanel.sources ? p : "";
    }
    // Where the bubbles of a panel hang: { panel, x, y, screen }, null while no module can hold them
    property var anchor: null
    function place() {
        const p = popups.slice().reverse().find(p => panelOf(p.n));
        const name = p ? panelOf(p.n) : "";
        // The panel itself is open there: its bubbles go to the corner rather than over it
        const at = name && FiliPanel.view !== name ? FiliPanel.spot(name) : null;
        anchor = at?.module?.item.visible ? { panel: name, x: at.x, y: at.y, screen: at.screen } : null;
    }
    // The module may only appear with the message (an unread counter): wait for the bar to lay out
    Timer {
        id: placer
        interval: 150
        onTriggered: notifs.place()
    }
    onPopupsChanged: placer.restart()
    Connections {
        target: FiliPanel
        function onViewChanged() {
            placer.restart();
        }
    }

    // Popups grouped by sender, newest group first, newest popup first: { app, items: [popup] }.
    // under: true = those hanging from the bar module, false = those of the corner, undefined = all
    function groups(under) {
        const out = [], idx = {};
        for (const p of popups.slice().reverse()) {
            const panel = panelOf(p.n);
            const hangs = panel !== "" && anchor?.panel === panel;
            // Not placed yet: neither, so that it does not flash in the corner first
            if (under !== undefined && (hangs !== under || (!under && panel !== "" && placer.running)))
                continue;
            const a = p.n.appName;
            if (idx[a] === undefined) {
                idx[a] = out.length;
                out.push({ app: a, items: [] });
            }
            out[idx[a]].items.push(p);
        }
        return out;
    }
    function toggleStack(app) {
        const e = Object.assign({}, expanded);
        if (e[app])
            delete e[app];
        else
            e[app] = true;
        expanded = e;
    }
    function closeGroup(app, how) {
        for (const p of popups.filter(p => p.n.appName === app))
            close(p.n, how);
    }

    // Actions offered as buttons (apart from "default", the click on the bubble); a niri screenshot gets its own:
    // Open and Edit, with the default applications of pictures
    function buttons(n) {
        if (screenshotPath(n))
            return [{ identifier: "shot-open", text: FiliI18n.tr("Open") }, { identifier: "shot-edit", text: FiliI18n.tr("Edit") }];
        const real = n.actions.filter(a => a.identifier !== "default");
        // A verification code (2FA, sign-in) gets a Copy button first
        const code = codeOf(n.summary, n.body);
        return (code ? [{ identifier: "copy-code", text: FiliI18n.tr("Copy %1", code), code: code }] : []).concat(real).slice(0, 4);
    }
    // Verification code of a notification (6 to 8 digits, or 123-456; 4 or 5 digits that are not a year), only when the
    // text speaks of a code; "" otherwise
    function codeOf(summary, body) {
        const text = ((summary || "") + " " + (body || "")).replace(/<[^>]*>/g, " ");
        if (!/(code|verif|v\u00e9rif|otp|2fa|passcode|one.time|sign.?in|log.?in|connexion|authenti)/i.test(text))
            return "";
        const long = text.match(/(?:^|\D)(\d{3}[- ]\d{3}|\d{6,8})(?!\d)/);
        if (long)
            return long[1].replace(/[- ]/g, "");
        const short = text.match(/(?:^|[^\d\w:.,\/-])(\d{4,5})(?![\d\w:.,\/-])/);
        return short && !/^(19|20)\d\d$/.test(short[1]) ? short[1] : "";
    }
    // Opens a screenshot with the default application of its type (xdg-open), or edits it with the editor chosen in
    // Settings > Default applications (fili-defaults edit: the first "Edit with" program for images, else the default one)
    function openShot(path, edit) {
        const p = "'" + path.replace(/'/g, "'\\''") + "'";
        FiliTheme.run(edit ? FiliTheme.bin + "/fili-defaults edit " + p : "xdg-open " + p);
    }
    // Answer to an action: the app is told (ActionInvoked), the bubble closes
    function answer(n, identifier) {
        if (identifier === "reply" && panelOf(n)) {
            activate(n);
            return;
        }
        if (identifier === "copy-code") {
            const code = codeOf(n.summary, n.body);
            if (FiliTheme.testing)
                FiliTheme.ran = FiliTheme.ran.concat(["wl-copy " + code]);
            else
                Quickshell.execDetached(["wl-copy", code]);
            close(n, "dismiss");
            return;
        }
        const shot = screenshotPath(n);
        if (shot) {
            openShot(shot, identifier === "shot-edit");
            close(n, "dismiss");
            return;
        }
        const a = n.actions.find(x => x.identifier === identifier);
        if (a)
            a.invoke();
        close(n, "dismiss");
    }
    // Low-battery alert (bar-status batwatch): stays until the user closes it
    function sticky(n) {
        return n.appName === "fili-battery";
    }
    function timeout(n) {
        // Real actions only (an app waits for the answer); the screenshot buttons keep the usual delay
        if (n.actions.some(a => a.identifier !== "default"))
            return n.expireTimeout > 0 ? n.expireTimeout : 60000;
        return n.urgency === NotificationUrgency.Critical ? 10000 : n.urgency === NotificationUrgency.Low ? 3000 : 5000;
    }
    // Notifications from AI agents (fili-ai-ask, fili-ai-session, Codex, opencode): drawn as a badge, not a theme icon
    function isAi(app) {
        return /^(claude code|fili-ai|codex|opencode)$/i.test(app || "");
    }
    function icon(n) {
        if (isAi(n.appName) && !n.image)
            return "";
        const i = n.image || n.appIcon;
        if (!i)
            return "";
        // Icon name already turned into image://icon/NAME: absent from the theme, it would give the Qt magenta checkerboard (nothing to show)
        if (i.startsWith("image://icon/") && !i.startsWith("image://icon//"))
            return FiliTheme.icon(i.slice(13));
        return i.indexOf("://") > 0 || i.startsWith("image:") ? i : FiliTheme.icon(i);
    }
    // Close a bubble; it goes into the history (except niri screenshots: full-screen image, as with the old mako)
    function close(n, how) {
        if (!n)
            return;
        popups = popups.filter(p => p.n !== n);
        if (expanded[n.appName] && !popups.some(p => p.n.appName === n.appName))
            toggleStack(n.appName);
        if (n.appName !== "niri")
            history = [{ app: n.appName, ai: isAi(n.appName) && !n.image, icon: icon(n), summary: n.summary, body: n.body, time: new Date() }].concat(history).slice(0, 30);
        if (how === "expire")
            n.expire();
        else
            n.dismiss();
    }
    // Newest bubble, from the keyboard (Mod+Alt+B): copies its verification code, else does what a click does (opens
    // the screenshot, the default action, the window of the app)
    function actNewest() {
        const p = popups[popups.length - 1];
        if (!p)
            return;
        if (codeOf(p.n.summary, p.n.body))
            answer(p.n, "copy-code");
        else
            activate(p.n);
    }
    function dismissAll() {
        for (const p of popups.slice())
            close(p.n, "dismiss");
    }
    // Copy the text of a history notification and close the center
    function copy(h) {
        if (FiliTheme.testing)
            FiliTheme.ran = FiliTheme.ran.concat(["wl-copy " + h.summary]);
        else
            Quickshell.execDetached(["wl-copy", h.summary + (h.body ? "\n" + h.body.replace(/<[^>]*>/g, "") : "")]);
        centerOpen = false;
    }
    function toggleCenter() {
        centerOpen = !centerOpen;
        if (centerOpen)
            FiliShell.popupOpened("center");
    }
    // File of a niri screenshot: niri sends it as a file:// URL in app_icon (no default action); image-path also accepted
    function screenshotPath(n) {
        if (n.appName !== "niri")
            return "";
        const i = [n.appIcon, n.image].find(u => (u || "").startsWith("file://")) || "";
        return i ? decodeURIComponent(i.slice(7)) : "";
    }
    function activate(n) {
        const panel = panelOf(n);
        if (panel) {
            const what = String(n.hints?.["x-fili-panel-arg"] ?? "");
            close(n, "dismiss");
            FiliPanel.openFor(panel, what);
            return;
        }
        const shot = screenshotPath(n);
        if (shot) {
            // Opens with the default application of pictures
            openShot(shot, false);
            close(n, "dismiss");
            return;
        }
        const def = n.actions.find(a => a.identifier === "default");
        const app = n.appName, entry = n.desktopEntry;
        if (def)
            def.invoke();
        Quickshell.execDetached([FiliTheme.bin + "/notif-focus", app, entry]);
        close(n, "dismiss");
    }

    NotificationServer {
        keepOnReload: true
        actionsSupported: true
        bodyMarkupSupported: true
        bodyHyperlinksSupported: true
        imageSupported: true
        persistenceSupported: true
        onNotification: n => {
            n.tracked = true;
            FiliSound.saw(n.appName);
            // Turned off in Settings > Notifications: no bubble, no sound, nothing kept
            if (!FiliSound.enabledFor(n.appName)) {
                n.expire();
                return;
            }
            if (notifs.dnd || (notifs.quietFullscreen && n.urgency !== NotificationUrgency.Critical && Niri.fullscreen())) {
                notifs.close(n, "expire");
                return;
            }
            if (n.urgency !== NotificationUrgency.Low && !n.hints?.["suppress-sound"])
                FiliSound.notified(n.appName);
            // Identical repeat (same sender, summary and body): replaces the older one and counts up
            const old = notifs.popups.find(p => p.n.appName === n.appName && p.n.summary === n.summary && p.n.body === n.body);
            let count = 1;
            if (old) {
                count = old.count + 1;
                notifs.popups = notifs.popups.filter(p => p !== old);
                old.n.dismiss();
            }
            notifs.popups = notifs.popups.concat([{ n: n, key: ++notifs.serial, count: count }]);
            n.closed.connect(() => notifs.popups = notifs.popups.filter(p => p.n !== n));
        }
    }

    Connections {
        target: FiliShell
        function onPopupOpened(who) {
            if (who !== "center")
                notifs.centerOpen = false;
        }
    }
    Connections {
        target: FiliShell
        function onCommand(target, name, args) {
            if (target !== "notification")
                return;
            if (name === "dnd")
                notifs.dnd = args[0] === "on" ? true : args[0] === "off" ? false : !notifs.dnd;
            else if (name === "dismiss-all")
                notifs.dismissAll();
            else if (name === "act")
                notifs.actNewest();
            else if (name === "dismiss") {
                const s = args.join(" ");
                const p = notifs.popups.find(p => p.n.summary === s);
                if (p)
                    notifs.close(p.n, "dismiss");
            } else if (name === "center")
                notifs.toggleCenter();
            else if (name === "history")
                FiliShell.reply(args[0], JSON.stringify(notifs.history.map(h => ({ app_name: h.app, app_icon: h.icon, summary: h.summary, body: h.body }))));
            else if (name === "settings")
                FiliSound.whenListed(() => FiliShell.reply(args[0], JSON.stringify(notifs.settings())));
            else if (name === "set")
                FiliShell.reply(args[args.length - 1], notifs.change(args.slice(0, -1)));
        }
    }

    // fili-notification: bulles
    PanelWindow {
        visible: !notifs.dnd && notifs.groups(false).length > 0 && !FiliTheme.testing
        anchors { top: true; right: true }
        margins { top: 12; right: 12 }
        exclusionMode: ExclusionMode.Normal
        exclusiveZone: 0
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "fili-notification"
        implicitWidth: 360
        implicitHeight: Math.max(1, stack.implicitHeight)
        color: "transparent"

        ColumnLayout {
            id: stack
            width: 360
            spacing: FiliTheme.space2
            Repeater {
                model: notifs.groups(false).slice(0, 4)
                Stack {
                    required property var modelData
                    g: modelData
                    Layout.fillWidth: true
                }
            }
        }
    }

    // Bubbles of a panel, under (or beside) its fili-bar module, placed like the panel itself
    PanelWindow {
        id: under
        visible: !notifs.dnd && notifs.anchor !== null && !FiliTheme.testing
        screen: notifs.anchor?.screen ?? null
        readonly property string edge: FiliTheme.barEdge
        readonly property bool vertical: edge === "left" || edge === "right"
        anchors {
            top: under.edge !== "bottom"
            bottom: under.edge === "bottom"
            left: under.edge !== "right"
            right: under.edge === "right"
        }
        margins.top: under.vertical ? Math.max(8, Math.min((under.screen?.height ?? 0) - under.implicitHeight - 8, (notifs.anchor?.y ?? 0) - under.implicitHeight / 2)) : under.edge === "top" ? FiliTheme.barThickness + 6 : 0
        margins.bottom: under.edge === "bottom" ? FiliTheme.barThickness + 6 : 0
        margins.left: under.edge === "left" ? FiliTheme.barThickness + 6 : under.vertical ? 0 : Math.max(8, Math.min((under.screen?.width ?? 0) - under.implicitWidth - 8, (notifs.anchor?.x ?? 0) - under.implicitWidth / 2))
        margins.right: under.edge === "right" ? FiliTheme.barThickness + 6 : 0
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "fili-notification"
        implicitWidth: 340
        implicitHeight: Math.max(1, hung.implicitHeight)
        color: "transparent"

        ColumnLayout {
            id: hung
            width: 340
            spacing: FiliTheme.space2
            Repeater {
                model: notifs.groups(true).slice(0, 4)
                Stack {
                    required property var modelData
                    g: modelData
                    Layout.fillWidth: true
                }
            }
        }
    }

    // One sender: its newest popup with two edges behind it when several are stacked; the "+N" pill spreads them out
    component Stack: Item {
        id: stack
        property var g
        readonly property bool open: notifs.expanded[g.app] === true
        readonly property bool stacked: g.items.length > 1 && !open
        // Each edge peeks out 8 px below the one in front, like a pile of cards
        readonly property int edges: stacked ? Math.min(2, g.items.length - 1) : 0
        implicitHeight: cards.implicitHeight + 8 * edges
        Repeater {
            model: stack.edges
            Rectangle {
                required property int index
                z: -1 - index
                anchors { left: parent.left; right: parent.right; leftMargin: 12 * (index + 1); rightMargin: 12 * (index + 1) }
                y: cards.implicitHeight - 30 + 8 * (index + 1)
                height: 30
                radius: FiliTheme.radiusWindow
                color: FiliTheme.nuit
                border { width: FiliTheme.borderWidth; color: FiliTheme.border }
                opacity: 1 - 0.25 * index
            }
        }
        ColumnLayout {
            id: cards
            width: parent.width
            spacing: FiliTheme.space2
            Repeater {
                model: stack.stacked ? [stack.g.items[0]] : stack.g.items.slice(0, 5)
                Card {
                    required property var modelData
                    required property int index
                    n: modelData.n
                    count: modelData.count
                    groupSize: stack.g.items.length
                    stacked: stack.stacked
                    first: index === 0
                    Layout.fillWidth: true
                }
            }
        }
    }

    component Card: Rectangle {
        id: card
        property var n
        property int count: 1
        property int groupSize: 1
        property bool stacked: false
        property bool first: true
        readonly property bool low: n.urgency === NotificationUrgency.Low
        readonly property bool critical: n.urgency === NotificationUrgency.Critical
        readonly property string img: notifs.icon(n)
        readonly property var btns: notifs.buttons(n)
        implicitHeight: Math.min(140, Math.max(row.implicitHeight + 28, 56)) + (btns.length > 0 ? btnRow.height + FiliTheme.space3 + FiliTheme.space1 : 0)
        color: FiliTheme.nuit
        radius: FiliTheme.radiusWindow
        border.width: FiliTheme.borderWidth
        border.color: critical ? FiliTheme.cendre : low ? FiliTheme.nuit3 : FiliTheme.border
        clip: true

        Timer {
            running: !area.containsMouse && !closeBtn.hovered && !pill.hovered && !notifs.sticky(card.n)
            interval: notifs.timeout(card.n)
            onTriggered: card.stacked ? notifs.closeGroup(card.n.appName, "expire") : notifs.close(card.n, "expire")
        }
        RowLayout {
            id: row
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: FiliTheme.space3; rightMargin: pill.visible ? 34 + pill.width + FiliTheme.space2 : 34 }
            height: Math.min(140, Math.max(row.implicitHeight + 28, 56)) - 2 * FiliTheme.space3
            spacing: FiliTheme.space3
            IconImage {
                visible: card.img !== ""
                source: card.img
                implicitSize: 40
                Layout.alignment: Qt.AlignTop
            }
            AiBadge {
                visible: card.img === "" && notifs.isAi(card.n.appName)
                size: 40
                Layout.alignment: Qt.AlignTop
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: 2
                Text {
                    Layout.fillWidth: true
                    text: card.n.summary + (card.count > 1 ? "  \u00d7" + card.count : "")
                    elide: Text.ElideRight
                    color: card.low ? FiliTheme.brume2 : FiliTheme.brume
                    font { family: FiliTheme.font; pixelSize: FiliTheme.size; weight: FiliTheme.weightAccent }
                }
                Text {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: card.n.body
                    textFormat: Text.StyledText
                    wrapMode: Text.Wrap
                    maximumLineCount: 4
                    elide: Text.ElideRight
                    color: card.low ? FiliTheme.brume2 : FiliTheme.brume
                    linkColor: FiliTheme.voile
                    font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                    onLinkActivated: l => Qt.openUrlExternally(l)
                }
                // Barre de progression (indice "value")
                Rectangle {
                    visible: card.n.hints.value !== undefined
                    Layout.fillWidth: true
                    Layout.topMargin: FiliTheme.space1
                    implicitHeight: 4
                    radius: FiliTheme.radiusMark
                    color: FiliTheme.nuit3
                    Rectangle {
                        width: parent.width * Math.max(0, Math.min(100, card.n.hints.value ?? 0)) / 100
                        height: parent.height
                        radius: FiliTheme.radiusMark
                        color: FiliTheme.voile
                    }
                }
            }
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: m => m.button === Qt.LeftButton ? notifs.activate(card.n) : notifs.close(card.n, "dismiss")
        }
        // Action buttons (above the click area of the bubble): one row at their natural width when they fit, else two
        // columns of equal buttons, else one under the other; a label is elided only past the width of the bubble
        Grid {
            id: btnRow
            z: 2
            visible: card.btns.length > 0
            anchors { right: parent.right; bottom: parent.bottom; margins: FiliTheme.space3 }
            spacing: FiliTheme.space2
            property real natural: 0
            property real widest: 0
            readonly property real full: card.width - 2 * FiliTheme.space3
            readonly property bool oneRow: natural + spacing * Math.max(0, card.btns.length - 1) <= full
            columns: oneRow ? Math.max(1, card.btns.length) : 2 * widest + spacing <= full ? 2 : 1
            readonly property real cell: (full - spacing * (columns - 1)) / columns
            Repeater {
                model: card.btns
                Rectangle {
                    id: btn
                    required property var modelData
                    required property int index
                    objectName: "notif-action-" + modelData.identifier
                    height: 24
                    readonly property real naturalWidth: label.implicitWidth + 2 * FiliTheme.space3
                    width: btnRow.oneRow ? naturalWidth : btnRow.cell
                    Component.onCompleted: {
                        btnRow.natural += naturalWidth;
                        btnRow.widest = Math.max(btnRow.widest, naturalWidth);
                    }
                    Component.onDestruction: btnRow.natural -= naturalWidth
                    radius: FiliTheme.radiusControl
                    color: index === 0 ? (btnArea.containsMouse ? FiliTheme.voileVif : FiliTheme.voile) : btnArea.containsMouse ? FiliTheme.nuit4 : FiliTheme.nuit3
                    Text {
                        id: label
                        anchors.centerIn: parent
                        width: Math.min(implicitWidth, btn.width - 2 * FiliTheme.space2)
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                        text: btn.modelData.text
                        color: btn.index === 0 ? FiliTheme.nuit : FiliTheme.brume
                        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeList; weight: FiliTheme.weightAccent }
                    }
                    MouseArea {
                        id: btnArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: notifs.answer(card.n, btn.modelData.identifier)
                    }
                }
            }
        }
        // Stack button: "N more" spreads the sender's notifications out, the arrow folds them back
        Rectangle {
            id: pill
            z: 2
            visible: card.first && card.groupSize > 1
            readonly property bool hovered: pillArea.containsMouse
            objectName: "notif-stack-" + card.n.appName
            anchors { top: parent.top; right: closeBtn.left; margins: FiliTheme.space2 }
            height: 22
            width: pillLabel.implicitWidth + 2 * FiliTheme.space2
            radius: FiliTheme.radiusControl
            color: hovered ? FiliTheme.nuit4 : FiliTheme.nuit3
            Text {
                id: pillLabel
                anchors.centerIn: parent
                text: card.stacked ? "\u25be " + FiliI18n.tr("%1 more", card.groupSize - 1) : "\u25b4 " + FiliI18n.tr("Collapse")
                color: FiliTheme.brume
                font { family: FiliTheme.font; pixelSize: FiliTheme.sizeList; weight: FiliTheme.weightAccent }
            }
            MouseArea {
                id: pillArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: notifs.toggleStack(card.n.appName)
            }
        }
        CloseCross {
            id: closeBtn
            anchors { top: parent.top; right: parent.right; margins: FiliTheme.space2 }
            onClicked: card.stacked ? notifs.closeGroup(card.n.appName, "dismiss") : notifs.close(card.n, "dismiss")
        }
    }

    // AI agent badge: Filigrane tile with a robot glyph, shown when the notification has no image
    component AiBadge: Rectangle {
        property int size: 32
        implicitWidth: size
        implicitHeight: size
        radius: size * 0.225
        color: FiliTheme.voile
        Text {
            anchors.centerIn: parent
            text: String.fromCodePoint(0xF06A9)  // nf-md-robot
            color: FiliTheme.nuit
            font { family: FiliTheme.font; pixelSize: parent.size * 0.6 }
        }
    }

    // Close cross (bubbles and fili-notification-center): discreet, lighter on hover
    component CloseCross: Rectangle {
        id: cross
        signal clicked
        readonly property bool hovered: crossArea.containsMouse
        width: 22
        height: 22
        radius: FiliTheme.radiusControl
        color: hovered ? FiliTheme.nuit3 : "transparent"
        Text {
            anchors.centerIn: parent
            text: "\u2715"
            color: cross.hovered ? FiliTheme.brume : FiliTheme.ardoise
            font { family: FiliTheme.font; pixelSize: FiliTheme.sizeList }
        }
        MouseArea {
            id: crossArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: cross.clicked()
        }
    }

    // Column of the center's bottom row: label above its switch, equal widths
    component Toggle: ColumnLayout {
        id: toggle
        property string name
        property string label
        property bool checked: false
        signal toggled
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        spacing: FiliTheme.space1
        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: toggle.label
            color: FiliTheme.brume
            font { family: FiliTheme.font; pixelSize: FiliTheme.sizeList }
        }
        PanelSwitch {
            objectName: toggle.name
            Layout.alignment: Qt.AlignHCenter
            checked: toggle.checked
            onToggled: toggle.toggled()
        }
    }

    // fili-notification-center: click = copy the text, cross or right click = remove, Escape or click on a window = close.
    // Keyboard (like the fili-panel): ↑/↓ or Tab from item to item, Enter = copy, Delete = remove, ←/→ = neighbouring panel.
    // Window the size of the panel (no full-screen layer); click elsewhere: the focus leaves, the center closes.
    PanelWindow {
        id: centerWin
        visible: notifs.centerOpen && !FiliTheme.testing
        anchors { top: true; right: true }
        margins { top: 12; right: 12 }
        implicitWidth: centerCard.width
        implicitHeight: centerCard.height
        exclusionMode: ExclusionMode.Normal
        exclusiveZone: 0
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "fili-notification-center"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
        color: "transparent"

        Rectangle {
            id: centerCard
            width: 380
            height: Math.min((centerWin.screen?.height ?? 800) - FiliTheme.barMargin("top") - FiliTheme.barMargin("bottom") - 24, col.implicitHeight + 28)
            color: FiliTheme.nuit
            radius: FiliTheme.radiusWindow
            border { width: 1; color: FiliTheme.nuit4 }
            focus: true
            Keys.onEscapePressed: notifs.centerOpen = false
            Keys.onUpPressed: FiliPanel.moveFocus(centerCard, Window.activeFocusItem, false)
            Keys.onDownPressed: FiliPanel.moveFocus(centerCard, Window.activeFocusItem, true)
            Keys.onTabPressed: FiliPanel.moveFocus(centerCard, Window.activeFocusItem, true)
            Keys.onBacktabPressed: FiliPanel.moveFocus(centerCard, Window.activeFocusItem, false)
            Keys.onLeftPressed: FiliPanel.step(-1)
            Keys.onRightPressed: FiliPanel.step(1)
            // Focus received on opening then lost (click on a window): close
            property bool held: false
            Window.onActiveChanged: {
                if (Window.active)
                    held = true;
                else if (held)
                    notifs.centerOpen = false;
            }
            Connections {
                target: notifs
                function onCenterOpenChanged() {
                    centerCard.held = false;
                    if (notifs.centerOpen && FiliShell.keyNav)
                        Qt.callLater(() => FiliPanel.focusFirst(centerCard));
                }
            }

            ColumnLayout {
                id: col
                anchors { fill: parent; margins: FiliTheme.space5 }
                spacing: FiliTheme.space2
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        Layout.fillWidth: true
                        text: FiliI18n.tr("Notifications") + (notifs.dnd ? "  ·  " + FiliI18n.tr("do not disturb") : "")
                        color: FiliTheme.voile
                        font { family: FiliTheme.font; pixelSize: FiliTheme.size; weight: FiliTheme.weightAccent }
                    }
                    Text {
                        text: FiliI18n.tr("Clear")
                        visible: notifs.history.length > 0
                        color: FiliTheme.ardoise
                        font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                        MouseArea { anchors.fill: parent; onClicked: notifs.history = [] }
                        activeFocusOnTab: true
                        Keys.onReturnPressed: notifs.history = []
                        Keys.onSpacePressed: notifs.history = []
                        FocusRing { gap: 4 }
                    }
                }
                Text {
                    visible: notifs.history.length === 0
                    text: FiliI18n.tr("No notifications")
                    color: FiliTheme.ardoise
                    font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                }
                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    implicitHeight: contentHeight
                    clip: true
                    spacing: FiliTheme.space2
                    boundsBehavior: Flickable.StopAtBounds
                    model: notifs.history
                    KineticScroll {}
                    delegate: Rectangle {
                        id: item
                        required property var modelData
                        required property int index
                        width: ListView.view.width
                        implicitHeight: Math.max(entry.implicitHeight, 32) + 16
                        radius: FiliTheme.radiusControl
                        color: hov.containsMouse ? FiliTheme.nuit3 : "transparent"
                        // Keyboard: Enter or Space = copy (like the click), Delete = remove; the list follows the focus
                        objectName: "center-item"
                        activeFocusOnTab: true
                        onActiveFocusChanged: if (activeFocus) ListView.view.positionViewAtIndex(index, ListView.Contain)
                        Keys.onReturnPressed: notifs.copy(modelData)
                        Keys.onSpacePressed: notifs.copy(modelData)
                        Keys.onDeletePressed: notifs.history = notifs.history.filter(x => x !== item.modelData)
                        FocusRing {}
                        RowLayout {
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: FiliTheme.space2; rightMargin: 32 }
                            spacing: FiliTheme.space2
                            // Icon of the app or image of the notification (empty: a discreet square keeps the alignment)
                            IconImage {
                                implicitSize: 32
                                Layout.alignment: Qt.AlignTop
                                source: item.modelData.icon
                                visible: item.modelData.icon !== ""
                            }
                            AiBadge {
                                visible: item.modelData.icon === "" && item.modelData.ai === true
                                Layout.alignment: Qt.AlignTop
                            }
                            Rectangle {
                                visible: item.modelData.icon === "" && item.modelData.ai !== true
                                implicitWidth: 32
                                implicitHeight: 32
                                Layout.alignment: Qt.AlignTop
                                radius: FiliTheme.radiusControl
                                color: FiliTheme.nuit3
                                Text {
                                    anchors.centerIn: parent
                                    text: ""
                                    color: FiliTheme.ardoise
                                    font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                                }
                            }
                            ColumnLayout {
                                id: entry
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    Layout.fillWidth: true
                                    text: item.modelData.app + "  ·  " + FiliI18n.locale.toString(item.modelData.time, "HH:mm")
                                    color: FiliTheme.ardoise
                                    font { family: FiliTheme.font; pixelSize: FiliTheme.sizeList }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: item.modelData.summary
                                    elide: Text.ElideRight
                                    color: FiliTheme.brume
                                    font { family: FiliTheme.font; pixelSize: FiliTheme.size; weight: FiliTheme.weightAccent }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    visible: text !== ""
                                    text: item.modelData.body.replace(/<[^>]*>/g, "")
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                    color: FiliTheme.brume2
                                    font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                                }
                            }
                        }
                        MouseArea {
                            id: hov
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: m => {
                                const h = parent.modelData;
                                if (m.button === Qt.RightButton)
                                    notifs.history = notifs.history.filter(x => x !== h);
                                else
                                    notifs.copy(h);
                            }
                        }
                        CloseCross {
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter; rightMargin: FiliTheme.space2 }
                            visible: hov.containsMouse || hovered
                            onClicked: notifs.history = notifs.history.filter(x => x !== parent.modelData)
                        }
                    }
                }
                // Settings: under the notifications, separated by a line
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 1
                    color: FiliTheme.nuit4
                }
                // Two rows of two switches: when to stay quiet, then the sounds (FiliSound)
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: FiliTheme.space2
                    rowSpacing: FiliTheme.space2
                    Toggle {
                        name: "center-dnd"
                        label: FiliI18n.tr("Silent")
                        checked: notifs.dnd
                        onToggled: notifs.dnd = !notifs.dnd
                    }
                    Toggle {
                        name: "center-fullscreen"
                        label: FiliI18n.tr("Silent in fullscreen")
                        checked: notifs.quietFullscreen
                        onToggled: notifs.setQuietFullscreen(!checked)
                    }
                    Toggle {
                        name: "sound-notify"
                        label: FiliI18n.tr("Alert sound")
                        checked: FiliSound.notify
                        onToggled: FiliSound.set("notify", !checked)
                    }
                    Toggle {
                        name: "sound-plug"
                        label: FiliI18n.tr("Charger sound")
                        checked: FiliSound.plug
                        onToggled: FiliSound.set("plug", !checked)
                    }
                }
            }
        }
    }
}
