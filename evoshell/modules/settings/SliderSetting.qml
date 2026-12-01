import QtQuick
import QtQuick.Layouts
import qs.commons
import qs.ui

Item {
    id: root

    property string label: ""
    property bool showHeader: true
    property int value: 0
    property int minimum: 0
    property int maximum: 20
    property int step: 1
    property bool enabled: true
    property bool keyboardSelected: false
    property string valueSuffix: ""

    signal valueEdited(int value)
    signal valueCommitted(int value)

    readonly property int activeValue: Math.round(slider.liveValue)
    readonly property int rowPad: Theme.settingsNavRowPad

    implicitWidth: line.implicitWidth
    implicitHeight: line.implicitHeight + rowPad * 2
    opacity: root.enabled ? 1 : Theme.opacityDisabled

    Rectangle {
        anchors.fill: parent
        visible: root.keyboardSelected
        radius: Theme.radiusM
        color: Theme.foregroundWash
        opacity: 0.85
    }

    RowLayout {
        id: line
        anchors.fill: parent
        anchors.margins: root.rowPad
        spacing: Theme.spacingL

        Text {
            visible: root.showHeader
            text: root.label
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeS
            font.bold: Theme.fontBold
            elide: Text.ElideRight
            Layout.alignment: Qt.AlignVCenter
            Layout.maximumWidth: parent.width * 0.45
        }

        PanelSlider {
            id: slider
            Layout.fillWidth: true
            Layout.minimumWidth: 80
            Layout.alignment: Qt.AlignVCenter
            enabled: root.enabled
            value: root.value
            minimum: root.minimum
            maximum: root.maximum
            step: root.step
            integer: true
            trackColor: Theme.foregroundTrack
            fillColor: Theme.accent
            knobColor: Theme.accent
            trackHeight: 4
            knobSize: 12
            onMoved: function(v) { root.valueEdited(Math.round(v)) }
            onReleased: function(v) { root.valueCommitted(Math.round(v)) }
        }

        Text {
            text: root.activeValue + root.valueSuffix
            color: Theme.accent
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeS
            font.bold: Theme.fontBold
            horizontalAlignment: Text.AlignRight
            Layout.alignment: Qt.AlignVCenter
            Layout.minimumWidth: 36
        }
    }
}
