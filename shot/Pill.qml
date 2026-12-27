import QtQuick

import "../themes"
import "../palette"

// pill over the frame: surface with an outline, content in a row, centered. Clicks on it do not reach the frame below
Rectangle {
    readonly property var pal: PaletteState.of("shot", Theme)
    default property alias content: row.data
    property alias spacing: row.spacing
    property real pad: 10

    width: row.width + pad * 2
    height: 56
    radius: height / 2
    color: pal.surfaceHi
    border.width: 1
    border.color: pal.line

    MouseArea { anchors.fill: parent }
    Row { id: row; anchors.centerIn: parent }
}
