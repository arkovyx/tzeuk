import QtQuick

import "../themes"
import "../palette"

// dotted line: a row or column of dots, 8px pitch (a line 8px thick gives exactly one row)
Image {
    readonly property var pal: PaletteState.of("shot", Theme)
    readonly property string hex: [pal.fg.r, pal.fg.g, pal.fg.b].map(v => Math.round(v * 255).toString(16).padStart(2, "0")).join("")
    fillMode: Image.Tile
    horizontalAlignment: Image.AlignLeft
    verticalAlignment: Image.AlignTop
    source: "data:image/svg+xml," + encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" width="8" height="8"><circle cx="4" cy="4" r="1.2" fill="#${hex}"/></svg>`)
}
