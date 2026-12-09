import QtQuick
import QtQuick.Shapes

// An eye that closes and opens slowly, to be mirrored by the viewer.
Item {
    id: root

    property real open: 1 // 1 = fully open, 0 = closed

    SequentialAnimation on open {
        loops: Animation.Infinite
        NumberAnimation { to: 0; duration: 800; easing.type: Easing.InOutSine }
        PauseAnimation { duration: 1400 }
        NumberAnimation { to: 1; duration: 800; easing.type: Easing.InOutSine }
        PauseAnimation { duration: 1000 }
    }

    NumberAnimation on opacity {
        from: 0
        to: 1
        duration: 800
    }

    Column {
        anchors.centerIn: parent
        spacing: 48

        Item {
            id: eye
            anchors.horizontalCenter: parent.horizontalCenter
            width: 320
            height: 160

            Rectangle {
                anchors.centerIn: parent
                width: eye.height * 0.36
                height: width
                radius: width / 2
                color: "#ffd9a0"
                opacity: Math.max(0, 2 * root.open - 1)
            }

            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    strokeColor: "#ffd9a0"
                    strokeWidth: 3
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    startX: 0
                    startY: eye.height / 2

                    // Upper lid: its control point moves down onto the lower lid.
                    PathQuad {
                        x: eye.width
                        y: eye.height / 2
                        controlX: eye.width / 2
                        controlY: eye.height * (1.5 - 2 * root.open)
                    }
                    PathQuad {
                        x: 0
                        y: eye.height / 2
                        controlX: eye.width / 2
                        controlY: eye.height * 1.5
                    }
                }
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Blink slowly"
            color: "#c0ffffff"
            font.pixelSize: 22
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.open < 0.5 ? "Close your eyes gently" : "Open"
            color: "#70ffffff"
            font.pixelSize: 15
        }
    }
}
