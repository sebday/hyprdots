import QtQuick
import Quickshell.Io
import Quickshell.Services.Notifications
import qs.commons
import "NotificationLogic.js" as NotificationLogic

// Serialized persistence store for live popups, notification history, and DND settings.
// All file writes/moves/deletes and history reads flow through one queue so bursts of
// replaces_id updates and replay barriers never race each other.
Item {
  id: store
  visible: false

  required property string filesHelper
  required property string imagesDir
  property int historyLimit: 10
  property bool dndValue: false

  readonly property var filesHelperCmd: ["/usr/bin/python3", "-I", filesHelper]

  property var historyEntries: []
  readonly property int unreadCount: {
    var n = 0
    var rows = historyEntries || []
    for (var i = 0; i < rows.length; i++) {
      var row = rows[i]
      if (row && row.read !== true && row.hidden !== true)
        n++
    }
    return n
  }

  // Popups restored from a previous shell process, keyed by file name
  // (timestamp-originalId) since ids repeat across server generations.
  property var restoredPopups: ({})

  property var popupFileQueue: []
  property var runningPopupFileJobDone: null
  property var replayCarryOver: []
  property bool historyReadQueued: false
  property string historyReadPurpose: "replay"
  property bool panelHistoryReadQueued: false
  property bool panelHistoryStale: false
  property bool settingsLoaded: false
  property bool settingsDirty: false

  signal settingsHydrated(bool dnd)
  signal popupsRestored(var entries)
  signal replayReady(var rows)

  function isRestoredRow(row) {
    return !!row && !!restoredPopups[NotificationLogic.popupFileName(row)]
  }

  function markRestored(row) {
    if (!row) return
    restoredPopups[NotificationLogic.popupFileName(row)] = true
  }

  function clearRestored(row) {
    if (!row) return
    delete restoredPopups[NotificationLogic.popupFileName(row)]
  }

  function startStartupReads() {
    settingsReadProc.run()
    restorePopupsProc.run()
    // Safe beside the restore read: it only re-persists entries whose
    // JSON exists, exactly the images the sweep keeps.
    sweepOrphanImages()
    requestPanelHistory()
  }

  function enqueuePopupFileJob(command, done, stdin) {
    popupFileQueue = popupFileQueue.concat([{ command: command, done: done || null, stdin: stdin || "" }])
    runNextPopupFileJob()
  }

  function enqueueHistoryRead() {
    popupFileQueue = popupFileQueue.concat([{ read: true }])
    runNextPopupFileJob()
  }

  function runNextPopupFileJob() {
    if (readHistoryProc.running || popupFileProc.running) return
    if (popupFileQueue.length === 0) return

    var job = popupFileQueue[0]
    popupFileQueue = popupFileQueue.slice(1)

    if (job.read) {
      startHistoryRead()
      return
    }
    if (job.panel) {
      startPanelHistoryRead()
      return
    }

    popupFileProc.payload = job.stdin || ""
    popupFileProc.stdinEnabled = popupFileProc.payload !== ""
    popupFileProc.command = job.command
    runningPopupFileJobDone = job.done || null
    popupFileProc.running = true
  }

  Process {
    id: popupFileProc
    running: false
    property string payload: ""
    onStarted: {
      if (payload !== "") write(payload)
      payload = ""
      stdinEnabled = false
    }
    onExited: {
      var done = store.runningPopupFileJobDone
      store.runningPopupFileJobDone = null
      if (done) {
        try {
          done()
        } catch (e) {
          console.warn("notifications: file job callback failed:", e)
        }
      }
      store.runNextPopupFileJob()
    }
  }

  function persistPopupFile(snapshot) {
    var persistable = NotificationLogic.persistablePopup(snapshot, imagesDir)
    var command = filesHelperCmd.concat(["persist", NotificationLogic.popupFileName(snapshot)])
    for (var i = 0; i < persistable.copies.length; i++)
      command.push(persistable.copies[i].from, persistable.copies[i].to)
    enqueuePopupFileJob(command, null, NotificationLogic.serializePopup(persistable.entry, NotificationUrgency.Normal))
  }

  function deletePopupFileFor(row) {
    if (!row) return
    enqueuePopupFileJob(filesHelperCmd.concat(["delete", NotificationLogic.imageStem(row)]))
  }

  function archivePopupFileFor(row) {
    if (!row) return
    enqueuePopupFileJob(filesHelperCmd.concat([
      "archive",
      NotificationLogic.popupFileName(row),
      String(historyLimit)
    ]), function() { store.requestPanelHistory() })
  }

  function writeHistoryFile(entry, done) {
    if (!entry) {
      if (done) done()
      return
    }
    var persistable = NotificationLogic.persistablePopup(entry, imagesDir)
    var command = filesHelperCmd.concat([
      "write-history",
      NotificationLogic.popupFileName(entry),
      String(historyLimit)
    ])
    for (var i = 0; i < persistable.copies.length; i++)
      command.push(persistable.copies[i].from, persistable.copies[i].to)
    enqueuePopupFileJob(command, function() {
      store.requestPanelHistory()
      if (done) done()
    }, NotificationLogic.serializePopup(persistable.entry, NotificationUrgency.Normal))
  }

  function clearHistory() {
    enqueuePopupFileJob(filesHelperCmd.concat(["clear-history"]), function() {
      store.requestPanelHistory()
    })
  }

  function sweepOrphanImages() {
    enqueuePopupFileJob(filesHelperCmd.concat(["sweep"]))
  }

  CommandRunner {
    id: readHistoryProc
    command: store.filesHelperCmd.concat(["read-history"])
    maxStdoutBytes: 262144
    onFinished: function(exitCode, stdoutText) {
      var purpose = store.historyReadPurpose
      var buf = stdoutText
      if (purpose === "panel") {
        store.historyEntries = NotificationLogic.panelHistoryEntries(buf, store.historyLimit)
      } else {
        var rows = NotificationLogic.historyRows(
          buf, store.replayCarryOver, NotificationUrgency.Normal, store.historyLimit)
        store.replayCarryOver = []
        store.replayReady(rows)
      }
      if (store.panelHistoryStale) {
        store.panelHistoryStale = false
        store.requestPanelHistory()
      }
      store.runNextPopupFileJob()
    }
  }

  function requestReplayHistory(carryOver) {
    if (readHistoryProc.running || historyReadQueued) return "ok"
    replayCarryOver = carryOver || []
    historyReadQueued = true
    enqueueHistoryRead()
    return "ok"
  }

  function startHistoryRead() {
    historyReadQueued = false
    historyReadPurpose = "replay"
    readHistoryProc.run()
  }

  function startPanelHistoryRead() {
    panelHistoryReadQueued = false
    historyReadPurpose = "panel"
    readHistoryProc.run()
  }

  function requestPanelHistory() {
    if (panelHistoryReadQueued || readHistoryProc.running) {
      panelHistoryStale = true
      return
    }
    panelHistoryReadQueued = true
    popupFileQueue = popupFileQueue.concat([{ panel: true }])
    runNextPopupFileJob()
  }

  function patchHistoryEntry(key, patch) {
    var stem = String(key || "")
    var rows = historyEntries || []
    var next = []
    var found = null
    for (var i = 0; i < rows.length; i++) {
      var row = rows[i]
      if (!row || String(row.key) !== stem) {
        next.push(row)
        continue
      }
      found = NotificationLogic.copyPanelEntry(row, patch)
      next.push(found)
    }
    if (!found) return
    historyEntries = next
    var record = NotificationLogic.historyRecordFromPanel(found)
    enqueuePopupFileJob(
      filesHelperCmd.concat(["write-history", NotificationLogic.popupFileName(record), String(historyLimit)]),
      function() { store.requestPanelHistory() },
      NotificationLogic.serializeHistoryRecord(record)
    )
  }

  function hideHistoryEntry(key) { patchHistoryEntry(key, { hidden: true }) }
  function unhideHistoryEntry(key) { patchHistoryEntry(key, { hidden: false }) }
  function markEntryRead(key) { patchHistoryEntry(key, { read: true }) }

  function markAllRead() {
    var rows = historyEntries || []
    var next = []
    var changed = false
    for (var i = 0; i < rows.length; i++) {
      var row = rows[i]
      if (!row || row.read === true || row.hidden === true) {
        next.push(row)
        continue
      }
      changed = true
      var updated = NotificationLogic.copyPanelEntry(row, { read: true })
      next.push(updated)
      var record = NotificationLogic.historyRecordFromPanel(updated)
      enqueuePopupFileJob(
        filesHelperCmd.concat(["write-history", NotificationLogic.popupFileName(record), String(historyLimit)]),
        null,
        NotificationLogic.serializeHistoryRecord(record)
      )
    }
    if (!changed) return
    historyEntries = next
    requestPanelHistory()
  }

  function removeHistoryEntry(key) {
    var stem = String(key || "")
    if (!/^[0-9]{1,16}-[0-9]{1,16}$/.test(stem)) return
    var rows = historyEntries || []
    var next = []
    for (var i = 0; i < rows.length; i++) {
      if (!rows[i] || String(rows[i].key) !== stem)
        next.push(rows[i])
    }
    historyEntries = next
    enqueuePopupFileJob(filesHelperCmd.concat(["delete-history", stem]), function() {
      store.requestPanelHistory()
    })
  }

  CommandRunner {
    id: restorePopupsProc
    command: store.filesHelperCmd.concat(["read-popups"])
    maxStdoutBytes: 262144
    onFinished: function(exitCode, stdoutText) {
      var entries = NotificationLogic.parsePopupFiles(stdoutText, NotificationUrgency.Normal)
      store.popupsRestored(entries)
    }
  }

  CommandRunner {
    id: settingsReadProc
    command: store.filesHelperCmd.concat(["settings-read"])
    maxStdoutBytes: 65536
    onFinished: function(exitCode, stdoutText) {
      if (store.settingsLoaded) return
      var parsed = NotificationLogic.parseSettings(stdoutText)
      if (parsed.error) console.warn("notifications: settings parse failed:", parsed.errorMessage || "")
      if (parsed.dnd !== null) store.settingsHydrated(parsed.dnd)
      store.settingsLoaded = true
      if (parsed.legacy) store.scheduleSettingsSave()
    }
  }

  Process {
    id: settingsWriteProc
    stdinEnabled: true
    property string payload: ""
    command: store.filesHelperCmd.concat(["settings-write"])
    onStarted: {
      write(payload)
      payload = ""
      stdinEnabled = false
    }
    onExited: if (store.settingsDirty) store.flushSettings()
  }

  Timer {
    id: settingsSaveTimer
    interval: 200
    repeat: false
    onTriggered: store.flushSettings()
  }

  function scheduleSettingsSave() {
    if (!settingsLoaded) return
    settingsSaveTimer.restart()
  }

  function flushSettings() {
    if (settingsWriteProc.running) {
      settingsDirty = true
      return
    }
    settingsDirty = false
    settingsWriteProc.payload = JSON.stringify({ version: 3, dnd: store.dndValue }, null, 2) + "\n"
    settingsWriteProc.stdinEnabled = true
    settingsWriteProc.running = true
  }
}
