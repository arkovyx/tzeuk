import QtQuick

import "../themes"
import "../palette"

// chip: selected / filled = white pill with dark text, otherwise dim text
Rectangle {
    readonly property var pal: PaletteState.of("shot", Theme)
    id: chip

    property alias text: lb.text
    property bool selected: false
    property bool filled: false
    property real px: 11
    signal clicked

    implicitWidth: lb.implicitWidth + 32
    implicitHeight: 36
    width: implicitWidth
    height: implicitHeight
    radius: height / 2
    color: selected || filled ? pal.fg : "transparent"
    Behavior on color { ColorAnimation { duration: 150 } }

    Text {
        id: lb
        anchors.centerIn: parent
        font.family: Theme.fontMono
        font.pixelSize: chip.px
        color: chip.selected || chip.filled ? pal.bg : pal.nText
    }
    TapHandler { onTapped: chip.clicked() }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
}
