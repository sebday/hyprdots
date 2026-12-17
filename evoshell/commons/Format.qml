pragma Singleton

import Quickshell
import QtQuick
import "NumberFormat.js" as NumberFormat

Singleton {
    function formatRevenue(val, symbol) {
        return String(symbol || "£") + NumberFormat.formatIntCommas(parseFloat(val) || 0)
    }

    function tempColor(temp) {
        var t = Number(temp)
        if (t >= 30) return Theme.urgent
        if (t >= 24) return Theme.mixColors(Theme.accent, Theme.urgent, 0.62)
        return Theme.accent
    }

    function usagePercentColor(percent) {
        var p = Number(percent)
        if (isNaN(p))
            return Theme.foreground
        p = Math.max(0, Math.min(100, p))
        if (p >= 80)
            return Theme.urgent
        if (p >= 40)
            return Theme.mixColors(Theme.accent, Theme.urgent, (p - 40) / 40)
        return Theme.mixColors(Theme.foreground, Theme.accent, p / 40)
    }
}
