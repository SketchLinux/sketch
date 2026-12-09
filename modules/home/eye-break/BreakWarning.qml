import QtQuick
import Quickshell
import Quickshell.Wayland

// Small notice shown shortly before a break so that it does not come as a surprise.
PanelWindow {
    id: window

    required property var modelData
    screen: modelData

    visible: Session.warning
    color: "transparent"
    anchors.top: true
    margins.top: 24
    implicitWidth: label.implicitWidth + 40
    implicitHeight: label.implicitHeight + 20
    exclusionMode: ExclusionMode.Ignore
    mask: Region {}
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "eye-break-warning"

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: "#e60b1220"
        border.color: "#40ffd9a0"

        Text {
            id: label
            anchors.centerIn: parent
            text: `Eye break in ${Session.workRemaining} s`
            color: "#ffd9a0"
            font.pixelSize: 15
        }
    }
}
