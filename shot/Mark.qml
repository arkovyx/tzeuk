import QtQuick
import QtQuick.Shapes

import "../themes"

// one editor mark, in the shot's pixels
Item {
    id: mk

    property var m
    property Item src        // the shot, for blur
    readonly property real x0: Math.min(m.x1, m.x2)
    readonly property real y0: Math.min(m.y1, m.y2)
    readonly property real w0: Math.abs(m.x2 - m.x1)
    readonly property real h0: Math.abs(m.y2 - m.y1)

    Loader {
        sourceComponent: ({ pen: pen, arrow: arrow, rect: rectC, blur: blur, text: word })[mk.m.k]
    }

    Component {
        id: pen
        Shape {
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: mk.m.c
                strokeWidth: mk.m.w
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathPolyline { path: mk.m.pts }
            }
        }
    }
    Component {
        id: arrow
        Shape {
            id: ar
            readonly property real a: Math.atan2(mk.m.y2 - mk.m.y1, mk.m.x2 - mk.m.x1)
            readonly property real hl: mk.m.w * 4
            readonly property point base: Qt.point(mk.m.x2 - Math.cos(a) * hl * 0.8, mk.m.y2 - Math.sin(a) * hl * 0.8)
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: mk.m.c
                strokeWidth: mk.m.w
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                PathPolyline { path: [Qt.point(mk.m.x1, mk.m.y1), ar.base] }
            }
            ShapePath {
                strokeColor: "transparent"
                fillColor: mk.m.c
                PathPolyline {
                    path: [Qt.point(mk.m.x2, mk.m.y2),
                           Qt.point(mk.m.x2 - Math.cos(ar.a - 0.45) * ar.hl, mk.m.y2 - Math.sin(ar.a - 0.45) * ar.hl),
                           Qt.point(mk.m.x2 - Math.cos(ar.a + 0.45) * ar.hl, mk.m.y2 - Math.sin(ar.a + 0.45) * ar.hl),
                           Qt.point(mk.m.x2, mk.m.y2)]
                }
            }
        }
    }
    Component {
        id: rectC
        Rectangle {
            x: mk.x0 - mk.m.w / 2
            y: mk.y0 - mk.m.w / 2
            width: mk.w0 + mk.m.w
            height: mk.h0 + mk.m.w
            color: "transparent"
            border.width: mk.m.w
            border.color: mk.m.c
        }
    }
    // blur: that part of the shot in big pixels
    Component {
        id: blur
        ShaderEffectSource {
            readonly property real px: mk.m.w * 3
            x: mk.x0
            y: mk.y0
            width: mk.w0
            height: mk.h0
            sourceItem: mk.src
            sourceRect: Qt.rect(mk.x0, mk.y0, mk.w0, mk.h0)
            textureSize: Qt.size(Math.max(1, Math.ceil(mk.w0 / px)), Math.max(1, Math.ceil(mk.h0 / px)))
            smooth: false
        }
    }
    Component {
        id: word
        Text {
            x: mk.m.x
            y: mk.m.y
            text: mk.m.t
            font.family: Theme.fontSans
            font.pixelSize: mk.m.s
            font.weight: Font.DemiBold
            color: mk.m.c
            style: Text.Outline
            styleColor: Qt.colorEqual(mk.m.c, "#000000") ? "#FFFFFF" : "#000000"
        }
    }
}
