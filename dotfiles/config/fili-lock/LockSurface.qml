// Content of the lock screen on one screen: wallpaper, clock, the sign grid when a sign is set (SignPad), password field
// (FiliTextField of the kit, eye to reveal), what else unlocks (sign, fingerprint) or why only the password does,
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

    // A new screen (docked after a resume) gets a new surface: the state is read again for it
    Component.onCompleted: LockState.refreshAuth()

    Connections {
        target: LockState
        function onFailed() {
            field.text = "";
            field.focusField();
            shake.restart();
        }
        function onSignRefused() {
            pad.error = true;
            field.focusField();
        }
    }

    Image {
        anchors.fill: parent
        source: root.wallpaper ? "file://" + root.wallpaper : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        smooth: false
        // Decoded at the screen size: a 12 MP photo at full size slowed the start past the 3 s after which
        // ~/.local/bin/lock falls back to swaylock
        sourceSize: Qt.size(surface.width, surface.height)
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

        // Sign (fili-lock-auth): the keyboard stays in the password field meanwhile
        SignPad {
            id: pad
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.signOn
            enabled: !root.signChecking && !root.checking
            dotColor: FiliTheme.textSecondary
            lineColor: FiliTheme.accentColor
            errorColor: FiliTheme.danger
            onDrawn: sign => {
                root.checkSign(sign);
                field.focusField();
            }
            onTooShort: {
                root.error = root.tr("A sign joins at least 4 dots");
                field.focusField();
            }
        }
        Item {
            width: 1
            height: FiliTheme.space3
            visible: root.signOn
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
            onTextEdited: {
                root.error = "";
                pad.reset();
            }
            onAccepted: root.submit(text)
            Keys.onEscapePressed: {
                text = "";
                root.error = "";
            }
            Component.onCompleted: focusField()
            // Wrong password: the field shakes side to side, like the Mac OS X login window (a translation, so the
            // centring anchor stays)
            transform: Translate { id: nudge }
            SequentialAnimation {
                id: shake
                NumberAnimation { target: nudge; property: "x"; to: -12; duration: 50; easing.type: Easing.OutQuad }
                NumberAnimation { target: nudge; property: "x"; to: 12; duration: 80; easing.type: Easing.InOutQuad }
                NumberAnimation { target: nudge; property: "x"; to: -8; duration: 70; easing.type: Easing.InOutQuad }
                NumberAnimation { target: nudge; property: "x"; to: 8; duration: 70; easing.type: Easing.InOutQuad }
                NumberAnimation { target: nudge; property: "x"; to: -4; duration: 60; easing.type: Easing.InOutQuad }
                NumberAnimation { target: nudge; property: "x"; to: 0; duration: 50; easing.type: Easing.InQuad }
            }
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

        // What else unlocks, or why only the password does now
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.hint !== ""
            color: FiliTheme.textSecondary
            font.family: FiliTheme.font
            font.pixelSize: FiliTheme.sizeLabel
            text: root.hint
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
