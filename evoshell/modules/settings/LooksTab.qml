import QtQuick
import QtQuick.Layouts
import qs.commons
import qs.ui

Item {
    id: root

    property var module: null

    implicitWidth: parent ? parent.width : Theme.settingsPanelWidth
    implicitHeight: settingsColumn.implicitHeight

    function rowVisible(labels) {
        if (!module)
            return true
        var q = String(module.menuFilterText || "").trim()
        if (q === "" || module.sectionFilterVisible("Settings") || module.sectionFilterVisible("Looks"))
            return true
        for (var i = 0; i < labels.length; i++) {
            if (module.sectionFilterVisible(labels[i]))
                return true
        }
        return false
    }

    ColumnLayout {
        id: settingsColumn
        width: parent.width
        spacing: Theme.spacingM

        SliderSetting {
            Layout.fillWidth: true
            visible: root.rowVisible(["Active opacity", "Opacity", "Window"])
            label: "Active opacity"
            value: module.activeOpacityPercent
            valueSuffix: "%"
            minimum: 0
            maximum: 100
            step: 1
            enabled: module.hyprReady && !module.settingsBusy
            onValueEdited: function(v) {
                module.activeOpacityPercent = v
            }
            onValueCommitted: function(v) {
                module.activeOpacityPercent = v
                module.setHyprOpacity("active", v)
            }
        }

        SliderSetting {
            Layout.fillWidth: true
            visible: root.rowVisible(["Inactive opacity", "Opacity", "Window"])
            label: "Inactive opacity"
            value: module.inactiveOpacityPercent
            valueSuffix: "%"
            minimum: 0
            maximum: 100
            step: 1
            enabled: module.hyprReady && !module.settingsBusy
            onValueEdited: function(v) {
                module.inactiveOpacityPercent = v
            }
            onValueCommitted: function(v) {
                module.inactiveOpacityPercent = v
                module.setHyprOpacity("inactive", v)
            }
        }

        Toggle {
            Layout.fillWidth: true
            compact: true
            label: "Window mode"
            titleSize: Theme.fontSizeS
            visible: root.rowVisible(["Window mode", "Floating", "Taskbar", "Window"])
            checked: module.windowMode
            enabled: module.hyprReady && !module.settingsBusy
            onClicked: module.toggleHypr("window-mode")
        }

        Toggle {
            Layout.fillWidth: true
            compact: true
            label: "Border radius"
            titleSize: Theme.fontSizeS
            visible: root.rowVisible(["Border radius", "Window"])
            checked: Theme.roundingOn
            enabled: module.hyprReady && !module.settingsBusy
            onClicked: module.toggleHypr("rounding")
        }

        Toggle {
            Layout.fillWidth: true
            compact: true
            label: "Fieldset radius"
            titleSize: Theme.fontSizeS
            visible: root.rowVisible(["Fieldset radius", "Window"])
            checked: module.fieldsetRoundingOn
            enabled: module.uiReady && !module.settingsBusy
            onClicked: module.toggleFieldsetRounding()
        }

        Toggle {
            Layout.fillWidth: true
            compact: true
            label: "Window gaps"
            titleSize: Theme.fontSizeS
            visible: root.rowVisible(["Window gaps", "Gaps", "Window"])
            checked: module.gapsOn
            enabled: module.hyprReady && !module.settingsBusy
            onClicked: module.toggleHypr("gaps")
        }

        Toggle {
            Layout.fillWidth: true
            compact: true
            label: "Window animations"
            titleSize: Theme.fontSizeS
            visible: root.rowVisible(["Window animations", "Animations", "Window"])
            checked: module.animationsOn
            enabled: module.hyprReady && !module.settingsBusy
            onClicked: module.toggleHypr("animations")
        }

        Toggle {
            Layout.fillWidth: true
            compact: true
            label: "Wallpaper"
            titleSize: Theme.fontSizeS
            visible: root.rowVisible(["Wallpaper", "Animations"])
            checked: module.wallpaperAnimationsOn
            enabled: module.hyprReady && !module.settingsBusy
            onClicked: module.toggleHypr("wallpaper")
        }

        Text {
            Layout.fillWidth: true
            Layout.topMargin: Theme.spacingS
            visible: root.fontSectionVisible()
            text: "Font"
            color: Theme.foreground
            opacity: Theme.opacityMuted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.caption
            font.bold: true
        }

        Column {
            Layout.fillWidth: true
            spacing: Theme.space(2)
            visible: root.fontSectionVisible()

            Repeater {
                model: module && module.fontFamilies ? module.fontFamilies : []
                delegate: Rectangle {
                    id: fontRow
                    required property string modelData
                    property bool keyboardSelected: false
                    readonly property bool settingsNavActivate: true
                    readonly property bool selected: module && String(module.fontFamily || "") === modelData
                    width: parent.width
                    height: Theme.space(26)
                    radius: Theme.radiusM
                    visible: root.rowVisible(["Font", modelData])
                    color: selected || keyboardSelected || fontMouse.containsMouse
                        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, selected ? 0.22 : 0.12)
                        : "transparent"
                    opacity: module && module.fontReady && !module.settingsBusy ? 1 : Theme.opacityDisabled

                    signal clicked()

                    Text {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: Theme.space(6)
                        anchors.rightMargin: Theme.space(6)
                        text: fontRow.modelData
                        color: fontRow.selected ? Theme.accent : Theme.foreground
                        font.family: fontRow.modelData
                        font.pixelSize: Theme.font.caption
                        font.bold: fontRow.selected
                        elide: Text.ElideRight
                    }

                    MouseArea {
                        id: fontMouse
                        anchors.fill: parent
                        enabled: module && module.fontReady && !module.settingsBusy
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: fontRow.clicked()
                    }

                    onClicked: {
                        if (module)
                            module.setFontFamily(modelData)
                    }
                }
            }
        }

        Text {
            Layout.fillWidth: true
            Layout.topMargin: Theme.spacingS
            visible: root.barSectionVisible()
            text: "Bar"
            color: Theme.foreground
            opacity: Theme.opacityMuted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.caption
            font.bold: true
        }

        Column {
            Layout.fillWidth: true
            spacing: Theme.space(2)
            visible: root.barSectionVisible()

            Repeater {
                model: module && module.barModuleRows ? module.barModuleRows : []
                delegate: Toggle {
                    required property var modelData
                    width: parent.width
                    plain: true
                    compact: true
                    switchTrackHeight: Theme.space(14)
                    label: String(modelData.label || modelData.key || "")
                    titleSize: Theme.font.caption
                    visible: root.rowVisible(["Bar", String(modelData.label || ""), String(modelData.key || "")])
                    checked: modelData.enabled === true
                    onClicked: module.toggleBarModule(modelData.key)
                }
            }
        }
    }

    function fontSectionVisible() {
        if (root.rowVisible(["Font"]))
            return true
        var rows = module && module.fontFamilies ? module.fontFamilies : []
        for (var i = 0; i < rows.length; i++) {
            if (root.rowVisible([String(rows[i] || "")]))
                return true
        }
        return false
    }

    function barSectionVisible() {
        if (root.rowVisible(["Bar"]))
            return true
        var rows = module && module.barModuleRows ? module.barModuleRows : []
        for (var i = 0; i < rows.length; i++) {
            if (root.rowVisible([String(rows[i].label || ""), String(rows[i].key || "")]))
                return true
        }
        return false
    }
}
