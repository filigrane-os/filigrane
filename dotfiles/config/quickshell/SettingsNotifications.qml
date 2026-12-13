// Settings page "Notifications" (fili-settings): the general switches, then one line per application or system message
// that notifies (shown or not, which sound). Sounds and choices live in FiliSound; own sounds: the user's folder.
import QtQuick
import QtQuick.Layouts
import qs.controls

ColumnLayout {
    id: view
    spacing: FiliTheme.space1
    Component.onCompleted: FiliSound.refresh()

    function openFolder() {
        FiliTheme.run("mkdir -p '" + FiliSound.userDir + "' && xdg-open '" + FiliSound.userDir + "'");
    }
    // Choosing a sound plays it
    function chooseDefault(id) {
        FiliSound.setDefault(id);
        FiliSound.play(id);
    }
    function chooseFor(app, id) {
        FiliSound.setApp(app, "sound", id);
        if (id !== "none")
            FiliSound.play(id || FiliSound.defaultSound);
    }

    component Option: RowLayout {
        id: option
        property alias name: toggle.objectName
        property alias label: caption.text
        property alias checked: toggle.checked
        signal toggled
        Layout.fillWidth: true
        spacing: FiliTheme.space2
        Text {
            id: caption
            Layout.fillWidth: true
            elide: Text.ElideRight
            color: FiliTheme.brume
            font { family: FiliTheme.font; pixelSize: FiliTheme.size }
        }
        PanelSwitch {
            id: toggle
            Accessible.name: option.label
            onToggled: option.toggled()
        }
    }

    Text {
        text: FiliI18n.tr("Notifications")
        color: FiliTheme.voile
        font { family: FiliTheme.font; pixelSize: FiliTheme.size; weight: FiliTheme.weightAccent }
    }

    PanelSection { divided: false; text: FiliI18n.tr("GENERAL") }
    Option {
        name: "dnd"
        label: FiliI18n.tr("Do not disturb")
        checked: FiliNotification.dnd
        onToggled: FiliNotification.dnd = !FiliNotification.dnd
    }
    Option {
        name: "fullscreen"
        label: FiliI18n.tr("Silent in full screen")
        checked: FiliNotification.quietFullscreen
        onToggled: FiliNotification.setQuietFullscreen(!FiliNotification.quietFullscreen)
    }
    Option {
        name: "alert-sound"
        label: FiliI18n.tr("Alert sound")
        checked: FiliSound.notify
        onToggled: FiliSound.set("notify", !FiliSound.notify)
    }
    Option {
        name: "charger-sound"
        label: FiliI18n.tr("Charger sound")
        checked: FiliSound.plug
        onToggled: FiliSound.set("plug", !FiliSound.plug)
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: FiliTheme.space2
        Text {
            Layout.fillWidth: true
            elide: Text.ElideRight
            text: FiliI18n.tr("Default sound")
            color: FiliTheme.brume
            font { family: FiliTheme.font; pixelSize: FiliTheme.size }
        }
        PanelSelect {
            objectName: "default-sound"
            Layout.preferredWidth: 160
            model: FiliSound.sounds
            current: FiliSound.defaultSound
            placeholder: FiliSound.label(FiliSound.defaultSound)
            onPicked: value => view.chooseDefault(value)
        }
        PanelButton {
            objectName: "play-default"
            Layout.fillWidth: false
            Layout.preferredWidth: 80
            label: FiliI18n.tr("Play")
            onClicked: FiliSound.play(FiliSound.defaultSound)
        }
    }
    PanelButton {
        objectName: "open-sounds"
        label: FiliI18n.tr("Add your own sounds (opens their folder)")
        onClicked: view.openFolder()
    }

    component Sender: RowLayout {
        id: row
        required property string modelData
        objectName: "app-" + modelData
        readonly property bool on: FiliSound.enabledFor(modelData)
        Layout.fillWidth: true
        spacing: FiliTheme.space2
        Text {
            Layout.fillWidth: true
            elide: Text.ElideRight
            text: FiliSound.title(row.modelData)
            color: row.on ? FiliTheme.brume : FiliTheme.ardoise
            font { family: FiliTheme.font; pixelSize: FiliTheme.size }
        }
        PanelSelect {
            objectName: "sound-of-" + row.modelData
            Layout.preferredWidth: 160
            enabled: row.on
            opacity: row.on ? 1 : 0.4
            model: [{ value: "", label: FiliI18n.tr("Default") }, { value: "none", label: FiliI18n.tr("No sound") }].concat(FiliSound.sounds)
            current: FiliSound.silentApps.indexOf(row.modelData) >= 0 && !FiliSound.chosenFor(row.modelData) ? "none" : FiliSound.chosenFor(row.modelData)
            onPicked: value => view.chooseFor(row.modelData, value)
        }
        PanelSwitch {
            objectName: "enable-" + row.modelData
            Accessible.name: FiliSound.title(row.modelData)
            checked: row.on
            switchable: !FiliSound.locked(row.modelData)
            onToggled: FiliSound.setApp(row.modelData, "enabled", !row.on)
        }
    }

    PanelSection { text: FiliI18n.tr("APPLICATIONS") }
    Text {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: FiliI18n.tr("An application turned off shows no notification and plays no sound.")
        color: FiliTheme.brume2
        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
    }
    Repeater {
        model: FiliSound.listOf("apps")
        Sender {}
    }
    PanelSection { text: FiliI18n.tr("SYSTEM") }
    Repeater {
        model: FiliSound.listOf("system")
        Sender {}
    }
}
