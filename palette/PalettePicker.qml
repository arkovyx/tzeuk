import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import "../glyphs"
import "../powermenu"
import "../themes"

PanelWindow {
    id: win
    property bool opened: false
    signal closeRequested()

    property real t: opened ? 1 : 0
    Behavior on t {
        NumberAnimation {
            duration: Theme.t
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.glide
        }
    }

    property bool picking: false

    visible: t > 0 && !picking
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "tzeuk-palette"
    WlrLayershell.keyboardFocus: opened && !picking ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    FontLoader { id: doto; source: Quickshell.shellDir + "/fonts/Doto.ttf" }

    // ── state ──
    property int current: 0
    property int roleIdx: 0
    property int swatch: 0
    property string mode: "wal"        // wal | custom
    property string zone: "list"       // list | grid | edit
    property int editing: -1
    property string armed: ""
    property string flash: ""
    property bool flashBad: false

    readonly property bool hot: opened && !picking && !hexInput.activeFocus

    readonly property var comps: PaletteState.components
    readonly property var comp: comps[Math.min(current, comps.length - 1)]
    readonly property var roles: comp.roles
    readonly property string role: roles[Math.min(roleIdx, roles.length - 1)]
    readonly property var pal: PaletteState.of(comp.id, Theme)
    readonly property color cur: pal[role] !== undefined ? pal[role] : Theme.fg

    readonly property var swatches: mode === "wal" ? PaletteState.colors : PaletteState.custom

    readonly property var hints: {
        if (zone === "list")
            return ["↑↓ component", "1-7 role", "tab colors", "esc close"]
        if (zone === "grid")
            return mode === "wal"
                ? ["arrows pick", "↵ apply", "c custom", "r reset", "esc close"]
                : ["arrows pick", "↵ apply", "e edit", "⌫ delete", "c wal", "esc close"]
        return ["←→ sat", "↑↓ val", "[ ] hue", "h hex", "s save", "esc close"]
    }

    // editor HSV
    property real cH: 0
    property real cS: 1
    property real cV: 1
    readonly property color editColor: Qt.hsva(cH, cS, cV, 1)
    onEditColorChanged: if (!hexInput.activeFocus) hexInput.text = hex6(editColor)

    Timer { id: flashT; interval: 2400; onTriggered: win.flash = "" }
    Timer { id: disarm; interval: 3000; onTriggered: win.armed = "" }

    // ── helpers ──
    function hex6(c) {
        var s = String(c).toLowerCase()
        return s.length === 9 ? "#" + s.slice(3) : s
    }
    function colorOf(hex) {
        return Qt.rgba(parseInt(hex.slice(1,3),16)/255,
                       parseInt(hex.slice(3,5),16)/255,
                       parseInt(hex.slice(5,7),16)/255, 1)
    }
    function say(msg, bad) { flash = msg; flashBad = !!bad; flashT.restart() }

    function clampSwatch() {
        var n = swatches.length
        swatch = n === 0 ? 0 : Math.max(0, Math.min(n - 1, swatch))
    }
    function syncSwatch() {
        var i = swatches.indexOf(hex6(cur))
        if (i >= 0) swatch = i
    }
    function applyColor(hex) {
        if (!hex) return
        PaletteState.setOverride(comp.id, role, hex)
        say("applied · " + comp.label + " / " + role + " · " + hex)
    }
    function resetRole() {
        if (PaletteState.clearOverride(comp.id, role)) say("reset · " + comp.label + " / " + role)
        else say("nothing to reset · " + comp.label + " / " + role, true)
    }
    function seedEditor(c) {
        var h = c.hsvHueF
        cH = h >= 0 ? h : cH
        cS = c.hsvSaturationF
        cV = c.hsvValueF
        hexInput.text = hex6(editColor)
    }
    function toggleMode() {
        mode = mode === "wal" ? "custom" : "wal"
        if (mode === "wal" && zone === "edit") zone = "grid"
        if (mode === "wal") editing = -1
        clampSwatch(); syncSwatch()
        say(mode === "wal" ? "wal palette · 16 colors"
                           : "custom palette · " + swatches.length + " / " + PaletteState.customMax)
        Qt.callLater(() => keys.forceActiveFocus())
    }
    function cycleZone(back) {
        var order = mode === "custom" ? ["list", "grid", "edit"] : ["list", "grid"]
        var i = order.indexOf(zone)
        if (i < 0) i = 0
        zone = order[(i + (back ? order.length - 1 : 1)) % order.length]
        if (zone === "grid") syncSwatch()
        Qt.callLater(() => keys.forceActiveFocus())
    }
    function confirm() {
        if (zone === "list") { zone = "grid"; syncSwatch(); return }
        if (zone === "grid") { applyColor(swatches[swatch]); return }
        applyColor(hex6(editColor))
    }
    function editSwatch() {
        if (mode !== "custom" || swatches.length === 0) { say("no custom color to edit", true); return }
        editing = swatch
        seedEditor(colorOf(swatches[swatch]))
        zone = "edit"
        say("editing · " + swatches[swatch])
        Qt.callLater(() => keys.forceActiveFocus())
    }
    function saveSwatch() {
        if (mode !== "custom") { mode = "custom"; zone = "edit" }
        var h = hex6(editColor)
        if (editing >= 0 && editing < swatches.length) {
            if (PaletteState.updateCustom(editing, h)) { say("updated · " + h); swatch = editing }
            else say("could not update", true)
            return
        }
        var at = PaletteState.addCustom(h)
        if (at < 0) { say("palette full · delete one first", true); return }
        swatch = at
        editing = at
        zone = "edit"
        say("saved · " + h)
    }
    function deleteSwatch() {
        if (mode !== "custom" || swatches.length === 0) { say("nothing to delete", true); return }
        var gone = PaletteState.removeCustom(swatch)
        editing = -1
        clampSwatch()
        say("deleted · " + gone)
    }
    function pickScreen() {
        if (eyedrop.running) return
        picking = true
        eyedrop.running = true
    }

    onOpenedChanged: {
        if (!opened) return
        current = 0; roleIdx = 0; swatch = 0
        mode = "wal"; zone = "list"; editing = -1
        armed = ""; flash = ""
        seedEditor(cur)
        syncSwatch()
        Qt.callLater(() => keys.forceActiveFocus())
    }
    onCurrentChanged: { roleIdx = 0; armed = ""; syncSwatch() }
    onCurChanged: syncSwatch()
    onSwatchesChanged: clampSwatch()

    // ── shortcuts ──
    Shortcut { sequence: "Escape"; enabled: win.opened && !win.picking
        onActivated: {
            if (hexInput.activeFocus) { keys.forceActiveFocus(); return }
            if (win.armed !== "") { win.armed = ""; return }
            win.closeRequested()
        }
    }
    Shortcut { sequence: "C"; enabled: win.hot; onActivated: win.toggleMode() }
    Shortcut { sequence: "E"; enabled: win.hot; onActivated: win.editSwatch() }
    Shortcut { sequence: "S"; enabled: win.hot; onActivated: win.saveSwatch() }
    Shortcut { sequence: "P"; enabled: win.hot; onActivated: win.pickScreen() }
    Shortcut { sequence: "H"; enabled: win.hot && win.mode === "custom"
        onActivated: { win.zone = "edit"; hexInput.forceActiveFocus(); hexInput.selectAll() } }
    Shortcut { sequence: "Delete";    enabled: win.hot; onActivated: win.deleteSwatch() }
    Shortcut { sequence: "Backspace"; enabled: win.hot; onActivated: win.deleteSwatch() }
    Shortcut { sequence: "R"; enabled: win.hot; onActivated: win.resetRole() }
    Shortcut { sequence: "Shift+R"; enabled: win.hot
        onActivated: {
            if (win.armed === "wipe") { win.armed = ""; PaletteState.clearAll(); win.say("all overrides cleared") }
            else { win.armed = "wipe"; disarm.restart() }
        }
    }
    Shortcut { sequence: "Return"; enabled: win.hot; onActivated: win.confirm() }
    Shortcut { sequence: "Enter";  enabled: win.hot; onActivated: win.confirm() }
    Shortcut { sequence: "BracketLeft"; enabled: win.hot && win.zone === "edit"
        onActivated: win.cH = (win.cH + 0.99) % 1 }
    Shortcut { sequence: "BracketRight"; enabled: win.hot && win.zone === "edit"
        onActivated: win.cH = (win.cH + 0.01) % 1 }

    // ── screen eyedropper ──
    Process {
        id: eyedrop
        command: ["bash", "-c",
            "command -v hyprpicker >/dev/null 2>&1 && hyprpicker -f hex || echo MISSING"]
        stdout: StdioCollector {
            onStreamFinished: {
                var h = text.trim().toLowerCase()
                if (/^#[0-9a-f]{6}$/.test(h)) {
                    win.mode = "custom"; win.zone = "edit"; win.editing = -1
                    win.seedEditor(win.colorOf(h))
                    win.say("picked · " + h + " · s to save")
                } else if (h === "missing") {
                    win.say("install hyprpicker for screen pick", true)
                }
            }
        }
        onRunningChanged: if (!running) {
            win.picking = false
            Qt.callLater(() => keys.forceActiveFocus())
        }
    }

    Rectangle {
        anchors.fill: parent
        color: "#000000"
        opacity: 0.62 * win.t
        MouseArea { anchors.fill: parent; onClicked: win.closeRequested() }
    }

    // ── key sink: arrows, tab, and role digits ──
    TextInput {
        id: keys
        width: 1; height: 1; opacity: 0
        Keys.onPressed: event => {
            var n = win.comps.length
            var m = win.swatches.length
            if (event.key === Qt.Key_Tab) { win.cycleZone(false); event.accepted = true }
            else if (event.key === Qt.Key_Backtab) { win.cycleZone(true); event.accepted = true }
            else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
                var ri = event.key - Qt.Key_1
                if (ri < win.roles.length) { win.roleIdx = ri; event.accepted = true }
            }
            else if (event.key === Qt.Key_Up) {
                if (win.zone === "list") win.current = (win.current + n - 1) % n
                else if (win.zone === "grid") { if (m) win.swatch = (win.swatch + Math.max(0, m - 4)) % m }
                else win.cV = Math.min(1, win.cV + 0.02)
                event.accepted = true
            } else if (event.key === Qt.Key_Down) {
                if (win.zone === "list") win.current = (win.current + 1) % n
                else if (win.zone === "grid") { if (m) win.swatch = (win.swatch + 4) % m }
                else win.cV = Math.max(0, win.cV - 0.02)
                event.accepted = true
            } else if (event.key === Qt.Key_Left) {
                if (win.zone === "list") { win.zone = "grid"; win.syncSwatch() }
                else if (win.zone === "grid") { if (m) win.swatch = (win.swatch + m - 1) % m }
                else win.cS = Math.max(0, win.cS - 0.02)
                event.accepted = true
            } else if (event.key === Qt.Key_Right) {
                if (win.zone === "list") { win.zone = "grid"; win.syncSwatch() }
                else if (win.zone === "grid") { if (m) win.swatch = (win.swatch + 1) % m }
                else win.cS = Math.min(1, win.cS + 0.02)
                event.accepted = true
            }
        }
    }

    Item {
        id: stage
        readonly property real s: Math.min(win.width / 1920, win.height / 1080)
        width: win.width / s
        height: win.height / s
        scale: s
        transformOrigin: Item.TopLeft
        opacity: win.t

        // ── header ──
        Lb { x: 180; y: 78; px: 14; color: Theme.fg; text: "tzeuk · palette" }
        Lb {
            x: 180; y: 104; px: 14; color: Theme.mute
            text: {
                var w = PaletteState.wallpaper
                var name = w ? w.split("/").pop() : "no wallpaper"
                var n = PaletteState.total()
                return name + " · " + n + (n === 1 ? " override" : " overrides")
            }
        }
        Lb {
            anchors.right: parent.right; anchors.rightMargin: 100; y: 78
            px: 14; color: Theme.mute
            text: win.zone === "list" ? "select component"
                : win.zone === "edit" ? "editor · " + win.comp.label + " / " + win.role
                : "pick color · " + win.comp.label + " / " + win.role
        }

        // ── role chips ──
        Row {
            x: 180; y: 150; spacing: 26
            Repeater {
                model: win.roles
                Row {
                    id: rr
                    required property var modelData
                    required property int index
                    spacing: 8
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 6; height: 6; radius: 3
                        color: Theme.live
                        visible: PaletteState.has(win.comp.id, rr.modelData)
                    }
                    Lb {
                        anchors.verticalCenter: parent.verticalCenter
                        px: 15
                        text: rr.modelData
                        color: rr.index === win.roleIdx ? Theme.fg : Theme.mute
                    }
                    TapHandler { onTapped: { win.roleIdx = rr.index; win.zone = "list" } }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                }
            }
        }

        // ── left: components ──
        Column {
            x: 180
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            Repeater {
                model: win.comps
                Row {
                    id: it
                    required property var modelData
                    required property int index
                    readonly property bool sel: win.current === index
                    spacing: 22
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: it.sel
                        width: 22; height: 22; radius: 11
                        color: Theme.live
                    }
                    Num {
                        text: it.modelData.label.toUpperCase()
                        font.pixelSize: it.sel ? 56 : 28
                        color: it.sel ? Theme.fg : Theme.mute
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: PaletteState.countFor(it.modelData.id) > 0
                        width: 8; height: 8; radius: 4
                        color: Theme.fade(Theme.fg, 0.35)
                    }
                    HoverHandler {
                        onHoveredChanged: if (hovered && win.current !== it.index) {
                            win.current = it.index; win.zone = "list"
                        }
                    }
                    TapHandler { onTapped: { win.current = it.index; win.zone = "list" } }
                }
            }
        }

        // ── centre: resolved-color dial ──
        Item {
            x: 790
            anchors.verticalCenter: parent.verticalCenter
            width: 340; height: 340
            Ring {
                anchors.fill: parent
                n: 48; dot: 8
                f: (win.current + 1) / win.comps.length
                activeColor: win.cur
                idleColor: Theme.fade(Theme.fg, 0.12)
            }
            Column {
                anchors.centerIn: parent
                spacing: 14
                Lb {
                    anchors.horizontalCenter: parent.horizontalCenter
                    px: 14; color: Theme.mute
                    text: win.comp.label + " / " + win.role
                }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 110; height: 110; radius: 55
                    color: win.cur
                    border.width: 1; border.color: Theme.fade(Theme.fg, 0.2)
                }
                Num {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: win.hex6(win.cur)
                    font.pixelSize: 24; color: Theme.fg
                }
                Lb {
                    anchors.horizontalCenter: parent.horizontalCenter
                    px: 13
                    color: PaletteState.has(win.comp.id, win.role) ? Theme.live : Theme.mute
                    text: PaletteState.has(win.comp.id, win.role) ? "custom · r to reset" : "from wal"
                }
            }
        }

        // ── right: mode tabs ──
        Row {
            x: stage.width - 100 - 588
            y: 150
            spacing: 26
            Repeater {
                model: [{ id: "wal", label: "wal · 16" },
                        { id: "custom", label: "custom · " + PaletteState.custom.length }]
                Row {
                    id: mt
                    required property var modelData
                    required property int index
                    readonly property bool on: win.mode === modelData.id
                    spacing: 8
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 7; height: 7; radius: 3.5
                        color: Theme.live
                        visible: mt.on
                    }
                    Lb {
                        anchors.verticalCenter: parent.verticalCenter
                        px: 15
                        text: mt.modelData.label
                        color: mt.on ? Theme.fg : Theme.mute
                    }
                    TapHandler { onTapped: { if (win.mode !== mt.modelData.id) win.toggleMode() } }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                }
            }
        }

        // ── wal grid ──
        Grid {
            visible: win.mode === "wal"
            x: stage.width - 100 - width
            anchors.verticalCenter: parent.verticalCenter
            columns: 4
            spacing: 24
            Repeater {
                model: win.mode === "wal" ? PaletteState.colors : []
                Item {
                    id: wc
                    required property var modelData
                    required property int index
                    readonly property bool sel: win.zone === "grid" && win.swatch === index
                    width: 132; height: 138
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: -9
                        width: 106; height: 106; radius: 53
                        color: "transparent"
                        border.width: 2; border.color: Theme.fg
                        visible: wc.sel
                    }
                    Rectangle {
                        id: wdot
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 88; height: 88; radius: 44
                        color: wc.modelData
                        border.width: 1; border.color: Theme.fade(Theme.fg, 0.14)
                        scale: whov.hovered ? 1.08 : 1
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    }
                    Rectangle {
                        visible: win.hex6(win.cur) === wc.modelData
                        width: 14; height: 14; radius: 7
                        color: Theme.live
                        border.width: 3; border.color: "#000000"
                        x: wdot.x + 70; y: 66
                    }
                    Num {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 100
                        text: wc.modelData
                        font.pixelSize: 17
                        color: wc.sel ? Theme.fg : Theme.mute
                    }
                    HoverHandler { id: whov; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        onTapped: { win.zone = "grid"; win.swatch = wc.index; win.applyColor(wc.modelData) }
                    }
                }
            }
        }

        // ── custom grid ──
        Item {
            visible: win.mode === "custom"
            x: stage.width - 100 - 588
            y: 200
            width: 588; height: 436

            Grid {
                columns: 4
                spacing: 20
                Repeater {
                    model: win.mode === "custom" ? PaletteState.custom : []
                    Item {
                        id: cc
                        required property var modelData
                        required property int index
                        readonly property bool sel: win.zone === "grid" && win.swatch === index
                        readonly property bool ed: win.editing === index
                        width: 132; height: 132
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: -8
                            width: 100; height: 100; radius: 50
                            color: "transparent"
                            border.width: 2; border.color: Theme.fg
                            visible: cc.sel
                        }
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: -14
                            width: 112; height: 112; radius: 56
                            color: "transparent"
                            border.width: 1; border.color: Theme.live
                            visible: cc.ed
                        }
                        Rectangle {
                            id: cdot
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 84; height: 84; radius: 42
                            color: cc.modelData
                            border.width: 1; border.color: Theme.fade(Theme.fg, 0.14)
                            scale: chov.hovered ? 1.08 : 1
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        }
                        Rectangle {
                            visible: win.hex6(win.cur) === cc.modelData
                            width: 14; height: 14; radius: 7
                            color: Theme.live
                            border.width: 3; border.color: "#000000"
                            x: cdot.x + 66; y: 62
                        }
                        Num {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 96
                            text: cc.modelData
                            font.pixelSize: 17
                            color: cc.sel ? Theme.fg : Theme.mute
                        }
                        HoverHandler { id: chov; cursorShape: Qt.PointingHandCursor }
                        TapHandler {
                            onTapped: { win.zone = "grid"; win.swatch = cc.index; win.applyColor(cc.modelData) }
                        }
                    }
                }
            }

            Column {
                visible: PaletteState.custom.length === 0
                anchors.centerIn: parent
                spacing: 12
                Lb {
                    anchors.horizontalCenter: parent.horizontalCenter
                    px: 15; color: Theme.mute; text: "no custom colors yet"
                }
                Lb {
                    anchors.horizontalCenter: parent.horizontalCenter
                    px: 13; color: Theme.fade(Theme.fg, 0.3)
                    text: "shape one below · s to save"
                }
            }
        }

        // ── custom editor ──
        Item {
            visible: win.mode === "custom"
            x: stage.width - 100 - 588
            y: 660
            width: 588; height: 276

            Lb {
                px: 14; color: win.zone === "edit" ? Theme.fg : Theme.mute
                text: win.editing >= 0 ? "editor · swatch " + (win.editing + 1) : "editor · new swatch"
            }

            Item {
                id: sv
                y: 28; width: 336; height: 180
                Rectangle { anchors.fill: parent; color: Qt.hsva(win.cH, 1, 1, 1) }
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: "#ffffff" }
                        GradientStop { position: 1; color: "transparent" }
                    }
                }
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        orientation: Gradient.Vertical
                        GradientStop { position: 0; color: "transparent" }
                        GradientStop { position: 1; color: "#000000" }
                    }
                }
                Rectangle {
                    width: 20; height: 20; radius: 10
                    x: win.cS * sv.width - 10
                    y: (1 - win.cV) * sv.height - 10
                    color: "transparent"
                    border.width: 2; border.color: win.cV > 0.55 ? "#000000" : "#ffffff"
                }
                MouseArea {
                    anchors.fill: parent
                    function upd(mx, my) {
                        win.cS = Math.max(0, Math.min(1, mx / sv.width))
                        win.cV = 1 - Math.max(0, Math.min(1, my / sv.height))
                        win.zone = "edit"
                    }
                    onPressed: e => upd(e.x, e.y)
                    onPositionChanged: e => { if (pressed) upd(e.x, e.y) }
                }
            }

            Item {
                id: hue
                x: 348; y: 28; width: 22; height: 180
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0.0;   color: "#ff0000" }
                        GradientStop { position: 0.167; color: "#ffff00" }
                        GradientStop { position: 0.333; color: "#00ff00" }
                        GradientStop { position: 0.5;   color: "#00ffff" }
                        GradientStop { position: 0.667; color: "#0000ff" }
                        GradientStop { position: 0.833; color: "#ff00ff" }
                        GradientStop { position: 1.0;   color: "#ff0000" }
                    }
                }
                Rectangle {
                    x: -4; width: hue.width + 8; height: 6
                    y: win.cH * hue.height - 3
                    color: "#ffffff"; border.width: 1; border.color: "#000000"
                }
                MouseArea {
                    anchors.fill: parent
                    function upd(my) {
                        win.cH = Math.max(0, Math.min(0.9999, my / hue.height))
                        win.zone = "edit"
                    }
                    onPressed: e => upd(e.y)
                    onPositionChanged: e => { if (pressed) upd(e.y) }
                }
            }

            Rectangle {
                x: 392; y: 28; width: 64; height: 64; radius: 32
                color: win.editColor
                border.width: 1; border.color: Theme.fade(Theme.fg, 0.25)
            }

            TextInput {
                id: hexInput
                x: 392; y: 116; width: 196; height: 40
                font.family: doto.name
                font.pixelSize: 26
                color: Theme.fg
                selectionColor: Theme.live
                selectedTextColor: "#000000"
                maximumLength: 7
                text: "#d71921"
                validator: RegularExpressionValidator { regularExpression: /^#?[0-9a-fA-F]{0,6}$/ }
                onTextEdited: {
                    var s = text.trim().toLowerCase()
                    if (s.charAt(0) !== "#") s = "#" + s
                    if (/^#[0-9a-f]{6}$/.test(s)) win.seedEditor(win.colorOf(s))
                }
                onAccepted: { win.applyColor(win.hex6(win.editColor)); keys.forceActiveFocus() }
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                        keys.forceActiveFocus(); win.cycleZone(event.key === Qt.Key_Backtab)
                        event.accepted = true
                    }
                }
            }
            Rectangle {
                x: 392; y: 158; width: 196; height: 2
                color: Theme.fade(Theme.fg, hexInput.activeFocus ? 0.6 : 0.2)
            }

            Row {
                y: 232; spacing: 26
                Lb { px: 14; color: Theme.fg;   text: "↵ apply"; TapHandler { onTapped: win.applyColor(win.hex6(win.editColor)) } }
                Lb { px: 14; color: Theme.mute; text: "s save";  TapHandler { onTapped: win.saveSwatch() } }
                Lb { px: 14; color: Theme.mute; text: "p pick";  TapHandler { onTapped: win.pickScreen() } }
            }
        }

        // ── feedback + contextual hints ──
        Lb {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom; anchors.bottomMargin: 96
            px: 15
            color: win.armed !== "" || win.flashBad ? Theme.err : Theme.live
            text: win.armed === "wipe" ? "R again · wipe every override" : win.flash
            visible: text !== ""
        }
        Row {
            x: 180
            anchors.bottom: parent.bottom; anchors.bottomMargin: 60
            spacing: 30
            Repeater {
                model: win.hints
                Lb {
                    required property string modelData
                    text: modelData
                    color: Theme.fade(Theme.fg, 0.38)
                }
            }
        }
    }
}
