import QtQuick
import QtQuick.Shapes

// Dusk landscape shown while the viewer looks away from the screen or moves around.
Item {
    id: root

    readonly property bool moving: Session.phase?.kind === "move"
    readonly property int ridgeCount: 5

    NumberAnimation on opacity {
        from: 0
        to: 1
        duration: 1500
    }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#0b1220" }
            GradientStop { position: 0.35; color: "#2a3560" }
            GradientStop { position: 0.6; color: "#e8a87c" }
            GradientStop { position: 1; color: "#e8a87c" }
        }
    }

    Rectangle {
        x: parent.width * 0.62
        y: parent.height * 0.5
        width: parent.height * 0.12
        height: width
        radius: width / 2
        color: "#ffe9c4"
    }

    // Ridges from far to near. Distant ones are paler and drift more slowly,
    // which gives the scene its depth.
    Repeater {
        model: root.ridgeCount

        Shape {
            id: ridge

            required property int index
            readonly property real depth: index / (root.ridgeCount - 1) // 0 = farthest
            readonly property real drift: root.width * 0.03 * (index + 1)
            readonly property real level: root.height * (0.6 + 0.26 * depth)
            readonly property real relief: root.height * (0.1 - 0.05 * depth)

            width: root.width + drift
            height: root.height
            preferredRendererType: Shape.CurveRenderer

            NumberAnimation on x {
                from: 0
                to: -ridge.drift
                duration: 240000
            }

            ShapePath {
                strokeColor: "transparent"
                fillColor: Qt.rgba(0.62 - 0.58 * ridge.depth, 0.5 - 0.44 * ridge.depth, 0.6 - 0.48 * ridge.depth, 1)

                PathPolyline {
                    path: {
                        let points = [Qt.point(0, ridge.height)];
                        let k = 2 * Math.PI / root.width;
                        let shift = ridge.index * 1.9;
                        for (let x = 0; x <= ridge.width + 8; x += 8) {
                            let wave = 0.55 * Math.sin(1.3 * k * x + shift)
                                + 0.3 * Math.sin(3.1 * k * x + 2 * shift)
                                + 0.15 * Math.sin(7.3 * k * x + 3 * shift);
                            points.push(Qt.point(x, ridge.level - ridge.relief * wave));
                        }
                        points.push(Qt.point(ridge.width + 8, ridge.height));
                        return points;
                    }
                }
            }
        }
    }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.1
        spacing: 14

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.moving ? "Stand up and move" : "Look far away"
            color: "#e0ffffff"
            font.pixelSize: 40
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            horizontalAlignment: Text.AlignHCenter
            text: root.moving
                ? "Stretch your neck and shoulders, walk a little, drink some water."
                : "Look away from the screen at something at least 6 metres away.\nA view out of a window is ideal."
            color: "#a0ffffff"
            font.pixelSize: 17
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: {
                let s = Session.phaseRemaining;
                return root.moving ? `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}` : s;
            }
            color: "#ffd9a0"
            font.pixelSize: 64
            font.weight: Font.Light
        }

        Text {
            visible: Session.chime !== ""
            anchors.horizontalCenter: parent.horizontalCenter
            text: "A chime plays when the break is over."
            color: "#70ffffff"
            font.pixelSize: 13
        }
    }
}
