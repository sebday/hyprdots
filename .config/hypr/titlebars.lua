-- Official hyprbars titlebars for Elena's Windows 10-like floating desktop.
-- Built from upstream hyprwm/hyprland-plugins into /usr/local/lib/hyprland/hyprbars.so
-- and auto-rebuilt on Hyprland upgrades via /etc/pacman.d/hooks/hyprbars-rebuild.hook.
-- Bar and button colours follow ~/.themes/current/colors.toml.

local window_mode = require("mode").window_mode
local plugin_path = "/usr/local/lib/hyprland/hyprbars.so"

if not window_mode then
	-- If hyprbars was loaded earlier in this session, turn it off cleanly on reload.
	pcall(function()
		if hl.plugin.hyprbars then
			hl.config({ plugin = { hyprbars = { enabled = false } } })
		end
	end)
	return
end

local f = io.open(plugin_path, "r")
if not f then
	return
end
f:close()

local loaded = pcall(function()
	hl.plugin.load(plugin_path)
end)
if not loaded and not (hl.plugin.hyprbars and hl.plugin.hyprbars.add_button) then
	return
end

local function theme_hex(colors, key, fallback)
	local value = colors[key]
	if type(value) == "string" and value:match("^%x%x%x%x%x%x$") then
		return value
	end
	return fallback
end

local function read_theme_colors()
	local home = os.getenv("HOME") or ""
	local path = home .. "/.themes/current/colors.toml"
	local colors = {}
	local file = io.open(path, "r")
	if not file then
		return colors
	end
	for line in file:lines() do
		local key, hex = line:match('^([%w_]+)%s*=%s*"#(%x%x%x%x%x%x)"')
		if key and hex then
			colors[key] = hex
		end
	end
	file:close()
	return colors
end

local colors = read_theme_colors()
local mantle = theme_hex(colors, "mantle", "181825")
local foreground = theme_hex(colors, "foreground", "cdd6f4")
local background = theme_hex(colors, "background", "1e1e2e")
local surface = theme_hex(colors, "color0", "45475a")
local close = theme_hex(colors, "color1", "e05d6f")
local inactive = theme_hex(colors, "color8", "313244")

hl.config({
	plugin = {
		hyprbars = {
			enabled = true,
			bar_height = 28,
			bar_color = "rgb(" .. mantle .. ")",
			col = {
				text = "rgb(" .. foreground .. ")",
			},
			bar_title_enabled = true,
			bar_text_size = 11,
			bar_text_weight = "medium",
			bar_text_font = "Sans",
			bar_text_align = "left",
			bar_buttons_alignment = "right",
			bar_part_of_window = true,
			bar_precedence_over_border = true,
			bar_padding = 10,
			bar_button_padding = 8,
			icon_on_hover = false,
			buttons_on_hover = false,
			inactive_button_color = "rgb(" .. inactive .. ")",
			on_double_click = "hyprctl eval 'hl_elena_toggle_max()'",
		},
	},
})

if hl.plugin.hyprbars and hl.plugin.hyprbars.add_button then
	-- Buttons are added right-to-left: Close, Maximize, Minimize.
	hl.plugin.hyprbars.add_button({
		bg_color = "rgb(" .. close .. ")",
		fg_color = "rgb(" .. background .. ")",
		size = 18,
		icon = "󰖭",
		action = [[hyprctl dispatch 'hl.dsp.window.close()']],
	})
	hl.plugin.hyprbars.add_button({
		bg_color = "rgb(" .. surface .. ")",
		fg_color = "rgb(" .. foreground .. ")",
		size = 18,
		icon = "󰖯",
		action = "hyprctl eval 'hl_elena_toggle_max()'",
	})
	hl.plugin.hyprbars.add_button({
		bg_color = "rgb(" .. surface .. ")",
		fg_color = "rgb(" .. foreground .. ")",
		size = 18,
		icon = "󰖰",
		action = [[hyprctl dispatch 'hl.dsp.window.move({ workspace = "special:minimized", follow = false })']],
	})
end
