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
	match = { class = "^(evo\\.github|evogithub)$" },
	float = true,
	no_anim = true,
	size = { 540, 520 },
	move = { "min(max(cursor_x - window_w * 0.5, 12), monitor_w - window_w - 12)", "monitor_h - window_h - 44" },
})

-- Shared Ghostty instance (quake console) opens GitHub as a normal window.
-- Class stays com.mitchellh.ghostty; the title is what marks the popout.
hl.window_rule({
	name = "evogithub-tui-popout-shared",
	match = {
		class = "^com\\.mitchellh\\.ghostty$",
		title = "^GitHub$",
	},
	float = true,
	no_anim = true,
	size = { 540, 520 },
	move = { "min(max(cursor_x - window_w * 0.5, 12), monitor_w - window_w - 12)", "monitor_h - window_h - 44" },
})

hl.window_rule({
	name = "opacity-media-players",
	match = { class = "^(mpv|imv|imv-dir)$" },
	opacity = "1 override 1 override",
})

hl.window_rule({
	name = "dashboard-no-initial-focus",
	match = {
		class = "^(evo\\.player|evo\\.dash|evo\\.top)$",
		title = "^(Dashboard|Evoplayer|Evotop)$",
	},
	no_initial_focus = true,
})

if not window_mode then
	hl.window_rule({
		name = "dashboard-workspace-10",
		match = {
			class = "^(evo\\.top|evo\\.dash|evo\\.player)$",
		},
		workspace = "10 silent",
		no_initial_focus = true,
	})
end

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
	local class = win.class or win.initial_class or ""
	local title = win.title or win.initial_title or ""
	if class == "evo.player" and title == "Evoplayer" then
		return true
	end
	if class == "evo.dash" and title == "Dashboard" then
		return true
	end
	if class == "evo.top" then
		return true
	end
	return false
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

local evogithub_popout_addr = nil
local evogithub_generation = 0
local evogithub_guard = false
local evogithub_drag_origin = nil

local evogithub_dismiss_path = (function()
	local runtime = os.getenv("XDG_RUNTIME_DIR")
	if runtime and runtime ~= "" then
		return runtime .. "/evogithub-dismissed"
	end
	return "/tmp/evogithub-dismissed"
end)()

local function monotonic_ms()
	local file = io.open("/proc/uptime", "r")
	if not file then
		return nil
	end
	local line = file:read("*l")
	file:close()
	local sec = line and tonumber(line:match("^(%d+%.?%d*)"))
	if not sec then
		return nil
	end
	return math.floor(sec * 1000 + 0.5)
end

local function record_evogithub_dismiss()
	local now_ms = monotonic_ms()
	if not now_ms then
		return
	end
	local file = io.open(evogithub_dismiss_path, "w")
	if not file then
		return
	end
	file:write(tostring(now_ms), "\n")
	file:close()
end

local function clear_evogithub_dismiss()
	os.remove(evogithub_dismiss_path)
end

local function is_evogithub_window(win)
	if not win then
		return false
	end
	local class = win.class or win.initial_class or ""
	if class == "evo.github" or class == "evogithub" then
		return true
	end
	if class ~= "com.mitchellh.ghostty" then
		return false
	end
	local title = win.title or ""
	local initial = win.initial_title or win.initialTitle or ""
	return title == "GitHub" or initial == "GitHub"
end

local function window_addr(win)
	if not win or not win.address then
		return nil
	end
	return tostring(win.address)
end

local function window_pos(win)
	if not win then
		return nil, nil
	end
	local at = win.at or {}
	return at.x or at[1], at.y or at[2]
end

local function is_evogithub_drag_moved(win)
	if not evogithub_drag_origin or not win then
		return false
	end
	if window_addr(win) ~= evogithub_drag_origin.addr then
		return false
	end
	local nx, ny = window_pos(win)
	if not nx or not ny then
		return false
	end
	return math.abs(nx - evogithub_drag_origin.x) > 3
		or math.abs(ny - evogithub_drag_origin.y) > 3
end

local function clear_evogithub_popout()
	evogithub_popout_addr = nil
	evogithub_guard = false
	evogithub_drag_origin = nil
	evogithub_generation = evogithub_generation + 1
end

local function track_evogithub_open(win)
	if not is_evogithub_window(win) then
		return false
	end
	local addr = window_addr(win)
	if not addr or not win.floating then
		return true
	end
	clear_evogithub_dismiss()
	evogithub_popout_addr = addr
	evogithub_generation = evogithub_generation + 1
	evogithub_guard = true
	local generation = evogithub_generation
	hl.timer(function()
		if generation ~= evogithub_generation then
			return
		end
		evogithub_guard = false
	end, { timeout = 250, type = "oneshot" })
	return true
end

local function dismiss_evogithub_if_blurred(active_win)
	if not evogithub_popout_addr or evogithub_guard then
		return
	end
	local active_addr = window_addr(active_win)
	if active_addr == evogithub_popout_addr then
		return
	end
	local win = hl.get_window("address:" .. evogithub_popout_addr)
	if not win or not win.mapped then
		clear_evogithub_popout()
		return
	end
	if not win.floating then
		clear_evogithub_popout()
		return
	end
	if is_evogithub_drag_moved(win) then
		return
	end
	clear_evogithub_popout()
	record_evogithub_dismiss()
	hl.dispatch(hl.dsp.window.close({ window = win }))
end

local function on_evogithub_closed(win)
	if not evogithub_popout_addr or not win then
		return
	end
	if window_addr(win) == evogithub_popout_addr then
		clear_evogithub_popout()
	end
end

for _, win in ipairs(hl.get_windows() or {}) do
	if win and win.mapped and win.floating and is_evogithub_window(win) then
		evogithub_popout_addr = window_addr(win)
		break
	end
end

hl.on("window.open", function(win)
	if track_evogithub_open(win) then
		return
	end
	if window_mode then
		if hl_elena_on_open then
			hl_elena_on_open(win)
		end
		return
	end
	brave_app_to_floating(win)
	pin_dashboard(win)
end)

hl.on("window.active", dismiss_evogithub_if_blurred)

hl.on("window.update_state", function(win, changes)
	if not evogithub_popout_addr or not win then
		return
	end
	if window_addr(win) ~= evogithub_popout_addr then
		return
	end
	if (changes and changes.float == false) or not win.floating then
		clear_evogithub_popout()
	end
end)

hl.on("workspace.active", function(ws)
	if not evogithub_popout_addr or evogithub_guard then
		return
	end
	local win = hl.get_window("address:" .. evogithub_popout_addr)
	if not win or not win.mapped or not win.floating then
		clear_evogithub_popout()
		return
	end
	if win.pinned or is_evogithub_drag_moved(win) then
		return
	end
	if ws and win.workspace and win.workspace.id ~= ws.id then
		clear_evogithub_popout()
		record_evogithub_dismiss()
		hl.dispatch(hl.dsp.window.close({ window = win }))
	end
end)

hl.on("window.close", on_evogithub_closed)
hl.on("window.destroy", on_evogithub_closed)

if not window_mode then
	-- When a floating TUI bar popout is Super-dragged and released, detach it straight into tiling.
	hl.bind("mouse:272", function()
		if not evogithub_popout_addr then
			evogithub_drag_origin = nil
			return
		end
		local win = hl.get_window("address:" .. evogithub_popout_addr)
		if not win or not win.mapped or not win.floating then
			evogithub_drag_origin = nil
			return
		end
		local x, y = window_pos(win)
		if x and y then
			evogithub_drag_origin = { addr = evogithub_popout_addr, x = x, y = y }
		else
			evogithub_drag_origin = nil
		end
	end, {
		non_consuming = true,
		ignore_mods = true,
		transparent = true,
	})

	hl.bind("mouse:272", function()
		local origin = evogithub_drag_origin
		evogithub_drag_origin = nil
		if not origin then
			return
		end
		hl.timer(function()
			if evogithub_popout_addr ~= origin.addr then
				return
			end
			local win = hl.get_window("address:" .. origin.addr)
			if not win or not win.mapped or not win.floating then
				return
			end
			local nx, ny = window_pos(win)
			if nx and ny and (math.abs(nx - origin.x) > 3 or math.abs(ny - origin.y) > 3) then
				clear_evogithub_popout()
				hl.dispatch(hl.dsp.window.float({ action = "unset", window = win }))
			end
		end, { timeout = 20, type = "oneshot" })
	end, {
		release = true,
		non_consuming = true,
		ignore_mods = true,
		transparent = true,
	})

	hl.on("window.open_early", pin_dashboard)
	hl.on("window.title", pin_dashboard)
end
