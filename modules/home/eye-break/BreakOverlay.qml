import QtQuick
import Quickshell
import Quickshell.Wayland

// Covers one screen during a break. The focused screen shows the exercises.
PanelWindow {
    id: window

    required property var modelData
    screen: modelData

    // Until the focused output is known, every screen guides.
    readonly property bool guiding: Session.focusedOutput === "" || Session.focusedOutput === modelData.name

    visible: Session.onBreak || content.opacity > 0
    color: "transparent"
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "eye-break"
    WlrLayershell.keyboardFocus: Session.onBreak && guiding ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Rectangle {
        id: content

        anchors.fill: parent
        opacity: Session.onBreak ? 1 : 0
        focus: true
        gradient: Gradient {
            GradientStop { position: 0; color: "#0b1220" }
            GradientStop { position: 1; color: "#05070c" }
        }

        Behavior on opacity {
            NumberAnimation { duration: 600; easing.type: Easing.InOutQuad }
        }

        Keys.onEscapePressed: Session.skip()
        Keys.onPressed: event => {
            if (event.key === Qt.Key_S)
                Session.snooze();
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.BlankCursor
        }

        Loader {
            anchors.fill: parent
            active: window.guiding && Session.phase !== null
            sourceComponent: {
                switch (Session.phase?.kind) {
                case "gaze":
                    return gaze;
                case "blink":
                    return blink;
                default:
                    return far;
                }
            }
        }

        Component {
            id: gaze
            GazeExercise { duration: Session.gazeDuration }
        }

        Component {
            id: blink
            BlinkExercise {}
        }

        Component {
            id: far
            FarScene {}
        }

        Text {
            visible: window.guiding
            anchors {
                bottom: parent.bottom
                horizontalCenter: parent.horizontalCenter
                bottomMargin: 28
            }
            text: `Esc to skip · S to postpone ${Session.snoozeDuration / 60} min`
            color: "#50ffffff"
            font.pixelSize: 13
        }
    }
}
