pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: ps

    property var colors: [
        "#0b0b0b", "#c94f4f", "#6fae6f", "#c9a86a",
        "#6f8fae", "#a06fae", "#6faea8", "#d8d8d8",
        "#5a5a5a", "#e06c6c", "#8fce8f", "#e0c98f",
        "#8faece", "#c08fce", "#8fcec9", "#ffffff"
    ]
    property string wallpaper: ""

    property var overrides: ({})
    property int revision: 0

    readonly property var roles: ["fg", "bg", "accent", "mute", "live", "err", "warn"]

    readonly property var components: [
        { id: "global",       label: "global",       roles: roles },
        { id: "bar",          label: "bar",          roles: roles },
        { id: "focus",        label: "focus",        roles: roles },
        { id: "panel",        label: "panel",        roles: roles },
        { id: "launcher",     label: "launcher",     roles: roles },
        { id: "glyphs",       label: "glyphs",       roles: roles },
        { id: "media",        label: "media",        roles: roles },
        { id: "clock",        label: "clock",        roles: roles },
        { id: "calendar",     label: "calendar",     roles: roles },
        { id: "desktop",      label: "desktop",      roles: roles },
        { id: "cava",         label: "cava",         roles: roles },
        { id: "wallpicker",   label: "wallpicker",   roles: roles },
        { id: "shaderpicker", label: "shaderpicker", roles: roles },
        { id: "powermenu",    label: "power",        roles: roles },
        { id: "overview",     label: "overview",     roles: roles },
        { id: "notifs",       label: "notifs",       roles: roles },
        { id: "shot",         label: "shot",         roles: roles }
    ]

    // ── custom palette ──────────────────────────────────────────
    readonly property int customMax: 12
    readonly property var defaultCustom: [
        "#d71921", "#ffffff", "#000000", "#8c8c8c",
        "#14a4dc", "#00ff88", "#ffcc00", "#cba6f7"
    ]
    property var custom: []

    FileView {
        id: walFile
        path: Quickshell.env("HOME") + "/.cache/wal/colors.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: ps.readWal()
        onLoadFailed: console.log("palette: no wal colors yet")
    }

    FileView {
        id: ovFile
        path: Quickshell.shellDir + "/palette/overrides.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: ps.readOverrides()
        onLoadFailed: ps.overrides = ({})
    }

    FileView {
        id: cuFile
        path: Quickshell.shellDir + "/palette/custom.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: ps.readCustom()
        onLoadFailed: { ps.custom = ps.defaultCustom.slice(); ps.saveCustom() }
    }

    function readWal() {
        try {
            var j = JSON.parse(walFile.text())
            var out = []
            for (var i = 0; i < 16; i++)
                out.push(String(j.colors["color" + i]).toLowerCase())
            colors = out
            wallpaper = j.wallpaper || ""
        } catch (e) { console.log("palette: bad colors.json ·", e) }
    }

    function readOverrides() {
        try { overrides = JSON.parse(ovFile.text()) }
        catch (e) { overrides = ({}) }
        revision++
    }

    function save() { ovFile.setText(JSON.stringify(overrides, null, 2) + "\n") }

    function validHex(h) { return /^#[0-9a-f]{6}$/.test(String(h).toLowerCase()) }

    function readCustom() {
        try {
            var a = JSON.parse(cuFile.text()), out = []
            for (var i = 0; i < a.length && out.length < customMax; i++) {
                var h = String(a[i]).toLowerCase()
                if (validHex(h) && out.indexOf(h) < 0) out.push(h)
            }
            custom = out
        } catch (e) { custom = defaultCustom.slice() }
        revision++
    }

    function saveCustom() { cuFile.setText(JSON.stringify(custom, null, 2) + "\n") }

    function addCustom(hex) {
        hex = String(hex).toLowerCase()
        if (!validHex(hex)) return -1
        var a = custom.slice()
        var at = a.indexOf(hex)
        if (at >= 0) return at
        if (a.length >= customMax) return -1
        a.push(hex)
        custom = a
        revision++
        saveCustom()
        return a.length - 1
    }

    function updateCustom(i, hex) {
        hex = String(hex).toLowerCase()
        if (!validHex(hex)) return false
        var a = custom.slice()
        if (i < 0 || i >= a.length) return false
        a[i] = hex
        custom = a
        revision++
        saveCustom()
        return true
    }

    function removeCustom(i) {
        var a = custom.slice()
        if (i < 0 || i >= a.length) return ""
        var gone = a[i]
        a.splice(i, 1)
        custom = a
        revision++
        saveCustom()
        return gone
    }

    // ── resolution ──────────────────────────────────────────────
    function pick(comp, role, fallback) {
        var r = revision
        var ov = overrides
        if (ov[comp] && ov[comp][role]) return ov[comp][role]
        return fallback
    }

    function toColor(v) {
        if (typeof v === "string") {
            var s = v.charAt(0) === "#" ? v : "#" + v
            return Qt.rgba(parseInt(s.slice(1,3),16)/255,
                           parseInt(s.slice(3,5),16)/255,
                           parseInt(s.slice(5,7),16)/255, 1)
        }
        return v
    }

    function withAlpha(c, a) {
        c = toColor(c)
        return Qt.rgba(c.r, c.g, c.b, a)
    }

    function of(comp, theme) {
        var fg     = toColor(pick(comp, "fg",     theme.fg))
        var bg     = toColor(pick(comp, "bg",     theme.bg))
        var accent = toColor(pick(comp, "accent", theme.accent))
        var err    = toColor(pick(comp, "err",    theme.err))
        var live   = toColor(pick(comp, "live",   accent))
        var warn   = toColor(pick(comp, "warn",   theme.warn))
        var dim    = toColor(pick(comp, "dim",    withAlpha(fg, 0.50)))
        var mute   = toColor(pick(comp, "mute",   dim))
        var line   = toColor(pick(comp, "line",   withAlpha(fg, 0.20)))
        var surf   = toColor(pick(comp, "surfaceHi", withAlpha(fg, 0.10)))
        var s3     = toColor(pick(comp, "s3",     theme.s3))
        return {
            fg: fg, bg: bg, accent: accent, err: err, live: live, warn: warn,
            dim: dim, mute: mute, line: line, surfaceHi: surf,
            fill: surf, fillFg: fg,
            barBg: toColor(pick(comp, "barBg", withAlpha(bg, 0.85))),
            nText: withAlpha(fg, 0.40),
            scrim: toColor(pick(comp, "scrim", withAlpha(bg, 0.70))),
            grey:  withAlpha(fg, 0.60),
            s3: s3, s1: withAlpha(s3, 0.40), s2: withAlpha(s3, 0.65),
            bright: fg, ink: bg,
            nBlack: bg, nWhite: fg, nRed: accent, nDim: line, nSurface: surf
        }
    }

    function setOverride(comp, role, hex) {
        hex = String(hex).toLowerCase()
        if (!validHex(hex)) return
        var ov = overrides
        if (!ov[comp]) ov[comp] = {}
        ov[comp][role] = hex
        overrides = ov
        revision++
        save()
    }

    function clearOverride(comp, role) {
        var ov = overrides
        if (!ov[comp] || !ov[comp][role]) return false
        delete ov[comp][role]
        if (Object.keys(ov[comp]).length === 0) delete ov[comp]
        overrides = ov
        revision++
        save()
        return true
    }

    function clearAll() { overrides = ({}); revision++; save() }

    function has(comp, role) {
        var r = revision
        return !!(overrides[comp] && overrides[comp][role])
    }
    function countFor(comp) {
        var r = revision
        return overrides[comp] ? Object.keys(overrides[comp]).length : 0
    }
    function total() {
        var r = revision
        var n = 0
        for (var k in overrides) n += Object.keys(overrides[k]).length
        return n
    }
}
