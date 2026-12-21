import QtQuick
import "."

Item {
    id: root

    property var shell: null
    property var settings: ({})
    property var command: []
    property int defaultIntervalSec: 60
    property int timeoutSec: 30
    property var value: ({})
    property string lastError: ""
    property bool loading: false
    property bool active: true
    property bool autoStart: true
    property bool keepStale: true
    property int maxStdoutBytes: 262144
    // Opt-in sandbox. Left unset, the process keeps the shell environment.
    property bool clearEnvironment: false
    property var processEnvironment: ({})
    readonly property bool running: runner.running
    readonly property bool timedOut: runner.timedOut

    signal polled(var json)
    signal exited(int exitCode, string stdoutText, string stderrText)

    function run(cmd) {
        return runner.run(cmd)
    }

    function stop() {
        intervalTimer.stop()
        runner.stop()
    }

    function parseJson(raw) {
        try {
            return { ok: true, value: JSON.parse(String(raw || "").trim() || "{}") }
        } catch (e) {
            return { ok: false, value: null }
        }
    }

    function hasValue() {
        return value && typeof value === "object" && Object.keys(value).length > 0
    }

    function runPoll() {
        if (!active || !command || command.length === 0)
            return
        if (!(keepStale && hasValue()))
            loading = true
        runner.restart(command)
    }

    function restartPolling() {
        var sec = Math.max(1, parseInt(settings.interval, 10) || defaultIntervalSec)
        intervalTimer.interval = sec * 1000
        intervalTimer.stop()
        runPoll()
        if (active)
            intervalTimer.start()
    }

    CommandRunner {
        id: runner
        command: root.command
        timeoutSec: root.timeoutSec
        maxStdoutBytes: root.maxStdoutBytes
        clearEnvironment: root.clearEnvironment
        processEnvironment: root.processEnvironment
        onTimedOutChanged: if (timedOut) root.loading = false
        onFinished: function(exitCode, out, err) {
            root.loading = false
            root.exited(exitCode, out, err)
            if (exitCode === 0 && String(out).trim() !== "") {
                var parsed = root.parseJson(out)
                if (parsed.ok) {
                    root.value = parsed.value
                    root.lastError = ""
                    root.polled(root.value)
                } else {
                    root.lastError = "Invalid JSON"
                }
            } else if (exitCode !== 0) {
                root.lastError = String(err || "").trim() || "Poll failed"
            }
        }
    }

    Timer {
        id: intervalTimer
        repeat: true
        onTriggered: root.runPoll()
    }

    onSettingsChanged: if (active) restartPolling()
    onCommandChanged: if (active) restartPolling()
    onActiveChanged: {
        if (!autoStart)
            return
        if (active) {
            restartPolling()
        } else {
            intervalTimer.stop()
            runner.stop()
        }
    }

    Component.onCompleted: {
        if (!autoStart)
            return
        if (active)
            restartPolling()
    }
}
