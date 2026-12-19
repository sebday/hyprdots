import QtQuick
import Quickshell
import Quickshell.Io
import qs.commons
import qs.ui

PanelHost {
    id: root
    moduleName: "evo.panels.network.stats"
    panelUrl: Qt.resolvedUrl("Panel.qml")
    anchor: button

    property var shell: null
    readonly property var effectiveShell: shell || (bar ? bar.shell : null)
    readonly property string script: Util.evoshellScript(Quickshell.env("HOME"), effectiveShell, "evo-bar-network")
    // Same MiB the panel uses when it labels a rate "MB/s".
    readonly property real fastDownloadBps: 1048576
    property real downloadBps: 0
    property real lastRxBytes: -1
    property real lastSampleMs: 0
    readonly property bool downloadingFast: downloadBps > fastDownloadBps
    readonly property bool iconPulsing: root.downloadingFast

    implicitWidth: button.implicitWidth
    implicitHeight: button.implicitHeight
    width: implicitWidth
    height: implicitHeight
    opacity: Theme.barIconOpacity

    SequentialAnimation on opacity {
        running: root.iconPulsing
        loops: Animation.Infinite

        NumberAnimation {
            from: Theme.barIconPulseMin
            to: Theme.barIconPulseMax
            duration: Theme.barIconPulseDuration
            easing.type: Easing.InOutSine
        }

        NumberAnimation {
            from: Theme.barIconPulseMax
            to: Theme.barIconPulseMin
            duration: Theme.barIconPulseDuration
            easing.type: Easing.InOutSine
        }
    }

    onIconPulsingChanged: if (!iconPulsing) opacity = Theme.barIconOpacity

    function sampleRx() {
        if (!rxProc.running)
            rxProc.running = true
    }

    function applyRx(raw) {
        var lines = String(raw || "").split("\n")
        var rx = NaN
        for (var i = 0; i < lines.length; i++) {
            var line = lines[i]
            if (line.indexOf("rx_bytes\t") !== 0)
                continue
            var value = line.substring(9)
            rx = value === "" ? NaN : parseFloat(value)
            break
        }
        if (!isFinite(rx)) {
            downloadBps = 0
            lastRxBytes = -1
            lastSampleMs = 0
            return
        }
        var now = Date.now()
        if (lastRxBytes >= 0 && lastSampleMs > 0 && now > lastSampleMs) {
            var dt = (now - lastSampleMs) / 1000
            if (dt >= 0.4 && dt <= 20 && rx >= lastRxBytes)
                downloadBps = (rx - lastRxBytes) / dt
            else if (rx < lastRxBytes)
                downloadBps = 0
        }
        lastRxBytes = rx
        lastSampleMs = now
    }

    Timer {
        interval: 1500
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: root.sampleRx()
    }

    Process {
        id: rxProc
        command: ["bash", root.script, "rx"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: root.applyRx(text)
        }
    }

    BarIconButton {
        id: button
        anchors.fill: parent
        bar: root.bar
        text: "󰈀"
        tooltipText: "Network"

        onPressed: function(b) {
            if (!root.bar) return
            if (b === Qt.LeftButton)
                root.togglePanel()
        }
    }
}
