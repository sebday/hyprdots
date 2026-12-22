import QtQuick
import QtQuick.Layouts

Item {
    id: root

    property string value: ""
    property string detail: ""
    property string label: ""
    property string icon: ""
    property color valueColor: Theme.accent
    property color iconColor: Theme.foreground
    property bool customFill: false
    property color customFillColor: Theme.panelMantle
    property int valueFontSize: Theme.fontSize5xl
    property string unit: ""
    property int unitFontSize: Theme.font.body
    property int iconFontSize: Theme.fontSize6xl
    property int labelFontSize: Theme.fontSizeS
    property int contentPad: Theme.panelContentPad
    property bool clickable: false
    property bool special: false
    property bool labelInline: false
    property string suffixIcon: ""
    property string suffixValue: ""
    property string suffixLabel: ""
    property color suffixValueColor: Theme.foreground
    property color suffixIconColor: Theme.foreground
    property int suffixValueFontSize: Theme.fontSizeL
    property int suffixIconFontSize: Theme.fontSizeL

    readonly property bool hasIcon: root.icon !== ""
    readonly property bool hasSuffix: root.suffixIcon !== "" || root.suffixValue !== "" || root.suffixLabel !== ""
    readonly property bool fieldsetLabel: root.label !== "" && !root.labelInline

    signal clicked()

    readonly property int legendHang: fieldsetLabel ? Math.round(Theme.font.caption / 2) : 0
    // 0 keeps the box as tall as its text. A set height matches the stat
    // tiles on the other panels (Theme.font.heading + Theme.space(56)).
    property int boxHeight: 0

    Layout.fillWidth: true
    implicitWidth: panel.implicitWidth
    implicitHeight: boxHeight > 0 ? boxHeight : panel.implicitHeight + legendHang

    SectionPanel {
        id: panel
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.topMargin: root.legendHang
        fillHeight: root.boxHeight > 0
        label: ""
        legendBackground: Theme.background
        filled: root.customFill || root.special
        fillColor: root.customFill
            ? root.customFillColor
            : (root.special
                ? Theme.fillAccentSubtle
                : Theme.panelMantle)
        contentPad: root.contentPad

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: root.boxHeight > 0
            spacing: Theme.spacing2

            RowLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignHCenter
                visible: root.hasIcon
                spacing: 0

                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: statContent.implicitHeight

                    RowLayout {
                        id: statContent
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.spacingS

                        Text {
                            text: root.icon
                            color: root.iconColor
                            font.family: Theme.iconFontFamily
                            font.pixelSize: root.iconFontSize
                            Layout.alignment: Qt.AlignVCenter
                            Layout.topMargin: 1
                        }

                        Text {
                            text: root.value
                            color: root.special ? Theme.accent : root.valueColor
                            font.family: Theme.fontFamily
                            font.pixelSize: root.valueFontSize
                            font.bold: Theme.fontBold
                            elide: Text.ElideRight
                            Layout.alignment: Qt.AlignVCenter
                        }

                        Text {
                            visible: root.hasSuffix
                            text: "·"
                            color: Theme.foreground
                            opacity: Theme.opacityMuted
                            font.family: Theme.fontFamily
                            font.pixelSize: root.suffixValueFontSize
                            font.bold: Theme.fontBold
                            Layout.alignment: Qt.AlignVCenter
                            Layout.leftMargin: Theme.spacing2
                        }

                        RowLayout {
                            visible: root.hasSuffix
                            spacing: Theme.spacing2
                            Layout.alignment: Qt.AlignVCenter

                            Text {
                                visible: root.suffixIcon !== ""
                                text: root.suffixIcon
                                color: root.suffixIconColor
                                font.family: Theme.fontFamily
                                font.pixelSize: root.suffixIconFontSize
                                Layout.alignment: Qt.AlignVCenter
                            }

                            Text {
                                visible: root.suffixValue !== ""
                                text: root.suffixValue
                                color: root.suffixValueColor
                                font.family: Theme.fontFamily
                                font.pixelSize: root.suffixValueFontSize
                                font.bold: Theme.fontBold
                                Layout.alignment: Qt.AlignVCenter
                            }

                            Text {
                                visible: root.suffixLabel !== ""
                                text: root.suffixLabel
                                color: root.suffixValueColor
                                opacity: Theme.opacityMuted
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeS
                                Layout.alignment: Qt.AlignVCenter
                            }
                        }

                        Text {
                            visible: root.labelInline && root.label !== ""
                            text: root.label
                            color: Theme.foreground
                            opacity: Theme.opacityMuted
                            font.family: Theme.fontFamily
                            font.pixelSize: root.labelFontSize
                            font.bold: root.special ? Theme.fontBold : false
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            Layout.alignment: Qt.AlignVCenter
                        }
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                Layout.fillHeight: root.boxHeight > 0
                visible: !root.hasIcon && root.unit === "" && root.detail === ""
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: root.value
                color: root.special ? Theme.accent : root.valueColor
                font.family: Theme.fontFamily
                font.pixelSize: root.valueFontSize
                font.bold: Theme.fontBold
                elide: Text.ElideRight
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: root.boxHeight > 0
                implicitHeight: detailCol.implicitHeight
                visible: !root.hasIcon && root.unit === "" && root.detail !== ""

                Column {
                    id: detailCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.spacing2

                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: root.value
                        color: root.special ? Theme.accent : root.valueColor
                        font.family: Theme.fontFamily
                        font.pixelSize: root.valueFontSize
                        font.bold: Theme.fontBold
                        elide: Text.ElideRight
                    }

                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: root.detail
                        color: root.special ? Theme.accent : root.valueColor
                        font.family: Theme.fontFamily
                        font.pixelSize: root.valueFontSize
                        font.bold: Theme.fontBold
                        elide: Text.ElideRight
                    }
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: root.boxHeight > 0
                visible: !root.hasIcon && root.unit !== ""

                Item {
                    anchors.centerIn: parent
                    width: Math.min(parent.width, valueText.implicitWidth + unitText.implicitWidth + unitText.anchors.leftMargin)
                    height: valueText.implicitHeight

                    Text {
                        id: valueText
                        width: Math.max(1, parent.width - unitText.implicitWidth - unitText.anchors.leftMargin)
                        text: root.value
                        color: root.special ? Theme.accent : root.valueColor
                        font.family: Theme.fontFamily
                        font.pixelSize: root.valueFontSize
                        font.bold: Theme.fontBold
                        fontSizeMode: Text.HorizontalFit
                        minimumPixelSize: Theme.font.body
                        horizontalAlignment: Text.AlignRight
                        elide: Text.ElideRight
                    }

                    Text {
                        id: unitText
                        anchors.left: valueText.right
                        anchors.leftMargin: Theme.space(3)
                        anchors.baseline: valueText.baseline
                        text: root.unit
                        color: root.special ? Theme.accent : root.valueColor
                        font.family: Theme.fontFamily
                        font.pixelSize: root.unitFontSize
                        font.bold: Theme.fontBold
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: root.label
                visible: !root.fieldsetLabel && root.label !== ""
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: root.labelFontSize
                font.bold: root.special ? Theme.fontBold : false
                opacity: root.special ? 0.82 : Theme.opacityMuted
                elide: Text.ElideRight
                maximumLineCount: 1
            }
        }
    }

    Item {
        id: legendChip
        visible: root.fieldsetLabel
        z: 4
        x: Theme.panelContentPad
        y: 0
        width: legendLabel.implicitWidth + 10
        height: Math.max(1, legendLabel.implicitHeight)
        implicitWidth: width
        implicitHeight: height

        Rectangle {
            anchors.fill: parent
            color: Theme.background
        }

        Text {
            id: legendLabel
            anchors.centerIn: parent
            text: root.label
            color: Theme.foreground
            opacity: 0.72
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.caption
            font.bold: Theme.fontBold
        }
    }

    Rectangle {
        anchors.fill: panel
        visible: root.special
        radius: Theme.fieldsetCornerRadius
        color: "transparent"
        antialiasing: true
        border.color: Theme.withOpacity(Theme.accent, 0.45)
        border.width: 1
        z: 3
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.clickable
        hoverEnabled: enabled
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.clicked()
    }
}
