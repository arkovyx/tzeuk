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

    property bool picking: false   // hidden while hyprpicker owns the screen

    visible: t > 0 && !picking
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "tzeuk-palette"
    WlrLayershell.keyboardFocus: opened && !picking ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    FontLoader { id: doto; source: Quickshell.shellDir + "/fonts/Doto.ttf" }

    // ── selection state ──
    property int current: 0
    property int roleIdx: 0
    property int swatch: 0
    property string zone: "list"          // list | grid | custom
    property bool custom: false
    property string armed: ""
    property string flash: ""
    property bool flashBad: false

    readonly property var comps: PaletteState.components
    readonly property var comp: comps[Math.min(current, comps.length - 1)]
    readonly property var roles: comp.roles
    readonly property string role: roles[Math.min(roleIdx, roles.length - 1)]
    readonly property var pal: PaletteState.of(comp.id, Theme)
    readonly property color cur: pal[role] !== undefined ? pal[role] : Theme.fg

    // custom picker HSV
    property real cH: 0
    property real cS: 1
    property real cV: 1
    readonly property color customColor: Qt.hsva(cH, cS, cV, 1)
    onCustomColorChanged: if (!hexInput.activeFocus) hexInput.text = hex6(customColor)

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
    function applyColor(hex) {
        PaletteState.setOverride(comp.id, role, hex)
        say("applied · " + comp.label + " / " + role + " · " + hex)
    }
    function resetRole() {
        if (PaletteState.clearOverride(comp.id, role)) say("reset · " + comp.label + " / " + role)
        else say("nothing to reset · " + comp.label + " / " + role, true)
    }
    function syncSwatch() {
        var i = PaletteState.colors.indexOf(hex6(cur))
        if (i >= 0) swatch = i
    }
    function seedCustom(c) {
        var h = c.hsvHueF
        cH = h >= 0 ? h : cH      // keep hue for greys
        cS = c.hsvSaturationF
        cV = c.hsvValueF
    }
    function openCustom() {
        seedCustom(cur)
        custom = true; zone = "custom"
        hexInput.text = hex6(customColor)
        Qt.callLater(() => keys.forceActiveFocus())
    }
    function closeCustom() {
        custom = false; zone = "grid"; syncSwatch()
        Qt.callLater(() => keys.forceActiveFocus())
    }
    function confirm() {
        if (zone === "list") { zone = "grid"; syncSwatch() }
        else if (zone === "grid") applyColor(PaletteState.colors[swatch])
        else applyColor(hex6(customColor))
    }
    function pickScreen() {
        if (eyedrop.running) return
        picking = true
        eyedrop.running = true
    }

    onOpenedChanged: {
        if (!opened) return
        current = 0; roleIdx = 0; swatch = 0
        zone = "list"; custom = false; armed = ""; flash = ""
        syncSwatch()
        Qt.callLater(() => keys.forceActiveFocus())
    }
    onCurrentChanged: { roleIdx = 0; armed = ""; syncSwatch() }
    onCurChanged: syncSwatch()

    Shortcut {
        sequence: "Escape"
        enabled: win.opened
        onActivated: {
            if (win.custom) win.closeCustom()
            else if (win.armed !== "") win.armed = ""
            else win.closeRequested()
        }
    }

    // ── screen eyedropper (optional: pacman -S hyprpicker) ──
    Process {
        id: eyedrop
        command: ["bash", "-c",
            "command -v hyprpicker >/dev/null 2>&1 && hyprpicker -f hex || echo MISSING"]
        stdout: StdioCollector {
            onStreamFinished: {
                var h = text.trim().toLowerCase()
                if (/^#[0-9a-f]{6}$/.test(h)) {
                    win.seedCustom(win.colorOf(h))
                    win.custom = true; win.zone = "custom"
                    win.say("picked · " + h)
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

    // ── black blur backdrop ──
    Rectangle {
        anchors.fill: parent
        color: "#000000"
        opacity: 0.62 * win.t
        MouseArea { anchors.fill: parent; onClicked: win.closeRequested() }
    }

    // ── keyboard sink (powermenu pattern) ──
    TextInput {
        id: keys
        width: 1; height: 1; opacity: 0
        Keys.onReturnPressed: win.confirm()
        Keys.onEnterPressed: win.confirm()
        Keys.onPressed: event => {
            var n = win.comps.length
            if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                if (win.custom) win.closeCustom()
                else if (win.zone === "list") { win.zone = "grid"; win.syncSwatch() }
                else win.zone = "list"
                event.accepted = true
            } else if (event.key === Qt.Key_Up) {
                if (win.zone === "list") win.current = (win.current + n - 1) % n
                else if (win.zone === "grid") win.swatch = (win.swatch + 12) % 16
                else win.cV = Math.min(1, win.cV + 0.02)
                event.accepted = true
            } else if (event.key === Qt.Key_Down) {
                if (win.zone === "list") win.current = (win.current + 1) % n
                else if (win.zone === "grid") win.swatch = (win.swatch + 4) % 16
                else win.cV = Math.max(0, win.cV - 0.02)
                event.accepted = true
            } else if (event.key === Qt.Key_Left) {
                if (win.zone === "grid") win.swatch = (win.swatch % 4 === 0) ? win.swatch + 3 : win.swatch - 1
                else if (win.zone === "custom") win.cS = Math.max(0, win.cS - 0.02)
                event.accepted = true
            } else if (event.key === Qt.Key_Right) {
                if (win.zone === "list") { win.zone = "grid"; win.syncSwatch() }
                else if (win.zone === "grid") win.swatch = (win.swatch % 4 === 3) ? win.swatch - 3 : win.swatch + 1
                else win.cS = Math.min(1, win.cS + 0.02)
                event.accepted = true
            } else if (event.key === Qt.Key_BracketLeft && win.zone === "custom") {
                win.cH = (win.cH + 0.99) % 1; event.accepted = true
            } else if (event.key === Qt.Key_BracketRight && win.zone === "custom") {
                win.cH = (win.cH + 0.01) % 1; event.accepted = true
            } else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
                var i = event.key - Qt.Key_1
                if (i < win.roles.length) { win.roleIdx = i; event.accepted = true }
            } else if (event.key === Qt.Key_C) {
                if (win.custom) win.closeCustom(); else win.openCustom()
                event.accepted = true
            } else if (event.key === Qt.Key_H && win.custom) {
                hexInput.forceActiveFocus(); event.accepted = true
            } else if (event.key === Qt.Key_P) {
                win.pickScreen(); event.accepted = true
            } else if (event.key === Qt.Key_R) {
                if (event.modifiers & Qt.ShiftModifier) {
                    if (win.armed === "wipe") { win.armed = ""; PaletteState.clearAll(); win.say("all overrides cleared") }
                    else { win.armed = "wipe"; disarm.restart() }
                } else win.resetRole()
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
                : win.custom ? "custom color"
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
            Lb { px: 13; color: Theme.fade(Theme.fg, 0.25); text: "1-" + win.roles.length }
        }

        // ── left: components (powermenu style) ──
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

        // ── centre: dial previewing the resolved color ──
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

        // ── right: 16 wal circles ──
        Grid {
            visible: !win.custom
            x: stage.width - 100 - width
            anchors.verticalCenter: parent.verticalCenter
            columns: 4
            spacing: 24
            Repeater {
                model: PaletteState.colors
                Item {
                    id: cell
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
                        visible: cell.sel
                    }
                    Rectangle {
                        id: dot
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 88; height: 88; radius: 44
                        color: cell.modelData
                        border.width: 1; border.color: Theme.fade(Theme.fg, 0.14)
                        scale: hov.hovered ? 1.08 : 1
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    }
                    Rectangle {
                        visible: win.hex6(win.cur) === cell.modelData
                        width: 14; height: 14; radius: 7
                        color: Theme.live
                        border.width: 3; border.color: "#000000"
                        x: dot.x + 70; y: 66
                    }
                    Num {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 100
                        text: cell.modelData
                        font.pixelSize: 17
                        color: cell.sel ? Theme.fg : Theme.mute
                    }
                    HoverHandler { id: hov }
                    TapHandler {
                        onTapped: { win.zone = "grid"; win.swatch = cell.index; win.applyColor(cell.modelData) }
                    }
                }
            }
        }

        // ── right: custom picker (replaces grid) ──
        Item {
            visible: win.custom
            x: stage.width - 100 - 600
            anchors.verticalCenter: parent.verticalCenter
            width: 600; height: 620

            Lb { px: 14; color: Theme.mute; text: "custom · " + win.comp.label + " / " + win.role }

            Item {
                id: sv
                y: 40; width: 500; height: 360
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
                    }
                    onPressed: e => upd(e.x, e.y)
                    onPositionChanged: e => { if (pressed) upd(e.x, e.y) }
                }
            }

            Item {
                id: hue
                x: 530; y: 40; width: 26; height: 360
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
                    function upd(my) { win.cH = Math.max(0, Math.min(0.9999, my / hue.height)) }
                    onPressed: e => upd(e.y)
                    onPositionChanged: e => { if (pressed) upd(e.y) }
                }
            }

            Rectangle {
                y: 440; width: 72; height: 72; radius: 36
                color: win.customColor
                border.width: 1; border.color: Theme.fade(Theme.fg, 0.2)
            }
            TextInput {
                id: hexInput
                x: 100; y: 452; width: 300; height: 48
                font.family: doto.name
                font.pixelSize: 30
                color: Theme.fg
                selectionColor: Theme.live
                selectedTextColor: "#000000"
                maximumLength: 7
                text: "#ffffff"
                validator: RegularExpressionValidator { regularExpression: /^#?[0-9a-fA-F]{0,6}$/ }
                onTextEdited: {
                    var t = text.trim().toLowerCase()
                    if (t.charAt(0) !== "#") t = "#" + t
                    if (/^#[0-9a-f]{6}$/.test(t)) win.seedCustom(win.colorOf(t))
                }
                onAccepted: { win.applyColor(win.hex6(win.customColor)); keys.forceActiveFocus() }
            }
            Rectangle {
                x: 100; y: 502; width: 300; height: 2
                color: Theme.fade(Theme.fg, hexInput.activeFocus ? 0.6 : 0.2)
            }
            Lb { x: 420; y: 460; px: 13; color: Theme.mute; text: "h · type hex" }

            Row {
                y: 545; spacing: 34
                Lb { px: 14; color: Theme.fg;   text: "↵ apply";         TapHandler { onTapped: win.applyColor(win.hex6(win.customColor)) } }
                Lb { px: 14; color: Theme.mute; text: "p · screen pick"; TapHandler { onTapped: win.pickScreen() } }
                Lb { px: 14; color: Theme.mute; text: "tab · palette";   TapHandler { onTapped: win.closeCustom() } }
            }
        }

        // ── feedback + hints ──
        Lb {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom; anchors.bottomMargin: 118
            px: 15
            color: win.armed !== "" || win.flashBad ? Theme.err : Theme.live
            text: win.armed === "wipe" ? "R again · wipe every override" : win.flash
            visible: text !== ""
        }
        Row {
            x: 180
            anchors.bottom: parent.bottom; anchors.bottomMargin: 64
            spacing: 30
            Lb { text: "↑↓ select";   color: Theme.mute }
            Lb { text: "tab palette"; color: Theme.mute }
            Lb { text: "1-7 role";    color: Theme.mute }
            Lb { text: "↵ apply";     color: Theme.mute }
            Lb { text: "c custom";    color: Theme.mute }
            Lb { text: "r reset";     color: Theme.mute }
            Lb { text: "R wipe";      color: Theme.mute }
            Lb { text: "esc close";   color: Theme.mute }
        }
    }
}
