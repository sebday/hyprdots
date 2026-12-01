import QtQuick
import qs.commons
import qs.ui
import "Model.js" as Model
import "UkCoast.js" as Coast

Item {
  id: root

  property color foreground: Theme.foreground
  property string fontFamily: Theme.font.family
  property string reportLocation: ""
  property string radarScript: ""

  property var radarData: ({ ok: false, error: "", time: 0, grid: 64, zoom: 7, lat: 0, lon: 0, cells: [] })
  property var radarFrames: []
  property int radarFrameIndex: -1
  property int radarStepPending: 0
  property bool radarLoading: false
  property bool radarHistoryLoading: false

  readonly property bool busy: radarProc.running || radarHistoryProc.running
  readonly property bool radarCanBack: !radarHistoryLoading && radarFrameIndex > 0
  readonly property bool radarCanForward: !radarHistoryLoading && radarData && radarData.ok === true
    && (radarFrames.length < 2 || radarFrameIndex < radarFrames.length - 1)
  readonly property var radarCells: {
    var frames = radarFrames
    var i = radarFrameIndex
    if (frames && i >= 0 && i < frames.length && frames[i] && frames[i].cells)
      return frames[i].cells
    return (radarData && radarData.cells instanceof Array) ? radarData.cells : []
  }
  readonly property int radarViewTime: {
    var frames = radarFrames
    var i = radarFrameIndex
    if (frames && i >= 0 && i < frames.length && frames[i])
      return parseInt(frames[i].time, 10) || 0
    return (radarData && radarData.time) ? radarData.time : 0
  }
  readonly property int radarGrid: (radarData && radarData.grid) ? radarData.grid : 64
  readonly property int radarZoom: (radarData && radarData.zoom) ? radarData.zoom : 7
  readonly property string radarStatus: {
    if (radarLoading && radarCells.length === 0)
      return "RADAR…"
    if (!radarData || radarData.ok !== true)
      return Model.plain(radarData && radarData.error ? radarData.error : "")
    var t = radarViewTime
    var nowSec = Date.now() / 1000
    var delta = t ? Math.round((t - nowSec) / 60) : 0
    var stamp = t ? Qt.formatTime(new Date(t * 1000), "HH:mm") : ""
    if (delta > 0)
      return stamp + "  +" + delta + "m"
    var age = Math.max(0, -delta)
    return (age <= 20 ? "LIVE" : "STALE") + "  " + stamp + "  " + age + "m"
  }

  readonly property real cellSize: radarMap.width / radarGrid
  readonly property int cross: Math.max(8, Math.round(cellSize))

  visible: radarCells.length > 0 || radarLoading || !!(radarData && radarData.error)
  implicitHeight: box.implicitHeight

  function refresh(coords) {
    if (!coords || !radarScript || radarProc.running) return
    radarLoading = true
    radarProc.run(["/usr/bin/python3", "-I", radarScript, String(coords.lat), String(coords.lon)])
  }

  function resetFrame() {
    radarFrameIndex = -1
  }

  function clearFrames() {
    radarStepPending = 0
    radarFrames = []
    radarFrameIndex = -1
  }

  // Frame 0 is the latest observation, which the live image already shows.
  // Forward from live lands on the next frame. Back from the first future
  // frame returns to the live image.
  function applyStep(delta) {
    var n = radarFrames.length
    if (n < 2) return
    var i = radarFrameIndex
    if (delta > 0) {
      var next = (i < 0 ? 0 : i) + 1
      if (next >= n) next = n - 1
      radarFrameIndex = next
      return
    }
    var prev = i - 1
    if (prev <= 0) prev = -1
    radarFrameIndex = prev
  }

  function step(delta, coords) {
    if (delta !== 1 && delta !== -1) return
    if (radarHistoryLoading || radarHistoryProc.running) return
    if (delta < 0 && !radarCanBack) return
    if (delta > 0 && !radarCanForward) return
    if (radarFrames.length >= 2) {
      applyStep(delta)
      return
    }
    radarStepPending = delta
    loadHistory(coords)
    if (!radarHistoryLoading) radarStepPending = 0
  }

  function loadHistory(coords) {
    if (!coords || !radarScript || radarHistoryProc.running) return
    radarHistoryLoading = true
    radarHistoryProc.run(["/usr/bin/python3", "-I", radarScript, String(coords.lat), String(coords.lon), "play"])
  }

  signal stepRequested(int delta)

  CommandRunner {
    id: radarProc
    maxStdoutBytes: 131072
    maxStderrBytes: 4096
    timeoutSec: 25
    onFinished: function(exitCode, stdoutText) {
      root.radarLoading = false
      var raw = String(stdoutText || "").trim()
      if (!raw) {
        if (!root.radarData || root.radarData.ok !== true)
          root.radarData = { ok: false, error: "unavailable", time: 0, grid: 64, zoom: 7, lat: 0, lon: 0, cells: [] }
        return
      }
      var parsed = Model.parseRadarPayload(raw)
      var prev = root.radarData
      root.radarData = parsed
      if (!parsed || parsed.ok !== true) return
      if (prev && parsed.lat === prev.lat && parsed.lon === prev.lon) return
      root.clearFrames()
    }
  }

  CommandRunner {
    id: radarHistoryProc
    maxStdoutBytes: 393216
    maxStderrBytes: 4096
    timeoutSec: 25
    onFinished: function(exitCode, stdoutText) {
      root.radarHistoryLoading = false
      var pending = root.radarStepPending
      root.radarStepPending = 0
      var raw = String(stdoutText || "").trim()
      if (!raw) return
      var parsed = Model.parseRadarHistory(raw)
      if (!parsed || parsed.ok !== true || parsed.frames.length < 2) return
      root.radarFrames = parsed.frames
      root.radarFrameIndex = -1
      if (pending) root.applyStep(pending)
    }
  }

  Component.onDestruction: {
    radarFrameIndex = -1
    radarProc.stop()
    radarHistoryProc.stop()
  }

  FieldsetBox {
    id: box
    anchors.left: parent.left
    anchors.right: parent.right
    legend: "RADAR"
    legendColor: Qt.darker(root.foreground, 1.4)
    borderColor: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.28)
    fontFamily: root.fontFamily
    paddingX: Theme.space(12)
    paddingTop: Theme.space(14)
    paddingBottom: Theme.space(12)
    contentHeight: radarColumn.implicitHeight

    Column {
      id: radarColumn
      width: parent.width
      spacing: Theme.space(6)

      Item {
        id: radarMap
        width: parent.width
        height: Math.round(width * 3 / 4)
        clip: true
        readonly property real originLat: root.radarData && root.radarData.ok ? root.radarData.lat : NaN
        readonly property real originLon: root.radarData && root.radarData.ok ? root.radarData.lon : NaN
        readonly property var rings: Model.radarRingRadii(originLat, width, root.radarZoom)
        readonly property var towns: Model.radarTowns(
          originLat, originLon, width, root.radarZoom,
          root.reportLocation, originLat, originLon, height)
        readonly property color ink: root.foreground
        readonly property string mapFont: root.fontFamily

        Rectangle {
          anchors.fill: parent
          color: Qt.rgba(0, 0, 0, 0.28)
        }

        Canvas {
          id: coastCanvas
          anchors.fill: parent
          contextType: "2d"
          readonly property var paths: Model.radarCoastPaths(
            Coast.RINGS, radarMap.originLat, radarMap.originLon,
            width, root.radarZoom, height)
          readonly property color landFill: Qt.rgba(
            radarMap.ink.r, radarMap.ink.g, radarMap.ink.b, 0.04)
          readonly property color shore: Qt.rgba(
            radarMap.ink.r, radarMap.ink.g, radarMap.ink.b, 0.22)

          onPathsChanged: requestPaint()
          onWidthChanged: requestPaint()
          onHeightChanged: requestPaint()
          onLandFillChanged: requestPaint()
          onShoreChanged: requestPaint()

          onPaint: {
            var ctx = getContext("2d")
            if (!ctx) return
            ctx.clearRect(0, 0, width, height)
            var rings = paths
            if (!rings || !rings.length) return
            ctx.lineWidth = 0.75
            ctx.strokeStyle = shore
            ctx.fillStyle = landFill
            ctx.lineJoin = "round"
            for (var i = 0; i < rings.length; i++) {
              var ring = rings[i]
              if (!ring || ring.length < 3) continue
              ctx.beginPath()
              ctx.moveTo(ring[0].x, ring[0].y)
              for (var j = 1; j < ring.length; j++)
                ctx.lineTo(ring[j].x, ring[j].y)
              ctx.closePath()
              ctx.fill()
              ctx.stroke()
            }
          }
        }

        Canvas {
          id: rainCanvas
          anchors.fill: parent
          contextType: "2d"
          // Antialiased fills blend with the previous frame. Cells that
          // go empty (the edge the storm moves off) would keep the old color.
          antialiasing: false
          smooth: false
          readonly property var cells: root.radarCells
          readonly property int grid: root.radarGrid
          readonly property int frameIndex: root.radarFrameIndex

          onCellsChanged: requestPaint()
          onGridChanged: requestPaint()
          onFrameIndexChanged: requestPaint()
          onWidthChanged: requestPaint()
          onHeightChanged: requestPaint()

          onPaint: {
            var ctx = getContext("2d")
            if (!ctx) return
            var rain = rainCanvas.cells
            var n = rainCanvas.grid
            var w = width
            var h = height
            // The sample is square. Draw it at the same scale as the width
            // and let the shorter view crop the top and bottom.
            var yOff = (h - w) / 2
            // "copy" replaces the pixel, including turning it transparent.
            // clearRect does not, once the painter is scaled for the screen.
            ctx.globalCompositeOperation = "copy"
            if (!rain || !n || n < 1 || rain.length < n * n) {
              ctx.fillStyle = "rgba(0,0,0,0)"
              ctx.fillRect(0, 0, Math.ceil(w) + 1, Math.ceil(h) + 1)
              ctx.globalCompositeOperation = "source-over"
              return
            }
            for (var row = 0; row < n; row++) {
              var y0 = Math.floor(yOff + row * w / n)
              var y1 = row === n - 1 ? Math.ceil(yOff + w) : Math.floor(yOff + (row + 1) * w / n)
              if (y1 <= 0 || y0 >= h) continue
              if (y0 < 0) y0 = 0
              if (y1 > Math.ceil(h) + 1) y1 = Math.ceil(h) + 1
              for (var col = 0; col < n; col++) {
                var c = rain[row * n + col]
                var x0 = Math.floor(col * w / n)
                var x1 = col === n - 1 ? Math.ceil(w) + 1 : Math.floor((col + 1) * w / n)
                if (!c || (c.a || 0) <= 0)
                  ctx.fillStyle = "rgba(0,0,0,0)"
                else
                  ctx.fillStyle = "rgba(" + c.r + "," + c.g + "," + c.b + "," + (c.a / 255) + ")"
                ctx.fillRect(x0, y0, x1 - x0, y1 - y0)
              }
            }
            ctx.globalCompositeOperation = "source-over"
          }
        }

        Repeater {
          model: radarMap.rings

          Rectangle {
            required property real modelData
            width: modelData * 2
            height: width
            radius: width / 2
            color: "transparent"
            border.width: 1
            border.color: Qt.darker(radarMap.ink, 1.5)
            opacity: 0.4
            anchors.centerIn: parent
          }
        }

        Rectangle {
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.verticalCenter: parent.verticalCenter
          width: root.cross
          height: 1
          color: Theme.accent
        }

        Rectangle {
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.verticalCenter: parent.verticalCenter
          width: 1
          height: root.cross
          color: Theme.accent
        }

        Repeater {
          model: radarMap.towns

          Item {
            required property var modelData
            x: modelData.x
            y: modelData.y

            Rectangle {
              width: 4
              height: 4
              x: -2
              y: -2
              color: modelData.home ? Theme.accent : radarMap.ink
            }

            Text {
              textFormat: Text.PlainText
              x: 6
              y: -7
              text: modelData.name
              color: modelData.home ? Theme.accent : Qt.darker(radarMap.ink, 1.25)
              font.family: radarMap.mapFont
              font.pixelSize: Theme.font.caption
            }
          }
        }
      }

      Item {
        width: parent.width
        height: radarNav.visible ? radarNav.height : radarErrorLabel.implicitHeight
        visible: radarNav.visible || radarErrorLabel.visible

        Text {
          id: radarErrorLabel
          textFormat: Text.PlainText
          width: parent.width
          visible: root.radarStatus !== "" && !(root.radarData && root.radarData.ok === true)
          text: root.radarStatus
          color: Qt.darker(radarMap.ink, 1.4)
          font.family: radarMap.mapFont
          font.pixelSize: Theme.font.caption
          font.letterSpacing: 1
          horizontalAlignment: Text.AlignHCenter
        }

        Row {
          id: radarNav
          anchors.horizontalCenter: parent.horizontalCenter
          spacing: Theme.space(2)
          visible: root.radarData && root.radarData.ok === true

          PanelActionButton {
            id: radarBack
            iconText: "󰅁"
            tooltipText: "Back"
            enabled: root.radarCanBack
            foreground: Qt.darker(radarMap.ink, 1.4)
            hoverColor: radarMap.ink
            fontFamily: radarMap.mapFont
            onClicked: root.stepRequested(-1)
          }

          Text {
            textFormat: Text.PlainText
            width: Theme.space(156)
            height: radarBack.height
            verticalAlignment: Text.AlignVCenter
            text: root.radarStatus
            color: Qt.darker(radarMap.ink, 1.4)
            font.family: radarMap.mapFont
            font.pixelSize: Theme.font.caption
            font.letterSpacing: 1
            horizontalAlignment: Text.AlignHCenter
          }

          PanelActionButton {
            iconText: "󰅂"
            tooltipText: "Forward"
            enabled: root.radarCanForward
            foreground: Qt.darker(radarMap.ink, 1.4)
            hoverColor: radarMap.ink
            fontFamily: radarMap.mapFont
            onClicked: root.stepRequested(1)
          }
        }
      }
    }
  }
}
