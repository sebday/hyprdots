import QtQuick
import Quickshell
import Quickshell.Io

// Bounded one-shot process runner with stdout/stderr limits and timeout watchdog.
Item {
    id: root
    visible: false

    property var command: []
    property int timeoutSec: 30
    property int maxStdoutBytes: 262144
    property int maxStderrBytes: 4096
    property bool clearEnvironment: false
    property var processEnvironment: ({})
    property bool timedOut: false
    readonly property bool running: proc.running

    signal finished(int exitCode, string stdoutText, string stderrText)

    function groupedCommand(argv) {
        var cmd = argv ? argv.slice() : []
        if (cmd.length === 0)
            return cmd
        if (String(cmd[0]) === "setsid")
            return cmd
        return ["setsid", "--wait"].concat(cmd)
    }

    function killProcessGroup() {
        var pid = parseInt(proc.processId, 10) || 0
        if (pid > 0)
            Quickshell.execDetached(["/usr/bin/kill", "-TERM", "--", "-" + pid])
        proc.signal(15)
        if (proc.running)
            proc.running = false
    }

    function run(argv) {
        var cmd = argv !== undefined ? argv : command
        if (!cmd || cmd.length === 0)
            return false
        if (proc.running)
            return false
        timedOut = false
        if (clearEnvironment) {
            proc.clearEnvironment = true
            proc.environment = processEnvironment
        }
        proc.execCommand = groupedCommand(cmd)
        startWatchdog()
        proc.running = true
        return true
    }

    function restart(argv) {
        stop()
        return run(argv)
    }

    function stop() {
        watchdog.stop()
        if (proc.running)
            killProcessGroup()
    }

    function startWatchdog() {
        var ms = Math.max(1000, (parseInt(timeoutSec, 10) || 30) * 1000)
        watchdog.interval = ms
        watchdog.restart()
    }

    Process {
        id: proc
        property var execCommand: root.command
        property string stdoutBuf: ""
        property string stderrBuf: ""
        command: execCommand

        onStarted: {
            stdoutBuf = ""
            stderrBuf = ""
        }

        stdout: SplitParser {
            splitMarker: ""
            onRead: function(chunk) {
                proc.stdoutBuf += chunk
                if (proc.stdoutBuf.length > root.maxStdoutBytes) {
                    root.killProcessGroup()
                    proc.stdoutBuf = ""
                }
            }
        }

        stderr: SplitParser {
            splitMarker: ""
            onRead: function(chunk) {
                proc.stderrBuf += chunk
                if (proc.stderrBuf.length > root.maxStderrBytes) {
                    root.killProcessGroup()
                    proc.stderrBuf = ""
                }
            }
        }

        onExited: function(exitCode) {
            watchdog.stop()
            root.finished(exitCode, String(proc.stdoutBuf || ""), String(proc.stderrBuf || ""))
        }
    }

    Timer {
        id: watchdog
        repeat: false
        onTriggered: {
            if (!proc.running)
                return
            root.timedOut = true
            root.killProcessGroup()
        }
    }
}
