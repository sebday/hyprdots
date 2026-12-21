import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Polkit
import Quickshell.Wayland
import qs.commons
import qs.ui
import "PolkitModel.js" as PolkitModel

Item {
  id: root

  property var shell: null
  property var hostScreen: null

  readonly property color accent: Theme.accent
  readonly property color background: Theme.background
  readonly property color foreground: Theme.foreground
  readonly property color border: Theme.popups.border
  readonly property color borderError: Theme.lock.borderError
  readonly property color scrim: Theme.withOpacity(Theme.background, 0.55)
  readonly property int cornerRadius: Theme.cornerRadius
  readonly property int contentMargin: Theme.space(16)
  readonly property int fieldHeight: Theme.space(48)
  readonly property int cardWidth: Theme.space(320)
  readonly property int cardHeight: fieldHeight + contentMargin * 2

  property bool dismissed: false
  property bool submitted: false
  property bool cancelRevealed: false
  property string currentMessage: ""
  property var expected: null
  property string currentLabel: ""
  property var currentAgent: null
  property bool requesterPending: false
  property int requestSerial: 0
  property string enteredPassword: ""
  property string currentPrompt: ""
  property string currentSupplementary: ""
  property bool responseRequired: false
  property bool responseVisible: false
  property bool failed: false
  property bool errorFlash: false
  property int shakeOffset: 0
  property real pointerX: -1
  property real pointerY: -1

  readonly property bool dialogVisible: polkitAgent.isActive && !dismissed
  readonly property url agentMarkSource: {
    if (!currentAgent) return ""
    var suffix = currentAgent.light && PolkitModel.luminance(background) >= 0.5 ? "-light.svg" : ".svg"
    return Qt.resolvedUrl("assets/" + currentAgent.mark + suffix)
  }
  readonly property var borderSpec: Border.flat(errorFlash ? borderError : border, Math.max(1, Theme.space(2)))

  function authorizationLabel(message) {
    var label = PolkitModel.singleLine(currentLabel)
    if (label !== "") return label
    return PolkitModel.authorizationLabel(message, currentAgent ? currentAgent.name : "")
  }

  readonly property string labelProgram: PolkitModel.singleLine(PolkitModel.promptProgram(currentMessage))

  signal focusField()

  IpcHandler {
    target: "evo.sys.polkit"
    function expect(program: string, label: string): string {
      root.expected = { program: program, label: label, until: Date.now() + 60000 }
      return "ok"
    }
    function ping(): string { return "ok" }
  }

  function hideCancel() {
    cancelRevealed = false
    pointerX = -1
    pointerY = -1
  }

  function notePointer(x, y) {
    if (cancelRevealed) return
    if (pointerX < 0) {
      pointerX = x
      pointerY = y
      return
    }
    var dx = x - pointerX
    var dy = y - pointerY
    if ((dx * dx + dy * dy) >= 64)
      cancelRevealed = true
  }

  function clearRequester() {
    currentAgent = null
    requesterPending = false
    requesterTimeout.stop()
    requestSerial++
  }

  function resetSnapshot() {
    currentMessage = ""
    currentLabel = ""
    clearRequester()
    currentPrompt = ""
    currentSupplementary = ""
    responseRequired = false
    responseVisible = false
    failed = false
    errorFlash = false
    submitted = false
    enteredPassword = ""
    hideCancel()
  }

  function syncFromFlow() {
    var flow = polkitAgent.flow
    if (!flow) return

    currentMessage = String(flow.message || "")
    currentPrompt = String(flow.inputPrompt || "")
    currentSupplementary = String(flow.supplementaryMessage || "")
    responseRequired = !!flow.isResponseRequired
    responseVisible = !!flow.responseVisible
    failed = !!flow.failed

    if (responseRequired) submitted = false
  }

  function beginFlow() {
    dismissed = false
    submitted = false
    hideCancel()
    enteredPassword = ""
    hostScreen = Util.focusedScreen()
    syncFromFlow()
    // Take the expected label here, not in syncFromFlow. Quickshell sets
    // isActive before it emits authenticationRequestStarted.
    currentLabel = PolkitModel.expectedLabel(currentMessage, expected, Date.now())
    if (currentLabel !== "") expected = null
    findRequester()
    Qt.callLater(refocus)
  }

  function findRequester() {
    clearRequester()
    requesterPending = PolkitModel.promptProgram(currentMessage) !== ""
    if (!requesterPending) return
    requesterTimeout.restart()
    lookUpRequester()
  }

  function lookUpRequester() {
    if (requesterProc.running) return
    requesterProc.forSerial = requestSerial
    requesterProc.command = [
      "python3",
      Util.localPath(Qt.resolvedUrl("requester.py")),
      PolkitModel.promptProgram(currentMessage)
    ]
    requesterProc.running = true
  }

  function dismissPolkit() {
    dismissed = true
    resetSnapshot()
  }

  function refocus() {
    if (!dialogVisible) return
    focusField()
  }

  function submitResponse() {
    var flow = polkitAgent.flow
    if (!flow || !flow.isResponseRequired) return
    submitted = true
    errorFlash = false
    flow.submit(enteredPassword)
    enteredPassword = ""
  }

  function cancelRequest() {
    var flow = polkitAgent.flow
    if (polkitAgent.isActive) dismissed = true
    resetSnapshot()
    if (flow) flow.cancelAuthenticationRequest()
  }

  function triggerFailureFeedback() {
    submitted = false
    errorFlash = true
    enteredPassword = ""
    errorTimer.restart()
    shakeAnimation.restart()
    Qt.callLater(refocus)
  }

  onDialogVisibleChanged: {
    if (dialogVisible) {
      if (!hostScreen) hostScreen = Util.focusedScreen()
      Qt.callLater(refocus)
    }
  }

  Timer {
    id: errorTimer
    interval: 1200
    repeat: false
    onTriggered: root.errorFlash = false
  }

  SequentialAnimation {
    id: shakeAnimation
    NumberAnimation { target: root; property: "shakeOffset"; to: -8; duration: Theme.duration(35); easing.type: Easing.OutQuad }
    NumberAnimation { target: root; property: "shakeOffset"; to: 8; duration: Theme.duration(50); easing.type: Easing.InOutQuad }
    NumberAnimation { target: root; property: "shakeOffset"; to: 0; duration: Theme.duration(55); easing.type: Easing.OutQuad }
  }

  Process {
    id: requesterProc
    property int forSerial: 0
    stdout: StdioCollector { id: requesterOut; waitForEnd: true }
    onExited: {
      if (forSerial === root.requestSerial) {
        requesterTimeout.stop()
        if (root.dialogVisible) root.currentAgent = PolkitModel.parseRequester(requesterOut.text)
        root.requesterPending = false
      } else if (root.requesterPending) {
        Qt.callLater(root.lookUpRequester)
      }
    }
  }

  Timer {
    id: requesterTimeout
    interval: 1000
    repeat: false
    onTriggered: {
      root.requestSerial++
      root.requesterPending = false
    }
  }

  PolkitAgent {
    id: polkitAgent
    path: "/org/evoshell/PolkitAgent"

    onAuthenticationRequestStarted: root.beginFlow()
    onIsActiveChanged: {
      if (isActive) root.syncFromFlow()
      else {
        root.dismissed = false
        root.resetSnapshot()
      }
    }
    onIsRegisteredChanged: {
      if (isRegistered) console.log("evoshell polkit agent registered")
      else console.warn("evoshell polkit agent is not registered; another agent may be running")
    }
  }

  Connections {
    target: polkitAgent.flow

    function onIsResponseRequiredChanged() {
      root.syncFromFlow()
      if (!polkitAgent.flow || !polkitAgent.flow.isResponseRequired) root.enteredPassword = ""
      Qt.callLater(root.refocus)
    }

    function onInputPromptChanged() { root.syncFromFlow() }
    function onResponseVisibleChanged() { root.syncFromFlow() }
    function onSupplementaryMessageChanged() { root.syncFromFlow() }
    function onFailedChanged() { root.syncFromFlow() }

    function onAuthenticationFailed() {
      root.syncFromFlow()
      root.triggerFailureFeedback()
    }

    function onAuthenticationSucceeded() {
      root.dismissPolkit()
    }

    function onAuthenticationRequestCancelled() {
      root.dismissPolkit()
    }
  }

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: panel
      required property var modelData
      readonly property bool showHere: Util.screenMatches(modelData, root.hostScreen || Util.focusedScreen())

      screen: modelData
      visible: root.dialogVisible && showHere
      anchors { top: true; bottom: true; left: true; right: true }
      color: "transparent"
      WlrLayershell.namespace: "evo-polkit"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: showHere && root.dialogVisible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Ignore

      function focusPassword() {
        if (showHere && root.dialogVisible)
          passwordInput.forceActiveFocus()
      }

      onVisibleChanged: if (visible) focusPassword()
      onBackingWindowVisibleChanged: if (backingWindowVisible) focusPassword()

      Connections {
        target: root
        function onFocusField() { panel.focusPassword() }
      }

      HoverHandler {
        onPointChanged: {
          if (hovered) root.notePointer(point.position.x, point.position.y)
        }
      }

      Rectangle {
        anchors.fill: parent
        color: root.scrim
      }

      MouseArea {
        anchors.fill: parent
        onClicked: {
          root.cancelRevealed = true
          root.refocus()
        }
      }

      BorderSurface {
        id: card
        width: root.cardWidth
        height: root.cardHeight
        radius: root.cornerRadius
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: root.shakeOffset
        color: root.background
        borderSpec: root.borderSpec
        padding: root.contentMargin

        MouseArea { anchors.fill: parent; onClicked: root.refocus() }

        Item {
          id: keyCatcher
          anchors.fill: parent
          focus: true

          Keys.priority: Keys.BeforeItem
          Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) {
              root.cancelRequest()
              event.accepted = true
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
              if (root.responseRequired) root.submitResponse()
              event.accepted = true
            }
          }
        }

        Row {
          anchors.fill: parent
          anchors.topMargin: card.contentTopInset
          anchors.rightMargin: card.contentRightInset
          anchors.bottomMargin: card.contentBottomInset
          anchors.leftMargin: card.contentLeftInset
          spacing: Theme.space(14)

          Item {
            width: Theme.space(26)
            height: root.fieldHeight

            Image {
              id: agentMark
              anchors.centerIn: parent
              width: Theme.font.iconLarge
              height: width
              source: root.agentMarkSource
              sourceSize.width: width * 2
              sourceSize.height: height * 2
              fillMode: Image.PreserveAspectFit
              visible: status === Image.Ready
            }

            Text {
              anchors.fill: parent
              visible: !agentMark.visible && !root.requesterPending
              text: "\uf023"
              color: root.errorFlash ? Theme.lock.textError : root.accent
              font.family: Theme.font.family
              font.pixelSize: Theme.font.iconLarge
              horizontalAlignment: Text.AlignHCenter
              verticalAlignment: Text.AlignVCenter
            }
          }

          Item {
            width: parent.width - Theme.space(40)
            height: root.fieldHeight

            TextInput {
              id: passwordInput
              anchors.fill: parent
              verticalAlignment: TextInput.AlignVCenter
              activeFocusOnPress: true
              selectByMouse: true
              clip: true
              selectionColor: Theme.lock.selection
              selectedTextColor: root.foreground
              font.family: Theme.font.family
              font.pixelSize: Theme.font.iconLarge
              echoMode: root.responseVisible ? TextInput.Normal : TextInput.Password
              passwordCharacter: "\u2022"
              color: root.errorFlash ? Theme.lock.textError : root.foreground
              cursorVisible: activeFocus && !root.submitted && !root.errorFlash
              readOnly: root.submitted || root.errorFlash
              enabled: root.dialogVisible
              text: root.enteredPassword
              onTextEdited: {
                root.enteredPassword = text
                root.hideCancel()
              }
              onAccepted: root.submitResponse()
              Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Escape) {
                  root.cancelRequest()
                  event.accepted = true
                }
              }

              HoverHandler {
                enabled: !passwordInput.readOnly
                cursorShape: Qt.IBeamCursor
              }
            }

            Text {
              textFormat: Text.PlainText
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              text: root.errorFlash ? "Wrong password" : (root.submitted ? "Checking..." : (root.currentPrompt || "Enter password"))
              color: root.errorFlash ? Theme.lock.textError : root.foreground
              opacity: root.errorFlash ? 1 : 0.36
              font.family: Theme.font.family
              font.pixelSize: Theme.font.iconLarge
              elide: Text.ElideRight
              visible: passwordInput.text.length === 0
            }

            Rectangle {
              width: Math.max(1, Theme.space(2))
              height: Theme.space(24)
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              color: root.errorFlash ? Theme.lock.textError : root.foreground
              visible: passwordInput.visible && passwordInput.activeFocus && passwordInput.text.length === 0 && !root.submitted && !root.errorFlash
            }
          }
        }
      }

      Rectangle {
        visible: !root.requesterPending || PolkitModel.singleLine(root.currentLabel) !== ""
        width: {
          var labelWidth = Math.max(labelMetrics.advanceWidth, labelMetrics.boundingRect.width)
          var programWidth = root.labelProgram !== "" ? Math.max(programMetrics.advanceWidth, programMetrics.boundingRect.width) : 0
          var naturalWidth = Math.ceil(Math.max(labelWidth, programWidth)) + Theme.space(24)
          return panel.width > 0 ? Math.min(naturalWidth, Math.max(0, panel.width - Theme.space(24))) : naturalWidth
        }
        height: Math.max(Theme.space(28), justificationLines.implicitHeight + Theme.space((root.labelProgram !== "" || root.currentSupplementary !== "") ? 16 : 10))
        anchors.horizontalCenter: card.horizontalCenter
        anchors.bottom: card.top
        anchors.bottomMargin: Theme.space(10)
        radius: root.cornerRadius
        color: root.background
        clip: true

        TextMetrics { id: labelMetrics; font: justificationText.font; text: justificationText.text }
        TextMetrics { id: programMetrics; font: programText.font; text: programText.text }

        Column {
          id: justificationLines
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.leftMargin: Theme.space(12)
          anchors.rightMargin: Theme.space(12)
          spacing: Theme.space(3)

          Text {
            id: justificationText
            textFormat: Text.PlainText
            width: parent.width
            maximumLineCount: 1
            text: root.authorizationLabel(root.currentMessage)
            color: root.foreground
            font.family: Theme.font.family
            font.pixelSize: root.labelProgram !== "" ? Theme.font.body : Theme.font.bodySmall
            horizontalAlignment: Text.AlignHCenter
            elide: root.labelProgram !== "" ? Text.ElideRight : Text.ElideMiddle
          }

          Text {
            id: programText
            textFormat: Text.PlainText
            width: parent.width
            maximumLineCount: 1
            visible: text !== ""
            text: root.labelProgram
            color: root.foreground
            opacity: 0.6
            font.family: Theme.font.family
            font.pixelSize: Theme.font.bodySmall
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideMiddle
          }

          Text {
            id: supplementaryText
            textFormat: Text.PlainText
            width: parent.width
            maximumLineCount: 2
            visible: text !== ""
            text: PolkitModel.singleLine(root.currentSupplementary)
            color: root.foreground
            opacity: 0.72
            font.family: Theme.font.family
            font.pixelSize: Theme.font.bodySmall
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            elide: Text.ElideRight
          }
        }
      }

      Rectangle {
        id: cancelPill
        property real shown: root.cancelRevealed ? 1 : 0
        Behavior on shown {
          id: cancelShowing
          enabled: root.dialogVisible
          NumberAnimation {
            duration: Theme.duration(cancelShowing.targetValue > 0 ? 180 : 120)
            easing.type: Easing.OutCubic
          }
        }
        visible: shown > 0
        opacity: shown
        width: Math.ceil(cancelText.implicitWidth) + Theme.space(24)
        height: Math.max(Theme.space(28), Math.ceil(cancelText.implicitHeight) + Theme.space(10))
        anchors.horizontalCenter: card.horizontalCenter
        anchors.top: card.bottom
        anchors.topMargin: Theme.space(10)
        radius: root.cornerRadius
        color: cancelMouse.containsMouse ? Theme.withOpacity(root.accent, 0.18) : root.background
        transform: Translate { y: -Theme.space(4) * (1 - cancelPill.shown) }

        Text {
          id: cancelText
          textFormat: Text.PlainText
          anchors.centerIn: parent
          text: "Cancel"
          color: root.foreground
          opacity: cancelMouse.containsMouse ? 1.0 : 0.72
          font.family: Theme.font.family
          font.pixelSize: Theme.font.bodySmall
        }

        MouseArea {
          id: cancelMouse
          anchors.fill: parent
          enabled: root.cancelRevealed
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.cancelRequest()
        }
      }
    }
  }
}
