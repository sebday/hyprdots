import QtQuick
import Quickshell
import Quickshell.Io
import qs.commons
import qs.ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "evo.weather"
  ipcTarget: "evo.weather"
  manageIpc: false

  property var anchorItem: null
  property bool openedFromHotkey: false

  // The bar tracks the widget mounted in its slot — BarWidget.qml — not this
  // nested panel. Everything the bar identifies a panel by has to be that
  // widget: the popout coordinator (and with it the open-panel dot under the
  // pill) compares against `slot.activeItem`, and switchPanelFrom looks the
  // slot up the same way.
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  readonly property color foreground: Theme.foreground
  readonly property color accent: Theme.accent
  readonly property string fontFamily: bar ? bar.fontFamily : Theme.font.family
  readonly property color themeOrange: Theme.orange
  readonly property color themeGreen: Theme.green

  function open() {
    openedFromHotkey = false
    setCenterHoverRevealSuppressed(false)
    root.controller.show()
    locationFile.reload()
    root.refresh()
  }

  function openFromHotkey() {
    openedFromHotkey = true
    root.controller.show()
    locationFile.reload()
    root.refresh()
    // Set after showing, not before: showing hands the popout coordinator
    // over, which closes whichever panel was open, and that close clears the
    // shared flag. Deferring means the panel taking over always wins, while
    // a handoff to a panel that does not manage the flag still leaves it
    // cleared rather than stuck on.
    Qt.callLater(function() {
      if (root.opened) setCenterHoverRevealSuppressed(true)
    })
  }

  function close() {
    radar.resetFrame()
    setCenterHoverRevealSuppressed(false)
    if (locationEditor.editing) locationEditor.cancel()
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.openFromHotkey()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  function setCenterHoverRevealSuppressed(value) {
    if (root.bar && typeof root.bar.setCenterHoverRevealSuppressed === "function")
      root.bar.setCenterHoverRevealSuppressed(value)
    else if (root.bar && "centerHoverRevealSuppressed" in root.bar)
      root.bar.centerHoverRevealSuppressed = value
  }

  // Parsed wttr.in j1 response. Kept on failure so stale data stays visible.
  property var report: null
  property var dailyForecastReport: null
  property string wttrLocation: ""

  // Configured location, read from $EVOSHELL_STATE/weather/location.json
  // (owned by bin/weather-location). The query is the wttr.in path segment
  // (coordinates when stored, else the encoded name); empty means IP
  // auto-detect. The watch makes hand edits take effect live.
  property var configuredLocationState: ({ name: "", latitude: null, longitude: null })
  readonly property string configuredLocation: configuredLocationState.name
  readonly property string locationQuery: Model.wttrLocationQuery(configuredLocationState.name, configuredLocationState.latitude, configuredLocationState.longitude)

  // Keep the previous report visible while the new location loads. The
  // editor remains open with a spinner, so stale data is never presented
  // under the newly configured location label.
  onLocationQueryChanged: {
    locationEditor.markQueryStarted()
    forecastRetries = 0
    dailyForecastRetries = 0
    forecastProc.stop()
    dailyForecastProc.stop()
    Qt.callLater(refresh)
  }

  property FileView locationFile: FileView {
    path: Util.statePath(Quickshell.env("HOME"), "weather/location.json")
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.configuredLocationState = Model.parseLocationFile(text())
    onLoadFailed: root.configuredLocationState = Model.parseLocationFile("")
  }

  // The first read can race shell startup (observed sporadically), leaving a
  // stored location unhonored until the next file write. One delayed reload
  // self-corrects; if the first read was fine it's a no-op, since identical
  // state doesn't change locationQuery and so triggers no refetch.
  Timer {
    interval: 1500
    running: true
    onTriggered: locationFile.reload()
  }

  property int forecastRetries: 0
  property int dailyForecastRetries: 0

  // Shared hero/bar icon state, updated with each successful weather response.
  property string label: ""

  // wttr's current conditions when available; open-meteo's (bundled with the
  // much faster daily forecast fetch) fill the hero while wttr is in flight.
  readonly property bool hasConfiguredCoordinates: !isNaN(parseFloat(String(configuredLocationState.latitude))) && !isNaN(parseFloat(String(configuredLocationState.longitude)))
  readonly property var openMeteoCurrent: Model.openMeteoCurrentCondition(dailyForecastReport)
  readonly property var current: (hasConfiguredCoordinates && openMeteoCurrent) ? openMeteoCurrent : ((report && report.current_condition && report.current_condition[0]) ? report.current_condition[0] : openMeteoCurrent)
  readonly property var areaInfo: report && report.nearest_area && report.nearest_area[0] ? report.nearest_area[0] : null
  readonly property var forecastDays: Model.buildForecastDays(report, dailyForecastReport, Qt.formatDate(new Date(), "yyyy-MM-dd"))
  readonly property string reportCountry: areaInfo && areaInfo.country && areaInfo.country[0] ? areaInfo.country[0].value : ""

  readonly property bool useImperial: Model.shouldUseImperial(setting("unit", ""), Qt.locale().name, reportCountry)

  // Auto-refresh interval in minutes; clamped to a sane minimum.
  readonly property int refreshMinutes: Math.max(1, parseInt(setting("refreshMinutes", 15), 10) || 15)
  readonly property string radarScript: Util.localPath(Qt.resolvedUrl("bin/weather-radar"))
  readonly property string locationScript: Util.localPath(Qt.resolvedUrl("bin/weather-location"))
  readonly property bool iconError: !root.current && root.label === ""
  readonly property bool iconBusy: forecastProc.running || dailyForecastProc.running || radar.busy
  readonly property string barTooltip: {
    if (root.reportLocation && root.reportTempNum)
      return root.reportLocation + " " + root.reportTempNum + root.tempUnit
    return "Weather"
  }
  readonly property string barValue: Model.barTemp(root.reportTempNum, root.tempUnit)

  readonly property string reportLocation:  configuredLocation || wttrLocation || (areaInfo && areaInfo.areaName && areaInfo.areaName[0] ? areaInfo.areaName[0].value : "")
  readonly property string reportTempNum:   current ? String(useImperial ? current.temp_F : current.temp_C) : ""
  readonly property string tempUnit:        "°" + (useImperial ? "F" : "C")
  readonly property string reportFeelsNum: {
    if (!current) return ""
    var v = useImperial ? current.FeelsLikeF : current.FeelsLikeC
    return (v === undefined || v === null || v === "") ? "" : String(v)
  }
  readonly property string reportWindNum: {
    if (!current) return ""
    var v = useImperial ? current.windspeedMiles : current.windspeedKmph
    return (v === undefined || v === null || v === "") ? "" : String(v)
  }
  readonly property string reportWindUnit: useImperial ? "mph" : "km/h"
  readonly property string reportHumidity:  current ? (current.humidity + "%") : ""
  readonly property var sunTimes: Model.sunTimes(dailyForecastReport, report, Qt.formatDate(new Date(), "yyyy-MM-dd")) || ({ sunrise: "", sunset: "" })
  readonly property string reportSunrise: sunTimes.sunrise || ""
  readonly property string reportSunset: sunTimes.sunset || ""

  function startForecastFetch() {
    if (forecastProc.running) return
    forecastProc.run(["curl", "-fsS", "--max-time", "10", "https://wttr.in/" + root.locationQuery + "?format=j1"])
  }

  function refresh() {
    // Each full refresh cycle gets a fresh retry budget, so an earlier
    // exhausted round (e.g. waking with the network still down) doesn't
    // starve retries for the rest of the session.
    forecastRetries = 0
    dailyForecastRetries = 0
    startForecastFetch()
    if (root.locationQuery === "" && !locationProc.running)
      locationProc.run(["curl", "-fsS", "--max-time", "4", "https://wttr.in/?format=%l"])
    // With stored coordinates this fetches open-meteo right away — no need
    // to wait for the slow wttr response. Without them it's a no-op until
    // wttr reports the detected area.
    refreshDailyForecast(null)
    if (root.opened)
      radar.refresh(radarLatLon())
  }

  function radarLatLon() {
    var lat = parseFloat(String(root.configuredLocationState.latitude))
    var lon = parseFloat(String(root.configuredLocationState.longitude))
    if (isNaN(lat) || isNaN(lon)) {
      var area = root.areaInfo
      if (!area) return null
      lat = parseFloat(String(area.latitude || ""))
      lon = parseFloat(String(area.longitude || ""))
    }
    if (isNaN(lat) || isNaN(lon)) return null
    return { lat: lat, lon: lon }
  }

  function refreshDailyForecast(sourceReport) {
    if (dailyForecastProc.running) return

    var lat = parseFloat(String(root.configuredLocationState.latitude))
    var lon = parseFloat(String(root.configuredLocationState.longitude))
    if (isNaN(lat) || isNaN(lon)) {
      var area = sourceReport && sourceReport.nearest_area && sourceReport.nearest_area[0] ? sourceReport.nearest_area[0] : root.areaInfo
      if (!area) return
      lat = parseFloat(String(area.latitude || ""))
      lon = parseFloat(String(area.longitude || ""))
    }
    if (isNaN(lat) || isNaN(lon)) return

    var url = "https://api.open-meteo.com/v1/forecast"
      + "?latitude=" + encodeURIComponent(String(lat))
      + "&longitude=" + encodeURIComponent(String(lon))
      + "&daily=weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset"
      + "&current=temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,is_day"
      + "&forecast_days=4"
      + "&timezone=auto"
    dailyForecastProc.run(["curl", "-fsS", "--max-time", "5", url])
  }

  function startEditingLocation() {
    locationEditor.start(root.configuredLocation)
  }

  function dayName(dateString) {
    return Model.dayName(dateString, function(date) { return Qt.formatDate(date, "dddd") })
  }

  function bareTempForDay(day, kind) {
    return Model.bareTempForDay(day, kind, useImperial)
  }

  function dayIcon(day) {
    return Model.dayIcon(day)
  }

  // wttr.in can be slow or flaky, especially for a location it hasn't
  // cached yet. Retry a few times before leaving it to the refresh timer.
  function scheduleForecastRetry() {
    if (forecastRetries >= 3) return
    forecastRetries++
    forecastRetryTimer.restart()
  }

  // With configured coordinates this fetch is the only thing that updates the
  // bar icon, so a dropped response (e.g. waking before the network is back)
  // must retry rather than wait out the refresh timer with a stale icon.
  function scheduleDailyForecastRetry() {
    if (dailyForecastRetries >= 3) return
    dailyForecastRetries++
    dailyForecastRetryTimer.restart()
  }

  CommandRunner {
    id: forecastProc
    timeoutSec: 15
    onFinished: function(exitCode, stdoutText) {
      var raw = String(stdoutText || "").trim()
      if (!raw) {
        root.scheduleForecastRetry()
        return
      }
      try {
        var parsed = JSON.parse(raw)
        root.report = parsed
        if (!root.hasConfiguredCoordinates)
          root.label = Model.provisionalCurrentIcon(parsed.current_condition && parsed.current_condition[0], root.label)
        root.forecastRetries = 0
        if (Model.weatherResponseCompletesSave(root.hasConfiguredCoordinates, "wttr"))
          locationEditor.finishSaving()
        // Stored coordinates already drove the fast open-meteo fetch from
        // refresh(); only auto-detect needs the area wttr reported.
        if (isNaN(parseFloat(String(root.configuredLocationState.latitude))))
          root.refreshDailyForecast(parsed)
        radar.refresh(root.radarLatLon())
      } catch (e) {
        // Keep last-good report visible, but try again shortly.
        root.scheduleForecastRetry()
      }
    }
  }

  Timer {
    id: forecastRetryTimer
    interval: 2500
    onTriggered: root.startForecastFetch()
  }

  Timer {
    id: dailyForecastRetryTimer
    interval: 2500
    onTriggered: root.refreshDailyForecast(null)
  }

  CommandRunner {
    id: dailyForecastProc
    timeoutSec: 10
    onFinished: function(exitCode, stdoutText) {
      var raw = String(stdoutText || "").trim()
      if (!raw) {
        root.scheduleDailyForecastRetry()
        return
      }
      try {
        var parsed = JSON.parse(raw)
        var parsedCurrent = Model.openMeteoCurrentCondition(parsed)
        root.dailyForecastReport = parsed
        root.label = Model.currentIcon(parsedCurrent, root.label)
        root.dailyForecastRetries = 0
        if (Model.weatherResponseCompletesSave(root.hasConfiguredCoordinates, "open-meteo"))
          locationEditor.finishSaving()
      } catch (e) {
        // Keep last-good daily forecast visible, but try again shortly.
        root.scheduleDailyForecastRetry()
      }
    }
  }

  CommandRunner {
    id: locationProc
    timeoutSec: 8
    onFinished: function(exitCode, stdoutText) {
      var raw = String(stdoutText || "").trim()
      if (!raw) return
      root.wttrLocation = raw.split(",")[0]
    }
  }

  Component.onCompleted: root.refresh()

  onOpenedChanged: {
    if (!root.opened)
      radar.resetFrame()
  }

  PollTimer {
    open: root.opened
    closedMs: root.refreshMinutes * 60 * 1000
    onPoll: root.refresh()
  }

  IpcHandler {
    enabled: !!root.hostWidget && root.hostWidget.ownsIpc
    target: root.ipcTarget

    function open(): void { root.openFromHotkey() }
    function close(): void { root.close() }
    function show(): void { root.openFromHotkey() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function refresh(): string { root.refresh(true); return "ok" }
    function detach(): void { root.detachPanel() }
    function edit(): void { root.openFromHotkey(); root.startEditingLocation() }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Theme.space(380))
    contentHeight: panel.fittedContentHeight(weatherColumn.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: locationEditor.editing
      onReturnRequested: root.startEditingLocation()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onMoveRequested: function(dx, dy) {
        if (dx !== 0) radar.step(dx > 0 ? 1 : -1, root.radarLatLon())
      }

      Flickable {
        id: weatherScroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: weatherColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
          id: weatherColumn
          width: weatherScroll.width
          spacing: Theme.space(14)

          FieldsetBox {
            id: todayCard
            width: parent.width
            legend: "TODAY"
            legendColor: Qt.darker(root.foreground, 1.4)
            borderColor: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.28)
            fontFamily: root.fontFamily
            paddingX: 0
            paddingTop: Theme.space(14)
            paddingBottom: Theme.space(12)
            contentHeight: todayColumn.implicitHeight

            Column {
              id: todayColumn
              width: parent.width
              spacing: Theme.space(12)

              LocationEditor {
                id: locationEditor
                x: Theme.space(12)
                width: parent.width - Theme.space(24)
                foreground: root.foreground
                fontFamily: root.fontFamily
                locationScript: root.locationScript
                onLocationSelected: function(name, lat, lon) {
                  root.configuredLocationState = { name: name, latitude: lat, longitude: lon }
                }
                onLocationCleared: {
                  root.wttrLocation = ""
                }
                onSavedWithoutQueryChange: {
                  locationFile.reload()
                  root.forecastRetries = 0
                  root.dailyForecastRetries = 0
                  forecastProc.stop()
                  dailyForecastProc.stop()
                  Qt.callLater(root.refresh)
                }
                onEditorClosed: {
                  Qt.callLater(function() { if (keyCatcher) keyCatcher.forceActiveFocus() })
                }
              }

              Grid {
                id: todayGrid
                visible: !!root.current
                width: parent.width
                columns: 3
                columnSpacing: forecastRow.spacing
                rowSpacing: Theme.space(12)
                readonly property real colWidth: (width - columnSpacing * 2) / 3

                WeatherStat {
                  width: todayGrid.colWidth
                  label: root.reportLocation || "NOW"
                  value: root.reportTempNum || "—"
                  unit: root.reportTempNum ? root.tempUnit : ""
                  glyph: root.label
                  locationTrigger: true
                  valueColor: root.accent
                }
                WeatherStat {
                  width: todayGrid.colWidth
                  label: "FEELS"
                  value: root.reportFeelsNum || "—"
                  unit: root.reportFeelsNum ? root.tempUnit : ""
                  valueColor: root.themeOrange
                }
                WeatherStat {
                  width: todayGrid.colWidth
                  label: "WIND"
                  value: root.reportWindNum || "—"
                  unit: root.reportWindNum ? root.reportWindUnit : ""
                  valueColor: root.themeGreen
                }
                WeatherStat {
                  width: todayGrid.colWidth
                  label: "HUMID"
                  value: root.reportHumidity
                  valueSize: Theme.font.body
                }
                WeatherStat {
                  width: todayGrid.colWidth
                  label: "SUNRISE"
                  value: root.reportSunrise || "—"
                  valueSize: Theme.font.body
                }
                WeatherStat {
                  width: todayGrid.colWidth
                  label: "SUNSET"
                  value: root.reportSunset || "—"
                  valueSize: Theme.font.body
                }
              }

              Text {
                visible: !root.current
                x: Theme.space(12)
                width: parent.width - Theme.space(24)
                textFormat: Text.PlainText
                text: "Fetching forecast…"
                color: Qt.darker(root.foreground, 1.5)
                font.family: root.fontFamily
                font.pixelSize: Theme.font.bodySmall
                font.italic: true
              }
            }
          }

          Row {
            id: forecastRow
            visible: root.forecastDays.length > 0
            width: parent.width
            spacing: Theme.space(16)

            Repeater {
              model: root.forecastDays

              ForecastTile {
                required property var modelData
                required property int index
                width: (forecastRow.width - forecastRow.spacing * Math.max(0, root.forecastDays.length - 1)) / Math.max(1, root.forecastDays.length)
                day: root.dayName(modelData.date).toUpperCase()
                icon: root.dayIcon(modelData)
                high: root.bareTempForDay(modelData, "max")
                low: root.bareTempForDay(modelData, "min")
              }
            }
          }

          RadarMap {
            id: radar
            width: parent.width
            foreground: root.foreground
            fontFamily: root.fontFamily
            reportLocation: root.reportLocation
            radarScript: root.radarScript
            onStepRequested: function(delta) {
              radar.step(delta, root.radarLatLon())
            }
          }
        }
      }
    }
  }

  component WeatherStat: Column {
    id: stat
    property string label: ""
    property string value: ""
    property string unit: ""
    property int valueSize: Theme.font.display
    property color valueColor: root.foreground
    property string glyph: ""
    property bool locationTrigger: false
    spacing: Theme.space(2)

    Text {
      textFormat: Text.PlainText
      width: parent.width
      text: stat.label.toUpperCase()
      color: Qt.darker(root.foreground, 1.5)
      font.family: root.fontFamily
      font.pixelSize: Theme.font.caption
      font.letterSpacing: 1
      horizontalAlignment: Text.AlignHCenter
      elide: Text.ElideRight
    }

    Item {
      width: parent.width
      height: valueLine.implicitHeight

      Row {
        id: valueLine
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: stat.glyph !== "" ? Theme.space(4) : 0

        Text {
          id: glyphText
          visible: stat.glyph !== ""
          textFormat: Text.PlainText
          text: stat.glyph
          color: stat.valueColor
          font.family: root.fontFamily
          font.pixelSize: Theme.font.display
        }

        Item {
          implicitWidth: valueText.implicitWidth + (unitText.visible ? unitText.implicitWidth + unitText.anchors.leftMargin : 0)
          implicitHeight: valueText.implicitHeight

          Text {
            id: valueText
            textFormat: Text.PlainText
            text: stat.value
            color: stat.valueColor
            font.family: root.fontFamily
            font.pixelSize: stat.valueSize
            font.bold: true
          }

          Text {
            id: unitText
            visible: stat.unit !== ""
            anchors.left: valueText.right
            anchors.leftMargin: stat.unit.indexOf("°") === 0 ? 0 : Theme.space(3)
            anchors.baseline: valueText.baseline
            textFormat: Text.PlainText
            text: stat.unit
            color: stat.valueColor
            font.family: root.fontFamily
            font.pixelSize: Theme.font.body
            font.bold: true
          }
        }
      }
    }

    TapHandler {
      enabled: stat.locationTrigger
      onTapped: if (!locationEditor.editing) root.startEditingLocation()
    }
    HoverHandler {
      enabled: stat.locationTrigger && !locationEditor.editing
      cursorShape: Qt.PointingHandCursor
    }
  }

  component ForecastTile: Item {
    id: tile
    property string day: ""
    property string icon: ""
    property string high: ""
    property string low: ""

    implicitWidth: Theme.space(108)
    implicitHeight: Theme.font.display + Theme.font.title + Theme.space(40)

    FieldsetBox {
      id: forecastBox
      anchors.fill: parent
      legend: tile.day
      legendColor: Qt.darker(root.foreground, 1.4)
      borderColor: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.28)
      fontFamily: root.fontFamily
      paddingX: 0
      paddingTop: 0
      paddingBottom: 0
    }

    Item {
      anchors.fill: parent
      anchors.topMargin: forecastBox.legendOffset

      Column {
        anchors.centerIn: parent
        width: Math.max(1, parent.width - Theme.space(12))
        spacing: Theme.space(2)

        Text {
          textFormat: Text.PlainText
          width: parent.width
          text: tile.icon || "—"
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Theme.font.display
          horizontalAlignment: Text.AlignHCenter
        }

        Item {
          width: parent.width
          height: tempRow.implicitHeight

          Row {
            id: tempRow
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Theme.space(6)

            Text {
              textFormat: Text.PlainText
              text: tile.high
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Theme.font.title
              font.bold: true
            }
            Text {
              textFormat: Text.PlainText
              text: tile.low
              color: Qt.darker(root.foreground, 1.5)
              font.family: root.fontFamily
              font.pixelSize: Theme.font.title
              font.bold: true
            }
          }
        }
      }
    }
  }
}
