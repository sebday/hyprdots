local window_mode = require("mode").window_mode

hl.config({
    input = {
        kb_layout = "gb",
        follow_mouse = 1,
        sensitivity = window_mode and 0.2 or 1,
        scroll_factor = window_mode and 1.1 or 1.2,
        numlock_by_default = true,
        touchpad = {
            natural_scroll = true,
            tap_to_click = true,
            disable_while_typing = true,
        },
    },
})
