import QtQuick
import qs.commons

// Labeled toggle row: title + optional description on the left, a
// `ToggleSwitch` on the right. Clicking anywhere on the row emits `clicked()`;
// consumers flip `checked` in response (the component is stateless about the
// actual value so it composes cleanly with model-driven UI).
//
// Cursor and focus styling match the rest of the kit: hasCursor / mouse
// hover and activeFocus share the hover-cursor defaults.
//
// `rounded` is forwarded to the switch, which auto-detects from
// Theme.cornerRadius: pill shape when Hyprland corners are rounded, square on
// sharp. Callers can override per-instance.
BorderSurface {
  id: root

  property string label: ""
  property string description: ""
  property bool checked: false
  property bool enabled: true
  property bool compact: false
  property bool plain: false
  property int switchTrackHeight: 0

  // Panel-cursor flag. Same role as Button.hasCursor:
  // panels with their own keyboard cursor bind this to drive the highlight
  // separately from activeFocus. Visuals use the same hover-cursor tokens.
  property bool hasCursor: false
  property bool keyboardSelected: false

  // Switch shape follows the theme by default: pill on round, square on sharp.
  // Override per-instance if a caller wants the opposite.
  property bool rounded: Theme.cornerRadius > 0

  property color foreground: Theme.foreground
  property color accent: Theme.accent
  property string fontFamily: Theme.font.family
  property real titleSize: Theme.font.subtitle
  property real descriptionSize: Theme.font.caption

  signal clicked()
  signal hovered(bool isHovered)

  activeFocusOnTab: enabled
  Keys.onReturnPressed: if (enabled) root.clicked()
  Keys.onEnterPressed: if (enabled) root.clicked()
  Keys.onSpacePressed: if (enabled) root.clicked()

  implicitHeight: plain
    ? Math.max(Theme.space(22), content.implicitHeight + Theme.space(4))
    : compact
      ? Math.max(Theme.space(34), content.implicitHeight + Theme.spacing.md * 2)
      : Math.max(54, content.implicitHeight + Theme.spacing.huge)
  implicitWidth: Theme.space(240)
  radius: Theme.cornerRadius
  opacity: enabled ? 1 : Theme.opacityDisabled

  readonly property bool _hot: hasCursor || keyboardSelected || (enabled && mouse.containsMouse)
  readonly property var _borderSpec: plain
    ? Border.none()
    : Border.controlSpec(activeFocus ? "focus" : (_hot ? "hover-cursor" : "normal"), foreground, accent)

  color: plain
    ? (_hot || activeFocus ? Theme.controlFill(activeFocus, true, foreground, accent) : "transparent")
    : Theme.controlFill(activeFocus, _hot, foreground, accent)
  borderSpec: _borderSpec

  Behavior on color { ColorAnimation { duration: Theme.duration(100) } }

  Row {
    id: content
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    anchors.leftMargin: root.plain ? Theme.space(2) : root.borderLeft + Theme.spacing.rowPaddingX
    anchors.rightMargin: root.plain ? Theme.space(2) : root.borderRight + Theme.spacing.rowPaddingX
    spacing: Theme.spacing.rowPaddingX

    Column {
      width: parent.width - track.width - parent.spacing
      spacing: Theme.spacing.xs
      anchors.verticalCenter: parent.verticalCenter

      Text {
        textFormat: Text.PlainText
        text: root.label
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: root.titleSize
        font.bold: true
        elide: Text.ElideRight
        width: parent.width
      }

      Text {
        textFormat: Text.PlainText
        visible: root.description !== ""
        text: root.description
        color: Qt.darker(root.foreground, 1.5)
        font.family: root.fontFamily
        font.pixelSize: root.descriptionSize
        wrapMode: Text.WordWrap
        width: parent.width
      }
    }

    // The row owns the click, so the switch is presentation only here.
    ToggleSwitch {
      id: track
      checked: root.checked
      rounded: root.rounded
      foreground: root.foreground
      accent: root.accent
      interactive: false
      trackHeight: root.switchTrackHeight > 0 ? root.switchTrackHeight : Math.max(22, Math.round(Theme.spacing.controlHeight * 0.55))
      anchors.verticalCenter: parent.verticalCenter
    }
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    enabled: root.enabled
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.clicked()
  }

  HoverHandler {
    onHoveredChanged: root.hovered(hovered)
  }
}
