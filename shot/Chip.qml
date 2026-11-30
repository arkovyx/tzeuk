import QtQuick

import "../themes"

// chip: selected / filled = white pill with dark text, otherwise dim text
Rectangle {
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
    color: selected || filled ? Theme.fg : "transparent"
    Behavior on color { ColorAnimation { duration: 150 } }

    Text {
        id: lb
        anchors.centerIn: parent
        font.family: Theme.fontMono
        font.pixelSize: chip.px
        color: chip.selected || chip.filled ? Theme.bg : Theme.nText
    }
    TapHandler { onTapped: chip.clicked() }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
}
