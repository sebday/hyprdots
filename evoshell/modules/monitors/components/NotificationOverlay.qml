import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs.commons
import "../LayoutModel.js" as LayoutModel
import "../NotificationLogic.js" as NotificationLogic

// On-screen toast overlay: one PanelWindow per placed output (Layer Overlay,
// exclusionMode Ignore, no keyboard focus).
Item {
  id: overlay
  visible: false

  required property var notifService

  // Every window shows every row, so a hover on any screen holds that row on
  // all of them. Counted by row key because two screens can hover at once.
  property var hoveredRows: ({})

  function setRowHovered(key, hovered) {
    var next = Object.assign({}, hoveredRows)
    var count = (next[key] || 0) + (hovered ? 1 : -1)
    if (count > 0) next[key] = count
    else delete next[key]
    hoveredRows = next
  }

  Variants {
    model: overlay.notifService ? overlay.notifService.popupScreens : []

    PanelWindow {
      id: popupWindow
      required property var modelData
      screen: modelData

      readonly property string screenName: modelData ? String(modelData.name || "") : ""
      readonly property bool screenHasBar: overlay.notifService
        ? overlay.notifService.barScreenNames.indexOf(screenName) >= 0 : false
      readonly property var placementConfig: LayoutModel.popupPlacementForScreen(
        LayoutModel.findPlacement(overlay.notifService ? overlay.notifService.notificationPlacements : [], screenName),
        screenHasBar && overlay.notifService ? overlay.notifService.barPosition : "",
        overlay.notifService ? overlay.notifService.barClearance : 0,
        Theme.popupMargin)
      readonly property int columnAlignment: {
        if (placementConfig.align === "left") return Qt.AlignLeft
        if (placementConfig.align === "center") return Qt.AlignHCenter
        return Qt.AlignRight
      }

      visible: overlay.notifService && overlay.notifService.popupModel ? overlay.notifService.popupModel.count > 0 : false

      WlrLayershell.namespace: "evo-notifications"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Ignore
      color: "transparent"

      anchors { top: true; bottom: true; left: true; right: true }

      mask: Region { item: popupColumn }

      ColumnLayout {
        id: popupColumn
        spacing: Theme.space(8)

        anchors.top: placementConfig.vertical === "top" ? parent.top : undefined
        anchors.bottom: placementConfig.vertical === "bottom" ? parent.bottom : undefined
        anchors.left: placementConfig.align === "left" ? parent.left : undefined
        anchors.right: placementConfig.align === "right" ? parent.right : undefined
        anchors.horizontalCenter: placementConfig.align === "center" ? parent.horizontalCenter : undefined
        anchors.topMargin: placementConfig.margins.top
        anchors.bottomMargin: placementConfig.margins.bottom
        anchors.leftMargin: placementConfig.margins.left
        anchors.rightMargin: placementConfig.margins.right

        Repeater {
          model: overlay.notifService ? overlay.notifService.popupModel : null

          delegate: Item {
            id: cardSlot
            required property int index
            required property string app
            required property string appIcon
            required property string summary
            required property string body
            required property string image
            required property string glyph
            required property string stackTag
            required property real value
            required property string actions
            required property int urgency
            required property double expireTimeout
            required property double timestamp
            required property double originalId

            readonly property bool shown: overlay.notifService ? index < overlay.notifService.maxVisiblePopups : false
            visible: shown
            Layout.preferredWidth: shown ? card.implicitWidth : 0
            Layout.preferredHeight: shown ? card.implicitHeight : 0
            Layout.alignment: popupWindow.columnAlignment
            implicitHeight: shown ? card.implicitHeight : 0

            readonly property string rowKey: NotificationLogic.imageStem({ timestamp: cardSlot.timestamp, originalId: cardSlot.originalId })
            readonly property real lifetime: overlay.notifService ? overlay.notifService.durationFor(cardSlot.urgency, cardSlot.expireTimeout) : 0
            property real remainingLifetime: 1.0
            readonly property bool ticking: cardSlot.lifetime > 0 && !overlay.hoveredRows[cardSlot.rowKey]
            property bool hoverCounted: false

            Component.onDestruction: if (hoverCounted) overlay.setRowHovered(rowKey, false)
            onSummaryChanged: cardSlot.remainingLifetime = 1.0
            onBodyChanged: cardSlot.remainingLifetime = 1.0
            onImageChanged: cardSlot.remainingLifetime = 1.0
            onValueChanged: cardSlot.remainingLifetime = 1.0

            Timer {
              interval: 50
              repeat: true
              running: cardSlot.ticking
              onTriggered: {
                if (cardSlot.lifetime <= 0) return
                cardSlot.remainingLifetime -= 50.0 / cardSlot.lifetime
                if (cardSlot.remainingLifetime <= 0) {
                  cardSlot.remainingLifetime = 0
                  if (overlay.notifService) overlay.notifService.expirePopup(cardSlot.index)
                }
              }
            }

            NotificationCard {
              id: card
              anchors.horizontalCenter: popupWindow.columnAlignment === Qt.AlignHCenter ? parent.horizontalCenter : undefined
              anchors.left: popupWindow.columnAlignment === Qt.AlignLeft ? parent.left : undefined
              anchors.right: popupWindow.columnAlignment === Qt.AlignRight ? parent.right : undefined
              app: cardSlot.app
              appIcon: cardSlot.appIcon
              summary: cardSlot.summary
              body: cardSlot.body
              image: cardSlot.image
              urgency: cardSlot.urgency
              timestamp: cardSlot.timestamp
              cornerRadius: overlay.notifService ? overlay.notifService.cornerRadius : Theme.cornerRadius
              fontFamily: overlay.notifService && overlay.notifService.shell && overlay.notifService.shell.bar
                ? overlay.notifService.shell.bar.fontFamily : ""
              glyph: cardSlot.glyph
              progress: cardSlot.value
              actionsJson: cardSlot.actions

              onHoveredChanged: {
                if (hovered === cardSlot.hoverCounted) return
                cardSlot.hoverCounted = hovered
                overlay.setRowHovered(cardSlot.rowKey, hovered)
              }
              onCloseRequested: if (overlay.notifService) overlay.notifService.dismissPopup(cardSlot.index)
              onCardClicked: if (overlay.notifService) overlay.notifService.invokePopupDefault(cardSlot.index)
              onActionInvoked: function(identifier) {
                if (overlay.notifService) overlay.notifService.invokePopupAction(cardSlot.index, identifier)
              }
            }
          }
        }

        Rectangle {
          readonly property int overflowCount: overlay.notifService && overlay.notifService.popupModel
            ? overlay.notifService.popupModel.count - overlay.notifService.maxVisiblePopups : 0
          visible: overflowCount > 0
          Layout.alignment: popupWindow.columnAlignment
          Layout.preferredWidth: moreLabel.implicitWidth + Theme.space(16)
          Layout.preferredHeight: moreLabel.implicitHeight + Theme.space(8)
          radius: Theme.space(8)
          color: Theme.notifications.background
          border.width: 1
          border.color: Theme.notifications.border

          Text {
            id: moreLabel
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: parent.overflowCount + " more"
            color: Theme.notifications.text
            font.family: overlay.notifService && overlay.notifService.shell && overlay.notifService.shell.bar
              ? overlay.notifService.shell.bar.fontFamily : Theme.font.family
            font.pixelSize: Theme.font.caption
            font.letterSpacing: 1
          }
        }
      }
    }
  }
}
