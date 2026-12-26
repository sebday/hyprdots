local window_mode = require("mode").window_mode

if window_mode then
	-- Float ordinary windows; hybrid placement then maximizes or half-tiles them.
	hl.window_rule({
		name = "elena-default-float",
		match = {
			class = "^.+$",
		},
		float = true,
		center = true,
		size = { "monitor_w * 0.78", "monitor_h * 0.80" },
	})

	-- Suppress hyprbars only on Evoshell/Quickshell windows so Brave and all normal
	-- apps get working hyprbars minimize / maximize / close controls.
	hl.window_rule({
		name = "elena-no-bar-csd",
		match = {
			class = "^org\\.quickshell$",
		},
		["hyprbars:no_bar"] = true,
	})

	hl.window_rule({
		name = "elena-brave-size",
		match = {
			class = "^brave-browser$",
		},
		float = true,
		center = true,
		size = { "monitor_w * 0.90", "monitor_h * 0.86" },
	})
end

hl.window_rule({
	name = "tag-floating-window-class",
	match = {
		class = "(TUI.float|floating-window)",
	},
	tag = "+floating-window",
})

-- Brave --app windows are named from the URL (brave-example.com__-Default).
-- Tag them as they map so the floating-window rules float, center, and size them.
-- A tag added after open does not re-run those rules.
hl.window_rule({
	name = "tag-floating-window-brave-app",
	match = {
		class = "^brave-.+__.+$",
	},
	tag = "+floating-window",
})

hl.window_rule({
	name = "tag-floating-window-title-signin",
	match = { title = "^(.*Sign in.*)" },
	tag = "+floating-window",
})

hl.window_rule({
	name = "tag-floating-window-title-dialogs",
	match = {
		title = "^(Rename.*|Open.*Files?|Save.*Files?|Save.*As|.*wants to save.*|.*wants to open.*|Export Image.*|Select.*)",
	},
	tag = "+floating-window",
})

-- Thunar's transfer dialog is an xdg dialog (class "thunar", not "Thunar").
-- Keep it off the floating-window tag so it is not stretched to 1600x900.
hl.window_rule({
	name = "thunar-file-operation-progress",
	match = {
		class = "^[Tt]hunar$",
		title = "^File Operation Progress$",
	},
	float = true,
	center = true,
})

hl.window_rule({
	name = "floating-window-float",
	match = { tag = "floating-window" },
	float = true,
})

hl.window_rule({
	name = "floating-window-center",
	match = { tag = "floating-window" },
	center = true,
})

hl.window_rule({
	name = "floating-window-size",
	match = { tag = "floating-window" },
	size = { 1600, 900 },
})

hl.window_rule({
	name = "file-dialog-size",
	match = {
		title = "^(Open.*|Save.*|.*wants to save.*|.*wants to open.*)",
	},
	float = true,
	center = true,
	size = { "monitor_w * 0.5", "monitor_h * 0.5" },
	max_size = { "monitor_w * 0.5", "monitor_h * 0.5" },
})

hl.window_rule({
	name = "rename-window-size",
	match = {
		tag = "floating-window",
		title = "^Rename.*",
	},
	size = { 450, 150 },
	move = { "cursor_x-192", "cursor_y-75" },
})

hl.window_rule({
	name = "tag-main-window",
	match = { class = "^(TUI.main)$" },
	tag = "+main-window",
})

hl.window_rule({
	name = "main-window-float",
	match = { tag = "main-window" },
	float = true,
})

hl.window_rule({
	name = "main-window-center",
	match = { tag = "main-window" },
	center = true,
})

hl.window_rule({
	name = "main-window-size",
	match = { tag = "main-window" },
	size = { 1600, 900 },
})

hl.window_rule({
	name = "evogithub-tui-popout",
	match = { class = "^evogithub$" },
	float = true,
	move = { "min(max(cursor_x - window_w * 0.5, 12), monitor_w - window_w - 12)", "44" },
})

hl.window_rule({
	name = "opacity-media-players",
	match = { class = "^(mpv|imv|imv-dir)$" },
	opacity = "1 override 1 override",
})

hl.window_rule({
	name = "dashboard-no-initial-focus",
	match = {
		class = "^(org%.quickshell|evoplayer|evodash|dashboard|evotop|evotop%-panel)$",
		title = "^(Dashboard|evo%.player|evo%.shopify|Evoplayer|Evotop)$",
	},
	no_initial_focus = true,
})

local function window_size(win)
	if not win then
		return 0, 0
	end
	local w = win.width or (win.size and (win.size.x or win.size.w)) or 0
	local h = win.height or (win.size and (win.size.y or win.size.h)) or 0
	return w, h
end

local function is_btop_window(win)
	if not win then
		return false
	end
	local class = win.class or ""
	local title = win.title or ""
	if title:match("^btop") == nil then
		return false
	end
	return class == "TUI.tiled" or class == "com.mitchellh.ghostty"
end

local function is_preserved_tui(win)
	local class = win and win.class or ""
	if class:match("^TUI%.") then
		return true
	end
	return is_btop_window(win)
end

local function is_brave_window(win)
	if not win or not win.class then
		return false
	end
	local class = win.class
	return class == "brave-browser" or class:match("^brave%-.-__") ~= nil
end

local function is_brave_notification_popup(win)
	if is_preserved_tui(win) or not is_brave_window(win) then
		return false
	end
	local class = win.class
	local w, h = window_size(win)
	if w <= 0 or h <= 0 then
		return false
	end

	if class == "brave-browser" and w <= 900 and h <= 500 then
		return true
	end

	if class:match("^brave%-.-__") and w <= 700 and h <= 500 then
		return true
	end

	return false
end

local function close_brave_notification_popup(win)
	if is_preserved_tui(win) or not is_brave_notification_popup(win) then
		return
	end
	hl.timer(function()
		hl.dispatch(hl.dsp.window.close({ window = win }))
	end, { timeout = 1, type = "oneshot" })
end

local function brave_app_to_floating(win)
	if is_preserved_tui(win) then
		return
	end
	if is_brave_notification_popup(win) then
		close_brave_notification_popup(win)
	end
end

local DASHBOARD_WORKSPACE = 10

local function is_pinned_dashboard(win)
	if not win then
		return false
	end
	local title = win.title or ""
	if win.class == "evoplayer" and title == "Evoplayer" then
		return true
	end
	if (win.class == "dashboard" or win.class == "evodash") and title == "Dashboard" then
		return true
	end
	if win.class == "evotop" and title == "Evotop" then
		return true
	end
	if win.class ~= "org.quickshell" then
		return false
	end
	return title == "Dashboard" or title == "evo.shopify" or title == "evo.player"
end

-- These panels are summoned from whichever workspace is focused. Move them to
-- workspace 10 without following, and leave them in the tile layout.
local function pin_dashboard(win)
	if not is_pinned_dashboard(win) then
		return
	end
	local ws = win.workspace
	if not ws or ws.id ~= DASHBOARD_WORKSPACE then
		hl.dispatch(hl.dsp.window.move({
			workspace = DASHBOARD_WORKSPACE,
			window = win,
			follow = false,
		}))
	end
	if win.floating then
		hl.dispatch(hl.dsp.window.float({ action = "unset", window = win }))
	end
end

hl.on("window.open", function(win)
	if window_mode then
		if hl_elena_on_open then
			hl_elena_on_open(win)
		end
		return
	end
	brave_app_to_floating(win)
	pin_dashboard(win)
end)

if not window_mode then
	hl.on("window.open_early", pin_dashboard)
	hl.on("window.title", pin_dashboard)
end
