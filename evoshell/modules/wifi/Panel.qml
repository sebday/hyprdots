import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.commons
import qs.ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "evo.wifi"
  ipcTarget: "evo.wifi"
  manageIpc: !!root.hostWidget && root.hostWidget.ownsIpc

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  readonly property color foreground: bar ? bar.barForeground : Theme.foreground
  readonly property color accent: Theme.accent
  readonly property string fontFamily: bar ? bar.fontFamily : Theme.font.family
  readonly property color hoverFill: Theme.hoverFillFor(foreground, accent)
  readonly property color selectedFill: Theme.selectedFillFor(foreground, accent)
  readonly property string script: {
    var dir = bar && bar.shell && bar.shell.shellDir ? String(bar.shell.shellDir) : ""
    if (!dir)
      dir = String(Quickshell.shellDir || "")
    return dir + "/modules/wifi/bin/wifi"
  }

  property var snapshot: ({})
  property var signals: ({})
  property var securityBySsid: ({})
  property var knownBySsid: ({})
  property var currentNets: []
  property var availableNets: []
  property var jobs: []
  property var pendingActions: ({})
  property var errors: ({})
  property string serviceError: ""
  property string promptSsid: ""
  property string passphrase: ""
  property string promptError: ""
  property int promptFocusTick: 0
  property bool editingPassphrase: false

  readonly property bool hasDevice: String(snapshot.device || "") !== ""
  readonly property bool radioOn: snapshot.powered === true
  readonly property bool scanning: snapshot.scanning === true
  readonly property string iconGlyph: {
    if (!radioOn)
      return Model.offGlyph()
    if (!snapshot.ssid)
      return Model.strengthGlyph(0, false)
    return Model.strengthGlyph(snapshot.signal, false)
  }
  readonly property bool iconMuted: !radioOn
  readonly property bool iconBusy: scanning && opened
  readonly property string barTooltip: {
    if (!hasDevice)
      return serviceError || "No Wi-Fi adapter"
    if (!radioOn)
      return "Wi-Fi off"
    if (snapshot.ssid)
      return String(snapshot.ssid)
    return "Wi-Fi on"
  }
  readonly property string heroStatus: {
    if (!hasDevice)
      return "No adapter"
    if (!radioOn)
      return "Off"
    return "On"
  }
  readonly property string toggleHint: radioOn ? "Turn off" : "Turn on"
  readonly property string emptyText: {
    if (serviceError && currentNets.length === 0 && availableNets.length === 0)
      return serviceError
    if (currentNets.length > 0)
      return "No other networks in range"
    if (scanning)
      return "Searching for networks"
    return "No networks in range"
  }
  readonly property bool showEmpty: hasDevice && radioOn && availableNets.length === 0

  property string focusSection: "header"
  property int selectedIndex: 0
  property bool actionFocused: false
  property bool cursorActive: false
  readonly property bool headerHasCursor: cursorActive && focusSection === "header"

  function securityFor(ssid) {
    return String(securityBySsid && securityBySsid[ssid] || "")
  }

  function knownFor(ssid) {
    return !!(knownBySsid && knownBySsid[ssid])
  }

  function rememberRows(rows, connectedSsid, connectedSignal) {
    var nextSignals = {}
    var nextSecurity = {}
    var nextKnown = {}
    var i, row, ssid
    var list = rows || []
    for (i = 0; i < list.length; i++) {
      row = list[i]
      ssid = Model.ssidOf(row)
      if (!ssid)
        continue
      nextSignals[ssid] = Model.signalOf(row)
      nextSecurity[ssid] = Model.securityOf(row)
      nextKnown[ssid] = row.known === true
    }
    if (connectedSsid) {
      nextSignals[connectedSsid] = Number(connectedSignal) || 0
    }
    signals = nextSignals
    securityBySsid = nextSecurity
    knownBySsid = nextKnown
  }

  function refreshLists(rows) {
    var next = Model.group(rows)
    var available = next.available
    if (promptSsid !== "" && Model.sameMembers(availableNets, available))
      available = availableNets
    if (!Model.sameRows(currentNets, next.current))
      currentNets = next.current
    if (!Model.sameRows(availableNets, available))
      availableNets = available
    if (opened && !cursorActive)
      placeCursor()
    else if (opened)
      clampCursor()
  }

  function errorFor(ssid) {
    if (!errors || !ssid)
      return ""
    return String(errors[ssid] || "")
  }

  function setError(ssid, message) {
    var next = Model.cloneMap(errors)
    if (!ssid)
      return
    if (message)
      next[ssid] = message
    else
      delete next[ssid]
    errors = next
  }

  function setPending(ssid, action) {
    pendingActions = Model.withPendingAction(pendingActions, ssid, action)
    if (action)
      pendingTimeout.restart()
  }

  function syncPending(rows) {
    var next = Model.cloneMap(pendingActions)
    var bySsid = {}
    var i, row, ssid, action, found, done, changed
    changed = false
    for (i = 0; i < rows.length; i++) {
      row = rows[i]
      ssid = Model.ssidOf(row)
      if (ssid)
        bySsid[ssid] = row
    }
    for (ssid in next) {
      action = next[ssid]
      found = bySsid[ssid]
      done = (action === "connecting" && found && found.connected === true)
        || (action === "disconnecting" && (!found || found.connected !== true))
        || (action === "forgetting" && (!found || found.known !== true))
      if (done) {
        delete next[ssid]
        changed = true
        if (action === "connecting")
          setError(ssid, "")
      }
    }
    if (changed)
      pendingActions = next
  }

  function enqueue(args, secret, ssid) {
    var name = args && args.length ? String(args[0]) : ""
    var i
    if (!secret && (name === "status" || name === "networks" || name === "scan")) {
      if (proc.running && proc.jobName === name)
        return
      for (i = 0; i < jobs.length; i++) {
        if (jobs[i].args[0] === name)
          return
      }
    }
    var next = jobs.slice()
    next.push({ args: args, secret: secret || "", ssid: ssid || "" })
    jobs = next
    pump()
  }

  function pump() {
    if (proc.running || jobs.length === 0)
      return
    var job = jobs[0]
    var rest = jobs.slice(1)
    jobs = rest
    proc.secret = job.secret || ""
    proc.jobName = String(job.args[0] || "")
    proc.jobSsid = String(job.ssid || "")
    var cmd = [script]
    var i
    for (i = 0; i < job.args.length; i++)
      cmd.push(String(job.args[i]))
    proc.exec(cmd)
  }

  function applyPayload(raw) {
    var text = String(raw || "").trim()
    var line = text
    var splitAt = text.lastIndexOf("\n")
    if (splitAt >= 0)
      line = text.slice(splitAt + 1).trim()
    var data
    try {
      data = JSON.parse(line)
    } catch (e) {
      return
    }
    if (!data || typeof data !== "object")
      return
    var failed = proc.jobSsid
    var failedJob = proc.jobName
    if (data.ok === false) {
      serviceError = String(data.error || "")
      if (failed) {
        setPending(failed, "")
        if (failedJob === "connect-psk")
          openPrompt(failed, /8 characters/.test(serviceError) ? serviceError : "Wrong password")
        else if (failedJob === "connect" && Model.needsPsk(securityFor(failed)) && !knownFor(failed))
          openPrompt(failed, "Password needed")
        else
          setError(failed, serviceError || "Couldn't connect")
      }
    } else {
      serviceError = ""
    }
    snapshot = data
    if (Array.isArray(data.networks)) {
      rememberRows(data.networks, data.ssid, data.signal)
      refreshLists(data.networks)
      syncPending(data.networks)
    } else if (data.ssid) {
      var nextSignals = Model.cloneMap(signals)
      nextSignals[String(data.ssid)] = Number(data.signal) || 0
      signals = nextSignals
    }
  }

  function openPrompt(ssid, errorText) {
    if (promptSsid !== ssid)
      passphrase = ""
    promptError = errorText || ""
    promptSsid = String(ssid || "")
    promptFocusTick += 1
    Qt.callLater(function() {
      if (availableList.currentIndex >= 0)
        availableList.positionViewAtIndex(availableList.currentIndex, ListView.Contain)
    })
  }

  function closePrompt() {
    if (!promptSsid && !passphrase && !promptError && !editingPassphrase)
      return
    promptSsid = ""
    passphrase = ""
    promptError = ""
    editingPassphrase = false
    if (opened)
      keyCatcher.forceActiveFocus()
  }

  function connectSsid(ssid) {
    var security = securityFor(ssid)
    setError(ssid, "")
    if (Model.needsPsk(security) && !knownFor(ssid)) {
      openPrompt(ssid, "")
      return
    }
    if (Model.needsSavedSignIn(security) && !knownFor(ssid)) {
      closePrompt()
      setError(ssid, "Needs a saved sign-in")
      return
    }
    closePrompt()
    setPending(ssid, "connecting")
    enqueue(["connect", "--", ssid], "", ssid)
  }

  function submitPassphrase() {
    var ssid = promptSsid
    var secret = passphrase
    if (!ssid)
      return
    if (secret.length < 8) {
      promptError = "At least 8 characters"
      return
    }
    closePrompt()
    setError(ssid, "")
    setPending(ssid, "connecting")
    enqueue(["connect-psk", "--", ssid], secret, ssid)
  }

  function disconnectSsid(ssid) {
    closePrompt()
    setPending(ssid, "disconnecting")
    enqueue(["disconnect"], "", ssid)
  }

  function forgetSsid(ssid) {
    if (promptSsid === ssid)
      closePrompt()
    setPending(ssid, "forgetting")
    enqueue(["forget", "--", ssid], "", ssid)
  }

  function toggleWifi() {
    if (!hasDevice)
      return
    enqueue(["power", radioOn ? "off" : "on"])
  }

  function sections() {
    return Model.visibleSections(currentNets, availableNets)
  }

  function sectionCount(section) {
    if (section === "current") return currentNets.length
    if (section === "available") return availableNets.length
    return 0
  }

  function rowAt(section, index) {
    var list = section === "current" ? currentNets : availableNets
    if (!list || index < 0 || index >= list.length)
      return null
    return list[index]
  }

  function clampCursor() {
    var list = sections()
    if (focusSection === "header")
      return
    if (!list || list.length === 0) {
      focusSection = "header"
      selectedIndex = 0
      actionFocused = false
      return
    }
    if (list.indexOf(focusSection) < 0) {
      focusSection = list[0]
      selectedIndex = 0
      actionFocused = false
      return
    }
    var count = sectionCount(focusSection)
    if (count <= 0) {
      focusSection = "header"
      selectedIndex = 0
      actionFocused = false
      return
    }
    if (selectedIndex > count - 1)
      selectedIndex = count - 1
    if (selectedIndex < 0)
      selectedIndex = 0
  }

  function moveCursor(delta) {
    cursorActive = true
    var list = sections()
    if (focusSection === "header") {
      if (delta > 0 && list && list.length > 0) {
        focusSection = list[0]
        selectedIndex = 0
        actionFocused = false
      }
      return
    }
    if (!list || list.length === 0) {
      focusSection = "header"
      actionFocused = false
      return
    }
    var sIdx = list.indexOf(focusSection)
    if (sIdx < 0) {
      focusSection = list[0]
      selectedIndex = 0
      actionFocused = false
      return
    }
    if (delta > 0) {
      if (selectedIndex < sectionCount(focusSection) - 1) {
        selectedIndex += 1
        actionFocused = false
        return
      }
      if (sIdx < list.length - 1) {
        focusSection = list[sIdx + 1]
        selectedIndex = 0
        actionFocused = false
      }
      return
    }
    if (selectedIndex > 0) {
      selectedIndex -= 1
      actionFocused = false
      return
    }
    if (sIdx > 0) {
      focusSection = list[sIdx - 1]
      selectedIndex = Math.max(0, sectionCount(focusSection) - 1)
      actionFocused = false
      return
    }
    focusSection = "header"
    actionFocused = false
  }

  function moveCursorH(delta) {
    cursorActive = true
    var row = rowAt(focusSection, selectedIndex)
    if (!row)
      return
    var ssid = Model.ssidOf(row)
    if (row.known !== true && promptSsid !== ssid)
      return
    if (delta > 0)
      actionFocused = true
    else if (delta < 0)
      actionFocused = false
  }

  function activateCursor() {
    if (focusSection === "header") {
      toggleWifi()
      return
    }
    var row = rowAt(focusSection, selectedIndex)
    if (!row)
      return
    var ssid = Model.ssidOf(row)
    if (actionFocused) {
      if (promptSsid === ssid)
        submitPassphrase()
      else
        forgetSsid(ssid)
      return
    }
    if (promptSsid === ssid) {
      promptFocusTick += 1
      return
    }
    if (row.connected === true)
      disconnectSsid(ssid)
    else
      connectSsid(ssid)
  }

  function deleteSelected() {
    var row = rowAt(focusSection, selectedIndex)
    if (row && row.known === true)
      forgetSsid(Model.ssidOf(row))
  }

  function placeCursor() {
    if (currentNets.length > 0) {
      focusSection = "current"
      selectedIndex = 0
    } else if (availableNets.length > 0) {
      focusSection = "available"
      selectedIndex = 0
    } else {
      focusSection = "header"
      selectedIndex = 0
    }
    actionFocused = false
    cursorActive = false
  }

  function openFromHotkey() {
    root.controller.show()
  }

  function toggle() {
    if (root.opened)
      root.close()
    else
      root.openFromHotkey()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  onOpenedChanged: {
    if (opened) {
      cursorActive = false
      enqueue(["scan"])
      enqueue(["networks"])
      placeCursor()
    } else {
      closePrompt()
    }
  }

  Component.onCompleted: enqueue(["status"])

  Timer {
    interval: 4000
    repeat: true
    running: !root.opened
    triggeredOnStart: true
    onTriggered: root.enqueue(["status"])
  }

  Timer {
    interval: 2000
    repeat: true
    running: root.opened && root.radioOn
    triggeredOnStart: false
    onTriggered: root.enqueue(["networks"])
  }

  Timer {
    interval: 12000
    repeat: true
    running: root.opened && root.radioOn
    triggeredOnStart: false
    onTriggered: root.enqueue(["scan"])
  }

  Timer {
    id: pendingTimeout
    interval: 20000
    repeat: false
    onTriggered: root.pendingActions = ({})
  }

  Process {
    id: proc
    stdinEnabled: true
    property string secret: ""
    property string jobName: ""
    property string jobSsid: ""
    onStarted: {
      if (secret !== "") {
        write(secret + "\n")
        secret = ""
      }
    }
    stdout: StdioCollector {
      id: procOut
      waitForEnd: true
      onStreamFinished: root.applyPayload(text)
    }
    stderr: StdioCollector {
      waitForEnd: true
    }
    onExited: function(code) {
      secret = ""
      if (code !== 0 && !String(procOut.text || "").trim())
        root.serviceError = "Wi-Fi command failed"
      Qt.callLater(root.pump)
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Theme.space(400))
    contentHeight: panel.fittedContentHeight(column.implicitHeight, Theme.space(560))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: root.editingPassphrase
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onMoveRequested: function(dx, dy) {
        if (dy !== 0)
          root.moveCursor(dy)
        else if (dx !== 0)
          root.moveCursorH(dx)
      }
      onActivateRequested: root.activateCursor()
      onDeleteRequested: root.deleteSelected()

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

          PanelHero {
            width: parent.width
            title: "Wi-Fi"
            meta: root.heroStatus
            foreground: root.foreground
            fontFamily: root.fontFamily
            iconOpacity: root.radioOn ? 1 : 0.5

            iconComponent: Component {
              Text {
                textFormat: Text.PlainText
                text: root.iconGlyph
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Theme.font.display
              }
            }

            trailingControl: Component {
              ToggleSwitch {
                id: powerSwitch
                visible: root.hasDevice
                checked: root.radioOn
                hasCursor: root.headerHasCursor
                foreground: root.foreground
                onColor: Theme.green
                onHovered: function(on) { if (on) { root.cursorActive = true; root.focusSection = "header"; root.actionFocused = false } }
                onToggled: root.toggleWifi()

                PanelToolTip {
                  visible: powerSwitch.containsMouse
                  text: root.toggleHint
                  fontFamily: root.fontFamily
                }
              }
            }
          }

          PanelSeparator { foreground: root.foreground }

          SectionFieldset {
            width: parent.width
            visible: root.radioOn && root.currentNets.length > 0
            legend: "Current"

            Repeater {
              model: root.currentNets
              NetworkRow {
                required property var modelData
                required property int index
                width: parent.width
                dev: modelData
                rowIndex: index
                sectionName: "current"
                allowPrompt: false
              }
            }
          }

          SectionFieldset {
            width: parent.width
            visible: root.radioOn && root.availableNets.length > 0
            legend: "In range"

            ListView {
              id: availableList
              width: parent.width
              implicitHeight: Math.min(contentHeight, Theme.space(400))
              height: implicitHeight
              spacing: Theme.space(8)
              clip: true
              boundsBehavior: Flickable.StopAtBounds
              interactive: contentHeight > height
              reuseItems: false
              model: root.availableNets
              currentIndex: root.focusSection === "available" ? root.selectedIndex : -1
              onCurrentIndexChanged: if (currentIndex >= 0) Qt.callLater(function() {
                availableList.positionViewAtIndex(availableList.currentIndex, ListView.Contain)
              })
              ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

              delegate: NetworkRow {
                required property var modelData
                required property int index
                width: availableList.width
                dev: modelData
                rowIndex: index
                sectionName: "available"
                allowPrompt: true
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            visible: root.showEmpty || (!root.hasDevice && root.serviceError !== "")
            text: root.hasDevice ? root.emptyText : (root.serviceError || "No adapter")
            color: Qt.darker(root.foreground, 1.5)
            font.family: root.fontFamily
            font.pixelSize: Theme.font.bodySmall
            wrapMode: Text.WordWrap
            width: parent.width
          }
        }
      }
    }
  }

  component NetworkRow: CursorSurface {
    id: row
    required property var dev
    required property int rowIndex
    required property string sectionName
    property bool allowPrompt: false

    readonly property string ssid: Model.ssidOf(dev)
    readonly property real strength: {
      var map = root.signals
      var n = Number(map ? map[ssid] : 0)
      return isFinite(n) ? n : 0
    }
    readonly property string action: Model.pendingAction(root.pendingActions, ssid)
    readonly property bool isConnected: !!(dev && dev.connected)
    readonly property bool prompting: allowPrompt && root.promptSsid === ssid && ssid !== ""
    readonly property string rowError: root.errorFor(ssid)
    readonly property bool rowSelected: root.cursorActive && root.focusSection === sectionName && root.selectedIndex === rowIndex
    readonly property bool showForgetButton: !!dev && dev.known === true && !prompting && (rowMouse.containsMouse || rowSelected)
    readonly property string actionTooltip: {
      if (!dev || prompting)
        return ""
      if (isConnected)
        return "Disconnect"
      if (Model.needsPsk(dev.security) && dev.known !== true)
        return "Enter password"
      return "Connect"
    }
    readonly property string statusText: {
      if (!dev)
        return ""
      if (action === "forgetting")
        return "Forgetting"
      if (action === "disconnecting")
        return "Disconnecting"
      if (action === "connecting")
        return "Connecting"
      if (rowError)
        return rowError
      var parts = []
      if (isConnected)
        parts.push("Connected")
      else if (dev.known === true)
        parts.push("Saved")
      var security = Model.securityLabel(dev.security)
      if (security)
        parts.push(security)
      var pct = Math.round(strength * 100)
      if (pct > 0)
        parts.push(pct + "%")
      return parts.join(" · ")
    }
    readonly property bool statusError: rowError !== "" && action === ""
    readonly property color statusColor: {
      if (statusError)
        return root.bar ? root.bar.urgent : Theme.urgent
      if (isConnected || action !== "")
        return root.foreground
      return Qt.darker(root.foreground, 1.5)
    }

    hasCursor: rowSelected && !root.actionFocused
    current: isConnected
    foreground: root.foreground
    fill: root.hoverFill
    currentFill: root.selectedFill
    implicitHeight: rowBody.implicitHeight + Theme.space(16)

    function focusRow() {
      root.cursorActive = true
      root.focusSection = row.sectionName
      root.selectedIndex = row.rowIndex
      root.actionFocused = false
    }

    Column {
      id: rowBody
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Theme.space(10)
      anchors.rightMargin: Theme.space(10)
      spacing: Theme.space(8)

      Item {
        id: head
        width: parent.width
        implicitHeight: Math.max(deviceIcon.implicitHeight, info.implicitHeight, forgetBtn.implicitHeight)
        height: implicitHeight

        MouseArea {
          id: rowMouse
          anchors.fill: parent
          hoverEnabled: true
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          cursorShape: row.dev ? Qt.PointingHandCursor : Qt.ArrowCursor
          onContainsMouseChanged: if (containsMouse) row.focusRow()
          onClicked: function(mouse) {
            if (!row.dev)
              return
            row.focusRow()
            if (mouse.button === Qt.RightButton) {
              if (row.dev.known === true)
                root.forgetSsid(row.ssid)
              return
            }
            if (row.prompting) {
              root.promptFocusTick += 1
              return
            }
            if (row.isConnected)
              root.disconnectSsid(row.ssid)
            else
              root.connectSsid(row.ssid)
          }
        }

        PanelToolTip {
          visible: row.actionTooltip !== "" && rowMouse.containsMouse && !root.actionFocused
          text: row.actionTooltip
          fontFamily: root.fontFamily
        }

        Text {
          id: deviceIcon
          textFormat: Text.PlainText
          text: Model.strengthGlyph(row.strength, row.dev && Model.isSecured(row.dev.security))
          color: row.statusColor
          font.family: root.fontFamily
          font.pixelSize: Theme.font.heading
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
        }

        Column {
          id: info
          spacing: Theme.space(1)
          anchors.left: deviceIcon.right
          anchors.leftMargin: Theme.space(10)
          anchors.right: forgetBtn.visible ? forgetBtn.left : parent.right
          anchors.rightMargin: forgetBtn.visible ? Theme.space(8) : 0
          anchors.verticalCenter: parent.verticalCenter

          Text {
            textFormat: Text.PlainText
            text: row.ssid || "Network"
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Theme.font.body
            elide: Text.ElideRight
            width: parent.width
          }

          Text {
            textFormat: Text.PlainText
            visible: row.statusText !== ""
            text: row.statusText
            color: row.statusColor
            font.family: root.fontFamily
            font.pixelSize: Theme.font.caption
            elide: Text.ElideRight
            width: parent.width
          }
        }

        PanelActionButton {
          id: forgetBtn
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          visible: row.showForgetButton
          iconText: Model.forgetGlyph()
          tooltipText: "Forget"
          foreground: root.foreground
          hoverColor: root.bar ? root.bar.urgent : Theme.urgent
          fontFamily: root.fontFamily
          hasCursor: row.rowSelected && root.actionFocused
          onHovered: function(isHovered) {
            if (!isHovered) {
              if (rowMouse.containsMouse)
                root.actionFocused = false
              return
            }
            root.cursorActive = true
            root.focusSection = row.sectionName
            root.selectedIndex = row.rowIndex
            root.actionFocused = true
          }
          onClicked: root.forgetSsid(row.ssid)
        }
      }

      Loader {
        id: passLoader
        width: parent.width
        active: row.prompting
        visible: active
        asynchronous: false
        sourceComponent: promptBox
        onLoaded: if (item) item.focusField()
      }
    }

    Connections {
      target: root
      function onPromptFocusTickChanged() {
        if (row.prompting && passLoader.item)
          passLoader.item.focusField()
      }
    }

    Component {
      id: promptBox
      Column {
        spacing: Theme.space(4)

        function focusField() {
          if (field.text.length === 0 && root.passphrase.length > 0)
            field.text = root.passphrase
          field.forceActiveFocus()
        }

        Item {
          width: parent.width
          height: Math.max(field.implicitHeight, confirmBtn.implicitHeight)

          TextField {
            id: field
            anchors.left: parent.left
            anchors.right: confirmBtn.left
            anchors.rightMargin: Theme.space(6)
            anchors.verticalCenter: parent.verticalCenter
            password: true
            placeholderText: "Password"
            verticalPadding: Theme.space(4)
            foreground: root.foreground
            font.family: root.fontFamily
            maximumLength: 63
            onTextEdited: root.passphrase = text
            onAccepted: root.submitPassphrase()
            onActiveFocusChanged: {
              if (activeFocus)
                root.editingPassphrase = true
              else if (root.promptSsid === row.ssid)
                root.editingPassphrase = false
            }
            Keys.onEscapePressed: function(event) {
              root.closePrompt()
              event.accepted = true
            }
          }

          PanelActionButton {
            id: confirmBtn
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            iconText: Model.checkGlyph()
            tooltipText: "Connect"
            foreground: root.foreground
            fontFamily: root.fontFamily
            hasCursor: row.rowSelected && root.actionFocused
            onHovered: function(isHovered) {
              if (!isHovered) {
                if (rowMouse.containsMouse)
                  root.actionFocused = false
                return
              }
              root.cursorActive = true
              root.focusSection = row.sectionName
              root.selectedIndex = row.rowIndex
              root.actionFocused = true
            }
            onClicked: root.submitPassphrase()
          }
        }

        Text {
          textFormat: Text.PlainText
          visible: root.promptError !== ""
          text: root.promptError
          color: root.bar ? root.bar.urgent : Theme.urgent
          font.family: root.fontFamily
          font.pixelSize: Theme.font.caption
          wrapMode: Text.WordWrap
          width: parent.width
        }
      }
    }
  }

  component SectionFieldset: Item {
    id: fieldset
    property string legend: ""
    default property alias contentData: fieldColumn.data

    implicitHeight: box.implicitHeight
    height: implicitHeight

    FieldsetBox {
      id: box
      anchors.fill: parent
      legend: fieldset.legend
      legendColor: Qt.darker(root.foreground, 1.4)
      borderColor: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.28)
      fontFamily: root.fontFamily
      paddingTop: Theme.space(14)
      paddingBottom: Theme.space(12)
      contentHeight: fieldColumn.implicitHeight

      Column {
        id: fieldColumn
        width: parent.width
        spacing: Theme.space(8)
      }
    }
  }
}
