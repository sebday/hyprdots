-- Layer rules for evoshell Quickshell surfaces.

hl.layer_rule({ match = { namespace = "evo-bar" }, no_anim = true, animation = "none", blur = true, ignore_alpha = 0.5 })
hl.layer_rule({ match = { namespace = "evo-popout" }, no_anim = true, animation = "none", blur = true, ignore_alpha = 0.5 })
hl.layer_rule({ match = { namespace = "evo-popout-dismiss" }, no_anim = true, animation = "none" })
hl.layer_rule({ match = { namespace = "evo-drop-preview" }, no_anim = true, animation = "none" })
hl.layer_rule({
	match = {
		namespace = "^(evo-sys-menu|evo-sys-clipboard|evo-sys-runner|evo-sys-wallpaper|evo-panels-[a-z0-9-]+|evo-notifications|evo-osd|evo-polkit|evo-keyboard-panel|evo-keyboard-panel-dismiss|evo-lock-preview|evo-bar-drag|evo-bar-tooltip)$",
	},
	no_anim = true,
	animation = "none",
})
hl.layer_rule({ match = { namespace = "evo-notifications" }, blur = true, ignore_alpha = 0.5 })
-- Dock fill is translucent. Blur only the pixels that are actually painted
-- so the fullscreen surface does not frost the whole screen.
hl.layer_rule({
	match = { namespace = "evo-panels-dock" },
	no_anim = true,
	animation = "none",
	blur = true,
	ignore_alpha = 0.4,
})
