pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// Screenshots. open() freezes the focused monitor with grim (raw ppm in $XDG_RUNTIME_DIR) and ShotAim shows that frame
// under the viewfinder (region / window / screen / record, timer). fire(rect): without a timer vips crops the frozen
// frame (what you saw is what you get), with one grim takes the live screen after a countdown. Every shot is copied;
// it is only a file in /tmp unless kept: Ctrl+S in the viewfinder or editor, or "save" on the card, puts it in ~/pix/ss
// (or the sub folder picked with the folder chip / `d`). After a shot ShotAim flashes the area and shows a card;
// a click on it opens ShotEditor (`editing`). Record mode hands the area to Rec.
//
// IPC (qs -c tzeuk ipc call shot <fn>): region · window · screen · record · ocr · edit · stop
Singleton {
    id: root

    readonly property var modes: ["region", "window", "screen", "record"]
    readonly property var delays: [0, 3, 10]
    readonly property var dirs: ["ss", "kl", "mpv"]
    readonly property string base: Quickshell.env("HOME") + "/pix/ss"
    property int dirIdx: 0
    readonly property string dir: base + (dirIdx === 0 ? "" : "/" + dirs[dirIdx])   // kept shots
    readonly property string tmp: "/tmp"                                             // the rest
    readonly property string run: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"

    property bool aiming: false
    property bool snap: false            // hide the viewfinder without the fade
    property int mode: 0
    property int delay: 0
    property var scr: null
    property var mon: null
    property string frozen: ""
    property var wins: []
    property point cursor

    // last shot (flash + card)
    property string last: ""
    readonly property bool kept: last !== "" && last.indexOf(base + "/") === 0
    property string lastWhat: ""
    property string lastDims: ""
    property rect lastRect
    property bool lastRec: false
    signal fired()

    property string editing: ""          // file open in ShotEditor
    property int countdown: 0
    property string countWhat: ""

    IpcHandler {
        target: "shot"
        function region(): void { root.open("region", 0) }
        function window(): void { root.open("window", 0) }
        function screen(): void { root.open("screen", 0) }
        function record(): void { root.open("record", 0) }
        function ocr(): void { root.ocr(0) }
        function edit(): void { root.edit() }
        function stop(): void { Rec.stop() }
    }

    // m: "region" | "window" | "screen" | "record"; wait: ms to let a panel/overlay leave first
    function open(m, wait) {
        if (m === "record" && Rec.running) { Rec.stop(); return }
        if (aiming) { close(); return }
        if (countdown > 0) { tick.stop(); countdown = 0; return }
        if (freeze.running) return
        var i = modes.indexOf(m)
        mode = i >= 0 && (i !== 3 || Rec.available) ? i : 0
        delay = 0
        if (wait > 0) { later.interval = wait; later.restart() }
        else start()
    }
    function close() { snap = false; aiming = false }
    // OCR: pick an area, the text goes to the clipboard (needs slurp, grim, tesseract)
    function ocr(wait) {
        Quickshell.execDetached(["sh", "-c",
            'sleep "$1"; g="$(slurp)" || exit 0; t="$(grim -g "$g" - | tesseract - - 2>/dev/null)"; '
            + '[ -n "$t" ] && printf %s "$t" | wl-copy && notify-send -a tzeuk "OCR" "text copied"',
            "sh", String((wait || 0) / 1000)])
    }
    function edit() { editing = editing !== "" ? "" : last }
    function isTemp(f) { return f.indexOf(tmp + "/") === 0 }
    function tempPath() { return tmp + "/shot-" + Qt.formatDateTime(new Date(), "yyyy-MM-dd_HH-mm-ss") + ".png" }

    // file -> clipboard; keep = also into the kept folder (same name). Becomes `last`.
    function done(file, keep, quiet) {
        doneProc.quiet = !!quiet
        doneProc.command = ["sh", "-c", 'f="$1"; if [ "$2" = 1 ]; then mkdir -p "$3" && cp -f "$f" "$3/${f##*/}" && f="$3/${f##*/}" || exit 1; fi\n'
            + 'wl-copy -t image/png < "$f" && printf %s "$f"', "sh", file, keep ? "1" : "0", dir]
        doneProc.running = true
    }
    function keep() { if (last !== "" && !kept) done(last, true, true) }
    Process {
        id: doneProc
        property bool quiet
        stdout: StdioCollector {
            onStreamFinished: {
                if (text === "") return
                root.last = text
                if (root.kept && !doneProc.quiet)
                    Quickshell.execDetached(["notify-send", "-a", "tzeuk", "-i", text, "screenshot saved", text])
            }
        }
        onExited: code => {
            if (code !== 0) Quickshell.execDetached(["notify-send", "-a", "tzeuk", "-u", "critical", "screenshot", "couldn't copy / save it"])
        }
    }

    Timer { id: later; onTriggered: root.start() }

    function start() {
        var m = Hyprland.focusedMonitor, l = Quickshell.screens, s = l[0]
        for (var i = 0; i < l.length; i++) if (m && l[i].name === m.name) s = l[i]
        scr = s
        mon = m
        Hyprland.refreshToplevels()
        freeze.next = run + "/tzeuk-frozen-" + Date.now() + ".ppm"
        // + where the cursor is (layout coordinates): crosshair, loupe and window mode work before the mouse moves
        freeze.command = ["sh", "-c", 'rm -f "$3"/tzeuk-frozen-*.ppm; grim -t ppm -o "$1" "$2" && echo ok && hyprctl cursorpos',
                          "sh", s.name, freeze.next, run]
        freeze.running = true
    }
    Process {
        id: freeze
        property string next
        stdout: StdioCollector {
            onStreamFinished: {
                var l = text.trim().split("\n")
                if (l[0] !== "ok") return
                var c = (l[1] || "").split(",")
                root.cursor = c.length === 2 ? Qt.point(parseFloat(c[0]) - (root.mon ? root.mon.x : 0), parseFloat(c[1]) - (root.mon ? root.mon.y : 0))
                                             : Qt.point(-1, -1)
                root.frozen = freeze.next
                root.wins = root.windows()
                root.snap = false
                root.aiming = true
            }
        }
    }

    // windows of the frozen monitor's workspace (+ its open special workspace on top), floating above tiled
    function windows() {
        var m = mon, ipc = m ? m.lastIpcObject : null
        var ws = m && m.activeWorkspace ? m.activeWorkspace.id : -1
        var sp = ipc && ipc.specialWorkspace ? ipc.specialWorkspace.id : 0
        var l = Hyprland.toplevels.values, out = []
        for (var i = 0; i < l.length; i++) {
            var o = l[i].lastIpcObject, w = l[i].workspace
            if (!w || !o || !o.size || !o.at || (w.id !== ws && (sp === 0 || w.id !== sp))) continue
            out.push({ x: o.at[0] - m.x, y: o.at[1] - m.y, w: o.size[0], h: o.size[1],
                       z: (w.id === sp ? 2 : 0) + (o.floating ? 1 : 0) })
        }
        out.sort(function (a, b) { return b.z - a.z })
        return out
    }

    // r: logical rect relative to the screen; fs: the frozen frame's size in pixels; keep: into the kept folder, not /tmp
    function fire(r, fs, keep) {
        var W = scr.width, H = scr.height, k = fs.width / Math.max(1, W)
        var x0 = Math.max(0, r.x), y0 = Math.max(0, r.y)
        var x1 = Math.min(W, r.x + r.width), y1 = Math.min(H, r.y + r.height)
        if (x1 - x0 <= 2 || y1 - y0 <= 2) { x0 = 0; y0 = 0; x1 = W; y1 = H }
        r = Qt.rect(x0, y0, x1 - x0, y1 - y0)
        var full = r.width >= W && r.height >= H
        var w = Math.round(r.width), h = Math.round(r.height)
        var gx = Math.round((mon ? mon.x : 0) + r.x), gy = Math.round((mon ? mon.y : 0) + r.y)
        lastRect = r
        lastRec = mode === 3
        lastWhat = modes[mode] + " · " + Qt.formatTime(new Date(), "hh:mm")
        snap = true
        aiming = false

        var live = delays[delay] > 0
        if (lastRec) {
            lastDims = w + "×" + h
            var g = full ? "" : gx + "," + gy + " " + w + "x" + h
            after(live, "rec", function () { Rec.begin(g); root.fired() })
            return
        }
        // vips fails on a crop a pixel past the frame: clamp in pixels
        var cx = Math.min(fs.width - 1, Math.round(r.x * k)), cy = Math.min(fs.height - 1, Math.round(r.y * k))
        var cw = Math.max(1, Math.min(Math.round(r.width * k), fs.width - cx))
        var ch = Math.max(1, Math.min(Math.round(r.height * k), fs.height - cy))
        lastDims = cw + "×" + ch
        take.command = ["sh", "-c", 'mkdir -p "$5"; f="$5/shot-$(date +%F_%H-%M-%S).png"\n'
            + 'if [ "$1" = 0 ]; then vips crop "$4" "$f[compression=1]" $2 2>/dev/null; else grim -g "$3" "$f"; fi'
            + ' && wl-copy -t image/png < "$f" && printf %s "$f"',
            "sh", live ? "1" : "0", cx + " " + cy + " " + cw + " " + ch, gx + "," + gy + " " + w + "x" + h, frozen, dir]
        after(live, "shot", function () { take.running = true })
    }

    // now, or after the countdown; the countdown pill gets 150ms to leave before the live capture
    property var pending: null
    function after(timed, what, fn) {
        if (!timed) { fn(); return }
        pending = fn
        countWhat = what
        countdown = delays[delay]
        tick.restart()
    }
    Timer {
        id: tick
        interval: 1000
        repeat: true
        onTriggered: {
            root.countdown--
            if (root.countdown > 0) return
            stop()
            go.restart()
        }
    }
    Timer { id: go; interval: 150; onTriggered: if (root.pending) root.pending() }
    Process {
        id: take
        stdout: StdioCollector {
            onStreamFinished: {
                if (text === "") return
                root.last = text
                root.fired()
            }
        }
        onExited: code => {
            if (code !== 0) Quickshell.execDetached(["notify-send", "-a", "tzeuk", "-u", "critical", "screenshot failed",
                                                     "grim / vips exited with " + code])
        }
    }
}
