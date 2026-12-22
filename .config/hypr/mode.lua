-- Reads per-user windowMode flag from ~/.config/evoshell/hypr-looks.json.
-- Default is false (tiling mode); true enables floating Windows 10-like mode.

local home = os.getenv("HOME") or ""
local path = (os.getenv("EVOSHELL_CONFIG") or (home .. "/.config/evoshell")) .. "/hypr-looks.json"

local function read_window_mode()
	local f = io.open(path, "r")
	if not f then
		return false
	end
	local text = f:read("*a") or ""
	f:close()
	return text:match('"windowMode"%s*:%s*true') ~= nil
end

return {
	window_mode = read_window_mode(),
}
