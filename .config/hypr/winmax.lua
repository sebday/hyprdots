-- Hybrid Windows-like window mode: maximize / minimize stay, new windows open
-- maximized, and restored windows tile to a 50% left or right half.

local window_mode = require("mode").window_mode

local saved_side = {}
local pending_open = {}
local last_geom = {}
local applying = {}
local pointer_down = false
local bind_down = false
local drag_moved = false
local window_dragged = false
local restored_for_drag = false
local press_x = nil
local press_y = nil
local press_key = nil
local press_was_max = false
local snap_retries = 0

local DIALOG_TITLE = "^(Rename.*|Open.*Files?|Save.*Files?|Save.*As|.*wants to save.*|.*wants to open.*|Export Image.*|Select.*|.*Sign in.*|File Operation Progress)$"

local function window_key(win)
	if not win or not win.address then
		return nil
	end
	return tostring(win.address)
end

local function geom_of(win)
	if not win then
		return nil
	end
	local at = win.at or {}
	local size = win.size or {}
	local x = at.x or at[1]
	local y = at.y or at[2]
	local w = size.x or size.w or size[1] or win.width
	local h = size.y or size.h or size[2] or win.height
	if not x or not y or not w or not h then
		return nil
	end
	return { x = x, y = y, w = w, h = h }
end

local function work_area_for(win)
	local mon = (win and win.monitor) or hl.get_active_monitor()
	if not mon then
		return nil
	end
	local res = mon.reserved or {}
	local left = res.left or 0
	local top = res.top or 0
	local right = res.right or 0
	local bottom = res.bottom or 0
	local mx = (mon.x or 0) + left
	local my = (mon.y or 0) + top
	local mw = (mon.width or 1920) - left - right
	local mh = (mon.height or 1080) - top - bottom
	return { x = mx, y = my, w = math.max(300, mw), h = math.max(200, mh) }
end

local function hyprbar_height(win)
	local cls = (win and win.class) or ""
	if cls == "org.quickshell" then
		return 0
	end
	return 28
end

local function half_geom(area, bar_h, side)
	local left_w = math.floor(area.w / 2)
	local right_w = area.w - left_w
	local h = math.max(200, area.h - bar_h)
	if side == "right" then
		return { x = area.x + left_w, y = area.y + bar_h, w = right_w, h = h }
	end
	return { x = area.x, y = area.y + bar_h, w = left_w, h = h }
end

local function max_geom(area, bar_h)
	return {
		x = area.x,
		y = area.y + bar_h,
		w = area.w,
		h = math.max(200, area.h - bar_h),
	}
end

local function near_rect(win, rect, tol)
	local g = geom_of(win)
	if not g or not rect then
		return false
	end
	tol = tol or 24
	return math.abs(g.x - rect.x) <= tol
		and math.abs(g.y - rect.y) <= tol
		and math.abs(g.w - rect.w) <= tol
		and math.abs(g.h - rect.h) <= tol
end

local function is_near_max(win, area, bar_h)
	return near_rect(win, max_geom(area, bar_h), 24)
end

local function is_max_size(win, area, bar_h)
	local g = geom_of(win)
	local rect = max_geom(area, bar_h)
	if not g or not rect then
		return false
	end
	return math.abs(g.w - rect.w) <= 24 and math.abs(g.h - rect.h) <= 24
end

local function current_half(win, area, bar_h)
	if near_rect(win, half_geom(area, bar_h, "left"), 28) then
		return "left"
	end
	if near_rect(win, half_geom(area, bar_h, "right"), 28) then
		return "right"
	end
	return nil
end

local function title_of(win)
	return (win and win.title) or ""
end

local function class_of(win)
	return (win and win.class) or ""
end

local function has_floating_tag(win)
	local tags = win and win.tags
	if type(tags) == "string" then
		return tags:find("floating-window", 1, true) ~= nil
	end
	if type(tags) == "table" then
		for _, tag in pairs(tags) do
			if tag == "floating-window" then
				return true
			end
		end
	end
	return false
end

local function is_small_popup(win)
	local g = geom_of(win)
	if not g then
		return false
	end
	return g.w > 0 and g.h > 0 and g.w <= 700 and g.h <= 500
end

function hl_elena_is_managed(win)
	if not win or not win.mapped then
		return false
	end
	if win.workspace and win.workspace.name == "special:minimized" then
		return false
	end
	local class = class_of(win)
	local title = title_of(win)
	if class == "org.quickshell" or class == "xdg-desktop-portal-gtk" then
		return false
	end
	if class:match("^TUI%.float") or class:match("floating%-window") then
		return false
	end
	if title == "Calculator" or title:match(DIALOG_TITLE) then
		return false
	end
	if has_floating_tag(win) then
		return false
	end
	if is_small_popup(win) then
		return false
	end
	return class ~= ""
end

local function apply_rect(win, rect)
	local key = window_key(win)
	if not win or not rect or not key then
		return
	end
	applying[key] = true
	if not win.floating then
		hl.dispatch(hl.dsp.window.float({ action = "set", window = win }))
	end
	hl.dispatch(hl.dsp.window.resize({
		x = rect.w,
		y = rect.h,
		relative = false,
		window = win,
	}))
	hl.dispatch(hl.dsp.window.move({
		x = rect.x,
		y = rect.y,
		relative = false,
		window = win,
	}))
	hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = win }))
	hl.timer(function()
		applying[key] = nil
	end, { timeout = 120, type = "oneshot" })
end

local function occupied_sides(win)
	local taken = { left = false, right = false }
	local ws = win and win.workspace
	if not ws or not ws.id then
		return taken
	end
	local wins = hl.get_workspace_windows(ws.id) or {}
	for _, other in ipairs(wins) do
		if other and other.address ~= win.address and hl_elena_is_managed(other) then
			local area = work_area_for(other)
			if area then
				local side = current_half(other, area, hyprbar_height(other))
				if side then
					taken[side] = true
				end
			end
		end
	end
	return taken
end

local function pick_side(win, prefer_center)
	local key = window_key(win)
	local remembered = key and saved_side[key]
	if prefer_center then
		local area = work_area_for(win)
		local g = geom_of(win)
		if area and g then
			local mid = area.x + area.w / 2
			if (g.x + g.w / 2) >= mid then
				return "right"
			end
			return "left"
		end
	end
	local taken = occupied_sides(win)
	if remembered == "left" and not taken.left then
		return "left"
	end
	if remembered == "right" and not taken.right then
		return "right"
	end
	if not taken.left then
		return "left"
	end
	if not taken.right then
		return "right"
	end
	local cursor = hl.get_cursor_pos and hl.get_cursor_pos() or nil
	local area = work_area_for(win)
	if cursor and area and cursor.x >= (area.x + area.w / 2) then
		return "right"
	end
	return remembered or "left"
end

function hl_elena_clear_max(win)
	local key = window_key(win)
	if not key then
		return
	end
	saved_side[key] = nil
	pending_open[key] = nil
	last_geom[key] = nil
	applying[key] = nil
end

function hl_elena_snap(win, side)
	win = win or hl.get_active_window()
	if not win or not win.address then
		return
	end
	if side ~= "right" then
		side = "left"
	end
	local area = work_area_for(win)
	if not area then
		return
	end
	local key = window_key(win)
	saved_side[key] = side
	apply_rect(win, half_geom(area, hyprbar_height(win), side))
end

function hl_elena_set_max(win)
	win = win or hl.get_active_window()
	if not win or not win.address then
		return
	end
	local area = work_area_for(win)
	if not area then
		return
	end
	local bar_h = hyprbar_height(win)
	local key = window_key(win)
	local side = current_half(win, area, bar_h)
	if side then
		saved_side[key] = side
	end
	apply_rect(win, max_geom(area, bar_h))
	hl_elena_raise_window(win)
end

function hl_elena_raise_window(win)
	if not win or not win.address then
		return
	end
	if class_of(win) == "org.quickshell" then
		return
	end
	hl.dispatch(hl.dsp.focus({ window = win }))
	hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = win }))
	-- bring_to_top takes no window argument. After focus, it lifts this window.
	hl.dispatch(hl.dsp.window.bring_to_top())
end

function hl_elena_toggle_max(win)
	win = win or hl.get_active_window()
	if not win or not win.address then
		return
	end
	local area = work_area_for(win)
	if not area then
		return
	end
	local bar_h = hyprbar_height(win)
	if is_near_max(win, area, bar_h) then
		hl_elena_snap(win, pick_side(win, false))
		return
	end
	hl_elena_set_max(win)
end

function hl_elena_on_open(win)
	if not window_mode or not win then
		return
	end
	local key = window_key(win)
	if key then
		pending_open[key] = true
	end
	-- Schedule placement first so a raise error cannot skip maximize.
	hl.timer(function()
		if key then
			pending_open[key] = nil
		end
		if not win.mapped then
			return
		end
		if hl_elena_is_managed(win) then
			hl_elena_set_max(win)
		else
			hl_elena_raise_window(win)
		end
	end, { timeout = 90, type = "oneshot" })
	-- Raise immediately. follow_mouse can leave focus on the window under the
	-- cursor, and a later bring_to_top() then lifts that old window.
	hl_elena_raise_window(win)
end

local function geom_changed(win)
	local key = window_key(win)
	local g = geom_of(win)
	if not key or not g then
		return false
	end
	local prev = last_geom[key]
	last_geom[key] = g
	if not prev then
		return true
	end
	return math.abs(prev.x - g.x) > 2
		or math.abs(prev.y - g.y) > 2
		or math.abs(prev.w - g.w) > 2
		or math.abs(prev.h - g.h) > 2
end

local function cursor_xy()
	local cursor = hl.get_cursor_pos and hl.get_cursor_pos() or nil
	if not cursor then
		return nil, nil
	end
	return cursor.x, cursor.y
end

local function window_by_key(key)
	if not key then
		return nil
	end
	return hl.get_window("address:" .. key)
end

local function restore_drag_window(win)
	local area = work_area_for(win)
	local g = geom_of(win)
	local cursor = hl.get_cursor_pos and hl.get_cursor_pos() or nil
	if not area or not g or not cursor then
		return
	end
	local bar_h = hyprbar_height(win)
	local rect = half_geom(area, bar_h, "left")
	local rel = 0.5
	if g.w > 1 then
		rel = (cursor.x - g.x) / g.w
	end
	if rel < 0.08 then
		rel = 0.08
	elseif rel > 0.92 then
		rel = 0.92
	end
	local x = math.floor(cursor.x - rel * rect.w + 0.5)
	local min_x = area.x - math.floor(rect.w * 0.35)
	local max_x = area.x + area.w - math.floor(rect.w * 0.65)
	if x < min_x then
		x = min_x
	elseif x > max_x then
		x = max_x
	end
	apply_rect(win, {
		x = x,
		y = area.y + bar_h,
		w = rect.w,
		h = rect.h,
	})
end

local on_pointer_press
local on_pointer_release
local sync_pointer

local function note_drag_motion()
	sync_pointer()
	if not pointer_down then
		return
	end
	local x, y = cursor_xy()
	if x and press_x and (math.abs(x - press_x) > 6 or math.abs(y - (press_y or y)) > 6) then
		drag_moved = true
	end
	if drag_moved then
		local active = hl.get_active_window()
		if active and hl_elena_is_managed(active) then
			press_key = window_key(active)
			local key = press_key
			local g = geom_of(active)
			local prev = key and last_geom[key]
			if prev and g and (
				math.abs(prev.x - g.x) > 2
				or math.abs(prev.y - g.y) > 2
				or math.abs(prev.w - g.w) > 2
				or math.abs(prev.h - g.h) > 2
			) then
				window_dragged = true
			end
		end
	end
	if not drag_moved or not press_was_max or restored_for_drag or not window_dragged then
		return
	end
	local win = window_by_key(press_key) or hl.get_active_window()
	if not win or not hl_elena_is_managed(win) then
		return
	end
	local area = work_area_for(win)
	if not area or not is_max_size(win, area, hyprbar_height(win)) then
		restored_for_drag = true
		return
	end
	restore_drag_window(win)
	restored_for_drag = true
end

local function snap_dragged_window()
	if pointer_down then
		return
	end
	local win = window_by_key(press_key) or hl.get_active_window()
	if not win or not win.mapped or not hl_elena_is_managed(win) then
		press_key = nil
		return
	end
	local key = window_key(win)
	if key and (pending_open[key] or applying[key]) then
		if snap_retries < 8 then
			snap_retries = snap_retries + 1
			hl.timer(snap_dragged_window, { timeout = 40, type = "oneshot" })
		end
		return
	end
	snap_retries = 0
	press_key = nil
	local area = work_area_for(win)
	if not area then
		return
	end
	local bar_h = hyprbar_height(win)
	if is_near_max(win, area, bar_h) then
		return
	end
	hl_elena_snap(win, pick_side(win, true))
end

local bar_down = false
local bar_pointer_path = (function()
	local runtime = os.getenv("XDG_RUNTIME_DIR")
	if not runtime or runtime == "" then
		return nil
	end
	return runtime .. "/hyprbars-pointer"
end)()

local function bar_pointer_down()
	if not bar_pointer_path then
		return bar_down
	end
	local file = io.open(bar_pointer_path, "r")
	if not file then
		return bar_down
	end
	local line = file:read("*l")
	file:close()
	if line == "1" then
		bar_down = true
	elseif line == "0" then
		bar_down = false
	end
	return bar_down
end

sync_pointer = function()
	local down = bind_down or bar_pointer_down()
	if down and not pointer_down then
		on_pointer_press()
	elseif not down and pointer_down then
		on_pointer_release()
	end
end

on_pointer_press = function()
	pointer_down = true
	drag_moved = false
	window_dragged = false
	restored_for_drag = false
	press_x, press_y = cursor_xy()
	local win = hl.get_active_window()
	press_key = window_key(win)
	press_was_max = false
	if win and hl_elena_is_managed(win) then
		local area = work_area_for(win)
		if area and is_near_max(win, area, hyprbar_height(win)) then
			press_was_max = true
		end
	end
end

on_pointer_release = function()
	local should_snap = pointer_down and window_dragged
	pointer_down = false
	if should_snap then
		snap_retries = 0
		hl.timer(snap_dragged_window, { timeout = 40, type = "oneshot" })
	else
		press_key = nil
	end
	drag_moved = false
	window_dragged = false
	restored_for_drag = false
	press_was_max = false
end

function hl_elena_drag_active()
	return pointer_down
end

local function settle_windows()
	if not window_mode then
		return
	end
	note_drag_motion()
	local wins = hl.get_windows() or {}
	for _, win in ipairs(wins) do
		local key = window_key(win)
		if key and not pending_open[key] and not applying[key] and hl_elena_is_managed(win) then
			if pointer_down then
				-- Keep following the pointer. Snap only after the button is released.
				local had_geom = last_geom[key] ~= nil
				if geom_changed(win) and had_geom then
					window_dragged = true
				end
			elseif geom_changed(win) then
				-- Still moving or resizing; wait until the geometry is stable.
			else
				local area = work_area_for(win)
				if area then
					local bar_h = hyprbar_height(win)
					if is_near_max(win, area, bar_h) then
						-- Maximized windows stay put.
					else
						local side = current_half(win, area, bar_h)
						if side then
							saved_side[key] = side
						else
							hl_elena_snap(win, pick_side(win, true))
						end
					end
				end
			end
		end
	end
end

local function clear_blocking_fullscreen(ws_id, target_win)
	local wins = hl.get_workspace_windows(ws_id) or {}
	for _, other in ipairs(wins) do
		if other and other.address ~= target_win.address and other.fullscreen and other.fullscreen ~= 0 then
			hl.dispatch(hl.dsp.window.fullscreen({ mode = "fullscreen", action = "unset", window = other }))
			hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "unset", window = other }))
		end
	end
end

function hl_elena_focus_window(addr)
	if not addr or addr == "" then
		return
	end
	local win = hl.get_window(addr)
	if not win then
		return
	end
	local ws = hl.get_active_workspace()
	local ws_id = (ws and ws.id and ws.id > 0) and ws.id or 1
	if win.workspace and win.workspace.name == "special:minimized" then
		hl.dispatch(hl.dsp.window.move({ workspace = ws_id, window = win, follow = false }))
	elseif win.workspace and win.workspace.id and win.workspace.id > 0 then
		ws_id = win.workspace.id
	end
	clear_blocking_fullscreen(ws_id, win)
	hl.dispatch(hl.dsp.focus({ window = win }))
	hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = win }))
	hl.dispatch(hl.dsp.window.bring_to_top())
end

function hl_elena_minimize_window(addr)
	if not addr or addr == "" then
		return
	end
	local win = hl.get_window(addr)
	if not win then
		return
	end
	hl.dispatch(hl.dsp.window.move({ workspace = "special:minimized", window = win, follow = false }))
end

function hl_elena_cycle_windows(prev)
	local ws = hl.get_active_workspace()
	local ws_id = (ws and ws.id and ws.id > 0) and ws.id or 1
	local wins = {}
	for _, win in ipairs(hl.get_windows() or {}) do
		if win and win.mapped and (win.class or "") ~= "org.quickshell" then
			local ws_name = win.workspace and win.workspace.name or ""
			local win_ws = win.workspace and win.workspace.id
			if ws_name == "special:minimized" or win_ws == ws_id then
				wins[#wins + 1] = win
			end
		end
	end
	if #wins == 0 then
		return
	end
	-- Stable order so each press visits every window. Sorting by focus
	-- history reshuffles after every focus and ping-pongs the last two.
	table.sort(wins, function(a, b)
		local a_min = (a.workspace and a.workspace.name == "special:minimized") and 1 or 0
		local b_min = (b.workspace and b.workspace.name == "special:minimized") and 1 or 0
		if a_min ~= b_min then
			return a_min < b_min
		end
		local ag = geom_of(a) or { x = 0, y = 0 }
		local bg = geom_of(b) or { x = 0, y = 0 }
		if ag.x ~= bg.x then
			return ag.x < bg.x
		end
		if ag.y ~= bg.y then
			return ag.y < bg.y
		end
		local a_id = a.stable_id
		local b_id = b.stable_id
		if type(a_id) == "number" and type(b_id) == "number" and a_id ~= b_id then
			return a_id < b_id
		end
		return tostring(a.address or "") < tostring(b.address or "")
	end)
	local active = hl.get_active_window()
	local idx = 1
	if active and active.address then
		for i, win in ipairs(wins) do
			if win.address == active.address then
				idx = i
				break
			end
		end
	end
	local next_idx = prev and (idx - 1) or (idx + 1)
	if next_idx < 1 then
		next_idx = #wins
	elseif next_idx > #wins then
		next_idx = 1
	end
	local target = wins[next_idx]
	if target and target.address then
		hl_elena_focus_window("address:" .. tostring(target.address))
	end
end

function hl_elena_taskbar_click(addr)
	if not addr or addr == "" then
		return
	end
	local win = hl.get_window(addr)
	if not win then
		return
	end
	local is_min = win.workspace and win.workspace.name == "special:minimized"
	if is_min then
		hl_elena_focus_window(addr)
		return
	end
	local active = hl.get_active_window()
	if active and active.address == win.address then
		hl_elena_minimize_window(addr)
		return
	end
	hl_elena_focus_window(addr)
end

hl.on("window.destroy", function(win)
	hl_elena_clear_max(win)
end)

if window_mode then
	-- Track the left button without taking the click. is_key_down cannot read mouse buttons.
	-- hyprbars swallows title-bar clicks, so those presses are reported in $XDG_RUNTIME_DIR/hyprbars-pointer.
	hl.bind("mouse:272", function()
		bind_down = true
		sync_pointer()
	end, {
		non_consuming = true,
		ignore_mods = true,
		transparent = true,
	})
	hl.bind("mouse:272", function()
		bind_down = false
		sync_pointer()
	end, {
		release = true,
		non_consuming = true,
		ignore_mods = true,
		transparent = true,
	})

	hl.timer(settle_windows, { timeout = 140, type = "repeat" })
	hl.timer(note_drag_motion, { timeout = 40, type = "repeat" })
end
