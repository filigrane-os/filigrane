// One ornament of the theme in use ([decor] of its file): `slot` names it (FiliTheme.decor), nothing is drawn without it.
// Natural size, or repeated over the width with `tiled`. It never takes the pointer. Drawn at the density of the screen: a
// first image measures the file, the others are rendered at that size.
import QtQuick

Item {
    id: o
    property string slot
    property bool tiled: false
    // Only complete copies of the image, spread evenly over the width: figures, that must not be cut
    property bool whole: false
    readonly property url file: FiliTheme.decor[slot] || ""
    readonly property bool present: file != "" && natural.width > 0
    readonly property alias natural: probe.natural
    // `<slot>_slice`: the two ends of the image, drawn over the ends of the repeated part. Their middle hides its cut, so the
    // strip can taper off instead of stopping dead
    readonly property int slice: tiled && FiliTheme.decor[slot + "_slice"] || 0
    // Pixels per unit of the image as drawn: Screen.devicePixelRatio is rounded up under Wayland, so it is measured on a cut
    readonly property real ratio: cut.implicitWidth > 0 ? cut.sourceClipRect.width / cut.implicitWidth : 1
    readonly property int copies: whole && natural.width > 0 ? Math.floor(width / natural.width) : 0

    visible: present
    implicitWidth: natural.width
    implicitHeight: natural.height
    FiliImageSize { id: probe; source: o.file }
    Image {
        anchors.fill: parent
        visible: !o.tiled && !o.whole
        source: o.present && visible ? o.file : ""
        sourceSize: probe.asked
        fillMode: Image.PreserveAspectFit
        horizontalAlignment: Image.AlignLeft
        verticalAlignment: Image.AlignTop
    }
    Repeater {
        model: o.present ? o.copies : 0
        Image {
            required property int index
            x: Math.round((index + 0.5) * o.width / o.copies - width / 2)
            source: o.file
            sourceSize: probe.asked
        }
    }
    Image { id: cut; visible: false; source: o.present && o.tiled ? o.file : ""; sourceSize: probe.asked; sourceClipRect: Qt.rect(0, 0, o.natural.width, o.natural.height) }
    // The repeated part, then the left and the right end. Side by side copies and not Image.Tile, which the software
    // renderer draws at half size for a picture named @2x
    Repeater {
        model: cut.status !== Image.Ready || !o.tiled || o.whole ? 0 : !o.slice ? 1 : o.width >= 2 * o.slice ? 3 : 0
        Item {
            id: part
            required property int index
            readonly property real from: [o.slice, 0, o.natural.width - o.slice][index]
            readonly property real span: index === 0 ? o.natural.width - 2 * o.slice : o.slice
            x: [o.slice / 2, 0, o.width - o.slice][index]
            width: index === 0 ? o.width - o.slice : o.slice
            height: o.natural.height
            clip: index === 0
            Repeater {
                model: part.span > 0 ? Math.ceil(part.width / part.span) : 0
                Image {
                    required property int index
                    x: index * part.span
                    width: part.span
                    height: part.height
                    source: o.file
                    sourceSize: probe.asked
                    sourceClipRect: Qt.rect(Math.round(part.from * o.ratio), 0, Math.round(part.span * o.ratio), Math.round(part.height * o.ratio))
                }
            }
        }
    }
}
