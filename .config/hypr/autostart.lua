local home = os.getenv("HOME") or ""
local evoshell_bin = os.getenv("EVOSHELL_BIN") or (home .. "/.local/lib/evoshell/bin")

local function primary_output()
	local fallback = "DP-1"
	local file = io.open(home .. "/.config/hypr-local/primary-output", "r")
	if not file then
		return fallback
	end
	local name = file:read("*l") or ""
	file:close()
	name = name:match("^%s*(.-)%s*$") or ""
	if name:match("^[%w%-]+$") then
		return name
	end
	return fallback
end

hl.on("hyprland.start", function()
	hl.exec_cmd("systemctl --user set-environment XCURSOR_THEME=Vimix-cursors XCURSOR_SIZE=24")
	hl.exec_cmd("systemctl --user start evoshell.service")
	hl.exec_cmd("bash -c 'sleep 5 && " .. evoshell_bin .. "/evo-panel-hypr restore-dashboards'")
	hl.exec_cmd("gnome-keyring-daemon --start --components=secrets")
	hl.exec_cmd("gsettings set org.gnome.desktop.wm.keybindings switch-input-source \"['XF86Keyboard']\"")
	-- Xwayland is not up yet at hyprland.start. Retry until the primary output
	-- is set, so games pick that mode. Override with ~/.config/hypr-local/primary-output.
	local primary = primary_output()
	hl.exec_cmd("bash -c 'for i in $(seq 1 15); do xrandr --output " .. primary .. " --primary 2>/dev/null && xrandr --query | grep -q \"" .. primary .. " connected primary\" && exit 0; sleep 1; done'")
	hl.dispatch(hl.dsp.exec_cmd(evoshell_bin .. "/evo-brave-launch", { workspace = "2" }))
	hl.dispatch(hl.dsp.exec_cmd("ghostty -e btop", { workspace = "10 silent" }))
	hl.exec_cmd("bash -c 'sleep 20 && systemctl --user cat cloudsync.service >/dev/null 2>&1 && systemctl --user start cloudsync.service'")
end)
