import Quickshell
import Quickshell.Hyprland
import QtQuick
import qs.commons
import "."

Item {
    id: root

    property var shell: null
    property bool opened: false
    property var openScreen: null

    function open(payloadJson) {
        openScreen = Util.focusedScreen()
        opened = true
        calcContent.onActivated()
    }

    function close() {
        opened = false
    }

    function dismiss() {
        if (shell)
            shell.hide("evo.calculator")
        else
            close()
    }

    FloatingWindow {
        id: calcWindow
        title: "Calculator"
        visible: root.opened
        screen: root.openScreen
        color: Theme.background
        implicitWidth: 300
        implicitHeight: 275

        // Super+W closes the toplevel. Escape goes through the input.
        onClosed: {
            if (root.opened)
                root.dismiss()
        }

        AppCalc {
            id: calcContent
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.leftMargin: Theme.overlaySideInset
            anchors.rightMargin: Theme.overlaySideInset
            anchors.topMargin: Theme.overlayTopInset
            anchors.bottomMargin: Theme.overlayMargin
            host: root
            shell: root.shell
        }
    }
}
