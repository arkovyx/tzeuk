import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import "../themes"

PanelWindow {
    id: win
    property bool opened: false
    signal closeRequested()

    visible: opened
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "tzeuk-overview"
    WlrLayershell.keyboardFocus: opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.anchors { top: true; bottom: true; left: true; right: true }

    // ═══ palette ═══
    readonly property color cBg: Theme.bg
    readonly property color cFg: Theme.fg
    readonly property color cAccent: Theme.accent
    function dim(a) { return Qt.rgba(Theme.fg.r, Theme.fg.g, Theme.fg.b, a) }
    function bgA(a) { return Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, a) }

    readonly property string fDot:  Theme.fontDoto  !== "" ? Theme.fontDoto  : "Doto"
    readonly property string fSans: Theme.fontSans !== "" ? Theme.fontSans : "SpaceGrotesk"
    readonly property string fMono: Theme.fontMono !== "" ? Theme.fontMono : "SpaceMono"

    // ═══ state ═══
    property int selectedWs: 1
    property var selectedWindow: null
    property string query: ""

    readonly property var mon: Hyprland.focusedMonitor
    readonly property int offset: {
        if (!mon || !mon.activeWorkspace || mon.activeWorkspace.id <= 0) return 0
        return Math.floor((mon.activeWorkspace.id - 1) / 10) * 10
    }
    readonly property real monW: mon ? mon.width / mon.scale : 1920
    readonly property real monH: mon ? mon.height / mon.scale : 1080

    onOpenedChanged: {
        if (!opened) return
        query = ""
        selectedWindow = null
        if (mon && mon.activeWorkspace) selectedWs = mon.activeWorkspace.id
        Hyprland.refreshToplevels()
        Hyprland.refreshMonitors()
        filter.forceActiveFocus()
    }

    function windowsOn(id) {
        var out = []
        var list = Hyprland.toplevels.values
        for (var i = 0; i < list.length; i++) {
            if (list[i].workspace && list[i].workspace.id === id) out.push(list[i])
        }
        return out
    }

    function allWindows() {
        var out = []
        var list = Hyprland.toplevels.values
        for (var i = 0; i < list.length; i++) {
            var t = list[i]
            if (t.workspace && t.workspace.id >= offset + 1 && t.workspace.id <= offset + 10) {
                out.push(t)
            }
        }
        return out
    }

    function cls(t) { return t.lastIpcObject && t.lastIpcObject.class ? t.lastIpcObject.class : "" }
    function title(t) { return t.title || "" }

    function matches(t) {
        if (query === "") return true
        var q = query.toLowerCase()
        return title(t).toLowerCase().indexOf(q) >= 0 || cls(t).toLowerCase().indexOf(q) >= 0
    }

    function iconFor(t) {
        var e = DesktopEntries.heuristicLookup(cls(t))
        return Quickshell.iconPath(e ? e.icon : cls(t).toLowerCase(), true)
    }

    function focusWindow(t) {
        Hyprland.focusWindow(t.address)
        closeRequested()
    }

    function moveWindow(t, wsId) {
        Hyprland.moveWindow(t.address, wsId)
        Hyprland.refreshToplevels()
    }

    Timer { id: resync; interval: 250; onTriggered: Hyprland.refreshToplevels() }

    // ═══ background ═══
    Rectangle {
        anchors.fill: parent
        color: bgA(0.92)
        MouseArea { anchors.fill: parent; onClicked: win.closeRequested() }
    }

    Canvas {
        anchors.fill: parent
        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            ctx.fillStyle = dim(0.15)
            var gap = 28
            for (var y = gap / 2; y < height; y += gap) {
                for (var x = gap / 2; x < width; x += gap) {
                    ctx.beginPath()
                    ctx.arc(x, y, 0.7, 0, Math.PI * 2)
                    ctx.fill()
                }
            }
        }
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
    }

    // ═══ main layout ═══
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 60
        anchors.topMargin: Math.max(60, (Theme.barTop || 0) + 40)
        spacing: 32

        // ── search bar ──
        Rectangle {
            Layout.alignment: Qt.AlignHCenter
            implicitWidth: 560
            implicitHeight: 64
            radius: 32
            color: bgA(0.95)
            border.width: 1
            border.color: filter.activeFocus ? cAccent : dim(0.2)
            Behavior on border.color { ColorAnimation { duration: 150 } }

            layer.enabled: true
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: bgA(0.3)
                shadowBlur: 24
                shadowVerticalOffset: 4
            }

            RowLayout {
                anchors.fill: parent
                anchors.margins: 6
                spacing: 0

                Rectangle {
                    Layout.preferredWidth: 52
                    Layout.fillHeight: true
                    radius: 26
                    color: cAccent

                    Text {
                        anchors.centerIn: parent
                        text: ">"
                        color: cBg
                        font.family: fDot
                        font.weight: Font.Black
                        font.pixelSize: 26
                    }
                }

                Item { Layout.preferredWidth: 16 }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: filter.text === ""
                        text: "SEARCH WINDOWS..."
                        color: dim(0.35)
                        font.family: fMono
                        font.pixelSize: 12
                        font.letterSpacing: 2
                    }

                    TextInput {
                        id: filter
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        color: cFg
                        selectionColor: cAccent
                        selectedTextColor: cBg
                        font.family: fSans
                        font.pixelSize: 18
                        inputMethodHints: Qt.ImhNoPredictiveText
                        onTextChanged: query = text

                        cursorDelegate: Rectangle {
                            width: 2
                            height: 24
                            color: cAccent
                            visible: filter.activeFocus
                            Timer { running: filter.activeFocus; interval: 500; repeat: true; onTriggered: parent.opacity = 1 - parent.opacity }
                        }

                        Keys.onEscapePressed: win.closeRequested()
                        Keys.onReturnPressed: {
                            if (selectedWindow) focusWindow(selectedWindow)
                        }
                    }
                }

                Text {
                    Layout.rightMargin: 20
                    text: query === "" ? "ESC CLOSE" : "↵ FOCUS"
                    color: dim(0.4)
                    font.family: fMono
                    font.pixelSize: 10
                    font.letterSpacing: 1.5
                }
            }
        }

        // ── workspace grid ──
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            readonly property int cols: 5
            readonly property int rows: 2
            readonly property real gap: 24
            readonly property real boxW: (width - gap * (cols - 1)) / cols
            readonly property real boxH: (height - gap * (rows - 1)) / rows
            readonly property real scale: boxW / monW

            Repeater {
                model: 10
                delegate: Item {
                    id: wsBox
                    required property int index
                    readonly property int wsId: offset + index + 1
                    readonly property bool active: wsId === selectedWs
                    readonly property var windows: windowsOn(wsId)

                    x: (index % parent.cols) * (parent.boxW + parent.gap)
                    y: Math.floor(index / parent.cols) * (parent.boxH + parent.gap)
                    width: parent.boxW
                    height: parent.boxH

                    // workspace card
                    Rectangle {
                        anchors.fill: parent
                        radius: 24
                        color: active ? bgA(0.6) : bgA(0.3)
                        border.width: active ? 2 : 1
                        border.color: active ? cAccent : dim(0.15)
                        Behavior on color { ColorAnimation { duration: 200 } }
                        Behavior on border.color { ColorAnimation { duration: 200 } }

                        layer.enabled: true
                        layer.effect: MultiEffect {
                            shadowEnabled: active
                            shadowColor: bgA(0.4)
                            shadowBlur: active ? 32 : 0
                            shadowVerticalOffset: active ? 8 : 0
                        }

                        // workspace header
                        Row {
                            x: 16
                            y: 12
                            spacing: 10

                            Text {
                                text: String(wsBox.index + 1).padStart(2, "0")
                                color: active ? cAccent : dim(0.5)
                                font.family: fDot
                                font.weight: Font.Black
                                font.pixelSize: 20
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: wsBox.windows.length + " WIN" + (wsBox.windows.length === 1 ? "" : "S")
                                color: dim(0.4)
                                font.family: fMono
                                font.pixelSize: 9
                                font.letterSpacing: 1.5
                            }
                        }

                        // windows
                        Repeater {
                            model: wsBox.windows
                            delegate: Item {
                                id: winCard
                                required property var modelData
                                readonly property var ipc: modelData.lastIpcObject || {}
                                readonly property var at: ipc.at || [0, 0]
                                readonly property var size: ipc.size || [monW / 2, monH / 2]
                                readonly property bool selected: selectedWindow === modelData
                                readonly property bool hit: matches(modelData)

                                readonly property real cardW: Math.max(80, size[0] * parent.scale)
                                readonly property real cardH: Math.max(60, size[1] * parent.scale)
                                readonly property real cardX: (at[0] - (mon ? mon.x : 0)) * parent.scale
                                readonly property real cardY: (at[1] - (mon ? mon.y : 0)) * parent.scale + 40

                                x: cardX
                                y: cardY
                                width: cardW
                                height: cardH
                                opacity: hit ? 1.0 : 0.2
                                Behavior on opacity { NumberAnimation { duration: 200 } }

                                Rectangle {
                                    anchors.fill: parent
                                    radius: 12
                                    color: cBg
                                    border.width: selected ? 2 : 1
                                    border.color: selected ? cAccent : (winHover.containsMouse ? dim(0.5) : dim(0.2))
                                    Behavior on border.color { ColorAnimation { duration: 150 } }

                                    scale: winHover.containsMouse && !selected ? 1.03 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 150 } }

                                    layer.enabled: true
                                    layer.effect: MultiEffect {
                                        shadowEnabled: selected || winHover.containsMouse
                                        shadowColor: bgA(0.5)
                                        shadowBlur: selected ? 24 : 16
                                        shadowVerticalOffset: selected ? 6 : 4
                                    }

                                    // live preview
                                    ScreencopyView {
                                        anchors.fill: parent
                                        anchors.margins: 2
                                        captureSource: win.opened && winCard.modelData.wayland ? winCard.modelData.wayland : null
                                        live: true
                                        visible: hasContent
                                    }

                                    // fallback icon
                                    Image {
                                        anchors.centerIn: parent
                                        width: Math.min(40, parent.width / 3)
                                        height: width
                                        sourceSize.width: 64
                                        sourceSize.height: 64
                                        source: iconFor(winCard.modelData)
                                        asynchronous: true
                                        visible: !shot.hasContent
                                        layer.enabled: visible
                                        layer.effect: MultiEffect { saturation: -1.0; brightness: 0.2 }
                                    }

                                    // title bar
                                    Rectangle {
                                        anchors.top: parent.top
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        height: 28
                                        radius: 12
                                        color: bgA(0.85)
                                        clip: true

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 8
                                            spacing: 6

                                            Image {
                                                Layout.preferredWidth: 14
                                                Layout.preferredHeight: 14
                                                sourceSize.width: 32
                                                sourceSize.height: 32
                                                source: iconFor(winCard.modelData)
                                                asynchronous: true
                                                layer.enabled: status === Image.Ready
                                                layer.effect: MultiEffect { saturation: -1.0 }
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: title(winCard.modelData) || cls(winCard.modelData)
                                                elide: Text.ElideRight
                                                color: cFg
                                                font.family: fSans
                                                font.pixelSize: 10
                                                font.weight: Font.Medium
                                            }
                                        }
                                    }

                                    // selected indicator
                                    Rectangle {
                                        visible: selected
                                        anchors.top: parent.top
                                        anchors.right: parent.right
                                        anchors.margins: 6
                                        width: 8
                                        height: 8
                                        radius: 4
                                        color: cAccent
                                    }
                                }

                                MouseArea {
                                    id: winHover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onEntered: selectedWindow = winCard.modelData
                                    onClicked: focusWindow(winCard.modelData)
                                }
                            }
                        }

                        // click workspace to switch
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!winHover.containsMouse) {
                                    selectedWs = wsBox.wsId
                                    Hyprland.workspace(wsBox.wsId)
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── footer ──
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 24

            Text {
                text: "CLICK WINDOW TO FOCUS • CLICK WORKSPACE TO SWITCH • TYPE TO FILTER • ESC CLOSE"
                color: dim(0.4)
                font.family: fMono
                font.pixelSize: 10
                font.letterSpacing: 1.5
            }

            Item { Layout.fillWidth: true }

            Row {
                spacing: 12
                Text {
                    text: String(selectedWs).padStart(2, "0")
                    color: cAccent
                    font.family: fDot
                    font.weight: Font.Black
                    font.pixelSize: 18
                }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 6
                    height: 6
                    radius: 3
                    color: cAccent
                    SequentialAnimation on opacity {
                        running: win.opened
                        loops: Animation.Infinite
                        NumberAnimation { to: 0.2; duration: 900 }
                        NumberAnimation { to: 1.0; duration: 900 }
                    }
                }
            }
        }
    }
}
