import QtQuick

import "../themes"
import "../palette"

// separator in a pill: one dim dot
Item {
    readonly property var pal: PaletteState.of("shot", Theme)
    width: 18
    height: 36
    Rectangle { anchors.centerIn: parent; width: 4; height: 4; radius: 2; color: pal.nText }
}
