pragma Singleton

import QtQuick
import Quickshell
import qs.commons

// Uniform flat border specs: { color, width }.
Singleton {
    function flat(color, width) {
        return {
            color: color || "transparent",
            width: Math.max(0, Math.round(Number(width) || 0))
        }
    }

    function none() {
        return flat("transparent", 0)
    }

    // Kept for external plugin compatibility (e.g. vendor/trading).
    function surfaceSpec(_section, _token, color, fallbackWidth) {
        return flat(color, fallbackWidth === undefined ? Theme.space(2) : fallbackWidth)
    }

    function controlWidth(state) {
        if (state === "focus") return Theme.focusBorderWidth
        if (state === "hover" || state === "hover-cursor") return Theme.hoverBorderWidth
        if (state === "selected") return Theme.selectedBorderWidth
        return Theme.normalBorderWidth
    }

    function controlSpec(state, foreground, accent, urgent) {
        var c
        if (state === "focus") c = Theme.focusBorderFor(foreground, accent, urgent)
        else if (state === "hover" || state === "hover-cursor") c = Theme.hoverBorderFor(foreground, accent, urgent)
        else if (state === "selected") c = Theme.selectedBorderFor(foreground, accent, urgent)
        else c = Theme.normalBorderFor(foreground, accent, urgent)
        return flat(c, controlWidth(state))
    }

    function controlHasWidth(state) { return controlWidth(state) > 0 }
    function width(spec) { return spec ? (Number(spec.width) || 0) : 0 }
    function color(spec) { return spec ? spec.color : "transparent" }
}
