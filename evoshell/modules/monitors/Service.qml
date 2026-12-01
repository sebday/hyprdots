// Notification service for evoshell.

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import qs.commons

import "components"
import "LayoutModel.js" as LayoutModel
import "NotificationLogic.js" as NotificationLogic

Item {
  id: service

  // Injected by the shell service loader.
  property var shell: null

  readonly property string home: Quickshell.env("HOME")
  // Must match bin/notif-files: $EVOSHELL_STATE/monitors/notifications/.
  readonly property string stateDir: Util.stateDir(home) + "/monitors/"
  readonly property string focusAppHelper: Util.localPath(Qt.resolvedUrl("bin/focus-app"))
  readonly property string filesHelper: Util.localPath(Qt.resolvedUrl("bin/notif-files"))
  readonly property string popupStateDir: stateDir + "notifications/"
  readonly property string imagesDir: popupStateDir + "images/"
  readonly property int cornerRadius: Theme.cornerRadius

  // Toasts honour per-monitor placements from the shell config. Bar clearance is
  // applied when the bar shares the same edge as the notification anchor.
  readonly property string barPosition: shell && shell.barConfig ? String(shell.barConfig.position || "top") : "top"
  readonly property bool barVertical: barPosition === "left" || barPosition === "right"
  readonly property int defaultBarSize: barVertical ? Theme.bar.sizeVertical : Theme.bar.sizeHorizontal
  readonly property int liveBarSize: shell && shell.bar && !shell.bar.barHidden ? Math.max(0, shell.bar.barSize) : defaultBarSize
  readonly property int barClearance: liveBarSize + Theme.popupMargin

  // Placements come from the merged shell config (repo defaults + overrides).
  readonly property bool shellConfigReady: !!(shell && shell.shellConfig)
  readonly property var shellConfig: shellConfigReady ? shell.shellConfig : ({})

  // One screen: the saved notification output, else the bar's output.
  // Wait until the shell config exists so the first frame does not flash popups
  // on every output.
  readonly property var notificationPlacements: LayoutModel.readNotificationPlacements(shellConfig)
  readonly property var popupScreens: shellConfigReady
    ? LayoutModel.screensForPlacements(notificationPlacements, Quickshell.screens)
    : []
  readonly property var barScreenNames: LayoutModel.screenNames(
    LayoutModel.screensForPlacements(
      LayoutModel.readBarPlacements(shell && shell.barConfig ? shell.barConfig : {}),
      Quickshell.screens))

  // Stack-tagged toasts whose insert is still deferred.
  property var pendingStacks: ({})
  // The notification object a stack adoption just dismissed.
  property var suppressedCloses: ({})

  // Live Notification objects by originalId, kept OUT of the ListModels so
  // server-destroyed C++ objects never become dangling model pointers.
  property var liveRefs: ({})

  // PersistentProperties handles in-process QML reloads; NotificationStore
  // handles the on-disk notifications.json cross-restart backstop.
  PersistentProperties {
    id: persisted
    reloadableId: "evo-notifications"
    property bool doNotDisturb: false
    onDoNotDisturbChanged: {
      if (service._hydrating) return
      store.scheduleSettingsSave()
    }
  }

  property bool _hydrating: false
  readonly property alias doNotDisturb: persisted.doNotDisturb

  function setDoNotDisturb(value) {
    persisted.doNotDisturb = !!value
  }

  property alias popupModel: popupModel
  ListModel { id: popupModel }

  readonly property int historyLimit: 10
  readonly property var historyEntries: store.historyEntries
  readonly property int unreadCount: store.unreadCount

  readonly property int lowPopupDuration: 3000
  readonly property int normalPopupDuration: 5000
  readonly property int maxPopupDuration: 30000
  readonly property int maxVisiblePopups: 5

  NotificationStore {
    id: store
    filesHelper: service.filesHelper
    imagesDir: service.imagesDir
    historyLimit: service.historyLimit
    dndValue: persisted.doNotDisturb

    onSettingsHydrated: function(dnd) {
      service._hydrating = true
      persisted.doNotDisturb = dnd
      service._hydrating = false
    }
    onPopupsRestored: function(entries) {
      service.applyRestoredPopups(entries)
    }
    onReplayReady: function(rows) {
      service.applyReplayedHistory(rows)
    }
  }

  function durationFor(urgency, expireTimeout) {
    switch (urgency) {
    case NotificationUrgency.Critical:
      return 0
    case NotificationUrgency.Low:
      return Math.min(maxPopupDuration, Math.max(lowPopupDuration, requestedDuration(expireTimeout)))
    default:
      return Math.min(maxPopupDuration, Math.max(normalPopupDuration, requestedDuration(expireTimeout)))
    }
  }

  function requestedDuration(expireTimeout) {
    var ms = Number(expireTimeout || 0)
    if (!isFinite(ms) || ms <= 0) return 0
    return Math.round(ms)
  }

  function shouldBypassDnd(notification) {
    return NotificationLogic.shouldBypassDnd(notification, NotificationUrgency.Critical)
  }

  function snapshotOf(notification) {
    return NotificationLogic.snapshotOf(notification, Date.now())
  }

  function isEphemeral(notification) {
    var transient = false
    try {
      transient = !!(notification.hints && notification.hints["transient"])
    } catch (e) { transient = false }
    return transient || NotificationLogic.isEphemeralApp(String(notification.appName || ""))
  }

  function findStackIndex(tag) {
    if (!tag) return -1
    for (var i = 0; i < popupModel.count; i++) {
      var row = popupModel.get(i)
      if (row && row.stackTag === tag) return i
    }
    return -1
  }

  function closeKey(originalId, timestamp) {
    return String(originalId) + ":" + String(timestamp)
  }

  function suppressClose(notification, originalId, timestamp) {
    if (!notification) return
    var next = Object.assign({}, suppressedCloses)
    next[closeKey(originalId, timestamp)] = notification
    suppressedCloses = next
  }

  function closeIsSuppressed(notification, originalId, timestamp) {
    var key = closeKey(originalId, timestamp)
    if (suppressedCloses[key] !== notification) return false
    var next = Object.assign({}, suppressedCloses)
    delete next[key]
    suppressedCloses = next
    return true
  }

  function bindClosed(notification, originalId, timestamp) {
    notification.closed.connect(function(reason) {
      if (service.liveRefs[originalId] === notification)
        delete service.liveRefs[originalId]
      if (service.closeIsSuppressed(notification, originalId, timestamp)) return
      if (reason === NotificationCloseReason.CloseRequested)
        Qt.callLater(function() { service.removeClosedPopup(originalId, timestamp) })
    })
  }

  function dismissPrevious(notification, originalId, timestamp) {
    if (!notification) return
    suppressClose(notification, originalId, timestamp)
    try {
      if (notification.tracked) notification.dismiss()
    } catch (e) {}
  }

  function rememberPending(tag, notification, snapshot) {
    var next = Object.assign({}, pendingStacks)
    next[tag] = {
      generation: closeKey(snapshot.originalId, snapshot.timestamp),
      notification: notification,
      snapshot: snapshot
    }
    pendingStacks = next
  }

  function clearPending(tag, generation) {
    var pending = pendingStacks[tag]
    if (!pending || pending.generation !== generation) return
    var next = Object.assign({}, pendingStacks)
    delete next[tag]
    pendingStacks = next
  }

  function adoptStack(notification, index) {
    var row = popupModel.get(index)
    if (!row) return
    var keptId = row.originalId
    var keptTime = row.timestamp
    var previous = liveRefs[keptId]
    liveRefs[keptId] = notification
    if (previous && previous !== notification)
      dismissPrevious(previous, keptId, keptTime)
    store.clearRestored(row)
    bindClosed(notification, keptId, keptTime)
    var updated = NotificationLogic.replacementSnapshot(notification, keptId, keptTime)
    watchForUpdates(notification, updated)
    var roles = NotificationLogic.popupRoles()
    for (var r = 0; r < roles.length; r++)
      popupModel.setProperty(index, roles[r], updated[roles[r]])
    if (index !== 0) popupModel.move(index, 0, 1)
    store.persistPopupFile(updated)
  }

  function handleNotification(notification) {
    notification.tracked = true
    var snapshot = snapshotOf(notification)
    var stackIndex = findStackIndex(snapshot.stackTag)
    if (stackIndex >= 0) {
      adoptStack(notification, stackIndex)
      return
    }
    var pending = snapshot.stackTag ? pendingStacks[snapshot.stackTag] : null
    if (pending) {
      var kept = NotificationLogic.replacementSnapshot(
        notification, pending.snapshot.originalId, pending.snapshot.timestamp)
      var previousPending = pending.notification
      liveRefs[kept.originalId] = notification
      if (previousPending && previousPending !== notification)
        dismissPrevious(previousPending, kept.originalId, kept.timestamp)
      bindClosed(notification, kept.originalId, kept.timestamp)
      rememberPending(snapshot.stackTag, notification, kept)
      store.persistPopupFile(kept)
      watchForUpdates(notification, kept)
      return
    }
    liveRefs[snapshot.originalId] = notification
    bindClosed(notification, snapshot.originalId, snapshot.timestamp)

    if (service.doNotDisturb && !shouldBypassDnd(notification)) {
      if (!isEphemeral(notification)) {
        writeSilenced(notification, snapshot)
        return
      }
      delete liveRefs[snapshot.originalId]
      notification.tracked = false
      return
    }

    var stackTag = snapshot.stackTag
    var generation = closeKey(snapshot.originalId, snapshot.timestamp)
    if (stackTag) rememberPending(stackTag, notification, snapshot)
    store.persistPopupFile(snapshot)
    watchForUpdates(notification, snapshot)
    Qt.callLater(function() {
      var current = snapshot
      var currentNotification = notification
      if (stackTag) {
        var held = pendingStacks[stackTag]
        if (!held || held.generation !== generation) return
        current = held.snapshot
        currentNotification = held.notification
        clearPending(stackTag, generation)
      }
      removePopupsByOriginalId(current.originalId, NotificationLogic.popupFileName(current))
      removeDuplicatePopups(service.currentContent(currentNotification, current))
      popupModel.insert(0, current)
      service.refreshPopup(currentNotification, current.originalId, current.timestamp)
    })
  }

  function writeSilenced(notification, written) {
    store.writeHistoryFile(written, function() {
      var updated = null
      try {
        updated = NotificationLogic.replacementSnapshot(notification, written.originalId, written.timestamp)
      } catch (e) {}
      if (updated && NotificationLogic.popupRowChanged(written, updated)) {
        service.writeSilenced(notification, updated)
        return
      }
      service.releaseSilenced(notification, written.originalId)
    })
  }

  function releaseSilenced(notification, originalId) {
    if (liveRefs[originalId] === notification) delete liveRefs[originalId]
    try {
      notification.tracked = false
    } catch (e) {}
  }

  readonly property var updateSignals: [
    "summaryChanged", "bodyChanged", "appNameChanged", "appIconChanged",
    "imageChanged", "urgencyChanged", "expireTimeoutChanged", "hintsChanged",
    "actionsChanged"
  ]

  function watchForUpdates(notification, snapshot) {
    function refresh() {
      service.refreshPopup(notification, snapshot.originalId, snapshot.timestamp)
    }

    for (var i = 0; i < updateSignals.length; i++) {
      var signal = notification[updateSignals[i]]
      if (signal && typeof signal.connect === "function") signal.connect(refresh)
    }
  }

  function refreshPopup(notification, originalId, timestamp) {
    if (service.liveRefs[originalId] !== notification) return

    var updated
    try {
      updated = NotificationLogic.replacementSnapshot(notification, originalId, timestamp)
    } catch (e) {
      return
    }

    var roles = NotificationLogic.popupRoles()
    for (var i = 0; i < popupModel.count; i++) {
      var row = popupModel.get(i)
      if (!row || row.originalId !== originalId || row.timestamp !== timestamp) continue
      if (!NotificationLogic.popupRowChanged(row, updated)) return
      for (var r = 0; r < roles.length; r++) popupModel.setProperty(i, roles[r], updated[roles[r]])
      store.persistPopupFile(updated)
      return
    }
  }

  function removePopupsByOriginalId(originalId, keepFileName) {
    for (var i = popupModel.count - 1; i >= 0; i--) {
      var row = popupModel.get(i)
      if (!row || row.originalId !== originalId) continue
      if (store.isRestoredRow(row)) continue
      if (NotificationLogic.popupFileName(row) !== keepFileName) store.deletePopupFileFor(row)
      popupModel.remove(i)
    }
  }

  function currentContent(notification, snapshot) {
    try {
      return NotificationLogic.replacementSnapshot(notification, snapshot.originalId, snapshot.timestamp)
    } catch (e) {
      return snapshot
    }
  }

  function removeDuplicatePopups(snapshot) {
    for (var i = popupModel.count - 1; i >= 0; i--) {
      var row = popupModel.get(i)
      if (!NotificationLogic.isDuplicatePopup(row, snapshot) || store.isRestoredRow(row)) continue
      var ref = liveRefs[row.originalId]
      if (!ref) continue
      store.deletePopupFileFor(row)
      popupModel.remove(i)
      try {
        if (ref.tracked) ref.dismiss()
      } catch (e) {}
    }
  }

  function removeClosedPopup(originalId, timestamp) {
    for (var i = popupModel.count - 1; i >= 0; i--) {
      var row = popupModel.get(i)
      if (!row || row.originalId !== originalId || row.timestamp !== timestamp || store.isRestoredRow(row)) continue
      store.archivePopupFileFor(row)
      popupModel.remove(i)
    }
  }

  function dismissPopup(index) { removePopup(index, "dismiss") }
  function expirePopup(index) { removePopup(index, "expire") }

  function removePopup(index, reason) {
    if (index < 0 || index >= popupModel.count) return
    var entry = popupModel.get(index)
    var originalId = entry ? entry.originalId : -1
    var restored = store.isRestoredRow(entry)
    var ref = !restored && originalId >= 0 ? liveRefs[originalId] : null
    if (entry) {
      store.archivePopupFileFor(entry)
      if (restored) store.clearRestored(entry)
    }
    popupModel.remove(index)
    if (ref) {
      try {
        if (ref.tracked) {
          if (reason === "expire" && typeof ref.expire === "function") ref.expire()
          else ref.dismiss()
        }
      } catch (e) {}
    }
  }

  function clearPopups() {
    while (popupModel.count > 0) dismissPopup(0)
  }

  // Ephemeral toast when the monitors panel enables a notification placement.
  function showPlacementPreview(headline, detail) {
    var snapshot = NotificationLogic.snapshotOf({
      id: Date.now(),
      appName: "evoshell-action",
      summary: String(headline || "Notifications here"),
      body: String(detail || ""),
      urgency: NotificationUrgency.Low,
      expireTimeout: lowPopupDuration,
      hints: { transient: true, "evoshell-glyph": "󰂚" }
    }, Date.now())
    Qt.callLater(function() {
      popupModel.insert(0, snapshot)
    })
  }

  function invokePopupDefault(index) {
    if (index < 0 || index >= popupModel.count) return
    var entry = popupModel.get(index)

    var argv = NotificationLogic.parseExecArgv(entry ? entry.execArgv : "")
    if (argv) {
      Util.execArgv(argv)
      dismissPopup(index)
      return
    }
    var ref = entry && !store.isRestoredRow(entry) ? liveRefs[entry.originalId] : null
    var invoked = false
    try {
      if (ref && ref.actions) {
        for (var i = 0; i < ref.actions.length; i++) {
          var action = ref.actions[i]
          if (action && action.identifier === "default") {
            action.invoke()
            invoked = true
            break
          }
        }
      }
    } catch (e) {
      console.warn("invoke default failed:", e)
    }
    if (!invoked) focusApp(entry)
    dismissPopup(index)
  }

  function invokePopupAction(index, identifier) {
    if (index < 0 || index >= popupModel.count) return
    var entry = popupModel.get(index)
    var id = String(identifier || "")
    if (!id || store.isRestoredRow(entry)) return
    var ref = entry ? liveRefs[entry.originalId] : null
    try {
      if (ref && ref.actions) {
        for (var i = 0; i < ref.actions.length; i++) {
          var action = ref.actions[i]
          if (action && action.identifier === id) {
            action.invoke()
            break
          }
        }
      }
    } catch (e) {
      console.warn("invoke action failed:", e)
    }
    dismissPopup(index)
  }

  function focusApp(entry) {
    if (!entry || !entry.app) return
    focusAppProc.restart([service.focusAppHelper, String(entry.app)])
  }

  CommandRunner {
    id: focusAppProc
    timeoutSec: 5
  }

  // ---------------------------------------------------- history & restore hooks

  function clearHistory() { store.clearHistory() }
  function requestPanelHistory() { store.requestPanelHistory() }
  function hideHistoryEntry(key) { store.hideHistoryEntry(key) }
  function unhideHistoryEntry(key) { store.unhideHistoryEntry(key) }
  function markEntryRead(key) { store.markEntryRead(key) }
  function markAllRead() { store.markAllRead() }
  function removeHistoryEntry(key) { store.removeHistoryEntry(key) }

  function openHistoryEntry(item) {
    if (!item) return
    var argv = NotificationLogic.parseExecArgv(item.execArgv || "")
    if (argv) {
      Util.execArgv(argv)
      return
    }
    focusApp(item)
  }

  function showRecentHistory() {
    return store.requestReplayHistory(liveRowsForReplay())
  }

  function liveRowsForReplay() {
    var rows = []
    for (var i = 0; i < popupModel.count; i++) {
      var row = popupModel.get(i)
      if (!row || row.originalId < 0) continue
      rows.push(NotificationLogic.persistablePopup({
        id: row.id,
        originalId: row.originalId,
        app: row.app,
        appIcon: row.appIcon,
        summary: row.summary,
        body: row.body,
        image: row.image,
        glyph: row.glyph || "",
        execArgv: row.execArgv || "",
        stackTag: row.stackTag || "",
        value: typeof row.value === "number" ? row.value : -1,
        actions: row.actions || "",
        urgency: row.urgency,
        timestamp: row.timestamp
      }, imagesDir).entry)
    }
    return rows
  }

  function applyReplayedHistory(rows) {
    if (!rows || rows.length === 0) {
      popupModel.insert(0, {
        id: -1,
        originalId: -1,
        app: "evoshell-action",
        appIcon: "",
        summary: "No recent notifications",
        body: "",
        image: "",
        glyph: "󰂚",
        execArgv: "",
        stackTag: "",
        value: -1,
        actions: "",
        urgency: NotificationUrgency.Low,
        expireTimeout: 0,
        timestamp: Date.now()
      })
      return
    }

    clearPopups()
    for (var i = 0; i < rows.length; i++) {
      store.markRestored(rows[i])
      popupModel.append(rows[i])
    }
  }

  function applyRestoredPopups(entries) {
    var now = Date.now()
    var live = []
    for (var i = 0; i < entries.length; i++) {
      var entry = entries[i]
      var duration = durationFor(entry.urgency, entry.expireTimeout)
      if (NotificationLogic.popupExpired(entry, duration, now)) {
        store.archivePopupFileFor(entry)
        continue
      }
      if (duration > 0) {
        entry.deadline = now + duration
        store.persistPopupFile(entry)
        delete entry.deadline
      }
      live.push(entry)
    }
    if (live.length === 0) return

    Qt.callLater(function() {
      for (var j = 0; j < live.length; j++) {
        var restored = live[j]
        var duplicate = false
        for (var k = 0; k < popupModel.count; k++) {
          var row = popupModel.get(k)
          if (row && row.originalId === restored.originalId && row.timestamp === restored.timestamp) {
            duplicate = true
            break
          }
        }
        if (duplicate) continue
        store.markRestored(restored)
        popupModel.append(restored)
      }
    })
  }

  Component.onCompleted: store.startStartupReads()

  // ---------------------------------------------------- IPC

  IpcHandler {
    target: "notifications"

    function dndState(): string { return service.doNotDisturb ? "on" : "off" }
    function toggleDnd(): string { service.setDoNotDisturb(!service.doNotDisturb); return dndState() }
    function setDnd(value: string): string {
      var v = String(value || "").toLowerCase()
      service.setDoNotDisturb(v === "true" || v === "1" || v === "on" || v === "yes")
      return dndState()
    }
    function isDnd(): string { return dndState() }
    function showHistory(): string { return service.showRecentHistory() }
    function clear(): string { service.clearHistory(); return "ok" }
    function dismissAll(): string { service.clearPopups(); return "ok" }
    function dismissOne(): string {
      if (popupModel.count === 0) return "none"
      service.dismissPopup(0)
      return "ok"
    }
    function invokeLast(): string {
      if (popupModel.count === 0) return "none"
      service.invokePopupDefault(0)
      return "ok"
    }
    function dismiss(summary: string): string {
      var needle = String(summary || "")
      if (!needle) return "none"
      var hit = false
      for (var i = popupModel.count - 1; i >= 0; i--) {
        var row = popupModel.get(i)
        if (row && String(row.summary || "").indexOf(needle) !== -1) {
          service.dismissPopup(i)
          hit = true
        }
      }
      return hit ? "ok" : "none"
    }
    function ping(): string { return "ok" }
  }

  // ---------------------------------------------------- server & overlay

  NotificationServer {
    id: server
    keepOnReload: false
    imageSupported: true
    actionsSupported: true
    bodyMarkupSupported: true
    bodyHyperlinksSupported: true
    persistenceSupported: true

    onNotification: function(notification) {
      service.handleNotification(notification)
    }
  }

  NotificationOverlay {
    notifService: service
  }
}
