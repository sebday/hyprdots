import QtQuick
import QtQuick.Layouts

Item {
    id: root

    property string label: ""
    property string labelAlign: "left"
    property int sectionSpacing: Theme.hoverPanelSectionSpacing
    property int labelFontSize: Theme.fontSizeL
    property int contentPad: Theme.hoverPanelContentPad
    property int legendPad: -1
    property color legendBackground: Theme.background
    property color frameBorder: Theme.foregroundBorder
    property bool filled: false
    property color fillColor: Theme.panelMantle
    property real labelOpacity: 0.72
    property bool labelProminent: false
    property bool labelClickable: false
    property bool fillHeight: false

    signal labelClicked()

    Layout.fillWidth: true
    Layout.fillHeight: fillHeight
    clip: false

    default property alias sectionContent: innerCol.data

    property Item legendOverlay: null

    readonly property bool hasLabel: label !== ""
    readonly property bool hasLegendOverlay: !!legendOverlay && legendOverlay.visible
    readonly property int legendOverlayHeight: hasLegendOverlay ? legendOverlay.implicitHeight : 0
    readonly property int legendOverlayWidth: hasLegendOverlay ? legendOverlay.implicitWidth : 0
    readonly property int legendTopInset: hasLegendOverlay ? 4 : 0
    readonly property int legendLineOverlap: 7
    readonly property int legendOverlap: legendOverlayHeight > 0
        ? legendOverlayHeight + legendTopInset - legendLineOverlap : 0
    readonly property int cornerRadius: Theme.fieldsetCornerRadius
    readonly property int scaledPad: contentPad
    readonly property int resolvedLegendPad: legendPad >= 0 ? legendPad : scaledPad
    readonly property int contentWidth: Math.max(contentHost.childrenRect.width, 1)
    readonly property int contentHeight: Math.max(contentHost.childrenRect.height, 1)
    readonly property int labelRowHeight: hasLabel ? frameLabel.implicitHeight + Theme.spacingM : 0
    readonly property int legendContentGap: hasLegendOverlay ? Theme.spacingS : 0
    readonly property int verticalChrome: scaledPad * 2 + labelRowHeight + legendContentGap
    readonly property int frameHeight: contentHeight + verticalChrome

    implicitWidth: parent ? parent.width : contentWidth + scaledPad * 2
    implicitHeight: Math.max(frameHeight + legendOverlap, 32)

    function syncLegendFill(child) {
        if (!child || child.fieldsetFill === undefined)
            return
        child.fieldsetFill = Qt.binding(function() { return root.legendBackground })
    }

    function syncLegendOverlay() {
        if (!root.hasLegendOverlay)
            return
        legendOverlay.parent = root
        var anchorPos = legendAnchor.mapToItem(root, 0, 0)
        legendOverlay.x = anchorPos.x
        legendOverlay.y = anchorPos.y - legendOverlay.implicitHeight + root.legendLineOverlap
        legendOverlay.z = 10
        legendBorderMask.x = legendAnchor.x - frameBox.x
        legendBorderMask.width = legendOverlay.implicitWidth
    }

    function adoptFieldsetLegend() {
        if (!root.parent)
            return
        if (legendOverlay && legendOverlay.fieldsetLegend === true) {
            syncLegendFill(legendOverlay)
            scheduleLegendOverlaySync()
            return
        }
        for (var i = 0; i < innerCol.children.length; i++) {
            var child = innerCol.children[i]
            if (!child || child.fieldsetLegend !== true)
                continue
            syncLegendFill(child)
            legendOverlay = child
            scheduleLegendOverlaySync()
            return
        }
        legendOverlay = null
    }

    Timer {
        id: legendOverlayDefer
        interval: 0
        repeat: false
        onTriggered: {
            if (root.parent)
                root.syncLegendOverlay()
        }
    }

    Timer {
        id: adoptLegendDefer
        interval: 0
        repeat: false
        onTriggered: {
            if (root.parent)
                root.adoptFieldsetLegend()
        }
    }

    function scheduleLegendOverlaySync() { legendOverlayDefer.restart() }
    function scheduleAdoptFieldsetLegend() { adoptLegendDefer.restart() }

    onLegendOverlayChanged: {
        legendOverlayConn.target = legendOverlay
        syncLegendOverlay()
    }
    onLegendOverlayHeightChanged: syncLegendOverlay()
    onLegendOverlayWidthChanged: Qt.callLater(syncLegendOverlay)
    onContentHeightChanged: Qt.callLater(syncLegendOverlay)
    onLegendOverlapChanged: Qt.callLater(syncLegendOverlay)
    onResolvedLegendPadChanged: Qt.callLater(syncLegendOverlay)
    onLegendBackgroundChanged: scheduleAdoptFieldsetLegend()
    onVisibleChanged: if (visible) scheduleAdoptFieldsetLegend()

    Item {
        id: frameBox
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: root.legendOverlap
        anchors.bottom: root.fillHeight ? parent.bottom : undefined
        height: root.fillHeight ? undefined : root.frameHeight

        Rectangle {
            id: frameRect
            anchors.fill: parent
            color: root.filled ? root.fillColor : "transparent"
            border.color: root.frameBorder
            border.width: 1
            radius: root.cornerRadius
            antialiasing: true
        }

        Rectangle {
            id: legendBorderMask
            visible: root.hasLegendOverlay
            z: 1
            y: -1
            height: 3
            color: root.legendBackground
        }

        ColumnLayout {
            id: frameColumn
            anchors.fill: parent
            anchors.leftMargin: root.scaledPad
            anchors.rightMargin: root.scaledPad
            anchors.bottomMargin: root.scaledPad
            anchors.topMargin: root.scaledPad + root.legendContentGap
            spacing: Theme.spacingM

            Text {
                id: frameLabel
                visible: root.hasLabel
                Layout.fillWidth: true
                horizontalAlignment: root.labelAlign === "center"
                    ? Text.AlignHCenter
                    : Text.AlignLeft
                text: root.label
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: root.labelProminent
                    ? Math.max(8, root.labelFontSize - 1)
                    : Math.max(8, root.labelFontSize - 2)
                font.bold: Theme.fontBold
                opacity: root.labelOpacity
            }

            Item {
                id: contentHost
                Layout.fillWidth: true
                Layout.fillHeight: true
                implicitHeight: 0

                ColumnLayout {
                    id: innerCol
                    width: parent.width
                    height: root.fillHeight ? parent.height : undefined
                    spacing: root.sectionSpacing

                    onChildrenChanged: root.scheduleAdoptFieldsetLegend()
                }
            }
        }

        MouseArea {
            anchors.left: frameColumn.left
            anchors.right: frameColumn.right
            anchors.top: frameColumn.top
            height: frameLabel.visible ? frameLabel.implicitHeight : 0
            visible: root.labelClickable && frameLabel.visible
            cursorShape: Qt.PointingHandCursor
            onClicked: root.labelClicked()
        }
    }

    Item {
        id: legendAnchor
        visible: root.hasLegendOverlay
        x: frameBox.x + root.resolvedLegendPad
        y: frameBox.y
        width: Math.max(root.legendOverlayWidth, 1)
        height: Math.max(root.legendOverlayHeight, 1)
    }

    Connections {
        target: frameBox
        function onYChanged() { Qt.callLater(root.syncLegendOverlay) }
        function onXChanged() { Qt.callLater(root.syncLegendOverlay) }
    }

    Connections {
        id: legendOverlayConn
        ignoreUnknownSignals: true
        function onImplicitHeightChanged() { root.syncLegendOverlay() }
        function onImplicitWidthChanged() { root.syncLegendOverlay() }
        function onVisibleChanged() { root.syncLegendOverlay() }
    }

    Component.onCompleted: {
        adoptFieldsetLegend()
        syncLegendOverlay()
    }
}
