// Container of the parts of a fili-bar module: side by side on a top or bottom bar, stacked on a left or right one
import QtQuick
import qs

Grid {
    flow: Grid.LeftToRight
    columns: FiliTheme.barVertical ? 1 : 1000
    horizontalItemAlignment: Grid.AlignHCenter
    verticalItemAlignment: Grid.AlignVCenter
    // A positioner keeps its last size when all its children turn invisible (a module in the folded drawer): sized
    // on the visible children only, so a hidden module leaves no gap and the bar measures its real width
    width: visibleChildren.length > 0 ? implicitWidth : 0
    height: visibleChildren.length > 0 ? implicitHeight : 0
}
