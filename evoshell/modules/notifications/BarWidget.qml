import QtQuick
import qs.commons
import qs.ui

PanelHost {
    id: root
    moduleName: "evo.panels.notifications"
    panelUrl: Qt.resolvedUrl("Panel.qml")
    anchor: button

    property var shell: null
    readonly property var effectiveShell: shell || (bar ? bar.shell : null)
    readonly property var notificationService: effectiveShell ? effectiveShell.serviceFor("evo.sys.notifications") : null
    readonly property int unreadCount: notificationService && notificationService.unreadCount
        ? notificationService.unreadCount : 0

    implicitWidth: button.implicitWidth
    implicitHeight: button.implicitHeight
    width: implicitWidth
    height: implicitHeight

    BarIconButton {
        id: button
        anchors.fill: parent
        bar: root.bar
        text: "󰂚"
        tooltipText: "Notifications"
        opacity: root.unreadCount > 0 ? Theme.barIconOpacityActive : Theme.barIconOpacity

        onPressed: function(b) {
            if (!root.bar) return
            if (b === Qt.LeftButton)
                root.togglePanel()
        }
    }
}
