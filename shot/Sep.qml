import QtQuick

import "../themes"

// separator in a pill: one dim dot
Item {
    width: 18
    height: 36
    Rectangle { anchors.centerIn: parent; width: 4; height: 4; radius: 2; color: Theme.nText }
}
