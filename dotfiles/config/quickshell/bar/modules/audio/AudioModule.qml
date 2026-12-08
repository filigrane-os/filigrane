// Audio output: click = sound panel, middle click = mute, wheel = volume, right click = menu (mixer, mute)
import QtQuick
import Quickshell.Services.Pipewire
import qs
import qs.bar

BarItem {
    objectName: "volume"
    panel: "audio"
    panelSource: Qt.resolvedUrl("AudioPanel.qml")
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var source: Pipewire.defaultAudioSource
    readonly property var audio: sink?.audio ?? null
    readonly property int vol: audio ? Math.round(audio.volume * 100) : 0
    readonly property string kind: FiliTheme.sinkGlyph(sink?.properties)
    PwObjectTracker { objects: [sink, source] }
    // No output (no sound card, PipeWire down): the icon stays, dimmed, and says the sound is unavailable
    text: !audio ? "\uf026 " + FiliI18n.tr("unavailable") : (kind || (audio.muted ? "" : vol < 34 ? "" : vol < 67 ? "" : ""))
        + (audio.muted ? " " + FiliI18n.tr("muted") : " " + vol + "%")
    color: !audio || audio.muted ? FiliTheme.barMuted : FiliTheme.barText
    tip: !audio ? { title: FiliI18n.tr("Sound unavailable"), rows: [[FiliI18n.tr("Output"), FiliI18n.tr("no audio device")]], hint: FiliI18n.tr("click: sound panel · right click: menu") } : {
        title: audio.muted ? FiliI18n.tr("Sound muted") : FiliI18n.tr("Sound"),
        rows: [[FiliI18n.tr("Output"), sink.description || sink.nickname || sink.name], [FiliI18n.tr("Volume"), vol + " %"],
               [FiliI18n.tr("Input"), source ? (source.description || source.name) : ""]].filter(r => r[1]),
        hint: FiliI18n.tr("click: sound panel · middle click: mute · wheel: volume · right click: menu")
    }
    hover.onLeftClicked: togglePanel()
    hover.onMiddleClicked: if (audio) audio.muted = !audio.muted
    hover.onWheelUp: if (audio) audio.volume = Math.min(1, audio.volume + 0.03)
    hover.onWheelDown: if (audio) audio.volume = Math.max(0, audio.volume - 0.03)
    hover.onRightClicked: contextMenu([{ glyph: "\uf08e", text: FiliI18n.tr("Open the mixer"), cmd: FiliTheme.bin + "/bar-tui wiremix --tab output", app: true },
                                       { glyph: "\uf026", text: audio?.muted ? FiliI18n.tr("Unmute") : FiliI18n.tr("Mute"), run: () => { if (audio) audio.muted = !audio.muted; } },
                                       { glyph: "\uf013", text: FiliI18n.tr("Sound settings…"), cmd: FiliTheme.bin + "/bar-tui sound-tune" }])
}
