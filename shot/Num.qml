import QtQuick

import "../themes"

// numbers and short words: Doto, round dots
Text {
    textFormat: Text.PlainText
    font.family: Theme.fontDoto
    font.pixelSize: 44
    font.weight: Font.Black
    font.variableAxes: ({ "ROND": 100, "wght": 900 })
    color: Theme.fg
}
