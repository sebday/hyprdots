import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.commons

// Layer-shell popup attached to a bar widget icon, designed for
// click-driven AND keyboard-driven panels (e.g. SUPER+CTRL+W summon).
//
// Built on PanelWindow with a brief WlrKeyboardFocus.Exclusive prime followed
// by OnDemand rather than PopupWindow (xdg-popup). The prime acquires focus
// both when the surface maps and when it reopens while still mapped for its
// fade-out. xdg-popups don't get that — they only receive keys after a
// click/hover routes focus through their parent surface — so keyboard-summoned
// popups fell flat without it.
//
// Exclusive would also grant map-time focus, but it makes Hyprland route
// *every* pointer event to the exclusive surface no matter which output
// the cursor is over, which leaves clicks on any other monitor unable to
// reach the dismissal surfaces below.
//
// API is a subset of Common.PopupCard: anchorItem, owner, bar, open,
// padding, margin, contentWidth/Height, centerOnBar, default contentItem.
// Missing on purpose (for now): triggerMode ("hover"), containsMouse.
//
// Positioning: full-screen layer-shell with the card placed inside at
// `cardOrigin`. We use the bar window's height/width for the perpendicular
// axis (away-from-bar) because mapToItem on the anchor returns
// bar-content-relative coords with internal layout offsets baked in
// (e.g. ~13px from the bar's vertical centering of its widget row). The
// parallel axis (along-the-bar) uses the anchor's content x/y since the
// bar spans full screen on that axis.
//
// Outside-click dismissal: an overlay MouseArea catches clicks, with the
// QsWindow.mask subtracting the bar strip so clicks on the bar still
// reach the bar widgets (activePopout coordinator hands off to another
// popup if the user clicks a different bar icon).
PanelWindow {
  id: root

  required property Item anchorItem
  required property QtObject bar
  property var owner: null
  property int margin: Theme.popupMargin
  property int padding: Theme.spacing.popupPadding
  property int contentWidth: Theme.space(280)
  property int contentHeight: Theme.space(200)
  property var borderSpec: Border.flat(Theme.popups.border, Math.max(1, Theme.space(2)))
  property bool centerOnBar: false
  property bool open: false
  property int gap: Theme.popupMargin  // distance between bar edge and panel
  property bool popoutSwitching: false
  property bool popoutSwitchClosing: false
  property bool focusPrimed: false

  // Item that should take keyboard focus once the panel maps. Typically a
  // PanelKeyCatcher inside the panel content. Layer-shell grants focus to the
  // surface during the Exclusive prime, but Qt still needs an active-focus
  // target inside the surface for Keys.onPressed handlers to fire. Schedule
  // the focus through Qt.callLater so it runs after the surface is fully
  // mapped and child items have completed layout.
  property Item focusTarget: null

  default property alias contentItem: contentHolder.children

  readonly property var coordinatorKey: owner || root
  readonly property var anchorWindow: anchorItem ? anchorItem.QsWindow.window : null
  readonly property string barPos: bar ? bar.position : "top"
  readonly property bool detachedNow: {
    if (!owner) return false
    if (owner.detached === true) return true
    if (owner.panel && owner.panel.detached === true) return true
    return false
  }
  readonly property bool popupOpen: open && !detachedNow
  property bool contentInWindow: false
  property real detachDragX: 0
  property real detachDragY: 0
  readonly property real detachDragThreshold: Theme.space(64)

  readonly property string detachedTitle: {
    var name = ""
    if (owner && owner.moduleName) name = String(owner.moduleName)
    else if (owner && owner.panel && owner.panel.moduleName) name = String(owner.panel.moduleName)
    return prettyPanelTitle(name)
  }

  function prettyPanelTitle(moduleName) {
    var raw = String(moduleName || "").replace(/^evo\./, "").replace(/^panels\./, "")
    if (raw === "") return "Panel"
    var parts = raw.split(/[.\-_]/)
    var out = []
    for (var i = 0; i < parts.length; i++) {
      var part = parts[i]
      if (!part) continue
      if (part === "github") out.push("GitHub")
      else out.push(part.charAt(0).toUpperCase() + part.slice(1))
    }
    return out.length ? out.join(" ") : "Panel"
  }

  function movePanelContent(target) {
    if (!target) return
    var source = contentInWindow ? detachedHolder : contentHolder
    if (source === target) return
    var kids = []
    var i
    for (i = 0; i < source.children.length; i++)
      kids.push(source.children[i])
    for (i = 0; i < kids.length; i++)
      kids[i].parent = target
    contentInWindow = target === detachedHolder
  }

  function resetDetachDrag() {
    detachDragX = 0
    detachDragY = 0
  }

  function requestDetach() {
    resetDetachDrag()
    if (owner && owner.panel && typeof owner.panel.detachPanel === "function")
      owner.panel.detachPanel()
    else if (owner && typeof owner.detachPanel === "function")
      owner.detachPanel()
  }

  function itemLabel(item) {
    return item ? String(item) : ""
  }

  function hasTapOrDrag(item) {
    if (!item || !item.data) return false
    for (var i = 0; i < item.data.length; i++) {
      var label = itemLabel(item.data[i])
      if (label.indexOf("TapHandler") >= 0 || label.indexOf("DragHandler") >= 0)
        return true
    }
    return false
  }

  function isFlickable(item) {
    return !!(item && item.contentY !== undefined && item.flickableDirection !== undefined)
  }

  function isPanelControl(item) {
    if (!item) return false
    // Hover-only areas, such as the GitHub heatmap, still count. They ignore
    // buttons, so a press would otherwise fall through and look like dead space.
    if (item instanceof MouseArea && item.enabled) return true
    if (item instanceof TextInput && item.enabled && !item.readOnly) return true
    if (item instanceof TextEdit && item.enabled && !item.readOnly) return true
    // Overflowing Flickables are not controls. Dead space inside them can
    // start a detach drag; nested buttons still count, and the drag handler
    // forwards a vertical scroll when the list can still move.
    return hasTapOrDrag(item)
  }

  function flickableAt(item, sceneX, sceneY) {
    if (!itemContainsScene(item, sceneX, sceneY))
      return null
    var kids = item.children
    var i
    for (i = kids.length - 1; i >= 0; i--) {
      var nested = flickableAt(kids[i], sceneX, sceneY)
      if (nested)
        return nested
    }
    if (isFlickable(item) && item.interactive === true && item.visible)
      return item
    return null
  }

  function flickableCanScroll(flick, dy) {
    if (!flick || flick.interactive !== true)
      return false
    var maxY = Math.max(0, (flick.contentHeight || 0) - (flick.height || 0))
    if (maxY <= 0)
      return false
    var y = Number(flick.contentY) || 0
    if (dy < 0)
      return y < maxY - 0.5
    if (dy > 0)
      return y > 0.5
    return true
  }

  function itemContainsScene(item, sceneX, sceneY) {
    if (!item || !item.visible || item.width <= 0 || item.height <= 0)
      return false
    var local = item.mapFromItem(null, sceneX, sceneY)
    return local.x >= 0 && local.y >= 0 && local.x < item.width && local.y < item.height
  }

  function pointHitsControl(item, sceneX, sceneY) {
    if (!itemContainsScene(item, sceneX, sceneY))
      return false
    if (isPanelControl(item))
      return true
    var kids = item.children
    for (var i = 0; i < kids.length; i++) {
      if (pointHitsControl(kids[i], sceneX, sceneY))
        return true
    }
    return false
  }

  function pressOnDeadSpace(sceneX, sceneY) {
    if (!itemContainsScene(contentHolder, sceneX, sceneY))
      return true
    return !pointHitsControl(contentHolder, sceneX, sceneY)
  }

  function syncDetachedHost() {
    resetDetachDrag()
    if (detachedNow && open) {
      detachedWindow.visible = true
      movePanelContent(detachedHolder)
      if (focusTarget) Qt.callLater(function() {
        if (root.detachedNow && root.open && root.focusTarget)
          root.focusTarget.forceActiveFocus()
      })
    } else {
      movePanelContent(contentHolder)
      detachedWindow.visible = false
    }
  }

  function close() {
    if (owner && "close" in owner) owner.close()
    else root.open = false
  }

  function beginFocusPrime() {
    if (popupOpen && backingWindowVisible) focusPrimeTimer.restart()
  }

  // --- screen + lifetime ---------------------------------------------------

  screen: anchorWindow ? anchorWindow.screen : null
  visible: !detachedNow && (popupOpen || card.opacity > 0 || popoutSwitching)
  color: "transparent"
  exclusionMode: ExclusionMode.Ignore

  WlrLayershell.namespace: "evo-keyboard-panel"
  WlrLayershell.layer: WlrLayer.Overlay
  // Keyboard focus follows `popupOpen` (NOT `visible`). The window remains
  // mapped during the fade-out so the opacity animation has something to
  // animate, but keyboard/click ownership must release the moment the
  // logical close fires — otherwise the user is locked out for 140ms.
  //
  // Prime with Exclusive on every open, then settle on OnDemand. Hyprland
  // focuses OnDemand when a surface first maps, but not when an already-mapped
  // fade-out surface changes from None back to OnDemand. Exclusive also takes
  // focus when the previously focused application has constrained the pointer.
  // The brief prime covers both cases; OnDemand then releases compositor-wide
  // pointer hit-testing so clicks can reach the dismissal windows below.
  WlrLayershell.keyboardFocus: popupOpen
    ? (focusPrimed ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive)
    : WlrKeyboardFocus.None

  onBackingWindowVisibleChanged: beginFocusPrime()

  // Full-screen layer-shell. The visible card is positioned inside via
  // `cardOrigin`. The `mask` below makes the bar area click-through (so
  // the user can click another bar icon while the panel is open and the
  // activePopout coordinator swaps to that popup); everywhere else, the
  // overlay catches the click and dismisses via the MouseArea below.
  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }

  mask: Region {
    width: root.screenW
    height: root.screenH

    Region {
      intersection: Intersection.Subtract
      x: root.barPos === "right" ? Math.max(0, root.screenW - root.barW) : 0
      y: root.barPos === "bottom" ? Math.max(0, root.screenH - root.barH) : 0
      width: (root.barPos === "left" || root.barPos === "right") ? root.barW : root.screenW
      height: (root.barPos === "top" || root.barPos === "bottom") ? root.barH : root.screenH
    }
  }

  // Track every layout change between the bar's contentItem and the
  // anchor item. `transform` updates whenever any item in that chain
  // moves/resizes, which is what makes the position binding below
  // actually reactive — mapToItem on its own is a one-shot.
  TransformWatcher {
    id: anchorWatcher
    a: anchorWindow ? anchorWindow.contentItem : null
    b: anchorItem
  }

  // Anchor item's position within the bar's content surface. For a
  // full-width top bar, the content x maps directly to screen x; the y
  // returned here has the bar's internal padding baked in (e.g. ~13px
  // from vertical centering of the widget row), which is why `cardOrigin`
  // below uses `barH` for the perpendicular axis instead of this y.
  readonly property point anchorScreenPos: {
    anchorWatcher.transform  // reactive dependency
    if (!anchorItem || !anchorWindow) return Qt.point(0, 0)
    return anchorItem.mapToItem(anchorWindow.contentItem, 0, 0)
  }
  readonly property real anchorW: anchorItem ? anchorItem.width : 0
  readonly property real anchorH: anchorItem ? anchorItem.height : 0
  readonly property real screenW: screen ? screen.width : 0
  readonly property real screenH: screen ? screen.height : 0
  readonly property real availableCardWidth: screenW > 0
    ? Math.max(120, screenW - ((barPos === "left" || barPos === "right") ? barW + gap + margin : margin * 2))
    : 0
  readonly property real availableCardHeight: screenH > 0
    ? Math.max(120, screenH - ((barPos === "top" || barPos === "bottom") ? barH + gap + margin : margin * 2))
    : 0
  readonly property real verticalContentInset: padding * 2 + Border.width(borderSpec) * 2

  function fittedContentWidth(width, cap) {
    var desired = Math.max(1, Number(width) || 1)
    var maxWidth = root.availableCardWidth > 0 ? root.availableCardWidth : desired
    if (cap !== undefined && Number(cap) > 0) maxWidth = Math.min(maxWidth, Number(cap))
    return Math.round(Math.min(desired, maxWidth))
  }

  function fittedContentHeight(implicitHeight, cap) {
    var desired = Math.max(root.verticalContentInset, (Number(implicitHeight) || 0) + root.verticalContentInset)
    var maxHeight = root.availableCardHeight > 0 ? root.availableCardHeight : desired
    if (cap !== undefined && Number(cap) > 0) maxHeight = Math.min(maxHeight, Number(cap))
    return Math.round(Math.min(desired, maxHeight))
  }

  function cappedContentHeight(height) {
    var desired = Math.max(root.padding * 2, Number(height) || root.padding * 2)
    var maxHeight = root.availableCardHeight > 0 ? root.availableCardHeight : desired
    return Math.round(Math.min(desired, maxHeight))
  }

  // Desired top-left of the card in screen coordinates. For the
  // perpendicular axis (away-from-bar) we anchor to the bar window's edge
  // directly — not the anchor item's y/x — because mapToItem(barContent)
  // returns coordinates in the bar's content space, which can be offset
  // from the bar surface's screen-anchored corner by internal layout
  // (centering wrappers, padding). The bar's surface IS aligned to its
  // anchored screen edge, so using `barW`/`barH` gives the right edge
  // regardless of how the bar's internal widgets are positioned. For the
  // parallel axis (along the bar) the anchor item's reported position is
  // still consistent with the bar content origin, so it's accurate for
  // centering the card under the icon.
  readonly property real barW: anchorWindow ? anchorWindow.width : screenW
  readonly property real barH: anchorWindow ? anchorWindow.height : 0
  readonly property point cardOrigin: {
    if (!anchorItem || !bar) return Qt.point(margin, margin)
    var x = 0, y = 0
    if (centerOnBar && (barPos === "top" || barPos === "bottom")) {
      x = screenW / 2 - contentWidth / 2
      y = barPos === "bottom" ? screenH - barH - contentHeight - gap : barH + gap
    } else if (centerOnBar) {
      x = barPos === "left" ? barW + gap : screenW - barW - contentWidth - gap
      y = screenH / 2 - contentHeight / 2
    } else if (barPos === "bottom") {
      x = anchorScreenPos.x + anchorW / 2 - contentWidth / 2
      y = screenH - barH - contentHeight - gap
    } else if (barPos === "left") {
      x = barW + gap
      y = anchorScreenPos.y + anchorH / 2 - contentHeight / 2
    } else if (barPos === "right") {
      x = screenW - barW - contentWidth - gap
      y = anchorScreenPos.y + anchorH / 2 - contentHeight / 2
    } else { // "top" (default)
      x = anchorScreenPos.x + anchorW / 2 - contentWidth / 2
      y = barH + gap
    }
    x = Math.max(margin, Math.min(x, screenW - contentWidth - margin))
    y = Math.max(margin, Math.min(y, screenH - contentHeight - margin))
    return Qt.point(Math.round(x), Math.round(y))
  }


  // --- popout coordination (same-bar single-popout model) -----------------

  onDetachedNowChanged: syncDetachedHost()
  onOpenChanged: {
    if (detachedNow) syncDetachedHost()
  }

  // Coordinate on `popupOpen`, not `visible`. `visible` lags into the fade-out
  // animation, which made ownership transfer to a sibling popup race.
  onPopupOpenChanged: {
    if (popupOpen) {
      focusPrimed = false
      beginFocusPrime()
      if (focusTarget) Qt.callLater(function() {
        if (root.popupOpen && root.focusTarget) root.focusTarget.forceActiveFocus()
      })
    } else {
      focusPrimeTimer.stop()
      focusPrimed = false
    }
    if (!bar) return
    if (popupOpen) {
      popoutSwitchClosing = false
      popoutSwitching = bar.activePopout && bar.activePopout !== coordinatorKey
      bar.requestPopout(coordinatorKey)
      if (popoutSwitching) popoutSwitchTimer.restart()
    } else {
      popoutSwitchClosing = !!(owner && owner.popoutSwitchClosing)
      popoutSwitching = false
      if (bar.activePopout === coordinatorKey) bar.releasePopout(coordinatorKey)
      if (popoutSwitchClosing) closeSwitchTimer.restart()
    }
  }

  Timer {
    id: focusPrimeTimer
    // Leave enough time for multiple Qt/Wayland commit cycles after the
    // backing window becomes visible while keeping the compositor-wide
    // Exclusive phase imperceptibly short. This interval is covered by the
    // immediate hide/re-summon acceptance case.
    interval: 75
    onTriggered: if (root.popupOpen) root.focusPrimed = true
  }

  Timer {
    id: popoutSwitchTimer
    interval: 150
    onTriggered: root.popoutSwitching = false
  }

  Timer {
    id: closeSwitchTimer
    interval: 1
    onTriggered: root.popoutSwitchClosing = false
  }

  // --- outside-click dismissal --------------------------------------------

  // Catches clicks anywhere in the clickable region (i.e. everywhere on
  // screen except the bar strip, which is masked out). The card has its
  // own MouseArea below so clicks on it don't bubble up here. Disabled
  // during the fade-out so the dying overlay doesn't swallow clicks that
  // were meant for the apps behind it.
  MouseArea {
    id: dismissArea
    anchors.fill: parent
    enabled: root.popupOpen
    acceptedButtons: Qt.AllButtons
    onClicked: root.close()
  }

  // The panel surface only spans the anchor's screen, and the compositor
  // hit-tests pointer input per output, so `dismissArea` above can never see
  // a click on another monitor. Give every other output a transparent twin
  // whose only job is to catch that click. They exist only while the panel is
  // logically open (not during the fade-out, matching `dismissArea.enabled`).
  //
  // Keyboard focus is None: these must catch the pointer without taking focus
  // from the panel when the cursor merely crosses onto their output.
  Variants {
    model: root.popupOpen ? Quickshell.screens : []

    delegate: Component {
      PanelWindow {
        required property var modelData

        screen: modelData
        // Compare by output name: the anchor screen must be known before any
        // twin maps, or a twin would cover the panel's own output.
        visible: root.popupOpen && !!root.screen && modelData.name !== root.screen.name
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore

        WlrLayershell.namespace: "evo-keyboard-panel-dismiss"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        anchors {
          top: true
          bottom: true
          left: true
          right: true
        }

        MouseArea {
          anchors.fill: parent
          acceptedButtons: Qt.AllButtons
          onPressed: {
            root.close()
          }
        }
      }
    }
  }

  // --- card ----------------------------------------------------------------

  BorderSurface {
    id: card
    x: root.cardOrigin.x + root.detachDragX
    y: root.cardOrigin.y + root.detachDragY
    width: root.contentWidth
    height: root.contentHeight
    color: Theme.popups.background
    borderSpec: root.borderSpec
    padding: root.padding
    radius: Theme.cornerRadius
    opacity: root.detachedNow ? 0 : (root.popupOpen || root.popoutSwitching ? 1.0 : 0)

    Behavior on opacity {
      enabled: !root.detachedNow && !root.popoutSwitching && !root.popoutSwitchClosing
      NumberAnimation { duration: Theme.duration(140); easing.type: Easing.OutCubic }
    }

    // Swallow clicks on the card so they don't bubble to the dismissal
    // MouseArea behind us.
    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.AllButtons
    }

    Item {
      id: contentHolder
      anchors.fill: parent
      anchors.topMargin: card.contentTopInset
      anchors.rightMargin: card.contentRightInset
      anchors.bottomMargin: card.contentBottomInset
      anchors.leftMargin: card.contentLeftInset
      opacity: root.popoutSwitching ? (root.open ? 1.0 : 0) : 1.0

      Behavior on opacity {
        enabled: root.popoutSwitching
        NumberAnimation { duration: Theme.duration(140); easing.type: Easing.OutCubic }
      }
    }

    QtObject {
      id: deadSpaceMask
      function contains(point: point) : bool {
        var scene = detachDragArea.mapToItem(null, point.x, point.y)
        return root.pressOnDeadSpace(scene.x, scene.y)
      }
    }

    MouseArea {
      id: detachDragArea
      anchors.fill: parent
      z: 20
      enabled: root.popupOpen
      acceptedButtons: Qt.LeftButton
      preventStealing: true
      hoverEnabled: false
      containmentMask: deadSpaceMask

      property bool tracking: false
      property bool dragged: false
      property bool scrolling: false
      property real startSceneX: 0
      property real startSceneY: 0
      property real startContentY: 0
      property var flickTarget: null

      onPressed: function(mouse) {
        var scene = detachDragArea.mapToItem(null, mouse.x, mouse.y)
        tracking = true
        dragged = false
        scrolling = false
        startSceneX = scene.x
        startSceneY = scene.y
        flickTarget = root.flickableAt(contentHolder, scene.x, scene.y)
        startContentY = flickTarget ? (Number(flickTarget.contentY) || 0) : 0
        root.resetDetachDrag()
      }

      onPositionChanged: function(mouse) {
        if (!tracking || !(mouse.buttons & Qt.LeftButton))
          return
        var scene = detachDragArea.mapToItem(null, mouse.x, mouse.y)
        var dx = scene.x - startSceneX
        var dy = scene.y - startSceneY
        if (!dragged && flickTarget && Math.abs(dy) >= Math.abs(dx)
            && root.flickableCanScroll(flickTarget, dy)) {
          scrolling = true
          var maxY = Math.max(0, (flickTarget.contentHeight || 0) - (flickTarget.height || 0))
          flickTarget.contentY = Math.max(0, Math.min(maxY, startContentY - dy))
          root.resetDetachDrag()
          return
        }
        scrolling = false
        root.detachDragX = dx
        root.detachDragY = dy
        if (Math.hypot(root.detachDragX, root.detachDragY) >= Theme.space(4))
          dragged = true
      }

      onReleased: function(mouse) {
        if (!tracking)
          return
        tracking = false
        var distance = Math.hypot(root.detachDragX, root.detachDragY)
        if (!scrolling && dragged && distance >= root.detachDragThreshold)
          root.requestDetach()
        else
          root.resetDetachDrag()
        dragged = false
        scrolling = false
        flickTarget = null
      }

      onCanceled: {
        tracking = false
        dragged = false
        scrolling = false
        flickTarget = null
        root.resetDetachDrag()
      }
    }
  }

  // Tiled host used after the open panel is dragged off its popup. Content is
  // reparented here so the popup and the window never own it at once.
  FloatingWindow {
    id: detachedWindow
    visible: false
    title: root.detachedTitle
    screen: root.screen
    color: Theme.popups.background
    implicitWidth: Math.max(root.contentWidth, Theme.space(320))
    implicitHeight: Math.max(root.contentHeight, Theme.space(240))
    minimumSize: Qt.size(Theme.space(280), Theme.space(200))

    onVisibleChanged: {
      if (visible && root.focusTarget) Qt.callLater(function() {
        if (detachedWindow.visible && root.focusTarget)
          root.focusTarget.forceActiveFocus()
      })
    }

    onClosed: {
      if (root.detachedNow)
        root.close()
    }

    Item {
      id: detachedHolder
      anchors.fill: parent
      anchors.margins: root.padding
    }
  }
}
