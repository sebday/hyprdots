import QtQuick
import QtQuick.Controls
import qs.commons
import qs.ui
import "."

Panel {
    id: root
    moduleName: "evo.panels.network.stats"
    ipcTarget: "evo.panels.network.stats"
    manageIpc: !!root.hostWidget && root.hostWidget.ownsIpc

    property var anchorItem: null
    property var hostWidget: null
    readonly property var barIdentity: hostWidget || root

    onOpenedChanged: {
        if (opened) {
            if (typeof content.onActivated === "function")
                content.onActivated()
        } else if (typeof content.onDeactivated === "function") {
            content.onDeactivated()
        }
    }

    KeyboardPanel {
        id: panel
        bar: root.bar
        anchorItem: root.anchorItem
        owner: root.barIdentity
        open: root.opened
        focusTarget: keyCatcher
        contentWidth: panel.fittedContentWidth(Theme.space(380))
        contentHeight: panel.fittedContentHeight(content.implicitHeight, Theme.space(620))

        PanelKeyCatcher {
            id: keyCatcher
            anchors.fill: parent
            onCloseRequested: root.close()

            Flickable {
                id: panelFlick
                anchors.fill: parent
                contentWidth: width
                contentHeight: content.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.VerticalFlick
                interactive: contentHeight > height
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                NetworkModule {
                    id: content
                    width: panelFlick.width
                    height: implicitHeight
                    host: root
                    shell: root.bar ? root.bar.shell : null
                    hoverPanelWidth: parent.width
                }
            }
        }
    }
}
