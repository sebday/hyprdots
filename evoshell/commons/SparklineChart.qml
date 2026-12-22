import QtQuick
import "."

Item {
    id: root

    property var bars: []
    property var secondaryBars: []
    property var overlayBars: []
    property string style: "bars" // "bars" | "line" | "candlestick"
    property int chartHeight: Theme.sparklineExpandedHeight
    property int barWidth: Theme.sparklineExpandedBarWidth
    property int barSpacing: Theme.sparklineExpandedBarSpacing
    property bool fillWidth: true
    property bool showEmptyLabel: true
    property color lineColor: Theme.accent
    property color secondaryLineColor: Theme.ansiFallback("green")
    property color overlayColor: Theme.foreground
    property color bullishColor: Theme.accent
    property color bearishColor: Theme.urgent
    property int lineWidth: 2
    property bool showAxes: false
    property string fontFamily: Theme.font.family
    property color axisColor: Theme.muted
    property color gridColor: Theme.foregroundDivider
    property int axisTicks: 3

    readonly property bool isLine: style === "line"
    readonly property bool isCandlestick: style === "candlestick"
    readonly property bool hasSecondary: secondaryBars.length > 0

    implicitHeight: chartHeight
    implicitWidth: fillWidth ? 200 : (bars.length * (barWidth + barSpacing) + 4)

    function repaintLine() {
        if (isLine)
            lineCanvas.requestPaint()
    }

    function repaintCandles() {
        if (isCandlestick)
            candleCanvas.requestPaint()
    }

    function repaintOverlay() {
        if (!isLine && !isCandlestick)
            overlayCanvas.requestPaint()
    }

    onBarsChanged: {
        repaintLine()
        repaintCandles()
        repaintOverlay()
    }
    onSecondaryBarsChanged: repaintLine()
    onOverlayBarsChanged: repaintOverlay()
    onOverlayColorChanged: repaintOverlay()
    onWidthChanged: {
        repaintLine()
        repaintCandles()
        repaintOverlay()
    }
    onHeightChanged: {
        repaintLine()
        repaintCandles()
        repaintOverlay()
    }
    onChartHeightChanged: {
        repaintLine()
        repaintCandles()
        repaintOverlay()
    }
    onLineColorChanged: repaintLine()
    onSecondaryLineColorChanged: repaintLine()
    onBullishColorChanged: repaintCandles()
    onBearishColorChanged: repaintCandles()
    onShowAxesChanged: repaintCandles()
    onFontFamilyChanged: repaintCandles()
    onAxisColorChanged: repaintCandles()
    onGridColorChanged: repaintCandles()
    onAxisTicksChanged: repaintCandles()
    onStyleChanged: {
        repaintLine()
        repaintCandles()
        repaintOverlay()
    }

    readonly property int scaledBarWidth: barWidth
    readonly property int scaledBarSpacing: barSpacing

    readonly property real effectiveBarWidth: {
        if (!fillWidth || bars.length === 0) return scaledBarWidth
        var gaps = Math.max(0, bars.length - 1) * scaledBarSpacing
        return Math.max(4, (width - gaps) / bars.length)
    }

    function valueRangeFor(series) {
        var pts = series || []
        var minV = Number.POSITIVE_INFINITY
        var maxV = Number.NEGATIVE_INFINITY
        for (var i = 0; i < pts.length; i++) {
            var v = parseFloat(pts[i] && pts[i].value)
            if (isNaN(v)) continue
            if (v < minV) minV = v
            if (v > maxV) maxV = v
        }
        if (!isFinite(minV) || !isFinite(maxV))
            return { min: 0, max: 1 }
        if (minV >= 0 && maxV >= 0) {
            if (maxV === 0)
                return { min: 0, max: 1 }
            var topPad = (maxV - minV) * 0.08
            if (topPad === 0)
                topPad = maxV * 0.08 || 1
            return { min: 0, max: maxV + topPad }
        }
        if (minV === maxV) {
            var pad = Math.abs(minV) * 0.02 || 1
            return { min: minV - pad, max: maxV + pad }
        }
        var span = maxV - minV
        return { min: minV - span * 0.08, max: maxV + span * 0.08 }
    }

    function ohlcForBar(bar, index, series) {
        var pts = series || []
        var close = parseFloat(bar && (bar.close !== undefined ? bar.close : bar.value))
        if (isNaN(close))
            close = 0
        var open = parseFloat(bar && bar.open)
        var high = parseFloat(bar && bar.high)
        var low = parseFloat(bar && bar.low)
        if (!isNaN(open) && !isNaN(high) && !isNaN(low))
            return { open: open, high: high, low: low, close: close }
        var prev = close
        if (index > 0) {
            var p = pts[index - 1]
            prev = parseFloat(p && (p.close !== undefined ? p.close : p.value))
            if (isNaN(prev))
                prev = close
        }
        return {
            open: prev,
            high: Math.max(prev, close),
            low: Math.min(prev, close),
            close: close
        }
    }

    function ohlcValueRange() {
        var pts = bars || []
        var minV = Number.POSITIVE_INFINITY
        var maxV = Number.NEGATIVE_INFINITY
        for (var i = 0; i < pts.length; i++) {
            var ohlc = ohlcForBar(pts[i], i, pts)
            if (ohlc.low < minV) minV = ohlc.low
            if (ohlc.high > maxV) maxV = ohlc.high
        }
        if (!isFinite(minV) || !isFinite(maxV))
            return { min: 0, max: 1 }
        if (minV === maxV) {
            var pad = Math.abs(minV) * 0.02 || 1
            return { min: minV - pad, max: maxV + pad }
        }
        var span = maxV - minV
        return { min: minV - span * 0.08, max: maxV + span * 0.08 }
    }

    function niceStep(span, ticks) {
        var raw = span / Math.max(1, ticks)
        if (!(raw > 0))
            return 1
        var exp = Math.floor(Math.log(raw) / Math.LN10)
        var fraction = raw / Math.pow(10, exp)
        var steps = [1, 2, 2.5, 5, 10]
        var nice = 10
        for (var i = 0; i < steps.length; i++) {
            if (fraction <= steps[i]) {
                nice = steps[i]
                break
            }
        }
        return nice * Math.pow(10, exp)
    }

    function axisPrice(value, step) {
        var n = Number(value)
        if (!isFinite(n))
            return ""
        var abs = Math.abs(n)
        if (abs >= 10000) {
            var thousands = n / 1000
            var whole = Math.abs(thousands - Math.round(thousands)) < 0.05
            return "$" + (whole ? String(Math.round(thousands)) : thousands.toFixed(1)) + "k"
        }
        if (step > 0 && step < 1)
            return "$" + n.toFixed(step < 0.1 ? 2 : 1)
        if (abs >= 1000) {
            var wholeDollars = String(Math.round(n))
            var grouped = ""
            for (var i = 0; i < wholeDollars.length; i++) {
                if (i > 0 && (wholeDollars.length - i) % 3 === 0)
                    grouped += ","
                grouped += wholeDollars.charAt(i)
            }
            return "$" + grouped
        }
        return "$" + (Math.abs(n - Math.round(n)) < 0.001 ? String(Math.round(n)) : n.toFixed(2))
    }

    function formatDay(dateStr) {
        var text = String(dateStr || "").replace(/^\s+|\s+$/g, "")
        var m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(text)
        if (!m)
            return ""
        var months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        var month = parseInt(m[2], 10)
        var day = parseInt(m[3], 10)
        if (month < 1 || month > 12 || day < 1 || day > 31)
            return ""
        return months[month - 1] + " " + day
    }

    function candleAxis() {
        var range = ohlcValueRange()
        var ticks = Math.max(2, axisTicks)
        var step = niceStep(range.max - range.min, ticks)
        var axisMin = Math.floor(range.min / step) * step
        var axisMax = Math.ceil(range.max / step) * step
        if (!(axisMax > axisMin))
            axisMax = axisMin + step
        var labels = []
        var guard = 0
        for (var value = axisMin; value <= axisMax + step * 0.01 && guard < 8; value += step) {
            labels.push({ value: value, text: axisPrice(value, step) })
            guard++
        }
        return { min: axisMin, max: axisMax, step: step, labels: labels }
    }

    function valueRange() {
        return valueRangeFor(bars)
    }

    function combinedValueRange() {
        if (!hasSecondary)
            return valueRangeFor(bars)
        var combined = []
        var i
        for (i = 0; i < bars.length; i++)
            combined.push(bars[i])
        for (i = 0; i < secondaryBars.length; i++)
            combined.push(secondaryBars[i])
        return valueRangeFor(combined)
    }

    Row {
        id: chartRow
        visible: !root.isLine && !root.isCandlestick
        anchors.fill: parent
        spacing: root.scaledBarSpacing

        Repeater {
            model: root.bars

            Item {
                required property var modelData
                width: root.effectiveBarWidth
                height: chartRow.height

                Rectangle {
                    width: parent.width
                    height: modelData.level > 0
                        ? Math.max(2, chartRow.height * modelData.level / 7)
                        : 0
                    anchors.bottom: parent.bottom
                    radius: Theme.radiusS
                    color: modelData.color || Theme.accent
                    opacity: Theme.opacityBodyText
                }
            }
        }
    }

    Canvas {
        id: overlayCanvas
        visible: !root.isLine && !root.isCandlestick && root.overlayBars.length > 1
        anchors.fill: parent
        z: 1

        onPaint: {
            var ctx = getContext("2d")
            if (ctx.reset)
                ctx.reset()
            var pts = root.overlayBars || []
            if (pts.length < 2)
                return

            var slot = root.effectiveBarWidth
            var gap = root.scaledBarSpacing
            var padY = 3
            var usableH = Math.max(1, height - padY * 2)
            var maxV = 0
            var i
            for (i = 0; i < pts.length; i++) {
                var v = parseFloat(pts[i] && pts[i].value)
                if (!isNaN(v) && v > maxV)
                    maxV = v
            }
            if (maxV <= 0)
                return

            function yAt(value) {
                var n = parseFloat(value)
                if (isNaN(n) || n < 0)
                    n = 0
                return padY + usableH - (n / maxV) * usableH
            }

            function xAt(index) {
                return index * (slot + gap) + slot / 2
            }

            ctx.beginPath()
            for (i = 0; i < pts.length; i++) {
                var x = xAt(i)
                var y = yAt(pts[i] && pts[i].value)
                if (i === 0)
                    ctx.moveTo(x, y)
                else
                    ctx.lineTo(x, y)
            }
            ctx.strokeStyle = root.overlayColor
            ctx.lineWidth = root.lineWidth
            ctx.lineJoin = "round"
            ctx.lineCap = "round"
            ctx.stroke()

            var last = pts.length - 1
            ctx.beginPath()
            ctx.arc(xAt(last), yAt(pts[last] && pts[last].value), 2.5, 0, Math.PI * 2)
            ctx.fillStyle = root.overlayColor
            ctx.fill()
        }

        Component.onCompleted: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
    }

    Canvas {
        id: lineCanvas
        visible: root.isLine
        anchors.fill: parent

        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            var pts = root.bars || []
            if (pts.length === 0) return

            var w = width
            var h = height
            var padX = 2
            var padY = 3
            var usableW = Math.max(1, w - padX * 2)
            var usableH = Math.max(1, h - padY * 2)
            var step = pts.length > 1 ? usableW / (pts.length - 1) : 0
            var sharedRange = root.hasSecondary ? root.combinedValueRange() : null

            function drawSeries(series, color, fill, range) {
                if (!series || series.length === 0)
                    return
                var resolved = range || root.valueRangeFor(series)
                var minV = resolved.min
                var maxV = resolved.max
                var span = maxV - minV || 1

                function yAt(v) {
                    var n = parseFloat(v)
                    if (isNaN(n)) n = minV
                    return padY + usableH - ((n - minV) / span) * usableH
                }

                if (fill) {
                    ctx.beginPath()
                    for (var i = 0; i < series.length; i++) {
                        var x = padX + i * step
                        var y = yAt(series[i].value)
                        if (i === 0) ctx.moveTo(x, y)
                        else ctx.lineTo(x, y)
                    }
                    ctx.lineTo(padX + (series.length - 1) * step, h)
                    ctx.lineTo(padX, h)
                    ctx.closePath()
                    ctx.globalAlpha = 0.14
                    ctx.fillStyle = color
                    ctx.fill()
                    ctx.globalAlpha = 1
                }

                ctx.beginPath()
                for (var j = 0; j < series.length; j++) {
                    var x2 = padX + j * step
                    var y2 = yAt(series[j].value)
                    if (j === 0) ctx.moveTo(x2, y2)
                    else ctx.lineTo(x2, y2)
                }
                ctx.strokeStyle = color
                ctx.lineWidth = root.lineWidth
                ctx.lineJoin = "round"
                ctx.lineCap = "round"
                ctx.stroke()

                var lastX = padX + (series.length - 1) * step
                var lastY = yAt(series[series.length - 1].value)
                ctx.beginPath()
                ctx.arc(lastX, lastY, 3, 0, Math.PI * 2)
                ctx.fillStyle = color
                ctx.fill()
            }

            if (root.hasSecondary)
                drawSeries(root.secondaryBars, root.secondaryLineColor, false, sharedRange)
            drawSeries(pts, root.lineColor, !root.hasSecondary, sharedRange)
        }

        Component.onCompleted: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
    }

    FontMetrics {
        id: axisMetrics
        font.family: root.fontFamily
        font.pixelSize: Theme.font.caption
    }

    Canvas {
        id: candleCanvas
        visible: root.isCandlestick
        anchors.fill: parent

        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            var pts = root.bars || []
            if (pts.length === 0)
                return

            var w = width
            var h = height
            var axis = root.showAxes ? root.candleAxis() : null
            var labelPx = Theme.font.caption
            var padLeft = 2
            var padRight = 2
            var padTop = 3
            var padBottom = 3
            if (axis) {
                var widest = 0
                for (var t = 0; t < axis.labels.length; t++)
                    widest = Math.max(widest, axisMetrics.advanceWidth(axis.labels[t].text))
                padLeft = Math.ceil(widest) + Theme.space(8)
                padTop = Math.ceil(labelPx / 2) + 2
                padBottom = labelPx + Theme.space(8)
            }
            var usableW = Math.max(1, w - padLeft - padRight)
            var usableH = Math.max(1, h - padTop - padBottom)
            var slotW = pts.length > 0 ? usableW / pts.length : usableW
            var bodyW = Math.max(2, Math.min(10, slotW * 0.62))
            var range = axis ? { min: axis.min, max: axis.max } : root.ohlcValueRange()
            var minV = range.min
            var maxV = range.max
            var span = maxV - minV || 1

            function yAt(v) {
                var n = parseFloat(v)
                if (isNaN(n))
                    n = minV
                return padTop + usableH - ((n - minV) / span) * usableH
            }

            if (axis) {
                ctx.font = labelPx + "px \"" + root.fontFamily + "\""
                ctx.textBaseline = "middle"
                for (var g = 0; g < axis.labels.length; g++) {
                    var gy = Math.round(yAt(axis.labels[g].value)) + 0.5
                    ctx.strokeStyle = root.gridColor
                    ctx.lineWidth = 1
                    ctx.beginPath()
                    ctx.moveTo(padLeft, gy)
                    ctx.lineTo(padLeft + usableW, gy)
                    ctx.stroke()
                    ctx.fillStyle = root.axisColor
                    ctx.textAlign = "right"
                    ctx.fillText(axis.labels[g].text, padLeft - Theme.space(6), gy)
                }
            }

            for (var i = 0; i < pts.length; i++) {
                var ohlc = root.ohlcForBar(pts[i], i, pts)
                var x = padLeft + i * slotW + slotW / 2
                var yHigh = yAt(ohlc.high)
                var yLow = yAt(ohlc.low)
                var yOpen = yAt(ohlc.open)
                var yClose = yAt(ohlc.close)
                var bullish = ohlc.close >= ohlc.open
                var color = bullish ? root.bullishColor : root.bearishColor

                ctx.beginPath()
                ctx.moveTo(x, yHigh)
                ctx.lineTo(x, yLow)
                ctx.strokeStyle = color
                ctx.lineWidth = 1
                ctx.stroke()

                var top = Math.min(yOpen, yClose)
                var bodyH = Math.max(1, Math.abs(yClose - yOpen))
                ctx.fillStyle = color
                ctx.globalAlpha = bullish ? 0.92 : 0.88
                ctx.fillRect(x - bodyW / 2, top, bodyW, bodyH)
                ctx.globalAlpha = 1
            }

            if (axis) {
                ctx.fillStyle = root.axisColor
                ctx.font = labelPx + "px \"" + root.fontFamily + "\""
                ctx.textAlign = "center"
                ctx.textBaseline = "alphabetic"
                var labelW = Math.max(
                    axisMetrics.advanceWidth("Nov 30"),
                    axisMetrics.advanceWidth("Dec 22")
                ) + Theme.space(12)
                var every = Math.max(1, Math.ceil(labelW / Math.max(1, slotW)))
                var baseY = padTop + usableH + Theme.space(4) + labelPx
                var gap = Theme.space(6)
                var placedLeft = padLeft + usableW + gap
                for (var d = pts.length - 1; d >= 0; d -= every) {
                    var day = root.formatDay(pts[d] && pts[d].date)
                    if (!day)
                        continue
                    var dayW = axisMetrics.advanceWidth(day)
                    var lx = padLeft + d * slotW + slotW / 2
                    lx = Math.max(padLeft + dayW / 2, Math.min(lx, padLeft + usableW - dayW / 2))
                    var left = lx - dayW / 2
                    var right = lx + dayW / 2
                    if (right + gap > placedLeft)
                        continue
                    ctx.fillText(day, lx, baseY)
                    placedLeft = left
                }
            }
        }

        Component.onCompleted: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
    }

    Text {
        anchors.centerIn: parent
        visible: root.showEmptyLabel && root.bars.length === 0
        text: "No chart data"
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSizeS
        opacity: Theme.opacityDisabled
    }
}
