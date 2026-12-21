import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.commons
import qs.ui
import "Model.js" as Model

// Local git repo scanner, dirty/unpushed card list, agent commit/push runners,
// and initial folder setup wizard for evo.github.
Item {
  id: root

  required property var panelRoot
  property color foreground: Theme.foreground
  property color urgent: Theme.urgent
  property color accent: Theme.accent
  property color dim: Qt.darker(Theme.foreground, 1.4)
  property string fontFamily: Theme.font.family
  property bool hasGithubData: false

  readonly property string repoScript: Util.localPath(Qt.resolvedUrl("bin/repo-dirty-status"))
  readonly property string repoSettingsScript: Util.localPath(Qt.resolvedUrl("bin/repo-settings"))
  readonly property string repoCommitScript: Util.localPath(Qt.resolvedUrl("bin/repo-agent-commit"))
  readonly property string repoCommitAllScript: Util.localPath(Qt.resolvedUrl("bin/repo-agent-commit-all"))
  readonly property string repoPushScript: Util.localPath(Qt.resolvedUrl("bin/repo-git-push"))

  property bool repoLoading: true
  property bool repoLoaded: false
  property var repoData: ({ ok: true, repos: [], error: "" })
  property bool repoUnconfigured: false
  property var configuredRepoRoots: []
  property var savedRepoRoots: null
  property var repoSetupCandidates: []
  property string repoSetupError: ""
  property bool repoSetupSaving: false
  property var committingRepos: ({})
  property bool repoRefreshQueued: false

  readonly property var repoList: (repoData && repoData.ok === true && repoData.repos instanceof Array)
    ? repoData.repos : []
  readonly property bool repoError: !repoLoading && !(repoData && repoData.ok === true)
  readonly property string repoStatusText: repoData && repoData.error ? String(repoData.error) : ""
  readonly property bool showSection: hasGithubData && (
    repoLoading || repoUnconfigured || repoList.length > 0
      || configuredRepoRoots.length > 0 || repoSetupCandidates.length > 0)
  readonly property string repoCleanMessage: Model.repoCleanMessage(configuredRepoRoots)
  readonly property var repoTotals: Model.repoTotals(repoList)
  readonly property int dirtyRepoCount: repoTotals.dirtyRepos
  readonly property int unpushedRepoCount: repoTotals.unpushedRepos
  readonly property bool committingAll: repoCommitAllProc.running
  readonly property bool pushingAll: repoPushAllProc.running

  visible: showSection
  implicitHeight: reposBox.implicitHeight

  function setting(key, fallback) {
    return panelRoot && typeof panelRoot.setting === "function"
      ? panelRoot.setting(key, fallback) : fallback
  }

  function refresh(forceRefresh) {
    if (!repoScript) return
    if (repoProc.running) {
      if (forceRefresh === true || repoLoaded)
        repoRefreshQueued = true
      return
    }
    repoRefreshQueued = false
    if (!repoLoaded) repoLoading = true
    var cmd = ["bash", repoScript]
    if (forceRefresh === true) cmd.push("--refresh")
    // savedRepoRoots covers the gap until shell.json reaches `settings`.
    var roots = setting("repoRoots", savedRepoRoots)
    if (roots !== undefined && roots !== null) cmd.push("--roots", JSON.stringify(roots))
    repoProc.run(cmd)
  }

  function drainRepoRefresh() {
    if (!repoRefreshQueued) return
    refresh(true)
  }

  function refreshIfLoaded() {
    if (repoLoaded) refresh(true)
  }

  function applyRepoPayload(raw) {
    repoLoading = false
    repoLoaded = true
    var parsed = Model.parseRepoPayload(raw)
    repoUnconfigured = parsed.unconfigured === true
    if (!repoUnconfigured && parsed.repoRoots instanceof Array)
      configuredRepoRoots = parsed.repoRoots
    repoData = {
      ok: parsed.ok === true,
      repos: parsed.ok && parsed.repos instanceof Array ? parsed.repos : [],
      error: parsed.ok ? "" : (parsed.error || "Scan failed")
    }
    if (repoUnconfigured)
      loadRepoSetup()
  }

  function loadRepoSetup() {
    if (!repoSettingsScript || repoSetupProc.running) return
    repoSetupError = ""
    repoSetupProc.run(["bash", repoSettingsScript, "detect"])
  }

  function setSetupSelected(index, selected) {
    if (index < 0 || index >= repoSetupCandidates.length) return
    var next = repoSetupCandidates.slice()
    var item = next[index]
    next[index] = {
      path: item.path,
      label: item.label,
      exists: item.exists,
      selected: selected === true
    }
    repoSetupCandidates = next
  }

  function saveRepoRoots() {
    if (repoSetupSaving) return
    var shell = panelRoot && panelRoot.bar ? panelRoot.bar.shell : null
    if (!shell || typeof shell.updateEntryInline !== "function") {
      repoSetupError = "Shell config is not writable from this bar"
      return
    }
    var roots = []
    for (var i = 0; i < repoSetupCandidates.length; i++) {
      var item = repoSetupCandidates[i]
      if (item && item.selected === true)
        roots.push({ path: String(item.path || ""), label: String(item.label || "") })
    }
    repoSetupSaving = true
    repoSetupError = ""
    var next = {}
    var current = (panelRoot && panelRoot.settings) ? panelRoot.settings : {}
    for (var key in current) next[key] = current[key]
    next.repoRoots = roots
    savedRepoRoots = roots
    shell.updateEntryInline(panelRoot.moduleName, next)
    repoSetupSaving = false
    repoUnconfigured = false
    configuredRepoRoots = roots
    repoSetupCandidates = []
    refresh(true)
  }

  function agentEnv() {
    return "EVO_GITHUB_AGENT=" + String(setting("agent", "grok"))
  }

  function repoIsCommitting(path) {
    var dir = path ? String(path) : ""
    return dir !== "" && committingRepos && committingRepos[dir] === true
  }

  function setRepoCommitting(path, active) {
    var dir = path ? String(path) : ""
    if (!dir) return
    var next = {}
    var key
    for (key in committingRepos) {
      if (committingRepos[key] === true)
        next[key] = true
    }
    if (active === true)
      next[dir] = true
    else
      delete next[dir]
    committingRepos = next
  }

  function commitRepo(path) {
    var dir = path ? String(path) : ""
    if (!dir || !repoCommitScript || committingAll || repoIsCommitting(dir)) return
    setRepoCommitting(dir, true)
    var runner = repoCommitRunner.createObject(root, { repoPath: dir })
    if (!runner) {
      setRepoCommitting(dir, false)
      return
    }
    if (!runner.run(["env", agentEnv(), "bash", repoCommitScript, dir])) {
      setRepoCommitting(dir, false)
      runner.destroy()
    }
  }

  function commitAll() {
    if (!repoCommitAllScript || repoCommitAllProc.running) return
    var command = ["env", agentEnv(), "bash", repoCommitAllScript]
    var count = 0
    for (var i = 0; i < repoList.length; i++) {
      var repo = repoList[i]
      if (!repo || repo.unstaged !== true) continue
      var dir = String(repo.path || "")
      if (!dir || repoIsCommitting(dir)) continue
      command.push(dir)
      count++
    }
    if (count <= 0) return
    repoCommitAllProc.timeoutSec = count * 900
    repoCommitAllProc.run(command)
  }

  function pushAll() {
    if (!repoPushScript || repoPushAllProc.running) return
    var command = ["bash", repoPushScript]
    var count = 0
    for (var i = 0; i < repoList.length; i++) {
      var repo = repoList[i]
      if (!repo || (parseInt(repo.unpushed, 10) || 0) <= 0) continue
      var dir = String(repo.path || "")
      if (dir) {
        command.push(dir)
        count++
      }
    }
    if (count <= 0) return
    repoPushAllProc.timeoutSec = count * 120
    repoPushAllProc.run(command)
  }

  JsonPollRunner {
    id: repoProc
    autoStart: false
    active: false
    onExited: function(exitCode, stdoutText, stderrText) {
      var err = String(stderrText || "").trim()
      var raw = String(stdoutText || "").trim()
      if (exitCode !== 0 || !raw) {
        root.repoLoading = false
        root.applyRepoPayload(JSON.stringify({
          ok: false,
          error: err || "Scan failed",
          repos: [],
          unconfigured: false
        }))
        root.drainRepoRefresh()
        return
      }
      root.applyRepoPayload(raw)
      root.drainRepoRefresh()
    }
  }

  CommandRunner {
    id: repoSetupProc
    maxStdoutBytes: 262144
    maxStderrBytes: 4096
    timeoutSec: 20
    onFinished: function(exitCode, stdoutText, stderrText) {
      var parsed = Model.parseRepoDetectPayload(stdoutText)
      if (parsed.ok !== true) {
        root.repoSetupError = parsed.error || "Detect failed"
        root.repoSetupCandidates = []
        return
      }
      root.repoSetupCandidates = parsed.candidates
      if (String(stderrText || "").trim() !== "")
        root.repoSetupError = String(stderrText || "").trim()
    }
  }

  Component {
    id: repoCommitRunner
    CommandRunner {
      id: runner
      property string repoPath: ""
      timeoutSec: 900
      onFinished: {
        var path = runner.repoPath
        root.setRepoCommitting(path, false)
        root.refresh(true)
        Qt.callLater(function() { runner.destroy() })
      }
    }
  }

  CommandRunner {
    id: repoCommitAllProc
    timeoutSec: 900
    onFinished: root.refresh(true)
  }

  CommandRunner {
    id: repoPushAllProc
    timeoutSec: 120
    onFinished: root.refresh(true)
  }

  FieldsetBox {
    id: reposBox
    anchors.left: parent.left
    anchors.right: parent.right
    legend: "local repos"
    legendColor: root.dim
    fontFamily: root.fontFamily
    paddingX: Theme.space(12)
    paddingTop: Theme.space(8)
    paddingBottom: Theme.space(4)
    contentHeight: reposColumn.implicitHeight

    Column {
      id: reposColumn
      width: parent.width
      spacing: Theme.space(8)

      Text {
        textFormat: Text.PlainText
        width: parent.width
        visible: root.repoLoading
        text: "Scanning repos…"
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Theme.font.bodySmall
        horizontalAlignment: Text.AlignHCenter
      }

      Text {
        textFormat: Text.PlainText
        width: parent.width
        visible: root.repoError
        text: root.repoStatusText
        color: root.urgent
        font.family: root.fontFamily
        font.pixelSize: Theme.font.bodySmall
        wrapMode: Text.WordWrap
        horizontalAlignment: Text.AlignHCenter
      }

      Column {
        width: parent.width
        visible: root.repoUnconfigured && !root.repoLoading && !root.repoError
        spacing: Theme.space(8)

        Text {
          textFormat: Text.PlainText
          width: parent.width
          text: "Choose folders to scan for dirty repos"
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Theme.font.bodySmall
          wrapMode: Text.WordWrap
        }

        Repeater {
          model: root.repoSetupCandidates

          CheckBox {
            required property var modelData
            required property int index
            width: parent.width
            text: "~/" + (modelData.label || "")
            checked: modelData.selected === true
            enabled: !root.repoSetupSaving
            font.family: root.fontFamily
            font.pixelSize: Theme.font.bodySmall
            onCheckedChanged: if (checked !== (modelData.selected === true))
              root.setSetupSelected(index, checked)
          }
        }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          visible: root.repoSetupCandidates.length === 0 && root.repoSetupError === ""
          text: "No ~/projects, ~/Projects, ~/work, or ~/Work folders found. Add repoRoots to the evo.github bar entry in shell.json."
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Theme.font.caption
          wrapMode: Text.WordWrap
        }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          visible: root.repoSetupError !== ""
          text: root.repoSetupError
          color: root.urgent
          font.family: root.fontFamily
          font.pixelSize: Theme.font.caption
          wrapMode: Text.WordWrap
        }

        MouseArea {
          width: saveRepoRootsLabel.implicitWidth + Theme.space(12)
          height: saveRepoRootsLabel.implicitHeight + Theme.space(8)
          enabled: !root.repoSetupSaving
          hoverEnabled: true
          cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
          onClicked: root.saveRepoRoots()

          Text {
            textFormat: Text.PlainText
            id: saveRepoRootsLabel
            anchors.centerIn: parent
            text: root.repoSetupSaving ? "Saving…" : "Save folders"
            color: parent.enabled && parent.containsMouse ? root.accent : root.foreground
            font.family: root.fontFamily
            font.pixelSize: Theme.font.bodySmall
            font.bold: true
          }
        }
      }

      Text {
        textFormat: Text.PlainText
        width: parent.width
        visible: !root.repoLoading && !root.repoError && !root.repoUnconfigured && root.repoList.length === 0
        text: root.repoCleanMessage
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Theme.font.bodySmall
        horizontalAlignment: Text.AlignHCenter
      }

      Column {
        id: repoColumn
        width: parent.width
        visible: !root.repoLoading && !root.repoError && !root.repoUnconfigured && root.repoList.length > 0
        spacing: Theme.space(4)

        Repeater {
          model: root.repoList

          Item {
            required property var modelData
            width: repoColumn.width
            implicitHeight: repoCard.implicitHeight

            Rectangle {
              id: repoCard
              width: parent.width
              implicitHeight: repoHeaderLayout.implicitHeight + Theme.space(8)
              radius: Theme.cornerRadius
              color: "transparent"

              RowLayout {
                id: repoHeaderLayout
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: Theme.space(4)
                anchors.rightMargin: Theme.space(4)
                anchors.topMargin: Theme.space(4)
                spacing: Theme.space(8)

                ColumnLayout {
                  Layout.fillWidth: true
                  Layout.alignment: Qt.AlignVCenter
                  spacing: Theme.spacing.labelGap

                  Text {
                    textFormat: Text.PlainText
                    Layout.fillWidth: true
                    text: modelData.name || ""
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Theme.font.bodySmall
                    font.bold: true
                    elide: Text.ElideRight
                  }

                  Text {
                    textFormat: Text.PlainText
                    Layout.fillWidth: true
                    text: "~/" + (modelData.parent || "projects") + "/" + (modelData.name || "")
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Theme.font.caption
                    elide: Text.ElideRight
                  }
                }

                RowLayout {
                  Layout.alignment: Qt.AlignVCenter
                  spacing: Theme.spacing.xs

                  StatusPill {
                    visible: modelData.unstaged === true
                    text: Model.unstagedPillLabel(modelData.dirtyCount)
                    textColor: root.urgent
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                  }

                  StatusPill {
                    visible: (parseInt(modelData.unpushed, 10) || 0) > 0
                    text: Model.unpushedPillLabel(modelData.unpushed)
                    textColor: root.accent
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                  }

                  RepoIconButton {
                    Layout.alignment: Qt.AlignVCenter
                    icon: "󰜘"
                    spinning: (root.committingRepos && root.committingRepos[modelData.path] === true)
                      || (root.committingAll && modelData.unstaged === true)
                    tooltip: spinning ? "Committing…" : "Commit with agent"
                    visible: modelData.unstaged === true
                    iconColor: root.urgent
                    enabled: !spinning
                    onClicked: root.commitRepo(modelData.path)
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  component RepoIconButton: MouseArea {
    id: repoIconButton
    property string icon: ""
    property string tooltip: ""
    property color iconColor: root.dim
    property color hoverColor: root.accent
    property string fontFamily: root.fontFamily
    property bool spinning: false

    width: iconText.implicitWidth + Theme.space(10)
    height: iconText.implicitHeight + Theme.space(6)
    hoverEnabled: true
    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor

    Text {
      textFormat: Text.PlainText
      id: iconText
      anchors.centerIn: parent
      text: repoIconButton.icon
      color: repoIconButton.containsMouse ? repoIconButton.hoverColor : repoIconButton.iconColor
      font.family: repoIconButton.fontFamily
      font.pixelSize: Theme.font.body
      rotation: 0
      transformOrigin: Item.Center

      RotationAnimation on rotation {
        from: 0
        to: 360
        duration: 900
        loops: Animation.Infinite
        running: repoIconButton.spinning && !Theme.reduceMotion
      }
    }

    PanelToolTip {
      visible: repoIconButton.containsMouse
      text: repoIconButton.tooltip
      fontFamily: repoIconButton.fontFamily
    }
  }
}
