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
        netDevFile.reload()
    }

    function applyProcNetDev(raw) {
        var lines = String(raw || "").split("\n")
        var totalRx = 0
        var found = false
        for (var i = 2; i < lines.length; i++) {
            var line = lines[i]
            var colon = line.indexOf(":")
            if (colon < 0)
                continue
            var iface = line.substring(0, colon).trim()
            if (!iface || iface === "lo" || /^(docker|br-|veth|virbr|tailscale|wg|tun|tap)/.test(iface))
                continue
            var fields = line.substring(colon + 1).trim().split(/\s+/)
            if (fields.length < 1)
                continue
            var bytes = parseFloat(fields[0])
            if (isFinite(bytes) && bytes >= 0) {
                totalRx += bytes
                found = true
            }
        }
        if (!found) {
            downloadBps = 0
            lastRxBytes = -1
            lastSampleMs = 0
            return
        }
        var now = Date.now()
        if (lastRxBytes >= 0 && lastSampleMs > 0 && now > lastSampleMs) {
            var dt = (now - lastSampleMs) / 1000
            if (dt >= 0.4 && dt <= 20 && totalRx >= lastRxBytes)
                downloadBps = (totalRx - lastRxBytes) / dt
            else if (totalRx < lastRxBytes)
                downloadBps = 0
        }
        lastRxBytes = totalRx
        lastSampleMs = now
    }

    FileView {
        id: netDevFile
        path: "/proc/net/dev"
        printErrors: false
        onLoaded: root.applyProcNetDev(text())
    }

    Timer {
        interval: 2000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: root.sampleRx()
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
