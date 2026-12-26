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

local window_mode = require("mode").window_mode

hl.on("hyprland.start", function()
	hl.exec_cmd("systemctl --user set-environment XCURSOR_THEME=Vimix-cursors XCURSOR_SIZE=24")
	hl.exec_cmd("systemctl --user start evoshell.service")
	hl.exec_cmd("systemctl --user start evobar.service")
	hl.exec_cmd("systemctl --user start evo-overlays.service")
	-- logind powers off on the power button unless the session holds this lock.
	-- The XF86PowerOff bind then opens the evoshell power menu instead.
	hl.exec_cmd("systemd-inhibit --what=handle-power-key --who=hyprland --why=power-menu --mode=block sleep infinity")
	if not window_mode then
		hl.exec_cmd("bash -c 'sleep 3 && " .. evoshell_bin .. "/evodash open && " .. evoshell_bin .. "/evoplayer open'")
	end
	hl.exec_cmd("gnome-keyring-daemon --start --components=secrets")
	hl.exec_cmd("gsettings set org.gnome.desktop.wm.keybindings switch-input-source \"['XF86Keyboard']\"")
	-- Xwayland is not up yet at hyprland.start. Retry until the primary output
	-- is set, so games pick that mode. Override with ~/.config/hypr-local/primary-output.
	local primary = primary_output()
	hl.exec_cmd("bash -c 'for i in $(seq 1 15); do xrandr --output " .. primary .. " --primary 2>/dev/null && xrandr --query | grep -q \"" .. primary .. " connected primary\" && exit 0; sleep 1; done'")
	if not window_mode then
		hl.dispatch(hl.dsp.exec_cmd(evoshell_bin .. "/evo-brave-launch", { workspace = "2" }))
		hl.exec_cmd("bash -c 'sleep 3 && " .. evoshell_bin .. "/evotop open'")
		hl.exec_cmd("bash -c 'sleep 20 && systemctl --user cat evosync.service >/dev/null 2>&1 && systemctl --user start evosync.service'")
	end
end)
