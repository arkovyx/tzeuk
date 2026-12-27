import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

import "../themes"
import "../glyphs"
import "../palette"

// Wallpaper picker, 3D card deck: tzeuk functionality (ALL / FOLDERS views, breadcrumb, filter with normal/insert modes,
// thumb cache, awww/swww/hyprpaper apply + tzk-theme, IPC "wallpaper") on a tilted card carousel. The selected card faces
// you, the neighbours turn toward it; the selected wallpaper is also the faint backdrop. Folders are dark cards with a count.
//
// Keys (normal): ←→ / h l browse · ↑↓ jump 5 · ↵ / space set (enter folder) · i or / filter · tab all/folders
//                g / G first / last · backspace up · esc back
// Keys (insert): type to filter · ←→ browse · ↵ set · esc normal
// Mouse: wheel browses, click a card selects it, click the selected one sets it.
Scope {
    readonly property var pal: PaletteState.of("wallpicker", Theme)
    id: picker
    property bool shown: false
    property string mode: "normal"      // "normal" | "insert"

    WallSettings { id: settings }

    readonly property string fDot:  Theme.fontDoto !== "" ? Theme.fontDoto : "monospace"
    readonly property string fMono: Theme.fontMono !== "" ? Theme.fontMono : "monospace"
    readonly property string fSans: Theme.fontSans !== "" ? Theme.fontSans : "sans-serif"
    readonly property string fBold: Theme.fontBold !== "" ? Theme.fontBold : "sans-serif"

    function dim(a) { return Qt.rgba(pal.fg.r, pal.fg.g, pal.fg.b, a) }
    function fade(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
    function pad2(n) { return String(n).padStart(2, "0") }
    function fileUrl(p) { return p ? "file://" + String(p).split("/").map(encodeURIComponent).join("/") : "" }

    // ── State ──
    property string viewMode: "all"
    property string currentPath: ""
    property string filterQuery: ""
    property var allWallpapers: []
    property var allDirs: [""]
    property var folderCounts: ({})
    property var folderPreview: ({})
    property bool scanning: false

    property int sel: 0                 // selected index in displayedItems
    property string currentWall: ""     // wallpaper that is live now (last applied)
    property int look: 0
    property int pitch: 10
    property int bright: 85
    readonly property var looks: ["dots", "vivid", "mono", "color"]
    readonly property var order: [0, 3, 1, 2]   // look number per pill position

    // ── Derived ──
    readonly property var displayedItems: {
        let items = rebuildItems()
        if (!filterQuery) return items
        const q = filterQuery.toLowerCase()
        return items.filter(it => {
            if (it.type === "folder") return it.name.toLowerCase().indexOf(q) >= 0
            return it.file.toLowerCase().indexOf(q) >= 0
        })
    }
    onDisplayedItemsChanged: clampSel()

    readonly property var breadcrumb: {
        const parts = currentPath === "" ? [] : currentPath.split("/")
        const out = [{ label: "WALLPAPERS", path: "" }]
        let acc = ""
        for (let i = 0; i < parts.length; i++) {
            acc = acc === "" ? parts[i] : acc + "/" + parts[i]
            out.push({ label: parts[i], path: acc })
        }
        return out
    }

    // picture shown in the big preview: the selected wallpaper (or a folder's preview), debounced while browsing
    readonly property string wantPath: {
        const it = displayedItems[sel]
        if (!it) return ""
        if (it.type === "folder") return it.preview ? it.preview.path : ""
        return it.path
    }
    property string viewPath: ""
    property string viewThumb: ""
    property var palette: []            // pywal colors of the active wallpaper (~/.cache/wal/colors)
    property string copied: ""
    function copyHex(h) {
        Quickshell.execDetached(["wl-copy", h])
        copied = h
        copyTimer.restart()
    }
    Timer { id: copyTimer; interval: 1400; onTriggered: picker.copied = "" }
    readonly property string wantThumb: {
        const it = displayedItems[sel]
        if (!it) return ""
        const sh = it.type === "folder" ? it.preview : it
        return sh ? sh.thumb : ""
    }
    onWantPathChanged: settle.restart()
    Timer { id: settle; interval: 160; onTriggered: { picker.viewPath = picker.wantPath; picker.viewThumb = picker.wantThumb } }

    readonly property string selName: {
        const it = displayedItems[sel]
        if (!it) return "nothing"
        if (it.type === "folder") return it.name
        return it.file.replace(/\.[^.]+$/, "")
    }

    function clampSel() {
        const n = displayedItems.length
        sel = n === 0 ? 0 : Math.max(0, Math.min(n - 1, sel))
    }
    function go(d) {
        const n = displayedItems.length
        if (n === 0) return
        sel = Math.max(0, Math.min(n - 1, sel + d))
    }
    function cycleLook(dir) {
        const i = order.indexOf(look)
        look = order[(i + dir + order.length) % order.length]
    }

    function rebuildItems() {
        if (viewMode === "all") return allWallpapers
        const out = []
        const prefix = currentPath === "" ? "" : currentPath + "/"
        const folderSet = Object.create(null)
        for (let i = 0; i < allDirs.length; i++) {
            const d = allDirs[i]
            if (d === "" || d === currentPath) continue
            if (!d.startsWith(prefix)) continue
            const rest = d.substring(prefix.length)
            if (rest.indexOf("/") >= 0) continue
            if (folderSet[rest]) continue
            folderSet[rest] = true
            out.push({
                type: "folder",
                name: rest,
                path: d,
                count: folderCounts[d] || 0,
                preview: folderPreview[d] || null
            })
        }
        out.sort((a, b) => a.name.localeCompare(b.name))
        for (let i = 0; i < allWallpapers.length; i++) {
            const w = allWallpapers[i]
            if (w.dir === currentPath) out.push(w)
        }
        return out
    }

    // ── Scan ──
    Process {
        id: scanProcess
        stdout: StdioCollector {
            id: scanOut
            onStreamFinished: picker.parseScan(scanOut.text)
        }
    }

    function scan() {
        scanning = true
        const extExpr = settings.imageExtensions.map(e => "-iname '*." + e + "'").join(" -o ")
        const script = `
ROOT='${settings.wallpapersRoot}'
CACHE='${settings.cacheDir}'
[ -f "$CACHE/last_wallpaper" ] && printf 'C|%s\\n' "$(cat "$CACHE/last_wallpaper")"
[ -f "$CACHE/glyph-look" ] && printf 'P|%s\\n' "$(cat "$CACHE/glyph-look")"
[ -f "$HOME/.cache/wal/colors" ] && printf 'W|%s\\n' "$(paste -sd' ' "$HOME/.cache/wal/colors")"
[ -d "$ROOT" ] || exit 0
find "$ROOT" -type d -printf 'D|%P\\n' 2>/dev/null
find "$ROOT" -type f \\( ${extExpr} \\) -printf 'F|%P\\n' 2>/dev/null
`
        scanProcess.command = ["bash", "-c", script]
        scanProcess.running = true
    }

    function parseScan(text) {
        const files = []
        const dirSet = Object.create(null)
        dirSet[""] = true
        const exts = {}
        for (let i = 0; i < settings.imageExtensions.length; i++)
            exts[settings.imageExtensions[i].toLowerCase()] = true

        const lines = String(text || "").split("\n")
        for (let i = 0; i < lines.length; i++) {
            const line = lines[i]
            if (!line) continue
            const sep = line.indexOf("|")
            if (sep <= 0) continue
            const kind = line.substring(0, sep)
            const rel = line.substring(sep + 1)
            if (!rel) continue
            if (kind === "C") {
                currentWall = rel.trim()
            } else if (kind === "P") {
                const p = rel.trim().split(/\s+/).map(Number)
                if (p.length === 3 && p.every(x => !isNaN(x))) {
                    if (order.indexOf(p[0]) >= 0) look = p[0]
                    pitch = Math.max(4, Math.min(32, p[1]))
                    bright = Math.max(10, Math.min(100, p[2]))
                }
            } else if (kind === "W") {
                palette = rel.trim().split(/\s+/).filter(x => /^#?[0-9a-fA-F]{6}$/.test(x)).map(x => x[0] === "#" ? x : "#" + x).slice(0, 16)
            } else if (kind === "D") {
                dirSet[rel] = true
            } else if (kind === "F") {
                const slash = rel.lastIndexOf("/")
                const file = slash < 0 ? rel : rel.substring(slash + 1)
                const dir = slash < 0 ? "" : rel.substring(0, slash)
                const dot = file.lastIndexOf(".")
                if (dot < 0) continue
                const ext = file.substring(dot + 1).toLowerCase()
                if (!exts[ext]) continue
                files.push({
                    type: "wallpaper",
                    dir: dir,
                    file: file,
                    relative: rel,
                    path: settings.wallpapersRoot + "/" + rel,
                    thumb: settings.thumbDir + "/" + rel.split("/").join("__")
                })
            }
        }
        files.sort((a, b) => a.relative.localeCompare(b.relative))

        const counts = Object.create(null)
        const preview = Object.create(null)
        for (let i = 0; i < files.length; i++) {
            const f = files[i]
            const parts = f.relative.split("/")
            for (let j = 0; j < parts.length - 1; j++) {
                const folderPath = parts.slice(0, j + 1).join("/")
                counts[folderPath] = (counts[folderPath] || 0) + 1
                if (!preview[folderPath]) preview[folderPath] = f
            }
        }

        allWallpapers = files
        allDirs = Object.keys(dirSet)
        folderCounts = counts
        folderPreview = preview
        scanning = false

        // start on the wallpaper that is live now
        if (viewMode === "all" && filterQuery === "") {
            const idx = files.findIndex(f => f.path === currentWall)
            sel = idx >= 0 ? idx : 0
        }
        syncThumbs()
    }

    Process { id: thumbProcess }

    function syncThumbs() {
        const extExpr = settings.imageExtensions.map(e => "-iname '*." + e + "'").join(" -o ")
        const script = `
THUMB_DIR='${settings.thumbDir}'
ROOT='${settings.wallpapersRoot}'
mkdir -p "$THUMB_DIR"
CMD=""
if command -v magick >/dev/null 2>&1; then CMD="magick"
elif command -v convert >/dev/null 2>&1; then CMD="convert"
else exit 0
fi
find "$ROOT" -type f \\( ${extExpr} \\) -print0 2>/dev/null | while IFS= read -r -d '' src; do
    rel="\${src#$ROOT/}"
    dest="$THUMB_DIR/\${rel//\\//__}"
    if [ -f "$dest" ] && [ "$dest" -nt "$src" ]; then continue; fi
    $CMD "$src" -auto-orient -thumbnail '800x500>' -quality 82 "$dest" 2>/dev/null || true
done
`
        thumbProcess.command = ["bash", "-c", script]
        thumbProcess.running = true
    }

    // ── Navigation ──
    function resetNav() {
        filterQuery = ""
        searchInput.text = ""
        sel = 0
        Qt.callLater(() => searchInput.forceActiveFocus())
    }

    function enterFolder(path) {
        currentPath = path
        viewMode = "folders"
        resetNav()
    }

    function goUp() {
        if (currentPath === "") { viewMode = "all"; resetNav(); return }
        const parts = currentPath.split("/")
        parts.pop()
        currentPath = parts.join("/")
        resetNav()
    }

    function gotoPath(path) {
        currentPath = path
        viewMode = "folders"
        resetNav()
    }

    function toggleMode() {
        viewMode = viewMode === "all" ? "folders" : "all"
        currentPath = ""
        resetNav()
    }

    function activateCurrent() {
        const items = displayedItems
        if (sel < 0 || sel >= items.length) return
        const item = items[sel]
        if (item.type === "folder") enterFolder(item.path)
        else applyWallpaper(item)
    }

    function handleEscape() {
        if (filterQuery !== "") {
            filterQuery = ""
            searchInput.text = ""
            return
        }
        if (viewMode === "folders" && currentPath !== "") { goUp(); return }
        if (viewMode === "folders") { viewMode = "all"; resetNav(); return }
        shown = false
    }

    // ── Apply ──
    function applyWallpaper(item) {
        if (!item || item.type !== "wallpaper") return

        const script = `
WALL="$1"
CACHE_DIR="$2"
DUR="$3"
FPS="$4"
BACKEND_PREF="$5"
TYPES_STR="$6"

mkdir -p "$CACHE_DIR"
printf '%s' "$WALL" > "$CACHE_DIR/last_wallpaper"

LOG="$CACHE_DIR/apply.log"
if [ -f "$LOG" ] && [ "$(stat -c%s "$LOG" 2>/dev/null || echo 0)" -gt 1000000 ]; then
    : > "$LOG"
fi
exec >> "$LOG" 2>&1
echo ""
echo "=== $(date '+%F %T') ==="
echo "WALL=$WALL"
echo "TYPES=$TYPES_STR"

BACKEND="$BACKEND_PREF"
if [ "$BACKEND" = "auto" ] || [ -z "$BACKEND" ]; then
    if command -v awww >/dev/null 2>&1; then BACKEND="awww"
    elif command -v swww >/dev/null 2>&1; then BACKEND="swww"
    elif command -v hyprctl >/dev/null 2>&1; then BACKEND="hyprpaper"
    else BACKEND="none"
    fi
fi
echo "BACKEND=$BACKEND"

pick_transition() {
    local -a arr
    read -r -a arr <<< "$TYPES_STR"
    local n=\${#arr[@]}
    if [ "$n" -eq 0 ]; then echo "fade"; return; fi
    local idx=$((RANDOM % n))
    echo "\${arr[$idx]}"
}

case "$BACKEND" in
    awww)
        pgrep -x awww-daemon >/dev/null 2>&1 || { awww-daemon >/dev/null 2>&1 & sleep 0.6; }
        T=$(pick_transition)
        echo "TRANSITION=$T"
        if ! awww img --transition-type "$T" --transition-duration "$DUR" --transition-fps "$FPS" "$WALL"; then
            echo "awww transition failed, trying plain"
            awww img "$WALL" || echo "awww FAILED"
        fi
        ;;
    swww)
        pgrep -x swww-daemon >/dev/null 2>&1 || { swww-daemon >/dev/null 2>&1 & sleep 0.6; }
        T=$(pick_transition)
        echo "TRANSITION=$T"
        if ! swww img --transition-type "$T" --transition-duration "$DUR" --transition-fps "$FPS" "$WALL"; then
            echo "swww transition failed, trying plain"
            swww img "$WALL" || echo "swww FAILED"
        fi
        ;;
    hyprpaper)
        pgrep -x hyprpaper >/dev/null 2>&1 || echo "WARN: hyprpaper not running"
        if hyprctl hyprpaper wallpaper ",$WALL"; then
            echo "hyprpaper OK (direct)"
        else
            echo "hyprpaper direct failed, preloading + per-monitor"
            hyprctl hyprpaper preload "$WALL" || true
            sleep 0.15
            MONS=$(hyprctl monitors 2>/dev/null | awk '/^Monitor /{print $2}')
            if [ -n "$MONS" ]; then
                for mon in $MONS; do
                    hyprctl hyprpaper wallpaper "$mon,$WALL" || true
                done
            else
                hyprctl hyprpaper wallpaper ",$WALL" || true
            fi
        fi
        ;;
    *)
        echo "No wallpaper backend found"
        exit 1
        ;;
esac

tzk-theme "$WALL" 2>/dev/null || echo "tzk-theme FAILED"
`
        Quickshell.execDetached([
            "bash", "-c", script, "apply",
            item.path,
            settings.cacheDir,
            String(settings.transitionDuration),
            String(settings.transitionFps),
            settings.wallpaperBackend,
            settings.setAnimations.join(" ")
        ])
        Quickshell.execDetached([
            "bash", "-c", 'printf "%s %s %s" "$1" "$2" "$3" > "$4/glyph-look"', "save",
            String(look), String(pitch), String(bright), settings.cacheDir
        ])
        currentWall = item.path
        shown = false
    }

    // ── Lifecycle ──
    onShownChanged: {
        if (shown) {
            mode = "normal"
            viewMode = "all"
            currentPath = ""
            filterQuery = ""
            searchInput.text = ""
            sel = 0
            viewPath = ""
            viewThumb = ""
            scan()
            Qt.callLater(() => searchInput.forceActiveFocus())
        }
    }

    Component.onCompleted: {
        Quickshell.execDetached(["bash", "-c",
            "mkdir -p '" + settings.cacheDir + "' '" + settings.thumbDir + "'"])
    }

    IpcHandler {
        target: "wallpaper"
        function toggle() { picker.shown = !picker.shown }
        function open()   { picker.shown = true }
        function close()  { picker.shown = false }
    }

    // ── Keyboard ──
    function handleKey(event) {
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0
        const up = event.key === Qt.Key_Up, down = event.key === Qt.Key_Down
        event.accepted = true

        if (event.key === Qt.Key_Left) { go(-1); return }
        if (event.key === Qt.Key_Right) { go(1); return }
        if (event.key === Qt.Key_PageUp) { go(-5); return }
        if (event.key === Qt.Key_PageDown) { go(5); return }
        if (event.key === Qt.Key_Home) { sel = 0; return }
        if (event.key === Qt.Key_End) { sel = Math.max(0, displayedItems.length - 1); return }
        if (up || down) { go(up ? -5 : 5); return }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { activateCurrent(); return }
        if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) { toggleMode(); return }

        if (mode === "insert") {
            if (event.key === Qt.Key_Escape) { mode = "normal"; return }
            event.accepted = false
            return
        }

        switch (event.key) {
        case Qt.Key_Escape:
            handleEscape()
            break
        case Qt.Key_I:
        case Qt.Key_Slash:
            mode = "insert"
            searchInput.forceActiveFocus()
            break
        case Qt.Key_H:
            go(-1)
            break
        case Qt.Key_L:
            go(1)
            break
        case Qt.Key_G:
            sel = shift ? Math.max(0, displayedItems.length - 1) : 0
            break
        case Qt.Key_Space:
            activateCurrent()
            break
        case Qt.Key_Backspace:
            if (viewMode === "folders") goUp()
            break
        }
    }

    // ── UI ──
    function paintDots(canvas, gap, alpha) {
        const ctx = canvas.getContext("2d")
        ctx.reset()
        ctx.fillStyle = "rgba(" + Math.round(pal.fg.r * 255) + "," + Math.round(pal.fg.g * 255) + "," + Math.round(pal.fg.b * 255) + "," + alpha + ")"
        for (let y = gap / 2; y < canvas.height; y += gap)
            for (let x = gap / 2; x < canvas.width; x += gap) {
                ctx.beginPath()
                ctx.arc(x, y, 1, 0, Math.PI * 2)
                ctx.fill()
            }
    }

    PanelWindow {
        id: win

        property real t: picker.shown ? 1 : 0
        Behavior on t { NumberAnimation { duration: 320; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.2, 0, 0, 1, 1, 1] } }

        // the deck glides with one animation: pos follows sel
        property real pos: picker.sel
        Behavior on pos { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }

        // ── deck geometry (design px on a 1920x1080 canvas) ──
        readonly property real cardW: 560
        readonly property real cardH: 350
        readonly property real tilt: 58       // degrees of the neighbours
        readonly property real tiltDir: 1     // if the side cards turn AWAY from the centre, set this to -1
        readonly property real deckY: 450
        function offX(d) {
            const a = Math.abs(d), x = a <= 1 ? 470 * a : 470 + (a - 1) * 175
            return d < 0 ? -x : x
        }
        function cardScale(d) { const a = Math.abs(d); return a < 1 ? 1 - 0.2 * a : Math.max(0.5, 0.8 - (a - 1) * 0.06) }
        function angle(d) { return -tiltDir * Math.max(-1, Math.min(1, d)) * tilt }

        readonly property var selItem: picker.displayedItems[picker.sel] || null

        visible: t > 0
        anchors { left: true; right: true; top: true; bottom: true }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        WlrLayershell.namespace: "tzeuk-wallpicker"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: picker.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        Item {
            id: stage
            readonly property real u: win.height / 1080
            width: win.width / u
            height: win.height / u
            scale: u
            transformOrigin: Item.TopLeft
            opacity: win.t

            Rectangle { anchors.fill: parent; color: pal.bg }

            // the selected wallpaper, very faint, as the room the deck stands in
            Image {
                anchors.fill: parent
                source: picker.fileUrl(picker.viewThumb)
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(960, 600)
                asynchronous: true
                opacity: 0.22
            }
            Rectangle { anchors.fill: parent; color: picker.fade(pal.bg, 0.45) }

            // wheel browses; click on empty space puts focus back on the filter input
            MouseArea {
                anchors.fill: parent
                property real acc: 0
                onClicked: searchInput.forceActiveFocus()
                onWheel: w => {
                    acc += w.angleDelta.y || w.angleDelta.x
                    while (Math.abs(acc) >= 120) {
                        picker.go(acc > 0 ? -1 : 1)
                        acc -= Math.sign(acc) * 120
                    }
                }
            }

            // ── header ──
            Item {
                x: 150
                y: 70
                width: stage.width - 300
                height: 60

                Text {
                    anchors.left: parent.left
                    anchors.bottom: parent.bottom
                    text: "WALLPICKER"
                    color: pal.fg
                    font.family: picker.fDot
                    font.weight: Font.Black
                    font.pixelSize: 54
                    font.letterSpacing: 1
                }
                Row {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 10
                    spacing: 14

                    Rectangle {
                        width: 92; height: 28; radius: 14
                        color: viewHover.containsMouse ? picker.fade(pal.accent, 0.15) : "transparent"
                        border.color: pal.accent
                        border.width: viewHover.containsMouse ? 2 : 1
                        Behavior on border.width { NumberAnimation { duration: 120 } }
                        Text {
                            anchors.centerIn: parent
                            text: picker.viewMode === "all" ? "ALL" : "FOLDERS"
                            color: pal.accent
                            font.family: picker.fMono
                            font.pixelSize: 11
                            font.letterSpacing: 1.5
                        }
                        MouseArea {
                            id: viewHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: picker.toggleMode()
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: picker.pad2(picker.displayedItems.length)
                        color: pal.fg
                        font.family: picker.fDot
                        font.weight: Font.Black
                        font.pixelSize: 28
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 9; height: 9; radius: 5
                        color: pal.accent
                        SequentialAnimation on opacity {
                            running: win.visible
                            loops: Animation.Infinite
                            NumberAnimation { to: 0.2; duration: 800 }
                            NumberAnimation { to: 1.0; duration: 800 }
                        }
                    }
                }
            }

            // ── filter ──
            Rectangle {
                id: searchBox
                x: (stage.width - width) / 2
                y: 156
                width: 560
                height: 42
                radius: 21
                color: "transparent"
                border.width: 1
                border.color: picker.mode === "insert" ? pal.fg
                    : (searchBoxHover.containsMouse ? picker.dim(0.55) : picker.dim(0.25))
                Behavior on border.color { ColorAnimation { duration: 120 } }

                Text {
                    id: prompt
                    anchors.left: parent.left
                    anchors.leftMargin: 18
                    anchors.verticalCenter: parent.verticalCenter
                    text: "/"
                    color: pal.accent
                    font.family: picker.fDot
                    font.weight: Font.Black
                    font.pixelSize: 20
                }

                Rectangle {
                    id: modeBadge
                    z: 101
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    width: 76; height: 26; radius: 13
                    color: picker.mode === "insert"
                        ? (modeBadgeHover.containsMouse ? picker.fade(pal.accent, 0.15) : "transparent")
                        : pal.fg
                    border.width: picker.mode === "insert" ? 1 : 0
                    border.color: pal.accent
                    Behavior on color { ColorAnimation { duration: 120 } }

                    Text {
                        anchors.centerIn: parent
                        text: picker.mode === "insert" ? "INSERT" : "NORMAL"
                        color: picker.mode === "insert" ? pal.accent : pal.bg
                        font.family: picker.fMono
                        font.pixelSize: 10
                        font.letterSpacing: 1
                    }
                    MouseArea {
                        id: modeBadgeHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            picker.mode = picker.mode === "insert" ? "normal" : "insert"
                            if (picker.mode === "insert") searchInput.forceActiveFocus()
                        }
                    }
                }

                TextInput {
                    id: searchInput
                    z: 1
                    anchors.left: prompt.right
                    anchors.leftMargin: 10
                    anchors.right: modeBadge.left
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    color: pal.fg
                    selectionColor: pal.accent
                    selectedTextColor: pal.fg
                    font.family: picker.fSans
                    font.pixelSize: 15
                    clip: true
                    readOnly: picker.mode === "normal"
                    inputMethodHints: Qt.ImhNoPredictiveText

                    onTextChanged: {
                        picker.filterQuery = text.toLowerCase()
                        picker.sel = 0
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: searchInput.text.length === 0
                        text: "FILTER BY NAME..."
                        color: picker.dim(0.4)
                        font.family: picker.fMono
                        font.pixelSize: 11
                        font.letterSpacing: 1.5
                    }

                    cursorDelegate: Rectangle {
                        width: picker.mode === "insert" ? 2 : 0
                        color: pal.accent
                        visible: picker.mode === "insert"
                    }

                    Keys.onPressed: (event) => picker.handleKey(event)
                }

                MouseArea {
                    id: searchBoxHover
                    z: 100
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: picker.mode === "normal"
                    cursorShape: Qt.IBeamCursor
                    onClicked: {
                        picker.mode = "insert"
                        searchInput.forceActiveFocus()
                    }
                }
            }

            // breadcrumb (folders view)
            Row {
                visible: picker.viewMode === "folders"
                x: (stage.width - width) / 2
                y: 212
                spacing: 8
                Repeater {
                    model: picker.breadcrumb
                    delegate: Row {
                        id: crumb
                        spacing: 8
                        readonly property bool isLast: index === picker.breadcrumb.length - 1
                        Text {
                            text: modelData.label
                            color: crumb.isLast || crumbHover.hovered ? pal.fg : picker.dim(0.5)
                            font.family: picker.fMono
                            font.pixelSize: 11
                            font.letterSpacing: 1
                            HoverHandler { id: crumbHover; enabled: !crumb.isLast; cursorShape: Qt.PointingHandCursor }
                            TapHandler { enabled: !crumb.isLast; onTapped: picker.gotoPath(modelData.path) }
                        }
                        Text { visible: !crumb.isLast; text: "/"; color: picker.dim(0.3); font.family: picker.fMono; font.pixelSize: 11 }
                    }
                }
            }

            // dot rules around the deck
            Canvas {
                id: ruleTop
                x: 150; y: 246
                width: stage.width - 300; height: 4
                onPaint: picker.paintDots(ruleTop, 5, 0.4)
                onWidthChanged: requestPaint()
            }
            Canvas {
                id: ruleBottom
                x: 150; y: 684
                width: stage.width - 300; height: 4
                onPaint: picker.paintDots(ruleBottom, 5, 0.4)
                onWidthChanged: requestPaint()
            }

            // ── the deck ──
            Repeater {
                model: picker.displayedItems
                delegate: Item {
                    id: card
                    required property var modelData
                    required property int index
                    readonly property real d: index - win.pos
                    readonly property real ad: Math.abs(d)
                    readonly property bool isFolder: modelData.type === "folder"
                    readonly property var shot: isFolder ? modelData.preview : modelData
                    readonly property bool isSel: index === picker.sel

                    visible: ad < 4.6
                    width: win.cardW
                    height: win.cardH
                    x: stage.width / 2 + win.offX(d) - width / 2
                    y: win.deckY - height / 2
                    z: 100 - ad * 10
                    scale: win.cardScale(d)
                    opacity: Math.max(0, 1 - ad * 0.2)
                    transform: Rotation {
                        origin.x: card.width / 2
                        origin.y: card.height / 2
                        axis { x: 0; y: 1; z: 0 }
                        angle: win.angle(card.d)
                    }

                    Rectangle { anchors.fill: parent; color: pal.bg }

                    Loader {
                        anchors.fill: parent
                        active: card.visible && !!card.shot
                        sourceComponent: Image {
                            property bool fb: false
                            source: picker.fileUrl(fb ? card.shot.path : card.shot.thumb)
                            fillMode: Image.PreserveAspectCrop
                            sourceSize: Qt.size(800, 500)
                            asynchronous: true
                            onStatusChanged: if (status === Image.Error && !fb) fb = true
                        }
                    }

                    // side cards are dimmed
                    Rectangle { anchors.fill: parent; color: Qt.rgba(0, 0, 0, Math.min(1, card.ad) * 0.45) }

                    // folder: dark veil + name + count
                    Rectangle {
                        visible: card.isFolder
                        anchors.fill: parent
                        color: picker.fade(pal.bg, card.shot ? 0.6 : 1)
                    }
                    Column {
                        visible: card.isFolder
                        anchors.centerIn: parent
                        spacing: 10
                        width: parent.width - 60
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            text: card.isFolder ? card.modelData.name.toUpperCase() : ""
                            color: pal.fg
                            font.family: picker.fBold
                            font.pixelSize: 30
                            font.letterSpacing: 3
                        }
                        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 32; height: 2; color: pal.accent }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: card.isFolder ? picker.pad2(card.modelData.count) + " ITEM" + (card.modelData.count === 1 ? "" : "S") : ""
                            color: picker.dim(0.7)
                            font.family: picker.fMono
                            font.pixelSize: 13
                            font.letterSpacing: 1
                        }
                    }

                    // live now
                    Rectangle {
                        visible: !card.isFolder && card.modelData.path === picker.currentWall
                        x: 14; y: 14
                        height: 24
                        width: nowRow.width + 20
                        radius: 12
                        color: picker.fade(pal.bg, 0.75)
                        border.width: 1
                        border.color: pal.accent
                        Row {
                            id: nowRow
                            anchors.centerIn: parent
                            spacing: 6
                            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 7; height: 7; radius: 4; color: pal.accent }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "NOW"
                                color: pal.fg
                                font.family: picker.fMono
                                font.pixelSize: 10
                                font.letterSpacing: 1.5
                            }
                        }
                    }

                    // frame; the selected one gets a red foot
                    Rectangle {
                        anchors.fill: parent
                        color: "transparent"
                        border.width: card.isSel ? 2 : 1
                        border.color: picker.dim(card.isSel ? 1 : 0.3)
                    }
                    Rectangle {
                        visible: card.isSel
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        height: 4
                        color: pal.accent
                    }

                    TapHandler {
                        onTapped: {
                            picker.mode = "normal"
                            if (card.isSel) picker.activateCurrent()
                            else picker.sel = card.index
                            searchInput.forceActiveFocus()
                        }
                    }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                }
            }

            // ── info under the deck ──
            Column {
                x: (stage.width - width) / 2
                y: 722
                width: 1000
                spacing: 8

                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: picker.scanning && picker.displayedItems.length === 0 ? "SCANNING..."
                        : picker.displayedItems.length === 0 ? (picker.filterQuery !== "" ? "NO MATCHES" : "EMPTY")
                        : picker.selName.toUpperCase()
                    color: pal.fg
                    font.family: picker.fBold
                    font.pixelSize: 30
                    font.letterSpacing: 3
                }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideMiddle
                    text: !win.selItem ? "" : win.selItem.type === "folder"
                        ? picker.pad2(win.selItem.count) + " items · enter to open"
                        : win.selItem.relative
                    color: picker.dim(0.45)
                    font.family: picker.fMono
                    font.pixelSize: 12
                    font.letterSpacing: 1.2
                }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    topPadding: 14
                    spacing: 10
                    Text {
                        id: cnt
                        text: picker.pad2(picker.displayedItems.length === 0 ? 0 : picker.sel + 1)
                        color: pal.fg
                        font.family: picker.fDot
                        font.weight: Font.Black
                        font.pixelSize: 84
                    }
                    Text {
                        anchors.baseline: cnt.baseline
                        text: "/" + picker.pad2(picker.displayedItems.length)
                        color: picker.dim(0.35)
                        font.family: picker.fDot
                        font.weight: Font.Black
                        font.pixelSize: 34
                    }
                }
            }

            // ── pywal palette: click a color to copy its hex ──
            Column {
                visible: picker.palette.length > 0
                x: (stage.width - width) / 2
                y: 928
                spacing: 8
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: picker.copied !== "" ? "COPIED  " + picker.copied.toUpperCase() : "PALETTE · CLICK A COLOR TO COPY"
                    color: picker.copied !== "" ? pal.accent : picker.dim(0.45)
                    font.family: picker.fMono
                    font.pixelSize: 10
                    font.letterSpacing: 1.5
                }
                Row {
                    spacing: 6
                    Repeater {
                        model: picker.palette
                        delegate: Item {
                            id: sw
                            required property string modelData
                            width: 84
                            height: 44
                            Rectangle {
                                width: parent.width
                                height: 20
                                radius: 10
                                color: sw.modelData
                                border.width: hov.hovered ? 2 : 1
                                border.color: picker.dim(hov.hovered ? 0.9 : 0.25)
                            }
                            Text {
                                y: 28
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                text: sw.modelData.toUpperCase()
                                color: hov.hovered ? pal.fg : picker.dim(0.5)
                                font.family: picker.fMono
                                font.pixelSize: 10
                                font.letterSpacing: 1
                            }
                            HoverHandler { id: hov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: picker.copyHex(sw.modelData) }
                        }
                    }
                }
            }

            // ── hints ──
            Row {
                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 50 }
                spacing: 34
                Repeater {
                    model: picker.mode === "insert"
                        ? ["←→ browse", "↵ set", "esc normal"]
                        : ["←→ browse", "↵ set", "i filter", "tab view", "↑↓ jump 5", "esc back"]
                    Text {
                        required property string modelData
                        text: modelData
                        color: picker.dim(0.45)
                        font.family: picker.fMono
                        font.pixelSize: 10
                        font.letterSpacing: 1
                        font.capitalization: Font.AllUppercase
                    }
                }
            }
        }
    }
}
