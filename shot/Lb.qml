import QtQuick

import "../themes"
import "../palette"

// label: Space Mono, caps, tracked. Size via px (tracking is computed from it)
Text {
    readonly property var pal: PaletteState.of("shot", Theme)
    textFormat: Text.PlainText
    property real px: 12
    font.family: Theme.fontMono
    font.pixelSize: px
    font.letterSpacing: px * 0.14
    font.capitalization: Font.AllUppercase
    color: pal.nText
}
