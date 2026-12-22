hl.env("XCURSOR_THEME", "Vimix-cursors")
hl.env("XCURSOR_SIZE", "24")
hl.env("GTK_THEME", "current")

local function evoshell_looks()
	local home = os.getenv("HOME") or ""
	local path = (os.getenv("EVOSHELL_CONFIG") or (home .. "/.config/evoshell")) .. "/hypr-looks.json"
	local looks = {
		rounding = 0,
		gaps_in = 0,
		gaps_out = 0,
		animations = true,
		active_opacity = 0.97,
		inactive_opacity = 0.88,
	}
	local f = io.open(path, "r")
	if not f then
		return looks
	end
	local text = f:read("*a") or ""
	f:close()
	local function flag(key)
		local value = text:match('"' .. key .. '"%s*:%s*(%a+)')
		if value == "true" then
			return true
		end
		if value == "false" then
			return false
		end
		return nil
	end
	local function num(key)
		return tonumber(text:match('"' .. key .. '"%s*:%s*([%d%.]+)'))
	end
	if flag("roundingOn") then
		looks.rounding = num("rounding") or 7
		if looks.rounding <= 0 then
			looks.rounding = 7
		end
	end
	if flag("gapsOn") then
		looks.gaps_in = 8
		looks.gaps_out = 16
	end
	local animations = flag("animationsOn")
	if animations ~= nil then
		looks.animations = animations
	end
	looks.active_opacity = num("activeOpacity") or looks.active_opacity
	looks.inactive_opacity = num("inactiveOpacity") or looks.inactive_opacity
	return looks
end

local mode = require("mode")
local window_mode = mode.window_mode

local looks = evoshell_looks()

hl.config({
    xwayland = {
        force_zero_scaling = true,
    },

    general = {
        gaps_in = looks.gaps_in,
        gaps_out = looks.gaps_out,
        border_size = 2,
        resize_on_border = window_mode,
        extend_border_grab_area = window_mode and 12 or 15,
        hover_icon_on_border = window_mode,
        allow_tearing = false,
        layout = "dwindle",
    },

    decoration = {
        rounding = window_mode and 0 or looks.rounding,
        active_opacity = window_mode and 1.0 or looks.active_opacity,
        inactive_opacity = window_mode and 1.0 or looks.inactive_opacity,
        fullscreen_opacity = 1,
        shadow = {
            enabled = window_mode,
            range = window_mode and 12 or 4,
            render_power = 3,
            color = window_mode and 0x66000000 or 0xee1a1a1a,
        },
        blur = {
            enabled = not window_mode,
            passes = 2,
        },
    },

    cursor = {
        no_warps = window_mode,
    },

    animations = {
        enabled = looks.animations,
    },

    dwindle = {
        preserve_split = true,
    },

    master = {
        new_status = "master",
    },

    misc = {
        force_default_wallpaper = 0,
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
        background_color = 0x0a0e19,
        on_focus_under_fullscreen = window_mode and 2 or 0,
    },

    binds = {
        workspace_back_and_forth = false,
        allow_workspace_cycles = false,
    },
})

hl.curve("myBezier", { type = "bezier", points = { { 0.05, 0.9 }, { 0.1, 1.05 } } })

hl.animation({ leaf = "windows", enabled = true, speed = 7, bezier = "myBezier" })
hl.animation({ leaf = "windowsIn", enabled = true, speed = 7, bezier = "myBezier", style = "slide top" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 7, bezier = "default", style = "popin 80%" })
hl.animation({ leaf = "border", enabled = true, speed = 10, bezier = "default" })
hl.animation({ leaf = "borderangle", enabled = true, speed = 8, bezier = "default" })
hl.animation({ leaf = "fade", enabled = true, speed = 7, bezier = "default" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 6, bezier = "myBezier", style = "slidevert" })
