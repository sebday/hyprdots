import QtQuick
import qs.commons
import "../Model.js" as Model

// Installs and uninstalls share the left axis. Errors use the right axis.
Canvas {
  id: root

  property var days: []
  property string fontFamily: "monospace"
  property color installColor: Theme.ansiFallback("green")
  property color uninstallColor: Theme.urgent
  property color errorColor: Theme.accent
  property color textColor: Theme.foreground
  property color mutedColor: Theme.muted
  property color gridColor: Theme.foregroundDivider
  property color surfaceColor: Theme.mantle

  readonly property int ticks: 4
  readonly property int labelPx: Theme.font.caption
  readonly property int padTop: Math.ceil(labelPx / 2) + 2
  readonly property int padBottom: labelPx + Theme.space(10)
  readonly property int count: (days || []).length

  function niceCount(maxValue) {
    var maxV = typeof maxValue === "number" && maxValue > 0 ? maxValue : 0
    if (maxV <= 0) return root.ticks
    var step = Math.ceil(maxV / root.ticks)
    if (step <= 1) step = 1
    else if (step <= 2) step = 2
    else if (step <= 5) step = 5
    else {
      var exp = Math.pow(10, Math.floor(Math.log(step) / Math.LN10))
      var fraction = step / exp
      var nice = fraction <= 1 ? 1 : (fraction <= 2 ? 2 : (fraction <= 5 ? 5 : 10))
      step = nice * exp
    }
    return step * root.ticks
  }

  function seriesMax(key) {
    var maxV = 0
    var rows = root.days || []
    for (var i = 0; i < rows.length; i++) {
      var v = rows[i] && rows[i][key]
      if (typeof v === "number" && isFinite(v) && v > maxV) maxV = v
    }
    return maxV
  }

  readonly property var axis: {
    var leftTop = niceCount(Math.max(seriesMax("installs"), seriesMax("uninstalls")))
    var rightTop = niceCount(seriesMax("errors"))
    var leftLabels = []
    var rightLabels = []
    var leftWide = 0
    var rightWide = 0
    for (var t = 0; t <= root.ticks; t++) {
      var leftText = Model.axisValue("orders", (leftTop / root.ticks) * t, "")
      var rightText = Model.axisValue("orders", (rightTop / root.ticks) * t, "")
      leftLabels.push(leftText)
      rightLabels.push(rightText)
      leftWide = Math.max(leftWide, axisMetrics.advanceWidth(leftText))
      rightWide = Math.max(rightWide, axisMetrics.advanceWidth(rightText))
    }
    return {
      leftTop: leftTop,
      rightTop: rightTop,
      leftLabels: leftLabels,
      rightLabels: rightLabels,
      padLeft: Math.ceil(leftWide) + Theme.space(10),
      padRight: Math.ceil(rightWide) + Theme.space(10)
    }
  }

  readonly property real plotX: axis.padLeft
  readonly property real plotW: Math.max(1, width - axis.padLeft - axis.padRight)
  readonly property real plotH: Math.max(1, height - padTop - padBottom)
  readonly property real slot: count > 0 ? plotW / count : plotW

  property int hoverIndex: -1

  function yFor(value, top) {
    var v = typeof value === "number" && isFinite(value) ? value : 0
    var scale = top > 0 ? v / top : 0
    return padTop + plotH - scale * plotH
  }

  function xCenter(i) {
    return plotX + (i + 0.5) * slot
  }

  function roundedTop(ctx, x, y, w, h, r) {
    var rr = Math.min(r, w / 2, Math.max(0, h))
    if (h <= 0 || w <= 0) return
    ctx.beginPath()
    ctx.moveTo(x, y + h)
    ctx.lineTo(x, y + rr)
    ctx.arcTo(x, y, x + rr, y, rr)
    ctx.lineTo(x + w - rr, y)
    ctx.arcTo(x + w, y, x + w, y + rr, rr)
    ctx.lineTo(x + w, y + h)
    ctx.closePath()
  }

  FontMetrics {
    id: axisMetrics
    font.family: root.fontFamily
    font.pixelSize: root.labelPx
  }

  antialiasing: true

  onDaysChanged: requestPaint()
  onAxisChanged: requestPaint()
  onHoverIndexChanged: requestPaint()
  onInstallColorChanged: requestPaint()
  onUninstallColorChanged: requestPaint()
  onErrorColorChanged: requestPaint()
  onGridColorChanged: requestPaint()
  onMutedColorChanged: requestPaint()
  onWidthChanged: requestPaint()
  onHeightChanged: requestPaint()
  onVisibleChanged: if (visible) requestPaint()

  onPaint: {
    var ctx = getContext("2d")
    if (ctx.reset) ctx.reset()
    ctx.clearRect(0, 0, width, height)
    if (width < 40 || height < 40) return

    var rows = root.days || []
    var n = rows.length
    if (n === 0) return

    ctx.font = root.labelPx + "px \"" + root.fontFamily + "\""
    ctx.textBaseline = "middle"

    for (var t = 0; t <= root.ticks; t++) {
      var gy = Math.round(root.padTop + root.plotH - (t / root.ticks) * root.plotH) + 0.5
      ctx.strokeStyle = root.gridColor
      ctx.lineWidth = 1
      ctx.globalAlpha = 1
      ctx.beginPath()
      ctx.moveTo(root.plotX, gy)
      ctx.lineTo(root.plotX + root.plotW, gy)
      ctx.stroke()
      ctx.fillStyle = root.mutedColor
      ctx.textAlign = "right"
      ctx.fillText(root.axis.leftLabels[t] || "", root.plotX - Theme.space(8), gy)
      ctx.fillStyle = root.errorColor
      ctx.textAlign = "left"
      ctx.fillText(root.axis.rightLabels[t] || "", root.plotX + root.plotW + Theme.space(8), gy)
    }

    var gap = Math.max(2, root.slot * 0.08)
    var barW = Math.max(2, Math.min(root.slot * 0.28, (root.slot - gap) / 2))
    var pairW = barW * 2 + gap
    var base = root.padTop + root.plotH

    for (var i = 0; i < n; i++) {
      var row = rows[i] || {}
      var dim = root.hoverIndex >= 0 && root.hoverIndex !== i
      ctx.globalAlpha = dim ? 0.45 : 1
      var pairX = root.xCenter(i) - pairW / 2
      var installs = row.installs
      var uninstalls = row.uninstalls
      if (typeof installs === "number" && installs > 0) {
        var installTop = root.yFor(installs, root.axis.leftTop)
        ctx.fillStyle = root.installColor
        root.roundedTop(ctx, pairX, installTop, barW, base - installTop, 2)
        ctx.fill()
      }
      if (typeof uninstalls === "number" && uninstalls > 0) {
        var uninstallTop = root.yFor(uninstalls, root.axis.leftTop)
        ctx.fillStyle = root.uninstallColor
        root.roundedTop(ctx, pairX + barW + gap, uninstallTop, barW, base - uninstallTop, 2)
        ctx.fill()
      }
    }
    ctx.globalAlpha = 1

    ctx.strokeStyle = root.errorColor
    ctx.fillStyle = root.errorColor
    ctx.lineWidth = 2
    ctx.lineJoin = "round"
    ctx.lineCap = "round"
    ctx.beginPath()
    for (var p = 0; p < n; p++) {
      var errors = rows[p] && rows[p].errors
      var ev = typeof errors === "number" && isFinite(errors) ? errors : 0
      var ex = root.xCenter(p)
      var ey = root.yFor(ev, root.axis.rightTop)
      if (p === 0) ctx.moveTo(ex, ey)
      else ctx.lineTo(ex, ey)
    }
    if (n >= 2) ctx.stroke()
    for (var d = 0; d < n; d++) {
      var dv = rows[d] && rows[d].errors
      var dotV = typeof dv === "number" && isFinite(dv) ? dv : 0
      ctx.beginPath()
      ctx.arc(root.xCenter(d), root.yFor(dotV, root.axis.rightTop), 3, 0, Math.PI * 2)
      ctx.fill()
    }

    ctx.fillStyle = root.mutedColor
    ctx.textAlign = "center"
    ctx.textBaseline = "alphabetic"
    var labelW = axisMetrics.advanceWidth("Nov 30") + Theme.space(12)
    var every = Math.max(1, Math.ceil(labelW / root.slot))
    var baseY = root.padTop + root.plotH + Theme.space(6) + root.labelPx
    for (var labelIndex = n - 1; labelIndex >= 0; labelIndex -= every) {
      var label = Model.formatDay(rows[labelIndex] && rows[labelIndex].date)
      if (!label) continue
      var lx = Math.max(root.plotX + labelW / 2 - Theme.space(6), Math.min(root.xCenter(labelIndex), root.plotX + root.plotW - labelW / 2 + Theme.space(6)))
      ctx.fillText(label, lx, baseY)
    }
  }

  readonly property var hoverDay: hoverIndex >= 0 && hoverIndex < count ? days[hoverIndex] : null

  function countText(value, singular, plural) {
    var n = typeof value === "number" && isFinite(value) ? Math.round(value) : 0
    return Model.commaInt(n) + " " + (n === 1 ? singular : plural)
  }

  Rectangle {
    id: tip
    visible: root.hoverDay !== null
    radius: Theme.space(6)
    color: root.surfaceColor
    border.width: 1
    border.color: root.gridColor
    width: tipCol.implicitWidth + Theme.space(10) * 2
    height: tipCol.implicitHeight + Theme.space(6) * 2
    x: {
      var cx = root.xCenter(root.hoverIndex)
      var right = cx + root.slot / 2 + Theme.space(8)
      return right + width <= root.width ? right : Math.max(0, cx - root.slot / 2 - Theme.space(8) - width)
    }
    y: root.padTop

    Column {
      id: tipCol
      x: Theme.space(10)
      y: Theme.space(6)
      spacing: Theme.space(2)

      Text {
        textFormat: Text.PlainText
        text: Model.formatDay(root.hoverDay && root.hoverDay.date)
        color: root.mutedColor
        font.family: root.fontFamily
        font.pixelSize: Theme.font.caption
      }

      Row {
        spacing: Theme.space(6)
        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: Theme.space(8)
          height: width
          radius: 2
          color: root.installColor
        }
        Text {
          textFormat: Text.PlainText
          text: root.countText(root.hoverDay ? root.hoverDay.installs : 0, "install", "installs")
          color: root.textColor
          font.family: root.fontFamily
          font.pixelSize: Theme.font.body
          font.bold: true
        }
      }

      Row {
        spacing: Theme.space(6)
        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: Theme.space(8)
          height: width
          radius: 2
          color: root.uninstallColor
        }
        Text {
          textFormat: Text.PlainText
          text: root.countText(root.hoverDay ? root.hoverDay.uninstalls : 0, "uninstall", "uninstalls")
          color: root.textColor
          font.family: root.fontFamily
          font.pixelSize: Theme.font.body
          font.bold: true
        }
      }

      Row {
        spacing: Theme.space(6)
        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: Theme.space(8)
          height: Theme.space(3)
          radius: 1
          color: root.errorColor
        }
        Text {
          textFormat: Text.PlainText
          text: root.countText(root.hoverDay ? root.hoverDay.errors : 0, "error", "errors")
          color: root.textColor
          font.family: root.fontFamily
          font.pixelSize: Theme.font.body
          font.bold: true
        }
      }
    }
  }

  HoverHandler {
    onPointChanged: {
      if (!hovered || root.count < 1) {
        root.hoverIndex = -1
        return
      }
      var i = Math.floor((point.position.x - root.plotX) / root.slot)
      root.hoverIndex = i >= 0 && i < root.count ? i : -1
    }
    onHoveredChanged: if (!hovered) root.hoverIndex = -1
  }
}
