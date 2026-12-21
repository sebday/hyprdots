import QtQuick
import QtQuick.Controls
import Quickshell
import qs.commons
import qs.ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "evo.github"
  ipcTarget: "evo.github"
  manageIpc: !!root.hostWidget && root.hostWidget.ownsIpc

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  readonly property color foreground: Theme.foreground
  readonly property color urgent: bar ? bar.urgent : Theme.urgent
  readonly property color accent: Theme.accent
  readonly property color dim: Qt.darker(foreground, 1.4)
  readonly property color surface: Theme.popups.background
  readonly property string fontFamily: bar ? bar.fontFamily : Theme.font.family
  readonly property var palette: Theme.heatmapColors

  property bool loading: false
  property var data: null
  property string statusText: ""

  property real shownToday: 0
  property real shownTotal30: 0
  property real shownStreak: 0
  property real shownBest: 0
  property real revealProgress: 0
  property int todayCelebrateToken: 0

  NumberAnimation {
    id: todayCountAnim
    target: root
    property: "shownToday"
    easing.type: Easing.OutCubic
    onFinished: root.todayCelebrateToken++
  }

  Behavior on shownTotal30 {
    enabled: !root.loading
    NumberAnimation { duration: 500; easing.type: Easing.OutCubic }
  }

  Behavior on shownStreak {
    enabled: !root.loading
    NumberAnimation { duration: 500; easing.type: Easing.OutCubic }
  }

  Behavior on shownBest {
    enabled: !root.loading
    NumberAnimation { duration: 500; easing.type: Easing.OutCubic }
  }

  NumberAnimation {
    id: revealAnimation
    target: root
    property: "revealProgress"
    from: 0
    to: 1
    duration: 400
    easing.type: Easing.OutCubic
  }

  readonly property bool hasData: !!(data && data.ok === true)
  readonly property var cells: (data && data.cells instanceof Array) ? data.cells : []
  readonly property bool iconActive: hasData && (data.today || 0) > 0
  readonly property bool iconError: !loading && !hasData && statusText !== ""
  readonly property bool iconBusy: loading
  readonly property bool iconMuted: false
  readonly property string barTooltip: Model.plain(hasData
    ? (data.today + " contribution" + (data.today === 1 ? "" : "s") + " today")
    : "GitHub contributions")

  readonly property int trendsSpacing: 3
  readonly property var trendCells: hasData ? Model.sparkBars(cells, palette, 40) : []
  readonly property string todayLabel: (data && data.today === 1)
    ? "contribution today"
    : "contributions today"
  readonly property color todayIconColor: hasData
    ? Model.contributionColor(data.today, palette)
    : foreground

  readonly property string statusScript: Util.localPath(Qt.resolvedUrl("bin/github-status"))
  readonly property int refreshMinutes: Math.max(5, parseInt(setting("refreshMinutes", 15), 10) || 15)

  function emptyData() {
    return {
      ok: false,
      today: 0,
      total30: 0,
      streak: 0,
      best: 0,
      username: "",
      profileUrl: "https://github.com/",
      cells: []
    }
  }

  function applyPayload(raw) {
    loading = false
    var parsed = Model.parsePayload(raw)
    data = {
      ok: parsed.ok === true,
      today: parsed.ok ? (parsed.today || 0) : 0,
      total30: parsed.ok ? (parsed.total30 || 0) : 0,
      streak: parsed.ok ? (parsed.streak || 0) : 0,
      best: parsed.ok ? (parsed.best || 0) : 0,
      username: parsed.ok ? (parsed.username || "") : "",
      profileUrl: parsed.ok ? (parsed.profileUrl || "https://github.com/") : "https://github.com/",
      cells: parsed.ok && parsed.cells instanceof Array ? parsed.cells : []
    }
    statusText = parsed.ok ? "" : (parsed.error || "No data")
    syncAnimatedStats()
  }

  function syncAnimatedStats() {
    if (!hasData) {
      todayCountAnim.stop()
      shownToday = 0
      shownTotal30 = 0
      shownStreak = 0
      shownBest = 0
      return
    }

    animateTodayCountTo(data.today || 0, false)
    shownTotal30 = data.total30 || 0
    shownStreak = data.streak || 0
    shownBest = data.best || 0
  }

  function animateTodayCountTo(target, fromZero) {
    var next = Number(target) || 0
    var start = fromZero ? 0 : shownToday
    if (!fromZero && Math.round(start) === Math.round(next)) {
      shownToday = next
      return
    }

    todayCountAnim.stop()
    todayCountAnim.from = fromZero ? 0 : start
    todayCountAnim.to = next
    todayCountAnim.duration = Math.min(1100, Math.max(480, next * 24))
    todayCountAnim.start()
  }

  function refresh(force) {
    refreshGithub(force === true)
    if (force === true || root.opened)
      dirtyRepos.refresh(force === true)
  }

  function refreshGithub(forceRefresh) {
    if (!statusScript || statusProc.running) return
    if (!hasData) loading = true
    var cmd = ["bash", statusScript]
    if (forceRefresh === true) cmd.push("--refresh")
    statusProc.run(cmd)
  }

  onSettingsChanged: dirtyRepos.refreshIfLoaded()

  function openProfile() {
    var url = data && data.profileUrl ? String(data.profileUrl) : "https://github.com/"
    Quickshell.execDetached(["xdg-open", url])
    root.close()
  }

  function openFromHotkey() {
    var wasOpen = root.opened
    root.controller.show()
    if (wasOpen)
      root.refresh(true)
  }

  function toggle() {
    if (root.opened) root.close()
    else root.openFromHotkey()
  }

  Component.onCompleted: {
    data = emptyData()
    refreshGithub()
  }

  onOpenedChanged: if (opened) {
    revealProgress = 0
    revealAnimation.restart()
    animateTodayCountTo(hasData ? (data.today || 0) : 0, true)
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  } else {
    trendsTrack.hoveredIndex = -1
  }

  JsonPollRunner {
    id: statusProc
    autoStart: false
    active: false
    onExited: function(exitCode, stdoutText) {
      var raw = String(stdoutText || "").trim()
      if (!raw) {
        root.loading = false
        if (!root.hasData) {
          root.applyPayload('{"class":"error","text":"No data"}')
          root.statusText = "No data"
        }
        return
      }
      root.applyPayload(raw)
    }
  }

  PollTimer {
    open: root.opened
    closedMs: root.refreshMinutes * 60 * 1000
    onPoll: root.refresh()
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Theme.space(380))
    contentHeight: panel.fittedContentHeight(column.implicitHeight, Theme.space(640))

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
            visible: root.loading
            text: "Loading contributions…"
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Theme.font.body
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
          }

          Text {
            textFormat: Text.PlainText
            width: parent.width
            visible: !root.loading && !root.hasData
            text: root.statusText
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Theme.font.body
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
          }

          MouseArea {
            width: parent.width
            visible: !root.loading && root.hasData
            implicitHeight: hero.implicitHeight
            cursorShape: Qt.PointingHandCursor
            onClicked: root.openProfile()

            PanelHero {
              id: hero
              width: parent.width
              title: root.data.username ? ("@" + root.data.username) : "GitHub"
              meta: root.todayLabel
              foreground: root.foreground
              fontFamily: root.fontFamily

              iconComponent: Component {
                Text {
                  textFormat: Text.PlainText
                  text: "󰊤"
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Theme.font.display
                  opacity: 0.92
                }
              }

              trailingControl: Component {
                Row {
                  spacing: Theme.space(8)

                  Item {
                    visible: !dirtyRepos.repoLoading && !dirtyRepos.repoError && !dirtyRepos.repoUnconfigured
                      && dirtyRepos.dirtyRepoCount > 0
                    width: visible ? commitAllButton.width : 0
                    height: todayBadge.height

                    HeroIconButton {
                      id: commitAllButton
                      anchors.verticalCenter: parent.verticalCenter
                      icon: "󰜘"
                      spinning: dirtyRepos.committingAll
                      tooltip: dirtyRepos.committingAll
                        ? "Committing all…"
                        : ("Commit all (" + dirtyRepos.dirtyRepoCount + ")")
                      iconColor: root.urgent
                      hoverColor: root.urgent
                      fontFamily: root.fontFamily
                      onClicked: if (!dirtyRepos.committingAll) dirtyRepos.commitAll()
                    }
                  }

                  Item {
                    visible: !dirtyRepos.repoLoading && !dirtyRepos.repoError && !dirtyRepos.repoUnconfigured
                      && dirtyRepos.unpushedRepoCount > 0
                    width: visible ? pushAllButton.width : 0
                    height: todayBadge.height

                    HeroIconButton {
                      id: pushAllButton
                      anchors.verticalCenter: parent.verticalCenter
                      icon: "󰁝"
                      tooltip: dirtyRepos.pushingAll
                        ? "Pushing all…"
                        : ("Push all (" + dirtyRepos.unpushedRepoCount + ")")
                      iconColor: root.accent
                      hoverColor: root.accent
                      fontFamily: root.fontFamily
                      onClicked: if (!dirtyRepos.pushingAll) dirtyRepos.pushAll()
                    }
                  }

                  TodayCountBadge {
                    id: todayBadge
                    loading: root.loading
                    value: root.shownToday
                    fillColor: root.todayIconColor
                    fontFamily: root.fontFamily
                    celebrateToken: root.todayCelebrateToken
                  }
                }
              }
            }
          }

          Row {
            visible: !root.loading && root.hasData
            width: parent.width
            spacing: Theme.space(16)

            StatTile {
              width: (parent.width - parent.spacing * 2) / 3
              animatedValue: root.shownStreak
              streakFormat: true
              label: "streak"
              valueColor: root.data.streak > 0 ? root.accent : root.foreground
            }

            StatTile {
              width: (parent.width - parent.spacing * 2) / 3
              animatedValue: root.shownBest
              showDashWhenZero: true
              label: "best day"
            }

            StatTile {
              width: (parent.width - parent.spacing * 2) / 3
              animatedValue: dirtyRepos.dirtyRepoCount
              label: "dirty repos"
              valueColor: root.urgent
            }
          }

          Column {
            width: parent.width
            spacing: Theme.space(4)
            visible: !root.loading && root.hasData

            Item {
              id: trendsTrack
              width: parent.width
              visible: root.cells.length > 0
              implicitHeight: trendsRow.height

              property int hoveredIndex: -1
              readonly property int cellCount: root.cells.length
              readonly property int activeIndex: (hoveredIndex >= 0 && hoveredIndex < cellCount)
                ? hoveredIndex : -1
              readonly property int cellSize: cellCount > 0
                ? Math.max(7, Math.min(11, Math.floor(
                    (width - Math.max(0, cellCount - 1) * root.trendsSpacing) / cellCount)))
                : 8
              readonly property int rowHeight: cellSize + Theme.space(2)
              readonly property int chartWidth: cellCount > 0
                ? cellCount * cellSize + Math.max(0, cellCount - 1) * root.trendsSpacing
                : 0
              readonly property int cellStride: cellSize + root.trendsSpacing

              Row {
                id: trendsRow
                anchors.horizontalCenter: parent.horizontalCenter
                width: trendsTrack.chartWidth
                spacing: root.trendsSpacing

                Repeater {
                  model: root.cells

                  Item {
                    required property int index
                    readonly property var cell: root.trendCells[index] || {}
                    readonly property bool cellHovered: trendsTrack.activeIndex === index
                    readonly property real cellReveal: Math.min(
                      1, Math.max(0, root.revealProgress * trendsTrack.cellCount - index))

                    width: trendsTrack.cellSize
                    height: trendsTrack.rowHeight
                    opacity: cellReveal
                    scale: 0.85 + 0.15 * cellReveal
                    transformOrigin: Item.Bottom

                    Rectangle {
                      width: trendsTrack.cellSize
                      height: trendsTrack.cellSize
                      anchors.bottom: parent.bottom
                      anchors.horizontalCenter: parent.horizontalCenter
                      radius: 1
                      color: parent.cell.color || root.palette[0]
                      opacity: parent.cellHovered ? 1 : ((parent.cell.value || 0) > 0 ? 0.92 : 0.55)
                      scale: parent.cellHovered ? 1.12 : 1
                      transformOrigin: Item.Center

                      Behavior on scale {
                        NumberAnimation { duration: 90; easing.type: Easing.OutCubic }
                      }
                    }
                  }
                }
              }

              MouseArea {
                anchors.fill: trendsRow
                hoverEnabled: true
                acceptedButtons: Qt.NoButton
                z: 1
                onContainsMouseChanged: syncHover()
                onPositionChanged: syncHover()

                function syncHover() {
                  if (!containsMouse || trendsTrack.cellCount <= 0 || trendsTrack.cellStride <= 0) {
                    trendsTrack.hoveredIndex = -1
                    return
                  }
                  var index = Math.floor(mouseX / trendsTrack.cellStride)
                  if (index >= trendsTrack.cellCount)
                    index = trendsTrack.cellCount - 1
                  trendsTrack.hoveredIndex = index
                }
              }

              PanelToolTip {
                id: cellTip
                readonly property var cell: trendsTrack.activeIndex >= 0
                  ? (root.cells[trendsTrack.activeIndex] || null)
                  : null
                visible: cell !== null
                delay: 0
                margins: 0
                text: cell ? Model.formatCellTooltip(cell.date, cell.count) : ""
                fontFamily: root.fontFamily

                x: {
                  if (trendsTrack.activeIndex < 0)
                    return 0
                  var cellX = trendsRow.x + trendsTrack.activeIndex * trendsTrack.cellStride
                  var raw = cellX + (trendsTrack.cellSize - implicitWidth) / 2
                  var limit = Math.max(0, trendsTrack.width - implicitWidth)
                  return Math.round(Math.max(0, Math.min(raw, limit)))
                }
                y: Math.round(-implicitHeight - Theme.space(4))
              }
            }

            Text {
              textFormat: Text.PlainText
              width: parent.width
              visible: root.cells.length === 0
              text: "No activity data"
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Theme.font.bodySmall
              horizontalAlignment: Text.AlignHCenter
            }
          }

          DirtyReposSection {
            id: dirtyRepos
            width: parent.width
            panelRoot: root
            foreground: root.foreground
            urgent: root.urgent
            accent: root.accent
            dim: root.dim
            fontFamily: root.fontFamily
            hasGithubData: root.hasData
          }
        }
      }
    }
  }

  component HeroIconButton: MouseArea {
    id: heroIconButton
    property string icon: ""
    property string tooltip: ""
    property color iconColor: root.dim
    property color hoverColor: root.accent
    property string fontFamily: root.fontFamily
    property bool spinning: false

    width: iconText.implicitWidth + Theme.space(10)
    height: iconText.implicitHeight + Theme.space(6)
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    enabled: !spinning

    Text {
      textFormat: Text.PlainText
      id: iconText
      anchors.centerIn: parent
      text: heroIconButton.icon
      color: heroIconButton.containsMouse ? heroIconButton.hoverColor : heroIconButton.iconColor
      font.family: heroIconButton.fontFamily
      font.pixelSize: Theme.font.body
      rotation: 0
      transformOrigin: Item.Center

      RotationAnimation on rotation {
        from: 0
        to: 360
        duration: 900
        loops: Animation.Infinite
        running: heroIconButton.spinning && !Theme.reduceMotion
      }
    }

    PanelToolTip {
      visible: parent.containsMouse
      text: parent.tooltip
      fontFamily: parent.fontFamily
    }
  }

  component TodayCountBadge: Rectangle {
    id: badge
    property bool loading: false
    property real value: 0
    property color fillColor: Theme.accent
    property string fontFamily: Theme.font.family
    property int celebrateToken: 0

    readonly property int rounded: Math.round(value)
    property real popScale: 1

    onCelebrateTokenChanged: if (celebrateToken > 0) celebrate()

    function celebrate() {
      if (loading || rounded <= 0)
        return
      popAnim.restart()
    }

    implicitWidth: countText.implicitWidth + Theme.spacing.lg * 2
    implicitHeight: countText.implicitHeight + Theme.spacing.sm * 2
    radius: implicitHeight / 2
    color: Qt.rgba(fillColor.r, fillColor.g, fillColor.b, 0.14)
    scale: popScale
    transformOrigin: Item.Center

    SequentialAnimation {
      id: popAnim
      NumberAnimation {
        target: badge
        property: "popScale"
        to: 1.07
        duration: 140
        easing.type: Easing.OutCubic
      }
      NumberAnimation {
        target: badge
        property: "popScale"
        to: 1
        duration: 220
        easing.type: Easing.OutBack
      }
    }

    Text {
      textFormat: Text.PlainText
      id: countText
      anchors.centerIn: parent
      text: parent.loading ? "…" : String(parent.rounded)
      color: parent.fillColor
      font.family: parent.fontFamily
      font.pixelSize: Theme.font.displayLarge
      font.bold: true
    }
  }
}
