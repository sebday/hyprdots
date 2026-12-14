import QtQuick
import qs.commons
import qs.ui

Item {
  id: root

  property var hours: []
  property string totalText: "—"
  property string errorText: "—"
  property int errorCount: 0
  property color accent: Theme.accent
  property color urgent: Theme.urgent
  property color dim: Qt.darker(Theme.foreground, 1.4)
  property string fontFamily: Theme.font.family
  property bool clickable: false
  property bool selected: false

  signal clicked()

  implicitHeight: box.implicitHeight

  FieldsetBox {
    id: box
    anchors.left: parent.left
    anchors.right: parent.right
    legend: "24h requests"
    legendColor: root.dim
    borderColor: root.selected ? root.accent : Qt.rgba(root.dim.r, root.dim.g, root.dim.b, 0.9)
    borderWidth: root.selected ? 2 : 1
    fontFamily: root.fontFamily
    paddingX: Theme.space(14)
    paddingTop: Theme.space(10)
    paddingBottom: Theme.space(12)
    contentHeight: Theme.font.display + Theme.space(50)

    Item {
      anchors.fill: parent

      Text {
        id: requestTotal
        anchors.left: parent.left
        anchors.top: parent.top
        textFormat: Text.PlainText
        text: root.totalText
        color: root.accent
        font.family: root.fontFamily
        font.pixelSize: Theme.font.display
        font.bold: true
      }

      Text {
        anchors.right: parent.right
        anchors.verticalCenter: requestTotal.verticalCenter
        textFormat: Text.PlainText
        text: root.errorText
        color: root.errorCount > 0 ? root.urgent : root.dim
        font.family: root.fontFamily
        font.pixelSize: Theme.font.display
        font.bold: true
      }

      Canvas {
        id: requestBars
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: Theme.space(36)
        antialiasing: true

        property var series: root.hours
        onSeriesChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onVisibleChanged: if (visible) requestPaint()
        Component.onCompleted: requestPaint()

        onPaint: {
          var ctx = getContext("2d")
          if (ctx.reset) ctx.reset()
          ctx.clearRect(0, 0, width, height)
          var s = series || []
          var n = s.length
          if (n < 1 || width < 4 || height < 4) return
          var maxV = 0
          var i
          for (i = 0; i < n; i++)
            maxV = Math.max(maxV, Number(s[i]) || 0)
          var gap = 2
          var barW = Math.max(1, (width - gap * (n - 1)) / n)
          ctx.fillStyle = root.accent
          for (i = 0; i < n; i++) {
            var value = Number(s[i]) || 0
            var barH = maxV > 0 ? Math.max(value > 0 ? 2 : 0, (value / maxV) * height) : 0
            var x = i * (barW + gap)
            if (barH > 0) {
              ctx.fillRect(x, height - barH, barW, barH)
            } else {
              ctx.globalAlpha = 0.35
              ctx.fillRect(x, height - 1, barW, 1)
              ctx.globalAlpha = 1
            }
          }
        }
      }
    }
  }

  MouseArea {
    anchors.fill: parent
    enabled: root.clickable
    hoverEnabled: enabled
    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: root.clicked()
  }
}
