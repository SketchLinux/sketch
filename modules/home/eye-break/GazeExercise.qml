import QtQuick

// A dot that the eyes follow through a sequence of movement patterns.
Item {
    id: root

    required property real duration // seconds
    property real elapsed: 0

    // Each pattern maps its own progress u in [0, 1] to a point in [-1, 1]²
    // and starts and ends at the centre, so consecutive patterns join smoothly.
    // `share` is the pattern's relative share of the total duration.
    readonly property var patterns: [
        { label: "Side to side", share: 8, at: u => Qt.point(Math.sin(3 * Math.PI * u), 0) },
        { label: "Up and down", share: 6, at: u => Qt.point(0, Math.sin(3 * Math.PI * u)) },
        { label: "Diagonals", share: 5, at: u => Qt.point(Math.sin(2 * Math.PI * u), Math.sin(2 * Math.PI * u)) },
        { label: "Diagonals", share: 5, at: u => Qt.point(Math.sin(2 * Math.PI * u), -Math.sin(2 * Math.PI * u)) },
        { label: "Circles", share: 7, at: u => spiral(u, 1) },
        { label: "Circles", share: 7, at: u => spiral(u, -1) }
    ]

    readonly property var current: {
        let total = patterns.reduce((sum, p) => sum + p.share, 0);
        let start = 0;
        for (let p of patterns) {
            let span = p.share / total * duration;
            if (elapsed < start + span)
                return { label: p.label, point: p.at((elapsed - start) / span) };
            start += span;
        }
        return { label: "", point: Qt.point(0, 0) };
    }

    // Two turns whose radius grows from the centre and shrinks back to it.
    function spiral(u, direction) {
        let ramp = Math.min(1, u / 0.2, (1 - u) / 0.2);
        let radius = ramp * ramp * (3 - 2 * ramp);
        let angle = direction * 4 * Math.PI * u;
        return Qt.point(radius * Math.sin(angle), -radius * Math.cos(angle));
    }

    NumberAnimation on elapsed {
        from: 0
        to: root.duration
        duration: root.duration * 1000
    }

    NumberAnimation on opacity {
        from: 0
        to: 1
        duration: 800
    }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.05
        spacing: 8

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Follow the dot with your eyes, keeping your head still"
            color: "#c0ffffff"
            font.pixelSize: 22
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.current.label
            color: "#70ffffff"
            font.pixelSize: 15
        }
    }

    Item {
        x: root.width / 2 + root.current.point.x * root.width * 0.44
        y: root.height / 2 + root.current.point.y * root.height * 0.34

        Repeater {
            model: [{ size: 96, alpha: 0.06 }, { size: 60, alpha: 0.12 }, { size: 26, alpha: 1 }]

            Rectangle {
                required property var modelData
                anchors.centerIn: parent
                width: modelData.size
                height: width
                radius: width / 2
                color: Qt.rgba(1, 0.85, 0.63, modelData.alpha)
            }
        }
    }
}
