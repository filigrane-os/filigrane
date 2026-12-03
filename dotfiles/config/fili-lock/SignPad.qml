// Grid of 3 x 3 dots on which a sign is drawn (fili-lock-auth): dots numbered 1 to 9 from the top left, 4 to 9
// distinct dots. Two ways to draw, for a trackpad as for a mouse: press on a dot, drag over the others, release; or
// click a dot, move over the others without pressing, click again to end. A dot is taken when the pointer passes over
// it. Plain QtQuick, colours given by the host: used by fili-lock (Fili.UI theme) and by Settings > Lock Screen
// (fili-shell theme, loaded from ~/.config/fili-lock). No animation, no effect (software rendering).
import QtQuick

Item {
    id: pad
    // Colours of the host
    property color dotColor: "#a9b8c8"
    property color lineColor: "#9dbbd6"
    property color errorColor: "#c98f93"
    // The last sign was refused: the drawing stays, in errorColor, until the next one starts
    property bool error: false
    property bool enabled: true
    // Distance between two dots
    property int step: 64
    // Dots taken, in order (1-9), and where the pointer is while drawing
    property var dots: []
    property bool drawing: false
    property point pointer: Qt.point(0, 0)
    // A drag added at least one dot: the release ends the sign (otherwise the next click does)
    property bool dragged: false
    // Ended with 4 to 9 dots (a string of digits) / with fewer
    signal drawn(string sign)
    signal tooShort()

    implicitWidth: step * 3
    implicitHeight: step * 3

    function center(d) {
        return Qt.point(((d - 1) % 3 + 0.5) * step, (Math.floor((d - 1) / 3) + 0.5) * step);
    }
    // Dot under a point (0 = none): within a third of a step of its centre, so that a diagonal does not take a neighbour
    function dotAt(x, y) {
        const c = Math.floor(x / step), r = Math.floor(y / step);
        if (c < 0 || c > 2 || r < 0 || r > 2)
            return 0;
        const d = r * 3 + c + 1, p = center(d);
        return Math.hypot(x - p.x, y - p.y) <= step / 3 ? d : 0;
    }
    function reset() {
        dots = [];
        drawing = false;
        dragged = false;
        error = false;
    }
    function take(x, y) {
        pointer = Qt.point(x, y);
        const d = dotAt(x, y);
        if (d > 0 && dots.indexOf(d) < 0) {
            dots = dots.concat([d]);
            return true;
        }
        return false;
    }
    function finish() {
        drawing = false;
        idle.stop();
        if (dots.length >= 4)
            drawn(dots.join(""));
        else {
            dots = [];
            tooShort();
        }
    }

    // Segments between the dots taken, then from the last one to the pointer while drawing
    Repeater {
        model: Math.max(0, pad.dots.length - 1 + (pad.drawing ? 1 : 0))
        Rectangle {
            readonly property point a: pad.center(pad.dots[index])
            readonly property point b: index + 1 < pad.dots.length ? pad.center(pad.dots[index + 1]) : pad.pointer
            x: a.x
            y: a.y - height / 2
            width: Math.hypot(b.x - a.x, b.y - a.y)
            height: 3
            radius: 1.5
            color: pad.error ? pad.errorColor : pad.lineColor
            transformOrigin: Item.Left
            rotation: Math.atan2(b.y - a.y, b.x - a.x) * 180 / Math.PI
        }
    }
    Repeater {
        model: 9
        Rectangle {
            readonly property int dot: index + 1
            readonly property bool taken: pad.dots.indexOf(dot) >= 0
            readonly property point p: pad.center(dot)
            x: p.x - width / 2
            y: p.y - height / 2
            width: taken ? 18 : 12
            height: width
            radius: width / 2
            color: taken ? (pad.error ? pad.errorColor : pad.lineColor) : "transparent"
            border.width: taken ? 0 : 1.5
            border.color: pad.dotColor
            opacity: pad.enabled ? 1 : 0.4
        }
    }

    // Click mode left alone: forgotten after a while
    Timer {
        id: idle
        interval: 6000
        onTriggered: pad.reset()
    }
    MouseArea {
        anchors.fill: parent
        enabled: pad.enabled
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: mouse => {
            if (pad.drawing && !pad.dragged) {
                // Click mode: this click ends the sign (passing over a last dot on the way)
                pad.take(mouse.x, mouse.y);
                pad.finish();
                return;
            }
            const d = pad.dotAt(mouse.x, mouse.y);
            if (d === 0)
                return;
            pad.error = false;
            pad.dots = [d];
            pad.pointer = Qt.point(mouse.x, mouse.y);
            pad.dragged = false;
            pad.drawing = true;
            idle.restart();
        }
        onPositionChanged: mouse => {
            if (!pad.drawing)
                return;
            if (pad.take(mouse.x, mouse.y)) {
                idle.restart();
                if (pressed)
                    pad.dragged = true;
            }
        }
        onReleased: {
            if (pad.drawing && pad.dragged)
                pad.finish();
        }
    }
}
