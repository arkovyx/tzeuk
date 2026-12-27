import QtQuick
import Quickshell
import Quickshell.Wayland

import "../themes"
import "../palette"

// Screenshot editor (click the card after a shot): the screen almost dark, the shot in a frame with corner dots like the
// viewfinder; tools as chips in a pill, inks as circles, sizes as dots. Marks live in the shot's pixels and are baked in
// with grabToImage at the shot's own size: Ctrl+C / Enter = copy (a /tmp file: the shot's own if it was one, a new one
// if it was kept, so a saved shot is never changed), Ctrl+S = also save. P A R B T tool, 1-4 ink, [ ] size,
// Ctrl+Z undo, Esc discards. The inks are content baked into the image, not UI: fixed colours.
Scope {
    readonly property var pal: PaletteState.of("shot", Theme)
    id: root

    readonly property int dur: 320
    readonly property var glide: [0.2, 0, 0, 1, 1, 1]
    function fade(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }

    readonly property var tools: ["pen", "arrow", "rect", "blur", "text"]
    readonly property var hotkeys: [Qt.Key_P, Qt.Key_A, Qt.Key_R, Qt.Key_B, Qt.Key_T]
    readonly property var inks: ["#FF3B30", "#FFFFFF", "#000000", "#8C8C8C"]
    readonly property var sizes: [3, 6, 12]          // stroke in logical px; in the shot x dpr

    readonly property string shot: Shot.editing
    property int tool: 0
    property int ink: 0
    property int size: 1
    property var marks: []
    property var live: null
    readonly property var scr: Shot.scr || Quickshell.screens[0]
    readonly property real dpr: scr ? scr.devicePixelRatio : 1
    readonly property real w: sizes[size] * dpr

    onShotChanged: {
        if (shot === "") return
        marks = []
        live = null
        typing.visible = false
        st.forceActiveFocus()
    }
    function close() { Shot.editing = "" }

    function commitWord() {
        if (!typing.visible) return
        if (typing.text.trim() !== "")
            marks = marks.concat([{ k: "text", c: inks[ink], s: typing.font.pixelSize, x: typing.x, y: typing.y, t: typing.text }])
        typing.visible = false
        st.forceActiveFocus()
    }

    // keep: also into the kept folder (Shot.done copies it there and to the clipboard)
    function finish(keep) {
        commitWord()
        var path = shot
        canvas.grabToImage(function (r) {
            if (!r.saveToFile(path)) {
                Quickshell.execDetached(["notify-send", "-a", "tzeuk", "-u", "critical", "screenshot", "couldn't write " + path])
                return
            }
            Shot.done(path, keep, false)
            root.close()
        }, Qt.size(img.implicitWidth, img.implicitHeight))
    }

    PanelWindow {
        id: win

        property real t: root.shot !== "" ? 1 : 0
        Behavior on t { NumberAnimation { duration: root.dur; easing.type: Easing.BezierSpline; easing.bezierCurve: root.glide } }

        screen: root.scr
        visible: t > 0
        anchors { left: true; right: true; top: true; bottom: true }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.shot !== "" ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        WlrLayershell.namespace: "tzeuk-shot-edit"

        Rectangle { anchors.fill: parent; color: root.fade(pal.bg, 0.96); opacity: win.t }

        Item {
            id: st
            anchors.fill: parent
            focus: true
            Keys.onPressed: e => {
                var t = root.hotkeys.indexOf(e.key), ctrl = (e.modifiers & Qt.ControlModifier) !== 0
                if (e.key === Qt.Key_Escape) root.close()
                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || (ctrl && e.key === Qt.Key_C)) root.finish(false)
                else if (ctrl && e.key === Qt.Key_S) root.finish(true)
                else if (ctrl && e.key === Qt.Key_Z) root.marks = root.marks.slice(0, -1)
                else if (ctrl) return
                else if (t >= 0) root.tool = t
                else if (e.key >= Qt.Key_1 && e.key <= Qt.Key_4) root.ink = e.key - Qt.Key_1
                else if (e.key === Qt.Key_BracketLeft) root.size = Math.max(0, root.size - 1)
                else if (e.key === Qt.Key_BracketRight) root.size = Math.min(2, root.size + 1)
                else return
                e.accepted = true
            }

            // the shot fits between the labels and the pill, never above 1:1; grows in from 96%
            Item {
                id: frame
                readonly property real fit: Math.min(1 / root.dpr, (st.width - 240) / Math.max(1, img.implicitWidth),
                                                     (st.height - 140 - 220) / Math.max(1, img.implicitHeight))
                width: img.implicitWidth * fit
                height: img.implicitHeight * fit
                x: (st.width - width) / 2
                y: 140 + (st.height - 140 - 220 - height) / 2
                opacity: win.t
                scale: 0.96 + 0.04 * win.t

                Item {
                    id: canvas
                    width: img.implicitWidth
                    height: img.implicitHeight
                    scale: frame.fit
                    transformOrigin: Item.TopLeft

                    Image {
                        id: img
                        source: root.shot !== "" ? "file://" + root.shot : ""
                        cache: false
                        smooth: true
                        mipmap: true
                    }
                    Repeater {
                        model: root.marks
                        Mark { required property var modelData; m: modelData; src: img }
                    }
                    Repeater {
                        model: root.live ? [root.live] : []
                        Mark { required property var modelData; m: modelData; src: img }
                    }

                    TextInput {
                        id: typing
                        visible: false
                        font.family: Theme.fontSans
                        font.pixelSize: root.w * 6
                        font.weight: Font.DemiBold
                        color: root.inks[root.ink]
                        selectionColor: pal.line
                        cursorDelegate: Rectangle { width: 2 * root.dpr; color: pal.accent }
                        onAccepted: root.commitWord()
                        Keys.onEscapePressed: { visible = false; st.forceActiveFocus() }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: root.tool === 4 ? Qt.IBeamCursor : Qt.CrossCursor
                        onPressed: e => {
                            root.commitWord()
                            var c = root.inks[root.ink]
                            if (root.tool === 0) root.live = { k: "pen", c: c, w: root.w, pts: [Qt.point(e.x, e.y)] }
                            else if (root.tool === 4) {
                                typing.text = ""
                                typing.x = e.x
                                typing.y = e.y - typing.height / 2
                                typing.visible = true
                                typing.forceActiveFocus()
                            } else root.live = { k: root.tools[root.tool], c: c, w: root.w, x1: e.x, y1: e.y, x2: e.x, y2: e.y }
                        }
                        onPositionChanged: e => {
                            var l = root.live
                            if (!l) return
                            if (l.k === "pen") root.live = Object.assign({}, l, { pts: l.pts.concat([Qt.point(e.x, e.y)]) })
                            else root.live = Object.assign({}, l, { x2: e.x, y2: e.y })
                        }
                        onReleased: {
                            var l = root.live
                            root.live = null
                            if (l && (l.k === "pen" ? l.pts.length > 1 : Math.hypot(l.x2 - l.x1, l.y2 - l.y1) > 4 * root.dpr))
                                root.marks = root.marks.concat([l])
                        }
                    }
                }

                // frame and corner dots, like the viewfinder
                Rectangle { anchors.fill: parent; anchors.margins: -1; color: "transparent"; border.width: 1; border.color: pal.line }
                Repeater {
                    model: 4
                    Rectangle {
                        required property int index
                        x: (index % 2 ? frame.width : 0) - 6
                        y: (index > 1 ? frame.height : 0) - 6
                        width: 12
                        height: 12
                        radius: 6
                        color: pal.fg
                    }
                }
                Item {
                    y: -height - 18
                    width: parent.width
                    height: dims.height
                    Lb { x: 2; anchors.bottom: parent.bottom; text: "edit · " + root.tools[root.tool]; color: pal.fg }
                    Row {
                        anchors.right: parent.right
                        anchors.rightMargin: 2
                        spacing: 14
                        Lb { anchors.bottom: parent.bottom; text: root.marks.length + (root.marks.length === 1 ? " mark" : " marks") }
                        Num { id: dims; text: img.implicitWidth + "×" + img.implicitHeight; font.pixelSize: 44 }
                    }
                }
            }

            // tools as chips; then inks as circles and sizes as dots. They slide up from the bottom
            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 44 - 24 * (1 - win.t)
                opacity: win.t
                spacing: 12
                Pill {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 6
                    Repeater {
                        model: root.tools
                        Chip {
                            required property string modelData
                            required property int index
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData
                            selected: index === root.tool
                            onClicked: { root.commitWord(); root.tool = index }
                        }
                    }
                    Sep {}
                    Repeater {
                        model: root.inks
                        Item {
                            required property color modelData
                            required property int index
                            width: 30
                            height: 36
                            Rectangle {
                                anchors.centerIn: parent
                                width: 26
                                height: 26
                                radius: 13
                                color: "transparent"
                                border.width: 1.5
                                border.color: index === root.ink ? pal.fg : "transparent"
                            }
                            Rectangle {
                                anchors.centerIn: parent
                                width: 16
                                height: 16
                                radius: 8
                                color: modelData
                                border.width: 1
                                border.color: pal.line
                            }
                            TapHandler { onTapped: root.ink = index }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                        }
                    }
                    Sep {}
                    Repeater {
                        model: root.sizes
                        Item {
                            required property int modelData
                            required property int index
                            width: 26
                            height: 36
                            Rectangle {
                                anchors.centerIn: parent
                                width: modelData + 4
                                height: width
                                radius: width / 2
                                color: index === root.size ? pal.fg : pal.nText
                                Behavior on color { ColorAnimation { duration: root.dur } }
                            }
                            TapHandler { onTapped: root.size = index }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                        }
                    }
                    Item { width: 8; height: 36 }
                }
                Pill {
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: 36
                    pad: 22
                    spacing: 28
                    Repeater {
                        model: ["p a r b t tool", "1-4 ink", "[ ] size", "ctrl+z undo", "↵ save · copy", "esc discard"]
                        Lb { required property string modelData; anchors.verticalCenter: parent.verticalCenter; text: modelData; px: 10 }
                    }
                }
            }
        }
    }
}
