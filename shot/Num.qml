import QtQuick

import "../themes"
import "../palette"

// numbers and short words: Doto, round dots
Text {
    readonly property var pal: PaletteState.of("shot", Theme)
    textFormat: Text.PlainText
    font.family: Theme.fontDoto
    font.pixelSize: 44
    font.weight: Font.Black
    font.variableAxes: ({ "ROND": 100, "wght": 900 })
    color: pal.fg
}
