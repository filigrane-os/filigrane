// fili-force-quit: "Force Quit Applications" window in the middle of the screen, like Cmd+Option+Esc on the Mac
// (Mod+Alt+Escape, `fili-force-quit`, `fili-shell forcequit`). Its own short-lived Quickshell instance
// (quickshell -p ~/.config/fili-force-quit), started by ~/.local/bin/fili-force-quit at a high priority, apart from the
// fili-shell: when the fili-shell or an application freezes the desktop, this one still opens, lists the applications
// from niri (those that no longer respond first) and kills the one chosen. Software rendering (no GPU state shared with a frozen application), overlay layer
// above everything but the lock screen, keyboard taken.
// ↑ ↓ choose, Enter or "Force Quit" asks to confirm, Enter again kills the process (SIGKILL, like the Mac: unsaved
// changes are lost); Escape cancels the confirmation, then closes. The process quits once the window closes.
//@ pragma Env QT_QUICK_BACKEND=software
//@ pragma Env QSG_RENDER_LOOP=basic
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs

ShellRoot {
    id: root
    settings.watchFiles: false
    readonly property var fq: ForceQuit

    Connections {
        target: ForceQuit
        function onClosed() {
            quit.start();
        }
    }
    // Lets the kill leave first
    Timer {
        id: quit
        interval: 50
        onTriggered: Qt.quit()
    }

    PanelWindow {
        id: win
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "fili-force-quit"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        color: "#99101419"

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: fq.close()
        }
        FocusScope {
            anchors.fill: parent
            focus: true
            Keys.onEscapePressed: fq.back()
            Keys.onUpPressed: fq.move(-1)
            Keys.onDownPressed: fq.move(1)
            Keys.onReturnPressed: fq.enter()
            Keys.onEnterPressed: fq.enter()

            Rectangle {
                anchors.centerIn: parent
                width: 440
                height: col.implicitHeight + 2 * 20
                color: fq.nuit
                border { color: fq.border; width: 1 }
                radius: 10
                MouseArea { anchors.fill: parent }

                ColumnLayout {
                    id: col
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 20 }
                    spacing: 12

                    Text {
                        Layout.fillWidth: true
                        text: fq.tr("Force Quit Applications")
                        color: fq.brume
                        elide: Text.ElideRight
                        font { family: fq.font; pixelSize: 14; weight: Font.DemiBold }
                    }
                    Text {
                        Layout.fillWidth: true
                        text: fq.tr("If an application doesn't respond for a while, select its name and click Force Quit.")
                        color: fq.brume2
                        wrapMode: Text.WordWrap
                        font { family: fq.font; pixelSize: 13 }
                    }

                    // List of the applications
                    Rectangle {
                        Layout.fillWidth: true
                        visible: fq.apps.length > 0
                        implicitHeight: Math.min(fq.apps.length, 9) * 32 + 2
                        color: fq.nuitProfond
                        border { color: fq.border; width: 1 }
                        radius: 6
                        clip: true
                        ListView {
                            id: list
                            objectName: "forcequit-list"
                            anchors { fill: parent; margins: 1 }
                            model: fq.apps
                            currentIndex: fq.current
                            boundsBehavior: Flickable.StopAtBounds
                            onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                            delegate: Rectangle {
                                id: row
                                required property var modelData
                                required property int index
                                readonly property bool selected: index === fq.current
                                width: list.width
                                height: 32
                                color: selected ? Qt.alpha(fq.voile, 0.22) : rowArea.containsMouse ? fq.nuit3 : "transparent"
                                RowLayout {
                                    anchors { fill: parent; leftMargin: 8; rightMargin: 12 }
                                    spacing: 8
                                    Image {
                                        Layout.preferredWidth: 20
                                        Layout.preferredHeight: 20
                                        sourceSize: Qt.size(20, 20)
                                        fillMode: Image.PreserveAspectFit
                                        asynchronous: true
                                        source: row.modelData.shell ? "file://" + Quickshell.env("HOME") + "/.local/share/filigrane/filigrane-" + (fq.light ? "couleur" : "sombre") + ".svg" : row.modelData.icon
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: row.modelData.name
                                        color: fq.brume
                                        elide: Text.ElideRight
                                        font { family: fq.font; pixelSize: 14 }
                                    }
                                    Text {
                                        Layout.maximumWidth: 220
                                        text: row.modelData.detail
                                        visible: text !== ""
                                        color: row.modelData.hung ? fq.cendre : fq.brume2
                                        elide: Text.ElideRight
                                        font { family: fq.font; pixelSize: 12 }
                                    }
                                }
                                MouseArea {
                                    id: rowArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: if (fq.confirming === null) fq.select(row.index)
                                    onDoubleClicked: if (fq.confirming === null) fq.ask(row.index)
                                }
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: fq.apps.length === 0
                        text: fq.tr("No application is running.")
                        color: fq.brume2
                        font { family: fq.font; pixelSize: 13 }
                    }

                    // Confirmation, above the buttons
                    Text {
                        Layout.fillWidth: true
                        visible: fq.confirming !== null
                        text: fq.confirming ? fq.tr("Do you want to force “%1” to quit? Its unsaved changes will be lost.", fq.confirming.name) : ""
                        color: fq.cendre
                        wrapMode: Text.WordWrap
                        font { family: fq.font; pixelSize: 13 }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Item { Layout.fillWidth: true }
                        Button {
                            label: fq.tr("Cancel")
                            onClicked: fq.back()
                        }
                        Button {
                            label: fq.tr("Force Quit")
                            primary: true
                            dim: fq.apps.length === 0
                            onClicked: fq.enter()
                        }
                    }
                }
            }
        }
    }

    component Button: Rectangle {
        id: btn
        property string label
        property bool primary: false
        property bool dim: false
        signal clicked()
        implicitWidth: Math.max(110, txt.implicitWidth + 24)
        implicitHeight: 30
        radius: 6
        color: area.containsMouse ? fq.nuit3 : "transparent"
        border { color: primary ? fq.voile : fq.border; width: 1 }
        Text {
            id: txt
            anchors.centerIn: parent
            text: btn.label
            color: btn.dim ? fq.brume2 : btn.primary ? fq.voile : fq.brume
            font { family: fq.font; pixelSize: 14 }
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            onClicked: btn.clicked()
        }
    }
}
