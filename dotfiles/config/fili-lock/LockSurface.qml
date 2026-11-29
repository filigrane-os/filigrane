// Content of the lock screen on one screen: wallpaper, clock, password field (FiliTextField of the kit, eye to reveal),
// current keyboard layout (a click goes to the next), Filigrane logo at the bottom
import QtQuick
import Quickshell
import Fili.UI
import qs

Rectangle {
    id: surface
    color: FiliTheme.background
    readonly property var root: LockState
    // Readable whatever the wallpaper: a light veil on the whole picture, and under the text (centre block, logo)
    // a band dense enough for 4.5:1 with text_secondary even on a white wallpaper (checked by check-fili-lock.sh)
    readonly property real veil: 0.35
    readonly property real band: 0.85
    // The band is dense from this far above the clock
    readonly property int margin: FiliTheme.space6

    Connections {
        target: LockState
        function onFailed() {
            field.text = "";
            field.focusField();
        }
    }

    Image {
        anchors.fill: parent
        source: root.wallpaper ? "file://" + root.wallpaper : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        smooth: false
    }
    // Darkens the wallpaper (no blur: software rendering)
    Rectangle {
        anchors.fill: parent
        color: FiliTheme.background
        opacity: surface.veil
    }
    // Darker and darker from the top of the screen down to just above the clock, then dense down to the bottom
    // (centre block and logo): one continuous gradient, no visible band
    Rectangle {
        id: band
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.rgba(FiliTheme.background.r, FiliTheme.background.g, FiliTheme.background.b, 0) }
            GradientStop { position: Math.max(0, Math.min(1, (block.y - surface.margin) / band.height)); color: Qt.rgba(FiliTheme.background.r, FiliTheme.background.g, FiliTheme.background.b, surface.band) }
            GradientStop { position: 1; color: Qt.rgba(FiliTheme.background.r, FiliTheme.background.g, FiliTheme.background.b, surface.band) }
        }
    }

    Column {
        id: block
        anchors.centerIn: parent
        spacing: FiliTheme.space3

        Text {
            id: clock
            anchors.horizontalCenter: parent.horizontalCenter
            color: FiliTheme.text
            font.family: FiliTheme.font
            font.pixelSize: 56
            font.weight: Font.Light
            text: Qt.formatTime(new Date(), "HH:mm")
            Timer {
                interval: 1000
                running: true
                repeat: true
                onTriggered: {
                    clock.text = Qt.formatTime(new Date(), "HH:mm");
                    date.text = new Date().toLocaleDateString(Qt.locale(root.locale), "dddd d MMMM");
                }
            }
        }
        Text {
            id: date
            anchors.horizontalCenter: parent.horizontalCenter
            color: FiliTheme.textSecondary
            font.family: FiliTheme.font
            font.pixelSize: FiliTheme.size
            text: new Date().toLocaleDateString(Qt.locale(root.locale), "dddd d MMMM")
        }

        Item {
            width: 1
            height: FiliTheme.space5
        }

        FiliTextField {
            id: field
            anchors.horizontalCenter: parent.horizontalCenter
            width: 280
            secret: true
            placeholder: root.checking ? root.tr("Checking…") : root.tr("Password")
            readOnly: root.checking
            // Integrated in the wallpaper: no background, a neutral border (no accent on focus, no red on error: the
            // error is said in words below)
            color: "transparent"
            border.color: Qt.rgba(FiliTheme.text.r, FiliTheme.text.g, FiliTheme.text.b, 0.35)
            onTextEdited: root.error = ""
            onAccepted: root.submit(text)
            Keys.onEscapePressed: {
                text = "";
                root.error = "";
            }
            Component.onCompleted: focusField()
        }

        // Error, said in words (not only by the red border)
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            height: 18
            color: FiliTheme.danger
            font.family: FiliTheme.font
            font.pixelSize: FiliTheme.sizeList
            text: root.error
        }

        // How to switch the keyboard layout, then the current one, discreet (a click on it also goes to the next one)
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.layouts.length > 1
            color: FiliTheme.textSecondary
            font.family: FiliTheme.font
            font.pixelSize: FiliTheme.sizeLabel
            text: root.tr("Mod+Alt+Space switches the keyboard layout")
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.layouts.length > 1
            color: layoutArea.containsMouse ? FiliTheme.text : FiliTheme.textSecondary
            font.family: FiliTheme.font
            font.pixelSize: FiliTheme.sizeLabel
            text: root.layouts[root.layout] ?? ""
            MouseArea {
                id: layoutArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    root.selectLayout("next");
                    field.focusField();
                }
            }
        }
    }

    // Filigrane logo (brand/, linked into ~/.local/share/filigrane by bootstrap.sh): stacked version (name under the veils) for a dark background
    Image {
        id: logo
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 32
        height: 72
        sourceSize.height: 72
        fillMode: Image.PreserveAspectFit
        source: "file://" + Quickshell.env("HOME") + "/.local/share/filigrane/filigrane-empile-sombre.svg"
    }
}
