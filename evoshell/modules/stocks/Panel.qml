import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.commons
import qs.ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "evo.stocks"
  ipcTarget: "evo.stocks"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  readonly property color foreground: Theme.foreground
  readonly property color urgent: bar ? bar.urgent : Theme.urgent
  readonly property color accent: Theme.accent
  readonly property color dim: Qt.darker(foreground, 1.4)
  readonly property color surface: Theme.popups.background
  readonly property string fontFamily: bar ? bar.fontFamily : Theme.font.family

  readonly property int chartHistoryDays: 30
  readonly property int chartBlockHeight: 156
  readonly property int refreshSeconds: 300

  property bool btcLoading: false
  property bool spcxLoading: false
  property var btcData: ({})
  property var spcxData: ({})

  readonly property var btc: Model.marketSection(btcData, "BTC", "https://www.tradingview.com/symbols/BTCUSD/", accent, chartHistoryDays)
  readonly property var spcx: Model.marketSection(spcxData, "SPCX", "https://app.trading212.com/", Theme.highlight, chartHistoryDays)

  readonly property string market: {
    var raw = settings && settings.market !== undefined && settings.market !== null
      ? String(settings.market).toLowerCase()
      : ""
    if (raw === "btc" || raw === "spcx") return raw
    return ""
  }
  readonly property bool spcxMarket: market === "spcx"
  readonly property var activeData: spcxMarket ? spcxData : btcData
  readonly property bool activeLoading: spcxMarket ? spcxLoading : btcLoading

  readonly property bool iconActive: Model.hasPosition(activeData)
  readonly property bool iconError: market !== "" && !activeLoading && activeData && activeData.ok === false
  readonly property bool iconBusy: activeLoading && !(activeData && activeData.ok === true)
  readonly property bool iconMuted: false
  readonly property string barTooltip: market === "" ? "" : Model.plain(Model.marketTooltip(spcxMarket ? "SPCX" : "BTC", activeData))
  readonly property string marketName: spcxMarket ? "SPCX" : "BTC"
  readonly property string barAmount: market === "" ? "" : Model.barAmount(marketName, activeData)
  readonly property string barIcon: barAmount !== "" ? Model.marketSymbolIcon(marketName) : ""
  readonly property string barValue: {
    if (market === "") return ""
    if (barAmount !== "") return barAmount
    return Model.plain(Model.marketSymbolIcon(marketName))
  }

  readonly property string btcScript: Util.localPath(Qt.resolvedUrl("bin/btc-status"))
  readonly property string spcxScript: Util.localPath(Qt.resolvedUrl("bin/spcx-status"))
  readonly property string newsScript: Util.localPath(Qt.resolvedUrl("bin/market-news"))
  readonly property string nodeScript: Util.localPath(Qt.resolvedUrl("bin/btc-node"))

  property bool newsLoading: false
  property var newsData: ({ items: [] })
  property var nodeData: ({})
  property bool ready: false
  property int priceAttempts: 0

  readonly property bool loading: activeLoading

  function applyBtcPayload(raw) {
    btcLoading = false
    var parsed = Model.parseMarketPayload(raw)
    if (parsed.ok) btcData = parsed
  }

  function applySpcxPayload(raw) {
    spcxLoading = false
    var parsed = Model.parseMarketPayload(raw)
    if (parsed.ok) spcxData = parsed
  }

  function refreshBtc() {
    if (!btcScript || btcProc.running) return
    btcLoading = true
    btcProc.run(["bash", btcScript, String(chartHistoryDays)])
  }

  function refreshSpcx() {
    if (!spcxScript || spcxProc.running) return
    spcxLoading = true
    spcxProc.run(["bash", spcxScript, String(chartHistoryDays)])
  }

  function retryPrice() {
    if (!ready || market === "" || priceAttempts >= 2) return
    priceAttempts++
    Qt.callLater(function() {
      if (root.spcxMarket) root.refreshSpcx()
      else root.refreshBtc()
    })
  }

  function applyNewsPayload(raw) {
    newsLoading = false
    var parsed = Model.parseNewsPayload(raw)
    if (parsed.ok) newsData = parsed
  }

  function refreshNews() {
    if (!newsScript || newsProc.running || market === "") return
    newsLoading = true
    newsProc.command = ["bash", newsScript, market]
    newsProc.running = true
  }

  function applyNodePayload(raw) {
    var parsed = Model.parseNodePayload(raw)
    if (parsed.collectedAt || parsed.ok === false) nodeData = parsed
  }

  function refreshNode() {
    if (spcxMarket || !nodeScript || nodeProc.running) return
    nodeProc.run(["bash", nodeScript])
  }

  function refresh() {
    if (market === "") return
    if (spcxMarket) refreshSpcx()
    else {
      refreshBtc()
      refreshNode()
    }
    refreshNews()
  }

  function ensureStarted() {
    if (!ready || market === "") return
    refresh()
  }

  function openMarketUrl(url) {
    if (!url) return
    Quickshell.execDetached(["xdg-open", url])
    root.close()
  }

  function openNewsUrl(url) {
    var safe = Model.httpsUrl(url)
    if (!safe) return
    Quickshell.execDetached(["xdg-open", safe])
    root.close()
  }

  function openFromHotkey() {
    root.controller.show()
    root.refresh()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.openFromHotkey()
  }

  Component.onCompleted: {
    ready = true
    // Settings arrive after the panel is constructed. A deferred refresh
    // still runs once market is set, without waiting for a click.
    Qt.callLater(root.ensureStarted)
  }

  onMarketChanged: Qt.callLater(root.ensureStarted)

  onOpenedChanged: if (opened)
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })

  JsonPollRunner {
    id: btcProc
    active: false
    autoStart: false
    onExited: function(exitCode, stdoutText) {
      var raw = String(stdoutText || "").trim()
      if (!raw) {
        root.btcLoading = false
        root.retryPrice()
        return
      }
      root.priceAttempts = 0
      root.applyBtcPayload(raw)
    }
  }

  JsonPollRunner {
    id: spcxProc
    active: false
    autoStart: false
    onExited: function(exitCode, stdoutText) {
      var raw = String(stdoutText || "").trim()
      if (!raw) {
        root.spcxLoading = false
        root.retryPrice()
        return
      }
      root.priceAttempts = 0
      root.applySpcxPayload(raw)
    }
  }

  JsonPollRunner {
    id: nodeProc
    active: false
    autoStart: false
    maxStdoutBytes: 65536
    onExited: function(exitCode, stdoutText) {
      var raw = String(stdoutText || "").trim()
      if (!raw) return
      root.applyNodePayload(raw)
    }
  }

  PollTimer {
    open: root.opened
    closedMs: root.refreshSeconds * 1000
    onPoll: root.refresh()
  }



  Process {
    id: newsProc
    onStarted: { stdoutBuf = ""; stderrBuf = "" }

    property string stdoutBuf: ""
    property string stderrBuf: ""
    stdout: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        newsProc.stdoutBuf += chunk
        if (newsProc.stdoutBuf.length > 65536) {
          newsProc.signal(15)
          newsProc.stdoutBuf = ""
        }
      }
    }
    stderr: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        newsProc.stderrBuf += chunk
        if (newsProc.stderrBuf.length > 4096) {
          newsProc.signal(15)
          newsProc.stderrBuf = ""
        }
      }
    }
    onExited: function(exitCode) {
      var raw = String(stdoutBuf || "").trim()
      if (!raw) {
        root.newsLoading = false
        return
      }
      root.applyNewsPayload(raw)
    }
  }

  Loader {
    active: root.market !== ""
    sourceComponent: Component {
      IpcHandler {
        enabled: !!root.hostWidget && root.hostWidget.ownsIpc
        target: "evo.stocks." + root.market

        function open(): void { root.openFromHotkey() }
        function close(): void { root.close() }
        function show(): void { root.openFromHotkey() }
        function hide(): void { root.close() }
        function toggle(): void { root.toggle() }
        function refresh(): string { root.refresh(true); return "ok" }
        function detach(): void { root.detachPanel() }
      }
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Theme.space(380))
    contentHeight: panel.fittedContentHeight(column.implicitHeight, Theme.space(520))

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
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: column
          width: panelFlick.width
          spacing: Theme.space(12)

          Text {
            textFormat: Text.PlainText
            width: parent.width
            visible: root.loading && !root.iconActive
            text: "Loading…"
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Theme.font.body
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
          }

          MarketSection {
            width: parent.width
            visible: root.market !== ""
            market: root.spcxMarket ? root.spcx : root.btc
            loading: root.activeLoading
          }

          NewsSection {
            width: parent.width
            visible: root.market !== ""
            loading: root.newsLoading
            items: root.newsData && root.newsData.items ? root.newsData.items : []
          }
        }
      }
    }
  }

  component NewsSection: Column {
    id: news
    property bool loading: false
    property var items: []
    spacing: Theme.space(6)

    Text {
      textFormat: Text.PlainText
      width: parent.width
      text: "News"
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Theme.font.caption
      font.bold: true
    }

    Text {
      textFormat: Text.PlainText
      width: parent.width
      visible: news.loading && (!news.items || news.items.length === 0)
      text: "Fetching headlines…"
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Theme.font.caption
    }

    Text {
      textFormat: Text.PlainText
      width: parent.width
      visible: !news.loading && (!news.items || news.items.length === 0)
      text: "No headlines"
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Theme.font.caption
    }

    Repeater {
      model: news.items || []

      NewsRow {
        required property var modelData
        width: news.width
        title: String(modelData.title || "")
        source: String(modelData.source || "")
        url: String(modelData.url || "")
      }
    }
  }

  component NewsRow: MouseArea {
    property string title: ""
    property string source: ""
    property string url: ""
    implicitHeight: newsRow.implicitHeight
    enabled: url.indexOf("https://") === 0
    hoverEnabled: enabled
    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: root.openNewsUrl(url)

    RowLayout {
      id: newsRow
      width: parent.width
      spacing: Theme.space(8)

      Text {
        textFormat: Text.PlainText
        Layout.fillWidth: true
        text: title
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Theme.font.body
        elide: Text.ElideRight
      }

      Text {
        textFormat: Text.PlainText
        visible: source !== ""
        text: source
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Theme.font.caption
        elide: Text.ElideRight
        Layout.maximumWidth: parent.width * 0.4
      }
    }
  }

  component MarketSection: Column {
    id: section
    property var market: ({})
    property bool loading: false
    spacing: Theme.space(12)

    MouseArea {
      width: parent.width
      implicitHeight: marketHero.implicitHeight
      enabled: market.href !== ""
      cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: root.openMarketUrl(market.href)

      PanelHero {
        id: marketHero
        width: parent.width
        title: market.name || "Market"
        meta: market.source || market.priceLabel || ""
        detail: ""
        foreground: root.foreground
        fontFamily: root.fontFamily

        iconComponent: Component {
          Text {
            textFormat: Text.PlainText
            text: Model.marketSymbolIcon(market.name)
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Theme.font.display
            opacity: 0.92
          }
        }

        trailingControl: Component {
          Column {
            id: nodeStats
            visible: market.name === "BTC" && Model.nodePrimary(root.nodeData) !== ""
            spacing: Theme.space(2)
            width: Math.max(nodePrimaryText.implicitWidth, nodeSecondaryText.implicitWidth)

            Text {
              id: nodePrimaryText
              textFormat: Text.PlainText
              width: nodeStats.width
              horizontalAlignment: Text.AlignRight
              text: Model.nodePrimary(root.nodeData)
              color: root.nodeData && root.nodeData.ok === false ? root.urgent : root.foreground
              font.family: root.fontFamily
              font.pixelSize: Theme.font.title
              font.bold: true
            }

            Text {
              id: nodeSecondaryText
              textFormat: Text.PlainText
              width: nodeStats.width
              horizontalAlignment: Text.AlignRight
              text: Model.nodeSecondary(root.nodeData)
              color: root.nodeData && (root.nodeData.ok === false || root.nodeData.loaded === false) ? root.urgent : root.dim
              font.family: root.fontFamily
              font.pixelSize: Theme.font.caption
              font.bold: true
              font.letterSpacing: 1.2
            }
          }
        }
      }
    }

    GridLayout {
      width: parent.width
      columns: 4
      columnSpacing: Theme.space(16)
      rowSpacing: Theme.space(16)

      Repeater {
        model: Model.marketStatBoxes(market, root.accent, root.urgent, root.foreground)

        StatTile {
          required property var modelData
          Layout.fillWidth: true
          value: String(modelData.value)
          label: modelData.label
          valueColor: modelData.special === true
            ? (modelData.valueColor !== undefined ? modelData.valueColor : root.accent)
            : root.foreground
          labelColor: root.dim
          fontFamily: root.fontFamily
        }
      }
    }

    Rectangle {
      width: parent.width
      height: root.chartBlockHeight + chartPad * 2
      radius: Theme.fieldsetCornerRadius
      color: Theme.mantle
      border.width: 1
      border.color: Theme.foregroundDivider
      readonly property int chartPad: Theme.space(8)

      SparklineChart {
        anchors.fill: parent
        anchors.margins: parent.chartPad
        style: "candlestick"
        bullishColor: market.chartColor || root.accent
        bearishColor: root.urgent
        chartHeight: root.chartBlockHeight
        bars: market.bars || []
        showEmptyLabel: false
        showAxes: true
        fontFamily: root.fontFamily
        axisColor: root.dim
        gridColor: Theme.foregroundDivider
        opacity: (market.bars || []).length > 0 ? 1 : 0.18

        Behavior on opacity {
          NumberAnimation {
            duration: 150
            easing.type: Easing.OutCubic
          }
        }
      }
    }
  }

}
