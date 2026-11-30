import QtQuick

import "../themes"

// label: Space Mono, caps, tracked. Size via px (tracking is computed from it)
Text {
    textFormat: Text.PlainText
    property real px: 12
    font.family: Theme.fontMono
    font.pixelSize: px
    font.letterSpacing: px * 0.14
    font.capitalization: Font.AllUppercase
    color: Theme.nText
}
