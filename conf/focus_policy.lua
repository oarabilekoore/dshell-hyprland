-- Per-layout pointer focus policy for Hyprland (managed from Quickshell Settings > Mouse & Touchpad).
--
-- input:follow_mouse is global in Hyprland, so this module switches it at runtime:
--   - Tiled layouts (Dwindle / Master / Scrolling): `tiled` mode (default: hover).
--   - Floating layout, pointer over a snapped / tiled window: `floating_tiled` mode (default: hover).
--   - Floating layout, pointer over a free (non-tiled) floating window: `floating_free` mode (default: loose).
--
-- Modes: "hover" = focus follows mouse (follow_mouse 1), "loose" = pointer hover without stealing
-- keyboard focus, click to focus (follow_mouse 2), "click" = click to focus only (follow_mouse 0).

local F = {}

local MODES = { click = 0, hover = 1, loose = 2 }
local DEFAULTS = { tiled = "hover", floating_tiled = "hover", floating_free = "loose" }

local cfg = { tiled = DEFAULTS.tiled, floating_tiled = DEFAULTS.floating_tiled, floating_free = DEFAULTS.floating_free }
local L = nil
local helpers = {}
local current_value = nil
local last_floating_state = nil -- "tiled" | "free"
local poll_timer = nil
local last_cx, last_cy = nil, nil
local CFG_PATH = nil

local function valid_mode(m)
	m = tostring(m or "")
	return MODES[m] ~= nil and m or nil
end

local function vec2(v)
	if type(v) ~= "table" then
		return nil, nil
	end
	return tonumber(v.x or v[1]), tonumber(v.y or v[2])
end

local function apply_value(value)
	if value == nil or current_value == value then
		return
	end
	current_value = value
	pcall(hl.config, { input = { follow_mouse = value } })
end

local function same_ws(a, b)
	if not a or not b then
		return false
	end
	return helpers.ws_key(a) == helpers.ws_key(b)
end

local function contains(win, cx, cy)
	local x, y = vec2(win.at)
	local w, h = vec2(win.size)
	if not x or not y or not w or not h then
		return false
	end
	return cx >= x and cy >= y and cx < x + w and cy < y + h
end

local function is_tiled_window(win)
	local key = helpers.win_key(win)
	if key and L and L.is_window_snapped and L.is_window_snapped(key) then
		return true
	end
	-- Windows explicitly un-floated on a floating workspace behave as tiled.
	return not win.floating
end

-- Detects whether the floating workspace is currently in a "tiled" (snapped) or "free" state,
-- based on the window under the pointer (falls back to the workspace's overall state).
local function floating_state(ws)
	local wins = hl.get_workspace_windows(ws) or {}
	local cur = hl.get_cursor_pos()
	local cx, cy = vec2(cur)
	if cx and cy then
		local active = hl.get_active_window()
		if active and active.mapped and same_ws(active.workspace, ws) and contains(active, cx, cy) then
			return is_tiled_window(active) and "tiled" or "free"
		end
		local hit_tiled, hit_free = false, false
		for _, win in ipairs(wins) do
			if win.mapped and contains(win, cx, cy) then
				if is_tiled_window(win) then
					hit_tiled = true
				else
					hit_free = true
				end
			end
		end
		-- Overlap of a free window above a snapped one: prefer the safer free (loose) policy.
		if hit_free then
			return "free"
		end
		if hit_tiled then
			return "tiled"
		end
	end
	if last_floating_state then
		return last_floating_state
	end
	-- Pointer over the desktop: whole workspace tiled (all snapped) => tiled, otherwise free.
	local any, all_tiled = false, true
	for _, win in ipairs(wins) do
		if win.mapped then
			any = true
			if not is_tiled_window(win) then
				all_tiled = false
				break
			end
		end
	end
	return (any and all_tiled) and "tiled" or "free"
end

local function active_is_floating()
	local ws = hl.get_active_workspace()
	return ws, (ws and helpers.workspace_is_floating(ws)) or false
end

local function evaluate(force)
	local ws, is_float = active_is_floating()
	if not ws then
		return
	end
	if not is_float then
		last_floating_state = nil
		apply_value(MODES[cfg.tiled])
		return
	end
	local cur = hl.get_cursor_pos()
	local cx, cy = vec2(cur)
	if not force and cx == last_cx and cy == last_cy and last_floating_state ~= nil then
		return
	end
	last_cx, last_cy = cx, cy
	local state = floating_state(ws)
	last_floating_state = state
	apply_value(MODES[state == "tiled" and cfg.floating_tiled or cfg.floating_free])
end

local function sync_timer()
	if not poll_timer then
		return
	end
	local _, is_float = active_is_floating()
	local needs_poll = is_float and cfg.floating_tiled ~= cfg.floating_free
	poll_timer:set_enabled(needs_poll and true or false)
end

function F.refresh(reset)
	if reset then
		current_value = nil
		last_floating_state = nil
	end
	last_cx, last_cy = nil, nil
	evaluate(true)
	sync_timer()
end

local function save_cfg()
	if not CFG_PATH then
		return
	end
	local f = io.open(CFG_PATH .. ".tmp", "w")
	if not f then
		return
	end
	f:write(string.format(
		"return { tiled = %q, floating_tiled = %q, floating_free = %q }\n",
		cfg.tiled, cfg.floating_tiled, cfg.floating_free
	))
	f:close()
	os.rename(CFG_PATH .. ".tmp", CFG_PATH)
end

local function load_cfg()
	if not CFG_PATH then
		return
	end
	local loader = loadfile(CFG_PATH, "t", {})
	if not loader then
		return
	end
	local ok, data = pcall(loader)
	if ok and type(data) == "table" then
		cfg.tiled = valid_mode(data.tiled) or cfg.tiled
		cfg.floating_tiled = valid_mode(data.floating_tiled) or cfg.floating_tiled
		cfg.floating_free = valid_mode(data.floating_free) or cfg.floating_free
	end
end

function F.configure(opts)
	if type(opts) ~= "table" then
		return
	end
	local changed = false
	for _, k in ipairs({ "tiled", "floating_tiled", "floating_free" }) do
		local m = valid_mode(opts[k])
		if m and cfg[k] ~= m then
			cfg[k] = m
			changed = true
		end
	end
	if changed then
		save_cfg()
	end
	F.refresh(true)
end

function F.get_config()
	return { tiled = cfg.tiled, floating_tiled = cfg.floating_tiled, floating_free = cfg.floating_free }
end

function F.init(layout_module, h)
	L = layout_module
	helpers = h or {}
	if h and h.state_dir then
		CFG_PATH = h.state_dir .. "/hypr_focus_policy.lua"
	end
	load_cfg()

	poll_timer = hl.timer(function()
		evaluate(false)
	end, { timeout = 90, type = "repeat" })
	poll_timer:set_enabled(false)

	local function on_change()
		last_floating_state = nil
		F.refresh(false)
	end
	hl.on("workspace.active", on_change)
	hl.on("monitor.focused", on_change)
	hl.on("window.active", function()
		evaluate(true)
	end)
	hl.on("window.open", on_change)
	hl.on("window.close", on_change)
	hl.on("window.update_state", function()
		evaluate(true)
	end)
	-- Config reloads re-apply follow_mouse from config files; re-assert the policy afterwards.
	hl.on("config.reloaded", function()
		hl.timer(function()
			F.refresh(true)
		end, { timeout = 80, type = "oneshot" })
	end)
	hl.on("hyprland.start", function()
		hl.timer(function()
			F.refresh(true)
		end, { timeout = 120, type = "oneshot" })
	end)

	L.configure_focus = F.configure
	L.get_focus_config = F.get_config
	L.refresh_focus_policy = function()
		F.refresh(false)
	end

	F.refresh(true)
end

return F
