import QtQuick
import qs.commons

// Rectangle-compatible surface with uniform border specs (see Border.qml).
Rectangle {
  id: root

  property var borderSpec: Border.none()
  property real padding: 0
  property real topPadding: padding
  property real rightPadding: padding
  property real bottomPadding: padding
  property real leftPadding: padding

  readonly property real borderWidth: Border.width(borderSpec)
  readonly property real borderTop: borderWidth
  readonly property real borderRight: borderWidth
  readonly property real borderBottom: borderWidth
  readonly property real borderLeft: borderWidth
  readonly property real contentTopInset: borderWidth + topPadding
  readonly property real contentRightInset: borderWidth + rightPadding
  readonly property real contentBottomInset: borderWidth + bottomPadding
  readonly property real contentLeftInset: borderWidth + leftPadding

  border.color: Border.color(borderSpec)
  border.width: borderWidth
}
