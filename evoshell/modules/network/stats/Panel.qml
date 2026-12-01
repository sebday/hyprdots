import QtQuick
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
        contentWidth: panel.fittedContentWidth(Theme.hoverPanelWidthStandard)
        contentHeight: panel.fittedContentHeight(content.implicitHeight, Theme.space(620))

        PanelKeyCatcher {
            id: keyCatcher
            anchors.fill: parent
            onCloseRequested: root.close()

            NetworkModule {
                id: content
                width: parent.width
                host: root
                shell: root.bar ? root.bar.shell : null
                hoverPanelWidth: parent.width
            }
        }
    }
}
