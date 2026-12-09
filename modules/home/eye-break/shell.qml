import QtQuick
import Quickshell

ShellRoot {
    Variants {
        model: Quickshell.screens

        BreakOverlay {}
    }

    Variants {
        model: Quickshell.screens

        BreakWarning {}
    }
}
