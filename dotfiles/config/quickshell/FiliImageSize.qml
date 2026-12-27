// The size written in an image file. The implicit size of an Image is right only as it loads: a drawing is rendered at the
// density the window has then (rounded up before it is shown, 2 for 1.75) and divided by the one it has now. So it is
// taken at the load, and never from the shared cache, which may hold a rendering for another density.
import QtQuick

Image {
    id: i
    property size natural: Qt.size(0, 0)
    // The sourceSize to draw it with: a drawing is rendered for the screen, a picture (NAME@2x.png) keeps all its pixels
    readonly property var asked: /\.svg$/i.test(source) ? natural : undefined
    function measure() {
        natural = status === Image.Ready ? Qt.size(Math.round(implicitWidth), Math.round(implicitHeight)) : Qt.size(0, 0);
    }
    visible: false
    cache: false
    onStatusChanged: measure()
    onSourceSizeChanged: measure()
}
