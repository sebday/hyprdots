import QtQuick
import QtQuick.Controls
import qs.commons
import qs.ui
import "."

Panel {
    id: root
    moduleName: "evo.panels.notifications"
    ipcTarget: "evo.panels.notifications"
    manageIpc: !!root.hostWidget && root.hostWidget.ownsIpc

    property var anchorItem: null
    property var hostWidget: null
    readonly property var barIdentity: hostWidget || root

    KeyboardPanel {
        id: panel
        bar: root.bar
        anchorItem: root.anchorItem
        owner: root.barIdentity
        open: root.opened
        focusTarget: keyCatcher
        contentWidth: panel.fittedContentWidth(Theme.hoverPanelWidthStandard)
        contentHeight: panel.fittedContentHeight(content.implicitHeight, Theme.space(560))

        PanelKeyCatcher {
            id: keyCatcher
            anchors.fill: parent
            onCloseRequested: root.close()
            onTabRequested: function(direction) {
                if (root.bar && typeof root.bar.switchPanelFrom === "function")
                    root.bar.switchPanelFrom(root.barIdentity, direction)
            }

            Flickable {
                id: panelFlick
                anchors.fill: parent
                contentWidth: width
                contentHeight: root.detached ? height : content.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.VerticalFlick
                interactive: !root.detached && contentHeight > height
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                NotificationsModule {
                    id: content
                    width: panelFlick.width
                    height: root.detached ? panelFlick.height : implicitHeight
                    host: root
                    shell: root.bar ? root.bar.shell : null
                    hoverPanelWidth: parent.width
                }
            }
        }
    }
}
