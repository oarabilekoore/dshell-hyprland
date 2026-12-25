-- Custom floating workspace layout (`lua:floating`) for Hyprland 0.57+.
-- Registers a native Hyprland Lua layout so `lua:floating` works everywhere:
-- per-workspace rules, `general.layout`, `SUPER+M` cycling, and Quickshell's LayoutModule/Settings.
--
-- Behavior:
-- - Entering `lua:floating` automatically floats tiled windows on that workspace
--   with clean centered/cascaded geometry (preserving already-floating windows).
-- - New windows opened on (or moved into) a `lua:floating` workspace auto-float.
-- - Leaving `lua:floating` (or moving an auto-floated window to a tiled workspace)
--   cleanly retiles only the windows that were auto-floated by this layout,
--   leaving permanently/manually floating windows (PiP, dialogs, etc.) untouched.
-- - If you explicitly un-float a window on a `lua:floating` workspace, it is respected
--   and placed cleanly by `recalculate(ctx)` without fighting your toggle.

-- - Minimization moves windows silently to `special:minimized` and restores them
--   into the active workspace when selected (e.g. via SUPER+Tab WindowSwitcher).

local M = {}

M.LAYOUT_SHORT = "floating"
M.LAYOUT_NAME = "lua:floating"
M.MINIMIZED_WS = "special:minimized"

local auto_floated = {}
local saved_floating_layouts = {}
local manually_tiled = {}
local internal_toggling = {}
local cascade_index = {}
local pending_ws_timers = {}
local minimized_stack = {}
local minimized_geom = {}
local floating_workspaces = {}
local workspace_layouts = {} -- explicit per-workspace overrides; absent = "Same as Default"
local pinned_layouts = {} -- overrides chosen in Settings (survive Default Layout changes)
local tracked_default_layout = nil -- last seen general.layout, for auto-applying default changes
local applying_default_layout = false
local ruled_names = {} -- workspace names that received a runtime workspace_rule this session
local app_float_sizes = {}
local win_float_sizes = {}
local state_restored = false
local save_debounce_timer = nil

local function resolve_state_path()
	local home = os.getenv("HOME") or ""
	if home ~= "" then
		local dir = home .. "/.local/state/quickshell"
		os.execute('mkdir -p "' .. dir .. '" >/dev/null 2>&1')
		return dir .. "/hypr_floating_state.lua"
	end
	return (os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/hypr_floating_state.lua"
end

local STATE_PATH = resolve_state_path()
local LEGACY_STATE_PATH = (os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/hypr_floating_state.lua"

local function lua_quote(s)
	return string.format("%q", tostring(s or ""))
end

local function app_key(win)
	if not win then
		return nil
	end
	local raw = tostring(win.initial_class or win.class or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
	if raw == "" then
		return nil
	end
	return raw
end

local function save_state(force)
	-- Never clobber persisted state before initial restore finishes after Hyprland/config reload.
	if not state_restored and not force then
		return
	end
	local lines = { "return {" }
	lines[#lines + 1] = "\tworkspace_layouts = {"
	for ws_name, layout in pairs(workspace_layouts) do
		if type(ws_name) == "string" and ws_name ~= "" and layout ~= nil then
			lines[#lines + 1] = string.format(
				"\t\t[%s] = %s,",
				lua_quote(ws_name),
				lua_quote(layout)
			)
		end
	end
	lines[#lines + 1] = "\t},"
	lines[#lines + 1] = "\tpinned_layouts = {"
	for ws_name, on in pairs(pinned_layouts) do
		if on and type(ws_name) == "string" and ws_name ~= "" and workspace_layouts[ws_name] ~= nil then
			lines[#lines + 1] = "\t\t[" .. lua_quote(ws_name) .. "] = true,"
		end
	end
	lines[#lines + 1] = "\t},"
	lines[#lines + 1] = "\tfloating_workspaces = {"
	for ws_name, on in pairs(floating_workspaces) do
		if on and type(ws_name) == "string" and ws_name ~= "" then
			lines[#lines + 1] = "\t\t[" .. lua_quote(ws_name) .. "] = true,"
		end
	end
	lines[#lines + 1] = "\t},"
	lines[#lines + 1] = "\tauto_floated = {"
	for k, on in pairs(auto_floated) do
		if on and type(k) == "string" and k ~= "" then
			lines[#lines + 1] = "\t\t[" .. lua_quote(k) .. "] = true,"
		end
	end
	lines[#lines + 1] = "\t},"
	lines[#lines + 1] = "\tapp_float_sizes = {"
	for akey, sz in pairs(app_float_sizes) do
		if type(akey) == "string" and akey ~= "" and type(sz) == "table" and tonumber(sz.w) and tonumber(sz.h) then
			lines[#lines + 1] = string.format(
				"\t\t[%s] = { w = %d, h = %d },",
				lua_quote(akey),
				math.floor(tonumber(sz.w)),
				math.floor(tonumber(sz.h))
			)
		end
	end
	lines[#lines + 1] = "\t},"
	lines[#lines + 1] = "\twin_float_sizes = {"
	for k, sz in pairs(win_float_sizes) do
		if type(k) == "string" and k ~= "" and type(sz) == "table" and tonumber(sz.w) and tonumber(sz.h) then
			lines[#lines + 1] = string.format(
				"\t\t[%s] = { w = %d, h = %d },",
				lua_quote(k),
				math.floor(tonumber(sz.w)),
				math.floor(tonumber(sz.h))
			)
		end
	end
	lines[#lines + 1] = "\t},"
	lines[#lines + 1] = "\tminimized_stack = {"
	for _, k in ipairs(minimized_stack) do
		if type(k) == "string" and k ~= "" then
			lines[#lines + 1] = "\t\t" .. lua_quote(k) .. ","
		end
	end
	lines[#lines + 1] = "\t},"
	if M._serialize_snap_state then
		local snap_chunk = M._serialize_snap_state()
		if type(snap_chunk) == "string" and snap_chunk ~= "" then
			lines[#lines + 1] = "\tsnap = " .. snap_chunk .. ","
		end
	end
	lines[#lines + 1] = "}"

	local tmp = STATE_PATH .. ".tmp"
	local f = io.open(tmp, "w")
	if not f then
		return
	end
	f:write(table.concat(lines, "\n") .. "\n")
	f:close()
	os.rename(tmp, STATE_PATH)
end

local function schedule_save_state()
	if not state_restored then
		return
	end
	if save_debounce_timer then
		return
	end
	save_debounce_timer = hl.timer(function()
		save_debounce_timer = nil
		save_state()
	end, { timeout = 350, type = "oneshot" })
end

M._save_state = save_state
M._schedule_save_state = schedule_save_state

M.DWINDLE_LAYOUT = "dwindle"
M.MASTER_LAYOUT = "master"
M.SCROLLING_LAYOUT = "scrolling"
M.LAYOUT_CYCLE = {
	M.DWINDLE_LAYOUT,
	M.MASTER_LAYOUT,
	M.SCROLLING_LAYOUT,
	M.LAYOUT_NAME,
}
M.SUPPORTED_LAYOUTS = {
	M.DWINDLE_LAYOUT,
	M.MASTER_LAYOUT,
	M.SCROLLING_LAYOUT,
	M.LAYOUT_NAME,
}

function M.canonical(name)
	local s = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
	if s == M.DWINDLE_LAYOUT then
		return M.DWINDLE_LAYOUT
	elseif s == M.MASTER_LAYOUT then
		return M.MASTER_LAYOUT
	elseif s == M.SCROLLING_LAYOUT then
		return M.SCROLLING_LAYOUT
	elseif s == M.LAYOUT_SHORT or s == M.LAYOUT_NAME then
		return M.LAYOUT_NAME
	end
	return nil
end

function M.normalize(name)
	return M.canonical(name) or M.SCROLLING_LAYOUT
end

function M.next_layout(current, step)
	local cur = M.canonical(current) or M.SCROLLING_LAYOUT
	local idx = 1
	for i, layout in ipairs(M.LAYOUT_CYCLE) do
		if layout == cur then
			idx = i
			break
		end
	end
	step = tonumber(step) or 1
	local n = #M.LAYOUT_CYCLE
	local next_idx = ((idx - 1 + step) % n + n) % n + 1
	return M.LAYOUT_CYCLE[next_idx]
end

function M.is_scrolling(name)
	return M.canonical(name) == M.SCROLLING_LAYOUT
end

function M.is_floating(name)
	return M.canonical(name) == M.LAYOUT_NAME
end

local function ws_key(ws)
	if not ws then
		return nil
	end
	return tostring(ws.addressable_name or ws.id or ws.name or "")
end

local function win_key(win)
	if not win or not win.address then
		return nil
	end
	return tostring(win.address)
end

local function get_window_by_key(key)
	if not key or tostring(key) == "" then
		return nil
	end
	local s = tostring(key)
	if s:sub(1, 8) ~= "address:" then
		s = "address:" .. s
	end
	return hl.get_window(s)
end

local function workspace_is_floating(ws)
	if not ws then
		return false
	end
	local canon = M.canonical(ws.tiled_layout)
	if canon ~= nil then
		return canon == M.LAYOUT_NAME
	end
	local name = ws.addressable_name
	if name and floating_workspaces[name] then
		return true
	end
	return false
end

M.is_workspace_floating = workspace_is_floating

function M.is_active_floating()
	return workspace_is_floating(hl.get_active_workspace())
end

local function is_minimized_workspace(ws)
	if not ws then
		return false
	end
	local name = tostring(ws.name or ws.addressable_name or "")
	return name == M.MINIMIZED_WS
end

local function is_special_ws_name(ws_name)
	if type(ws_name) ~= "string" then
		return false
	end
	return ws_name == M.MINIMIZED_WS or ws_name:sub(1, 8) == "special:"
end

local function remove_from_minimized_stack(key)
	if not key then
		return
	end
	for i = #minimized_stack, 1, -1 do
		if minimized_stack[i] == key then
			table.remove(minimized_stack, i)
		end
	end
end

local MIN_ORIGIN_PREFIX = "dshell-minimized-from-"

local function clear_min_origin_tags(win, addr_ref, keep_tag)
	local tags = win and win.tags
	if type(tags) ~= "table" then
		return
	end
	for _, t in ipairs(tags) do
		local ts = tostring(t or ""):gsub("%*$", "")
		if ts:sub(1, #MIN_ORIGIN_PREFIX) == MIN_ORIGIN_PREFIX and ts ~= keep_tag then
			pcall(hl.dispatch, hl.dsp.window.tag({ tag = "-" .. ts, window = addr_ref }))
		end
	end
end

function M.minimize_window(win)
	local target = win or hl.get_active_window()
	if not target or not target.mapped then
		return false
	end
	local ws = target.workspace
	local ws_id = ws and tonumber(ws.id)
	if not ws or not ws_id or ws_id < 1 or is_minimized_workspace(ws) then
		return false
	end
	local key = win_key(target)
	if not key then
		return false
	end
	local addr_ref = "address:" .. key
	local origin_tag = MIN_ORIGIN_PREFIX .. tostring(ws_id)
	clear_min_origin_tags(target, addr_ref, origin_tag)
	pcall(hl.dispatch, hl.dsp.window.tag({ tag = "+" .. origin_tag, window = addr_ref }))
	remove_from_minimized_stack(key)
	minimized_stack[#minimized_stack + 1] = key
	local pos = target.position or target.at
	local sz = target.size
	if pos and sz then
		local px = tonumber(pos.x or pos[1])
		local py = tonumber(pos.y or pos[2])
		local pw = tonumber(sz.x or sz.w or sz[1])
		local ph = tonumber(sz.y or sz.h or sz[2])
		if px and py and pw and ph and pw > 60 and ph > 60 then
			minimized_geom[key] = {
				x = math.floor(px),
				y = math.floor(py),
				w = math.floor(pw),
				h = math.floor(ph),
				floating = target.floating == true,
				origin_ws = tostring(ws_id),
			}
		end
	end
	local ok = pcall(function()
		hl.dispatch(hl.dsp.window.move({
			workspace = M.MINIMIZED_WS,
			follow = false,
			window = addr_ref,
		}))
	end)
	if ok then
		local prev_no_warps = false
		local ok_cfg, v = pcall(hl.get_config, "cursor.no_warps")
		if ok_cfg then
			prev_no_warps = v == true
		end
		if not prev_no_warps then
			pcall(hl.config, { cursor = { no_warps = true } })
		end
		pcall(hl.dispatch, hl.dsp.focus({ workspace = tostring(ws_id) }))
		if not prev_no_warps then
			pcall(hl.config, { cursor = { no_warps = false } })
		end
	end
	save_state()
	return ok
end

function M.restore_minimized(addr)
	local target = nil
	if addr and tostring(addr) ~= "" then
		target = get_window_by_key(addr)
	else
		for i = #minimized_stack, 1, -1 do
			local candidate = get_window_by_key(minimized_stack[i])
			if candidate and candidate.mapped and is_minimized_workspace(candidate.workspace) then
				target = candidate
				break
			else
				table.remove(minimized_stack, i)
			end
		end
		if not target then
			local wins = hl.get_windows() or {}
			for _, w in ipairs(wins) do
				if w and w.mapped and is_minimized_workspace(w.workspace) then
					target = w
					break
				end
			end
		end
	end
	if not target then
		return false
	end
	local active_ws = hl.get_active_workspace()
	if not active_ws or not active_ws.addressable_name then
		return false
	end
	local key = win_key(target)
	if not key then
		return false
	end
	local addr_ref = "address:" .. key
	local saved_g = minimized_geom[key]
	minimized_geom[key] = nil
	remove_from_minimized_stack(key)
	clear_min_origin_tags(target, addr_ref, nil)
	local is_float_ws = workspace_is_floating(active_ws)
	local ok = pcall(function()
		hl.dispatch(hl.dsp.window.move({
			workspace = active_ws.addressable_name,
			follow = true,
			window = addr_ref,
		}))
		if is_float_ws and saved_g then
			if not target.floating then
				hl.dispatch(hl.dsp.window.float({ action = "on", window = addr_ref }))
			end
			hl.dispatch(hl.dsp.window.resize({ x = saved_g.w, y = saved_g.h, relative = false, window = addr_ref }))
			hl.dispatch(hl.dsp.window.move({ x = saved_g.x, y = saved_g.y, relative = false, window = addr_ref }))
		end
		hl.dispatch(hl.dsp.focus({ window = addr_ref }))
		hl.dispatch(hl.dsp.window.bring_to_top())
	end)
	save_state()
	return ok
end

local function get_workspace_area(ws)
	local mon = (ws and ws.monitor) or hl.get_active_monitor()
	if not mon then
		return { x = 0, y = 0, w = 1280, h = 720 }
	end
	local mx = tonumber(mon.x) or 0
	local my = tonumber(mon.y) or 0
	local mw = tonumber(mon.width) or 1280
	local mh = tonumber(mon.height) or 720
	local scale = tonumber(mon.scale) or 1
	if scale <= 0 then
		scale = 1
	end
	local lw = math.floor((mw / scale) + 0.5)
	local lh = math.floor((mh / scale) + 0.5)
	local tr = tonumber(mon.transform) or 0
	if tr % 2 == 1 then
		lw, lh = lh, lw
	end
	local res = type(mon.reserved) == "table" and mon.reserved or {}
	local r_left = tonumber(res[1] or res.left) or 0
	local r_top = tonumber(res[2] or res.top) or 0
	local r_right = tonumber(res[3] or res.right) or 0
	local r_bottom = tonumber(res[4] or res.bottom) or 0
	return {
		x = math.floor(mx + r_left + 0.5),
		y = math.floor(my + r_top + 0.5),
		w = math.floor(math.max(320, lw - r_left - r_right) + 0.5),
		h = math.floor(math.max(240, lh - r_top - r_bottom) + 0.5),
	}
end

local function get_remembered_size(win)
	if not win then
		return nil
	end
	local key = win_key(win)
	if key and win_float_sizes[key] then
		return win_float_sizes[key]
	end
	local akey = app_key(win)
	if akey and app_float_sizes[akey] then
		return app_float_sizes[akey]
	end
	return nil
end

function M.get_remembered_size(win)
	return get_remembered_size(win)
end

local function compute_float_box(area, step, win)
	local a = area or { x = 0, y = 0, w = 1280, h = 720 }
	local margin = 20
	local max_w = math.max(320, a.w - margin * 2)
	local max_h = math.max(240, a.h - margin * 2)
	local rem = get_remembered_size(win)
	local bw, bh
	if rem and tonumber(rem.w) and tonumber(rem.h) then
		bw = math.floor(math.max(240, math.min(max_w, tonumber(rem.w))))
		bh = math.floor(math.max(180, math.min(max_h, tonumber(rem.h))))
	else
		bw = math.floor(math.max(480, math.min(max_w, a.w * 0.68)))
		bh = math.floor(math.max(360, math.min(max_h, a.h * 0.70)))
	end
	bw = math.min(bw, max_w)
	bh = math.min(bh, max_h)

	local idx = (tonumber(step) or 0) % 6
	local offset = (idx - 2) * 26
	local base_x = a.x + math.floor((a.w - bw) / 2) + offset
	local base_y = a.y + math.floor((a.h - bh) / 2) + offset

	local min_x = a.x + margin
	local min_y = a.y + margin
	local max_x = math.max(min_x, a.x + a.w - bw - margin)
	local max_y = math.max(min_y, a.y + a.h - bh - margin)

	return {
		x = math.floor(math.max(min_x, math.min(max_x, base_x))),
		y = math.floor(math.max(min_y, math.min(max_y, base_y))),
		w = bw,
		h = bh,
	}
end

local function get_window_size(win)
	if not win or type(win.size) ~= "table" then
		return 0, 0
	end
	local w = tonumber(win.size[1] or win.size.x or win.size.w) or 0
	local h = tonumber(win.size[2] or win.size.y or win.size.h) or 0
	return w, h
end

function M.remember_window_size(win, explicit_w, explicit_h, force)
	if not win or not win.mapped or not win.floating then
		return false
	end
	if win.fullscreen and win.fullscreen ~= 0 then
		return false
	end
	local key = win_key(win)
	if not key then
		return false
	end
	if M.is_window_maximized and M.is_window_maximized(key) then
		return false
	end
	if M.is_window_snapped and M.is_window_snapped(key) then
		return false
	end
	local w, h
	if tonumber(explicit_w) and tonumber(explicit_h) then
		w = math.floor(tonumber(explicit_w))
		h = math.floor(tonumber(explicit_h))
	else
		w, h = get_window_size(win)
		w, h = math.floor(w), math.floor(h)
	end
	if w < 360 or h < 260 then
		return false
	end
	local area = get_workspace_area(win.workspace)
	-- Reject oversized/off-screen self-resizes and accidental full-workspace sizes
	if area then
		if w > area.w + 20 or h > area.h + 20 then
			return false
		end
		if not force and w >= area.w * 0.94 and h >= area.h * 0.94 then
			return false
		end
	end
	local prev_w = win_float_sizes[key]
	if prev_w and math.abs(prev_w.w - w) <= 2 and math.abs(prev_w.h - h) <= 2 then
		return false
	end
	win_float_sizes[key] = { w = w, h = h }
	local akey = app_key(win)
	if akey and not akey:match("^%-") then
		app_float_sizes[akey] = { w = w, h = h }
	end
	schedule_save_state()
	return true
end

local function set_window_floating(win, want_float)
	local key = win_key(win)
	if not key then
		return false
	end
	internal_toggling[key] = true
	local ok = pcall(function()
		hl.dispatch(hl.dsp.window.float({
			action = want_float and "set" or "unset",
			window = win,
		}))
	end)
	internal_toggling[key] = nil
	return ok
end

local function float_single_window(win, area_hint, force)
	local key = win_key(win)
	if not key then
		return
	end
	if not win.mapped then
		return
	end
	if win.fullscreen and win.fullscreen ~= 0 then
		return
	end
	if win.floating then
		return
	end
	if not force and manually_tiled[key] then
		return
	end
	if not force and M.is_window_snapped and M.is_window_snapped(key) then
		return
	end

	local ws = win.workspace
	local wk = ws_key(ws) or "default"
	local area = area_hint or get_workspace_area(ws)
	local drop_box = M.take_pending_drop_box and M.take_pending_drop_box(key) or nil
	local step = cascade_index[wk] or 0
	cascade_index[wk] = (step + 1) % 6
	local remembered = get_remembered_size(win)
	local box = drop_box or compute_float_box(area, step, win)

	auto_floated[key] = true
	manually_tiled[key] = nil
	save_state()

	if not set_window_floating(win, true) then
		return
	end

	-- Apply drop box (unsnap-on-drag), remembered size, or default centered/cascaded floating box.
	-- Never auto-snap newly opened windows into tiled split slots in floating mode!
	local fresh = get_window_by_key(key) or win
	local cw, ch = get_window_size(fresh)
	local needs_box = (drop_box ~= nil)
		or (remembered ~= nil)
		or (cw <= 0 or ch <= 0)
		or (cw >= area.w * 0.90 and ch >= area.h * 0.90)
		or (cw < 240 or ch < 180)

	if needs_box then
		pcall(function()
			hl.dispatch(hl.dsp.window.resize({
				x = box.w,
				y = box.h,
				relative = false,
				window = fresh,
			}))
			hl.dispatch(hl.dsp.window.move({
				x = box.x,
				y = box.y,
				relative = false,
				window = fresh,
			}))
		end)
	else
		-- Clamp natural window position & size inside workspace area so windows never spawn off-screen
		local pad = 12
		local max_w = math.max(320, area.w - pad * 2)
		local max_h = math.max(240, area.h - pad * 2)
		local nw = math.floor(math.min(cw, max_w))
		local nh = math.floor(math.min(ch, max_h))
		local at = type(fresh.at) == "table" and fresh.at or {}
		local cx = tonumber(at.x or at[1]) or box.x
		local cy = tonumber(at.y or at[2]) or box.y
		local min_x = area.x + pad
		local min_y = area.y + pad
		local max_x = math.max(min_x, area.x + area.w - nw - pad)
		local max_y = math.max(min_y, area.y + area.h - nh - pad)
		local nx = math.floor(math.max(min_x, math.min(max_x, cx)))
		local ny = math.floor(math.max(min_y, math.min(max_y, cy)))
		if nw ~= math.floor(cw) or nh ~= math.floor(ch) or math.abs(nx - cx) > 2 or math.abs(ny - cy) > 2 then
			pcall(function()
				if nw ~= math.floor(cw) or nh ~= math.floor(ch) then
					hl.dispatch(hl.dsp.window.resize({
						x = nw,
						y = nh,
						relative = false,
						window = fresh,
					}))
				end
				hl.dispatch(hl.dsp.window.move({
					x = nx,
					y = ny,
					relative = false,
					window = fresh,
				}))
			end)
		end
	end
end

local function retile_single_window(win)
	local key = win_key(win)
	if not key or not auto_floated[key] then
		return
	end
	if win.floating then
		M.remember_window_size(win)
	end
	if M.release_snap_window then
		M.release_snap_window(key, win)
	end
	auto_floated[key] = nil
	manually_tiled[key] = nil
	if win.floating then
		set_window_floating(win, false)
	end
end

function M.float_workspace_windows(ws, area_hint, force)
	if not ws then
		return
	end
	if force and M.clear_workspace_snap_state then
		M.clear_workspace_snap_state(ws)
	end
	local area = area_hint or get_workspace_area(ws)
	local wins = hl.get_workspace_windows(ws) or {}
	for _, win in ipairs(wins) do
		float_single_window(win, area, force)
	end
end

function M.retile_workspace_windows(ws)
	if not ws then
		return
	end
	local wk = ws_key(ws)
	if wk then
		cascade_index[wk] = 0
	end
	if M.clear_workspace_snap_state then
		M.clear_workspace_snap_state(ws)
	end
	local wins = hl.get_workspace_windows(ws) or {}
	for _, win in ipairs(wins) do
		local key = win_key(win)
		if key then
			manually_tiled[key] = nil
		end
		retile_single_window(win)
	end
end

function M.cascade_workspace_windows(ws, area_hint)
	if not ws then
		return
	end
	local area = area_hint or get_workspace_area(ws)
	local wins = hl.get_workspace_windows(ws) or {}
	local step = 0
	for _, win in ipairs(wins) do
		if win and win.mapped and win.floating and (not win.fullscreen or win.fullscreen == 0) then
			local box = compute_float_box(area, step, win)
			step = step + 1
			pcall(function()
				hl.dispatch(hl.dsp.window.resize({
					x = box.w,
					y = box.h,
					relative = false,
					window = win,
				}))
				hl.dispatch(hl.dsp.window.move({
					x = box.x,
					y = box.y,
					relative = false,
					window = win,
				}))
			end)
		end
	end
end

local function schedule_float_workspace(ws_name, area_hint, force)
	if not ws_name or ws_name == "" then
		return
	end
	if pending_ws_timers[ws_name] then
		return
	end
	pending_ws_timers[ws_name] = hl.timer(function()
		pending_ws_timers[ws_name] = nil
		local ws = hl.get_workspace(ws_name)
		if ws and workspace_is_floating(ws) then
			M.float_workspace_windows(ws, area_hint, force)
		end
	end, { timeout = 15, type = "oneshot" })
end

function M.default_layout()
	local ok, v = pcall(hl.get_config, "general.layout")
	return (ok and M.canonical(v)) or M.DWINDLE_LAYOUT
end

-- JSON snapshot of per-workspace layouts for Quickshell (Settings > Layout & Snap).
local LAYOUTS_JSON_PATH = (STATE_PATH:match("^(.*)/[^/]*$") or "/tmp") .. "/hypr_workspace_layouts.json"

local function json_str(s)
	local escaped = tostring(s or ""):gsub('[%c"\\]', function(c)
		return string.format("\\u%04x", c:byte())
	end)
	return '"' .. escaped .. '"'
end

function M.export_layouts()
	local ws_parts = {}
	for ws_name, layout in pairs(workspace_layouts) do
		if type(ws_name) == "string" and ws_name ~= "" and not is_special_ws_name(ws_name) then
			ws_parts[#ws_parts + 1] = json_str(ws_name) .. ':{"layout":' .. json_str(layout)
				.. ',"pinned":' .. (pinned_layouts[ws_name] and "true" or "false") .. "}"
		end
	end
	local live_parts = {}
	for _, ws in ipairs(hl.get_workspaces() or {}) do
		if ws and ws.addressable_name and not is_special_ws_name(ws.addressable_name) then
			live_parts[#live_parts + 1] = json_str(ws.addressable_name) .. ":"
				.. json_str(M.canonical(ws.tiled_layout) or tostring(ws.tiled_layout or ""))
		end
	end
	local body = '{"default":' .. json_str(M.default_layout())
		.. ',"workspaces":{' .. table.concat(ws_parts, ",") .. "}"
		.. ',"live":{' .. table.concat(live_parts, ",") .. "}}\n"
	local tmp = LAYOUTS_JSON_PATH .. ".tmp"
	local f = io.open(tmp, "w")
	if not f then
		return
	end
	f:write(body)
	f:close()
	os.rename(tmp, LAYOUTS_JSON_PATH)
end

local export_timer = nil
function M.schedule_export()
	if export_timer then
		return
	end
	export_timer = hl.timer(function()
		export_timer = nil
		pcall(M.export_layouts)
	end, { timeout = 90, type = "oneshot" })
end

-- opts.follow_default: workspace follows general.layout ("Same as Default"), no override stored.
-- opts.pinned: true/false marks an explicit override as chosen in Settings; nil keeps the old flag.
function M.set_workspace_layout(ws, target_layout, opts)
	if not ws or not ws.addressable_name then
		return
	end
	local target = M.canonical(target_layout)
	if not target then
		return
	end
	opts = opts or {}
	local ws_name = ws.addressable_name
	local was_floating = workspace_is_floating(ws)
	local will_float = M.is_floating(target)

	if not will_float and pending_ws_timers[ws_name] then
		pcall(function()
			pending_ws_timers[ws_name]:stop()
		end)
		pending_ws_timers[ws_name] = nil
	end

	hl.workspace_rule({
		workspace = ws_name,
		layout = target,
	})
	ruled_names[ws_name] = true

	if opts.follow_default then
		workspace_layouts[ws_name] = nil
		pinned_layouts[ws_name] = nil
	else
		workspace_layouts[ws_name] = target
		if opts.pinned ~= nil then
			pinned_layouts[ws_name] = opts.pinned and true or nil
		end
	end
	floating_workspaces[ws_name] = will_float and true or nil

	if will_float then
		-- Explicit switch into floating layout: restore previous snapped/floating snapshot if available,
		-- otherwise float all currently tiled windows cleanly.
		local wk = ws_key(ws)
		local saved = wk and saved_floating_layouts[wk] or nil
		if wk then
			saved_floating_layouts[wk] = nil
		end
		local wins = hl.get_workspace_windows(ws) or {}
		for _, win in ipairs(wins) do
			local key = win_key(win)
			if key then
				manually_tiled[key] = nil
			end
		end
		cascade_index[wk or "default"] = 0
		if saved and M.restore_workspace_snap_state and M.restore_workspace_snap_state(ws, saved) then
			save_state(true)
			-- Float any newly opened windows that were not part of the saved snapped layout.
			schedule_float_workspace(ws.addressable_name, nil, false)
		else
			save_state(true)
			schedule_float_workspace(ws.addressable_name, nil, true)
		end
	elseif was_floating then
		-- Snapshot snapped & floating window geometry before switching to scrolling so switching back restores it.
		local wk = ws_key(ws)
		if wk and M.snapshot_workspace_snap_state then
			saved_floating_layouts[wk] = M.snapshot_workspace_snap_state(ws)
		end
		-- Switching from floating layout into scrolling restores auto-floated & snapped windows back to tiled columns.
		M.retile_workspace_windows(ws)
		save_state(true)
	else
		save_state(true)
	end

	local active_ws = hl.get_active_workspace()
	if not active_ws or ws_key(active_ws) == ws_key(ws) then
		if M.sync_snap_watcher then
			M.sync_snap_watcher(ws, will_float)
		end
		if M.refresh_focus_policy then
			M.refresh_focus_policy()
		end
	end
	M.schedule_export()
end

function M.switch_to_scrolling(ws)
	ws = ws or hl.get_active_workspace()
	if not ws then
		return
	end
	M.set_workspace_layout(ws, M.SCROLLING_LAYOUT)
end

function M.toggle_workspace_layout(ws, step)
	ws = ws or hl.get_active_workspace()
	if not ws then
		return nil
	end
	local next_layout = M.next_layout(ws.tiled_layout, step or 1)
	M.set_workspace_layout(ws, next_layout)
	return next_layout
end

function M.cycle_workspace_layout(ws, step)
	ws = ws or hl.get_active_workspace()
	if not ws or not ws.addressable_name then
		return nil
	end
	local next_layout = M.next_layout(ws.tiled_layout, step or 1)
	M.set_workspace_layout(ws, next_layout)
	return next_layout
end

local function record_layout(ws_name, target, follow, pinned)
	pcall(hl.workspace_rule, { workspace = ws_name, layout = target })
	ruled_names[ws_name] = true
	if follow then
		workspace_layouts[ws_name] = nil
		pinned_layouts[ws_name] = nil
	else
		workspace_layouts[ws_name] = target
		pinned_layouts[ws_name] = pinned and true or nil
	end
	floating_workspaces[ws_name] = M.is_floating(target) and true or nil
end

-- Settings entry point: layout = "default" (Same as Default) or a layout id.
-- Applies immediately when the workspace exists, otherwise becomes a rule for when it is created.
function M.set_workspace_layout_by_name(ws_name, layout, pinned)
	ws_name = tostring(ws_name or "")
	if ws_name == "" or is_special_ws_name(ws_name) then
		return
	end
	local follow = (layout == nil or layout == "" or layout == "default")
	local target = follow and M.default_layout() or M.canonical(layout)
	if not target then
		return
	end
	local pin = (not follow) and (pinned ~= false)
	local ws = hl.get_workspace(ws_name)
	if ws and ws.addressable_name then
		local same = M.canonical(ws.tiled_layout) == target
			and (workspace_is_floating(ws) == M.is_floating(target))
		if same then
			record_layout(ws_name, target, follow, pin)
			save_state(true)
		else
			M.set_workspace_layout(ws, target, { follow_default = follow, pinned = pin })
		end
	else
		record_layout(ws_name, target, follow, pin)
		save_state(true)
	end
	M.schedule_export()
end

-- Called when the Default Layout changes: every workspace without a Settings-pinned layout
-- (including ones changed with the layout keybind) switches to the new default immediately.
function M.apply_default_layout(layout)
	local target = M.canonical(layout) or M.default_layout()
	applying_default_layout = true
	tracked_default_layout = target
	pcall(hl.config, { general = { layout = target } })
	for ws_name, _ in pairs(workspace_layouts) do
		if not pinned_layouts[ws_name] then
			workspace_layouts[ws_name] = nil
			ruled_names[ws_name] = true
		end
	end
	for _, ws in ipairs(hl.get_workspaces() or {}) do
		local name = ws and ws.addressable_name
		if name and not is_special_ws_name(name) and workspace_layouts[name] == nil then
			if M.canonical(ws.tiled_layout) ~= target or workspace_is_floating(ws) ~= M.is_floating(target) then
				M.set_workspace_layout(ws, target, { follow_default = true })
			else
				record_layout(name, target, true, false)
			end
		end
	end
	for name, _ in pairs(ruled_names) do
		if workspace_layouts[name] == nil and not hl.get_workspace(name) then
			record_layout(name, target, true, false)
		end
	end
	save_state(true)
	applying_default_layout = false
	M.schedule_export()
	if M.refresh_focus_policy then
		M.refresh_focus_policy()
	end
end

function M.sync_all()
	local workspaces = hl.get_workspaces() or {}
	for _, ws in ipairs(workspaces) do
		if workspace_is_floating(ws) then
			schedule_float_workspace(ws.addressable_name, nil, false)
		elseif not is_minimized_workspace(ws) then
			M.retile_workspace_windows(ws)
		end
	end
	if M.sync_snap_watcher then
		M.sync_snap_watcher()
	end
end

function M.compute_tiled_slot_box(area, slot)
	local rx, ry, rw, rh = slot[1], slot[2], slot[3], slot[4]
	local x1 = area.x + math.floor(rx * area.w + 0.5)
	local x2 = area.x + math.floor((rx + rw) * area.w + 0.5)
	local y1 = area.y + math.floor(ry * area.h + 0.5)
	local y2 = area.y + math.floor((ry + rh) * area.h + 0.5)
	return {
		x = x1,
		y = y1,
		w = math.max(160, x2 - x1),
		h = math.max(120, y2 - y1),
	}
end

-- Register the native Hyprland Lua layout: referenced as `lua:floating`.
-- Hybrid compositor-native design:
-- - Snapped split windows stay tiled (`floating = false`) and are placed directly here via
--   `target:place(box)` so apps (Spotifast, Electron, GTK, Qt) receive TILED states, ignore
--   floating min_size bloat, and natively restore exact splits after F11 fullscreen & Super+F!
-- - Unsnapped windows auto-float (`floating = true`) for free Windows 11-style dragging & resizing.
hl.layout.register(M.LAYOUT_SHORT, {
	recalculate = function(ctx)
		if not ctx or not ctx.targets or not state_restored then
			return
		end
		local area = ctx.area
		M._last_recalc_area = { x = area.x, y = area.y, w = area.w, h = area.h }
		local workspaces_to_float = {}
		local unslotted_manual = {}

		for i, target in ipairs(ctx.targets) do
			local win = target.window
			local key = win_key(win)
			if win and key then
				local slot = M.get_snapped_slot and M.get_snapped_slot(key) or nil
				if slot then
					local box = M.compute_tiled_slot_box(area, slot)
					target:place(box)
					if M.update_snapped_slot_box then
						M.update_snapped_slot_box(key, box)
					end
				elseif manually_tiled[key] then
					unslotted_manual[#unslotted_manual + 1] = target
				else
					local drop = M.peek_pending_drop_box and M.peek_pending_drop_box(key) or nil
					local box = drop or compute_float_box(area, i - 1, win)
					target:place(box)
					if not win.floating then
						local ws = win.workspace
						if ws and ws.addressable_name then
							workspaces_to_float[ws.addressable_name] = area
						end
					end
				end
			end
		end

		for idx, target in ipairs(unslotted_manual) do
			if #unslotted_manual == 1 then
				target:place({ x = area.x, y = area.y, w = area.w, h = area.h })
			else
				local rx = (idx - 1) / #unslotted_manual
				local rw = 1.0 / #unslotted_manual
				target:place(M.compute_tiled_slot_box(area, { rx, 0.0, rw, 1.0 }))
			end
		end

		for ws_name, ws_area in pairs(workspaces_to_float) do
			schedule_float_workspace(ws_name, ws_area, false)
		end
	end,

	layout_msg = function(ctx, msg)
		local cmd = tostring(msg or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
		if cmd == "recalc" then
			return true
		end
		local ws = hl.get_active_workspace()
		if not ws then
			return false
		end
		if cmd == "cascade" then
			M.cascade_workspace_windows(ws, ctx and ctx.area or nil)
			return true
		elseif cmd == "floatall" then
			M.float_workspace_windows(ws, ctx and ctx.area or nil, true)
			return true
		elseif cmd == "tileall" then
			M.retile_workspace_windows(ws)
			return true
		elseif cmd == "center" then
			if M.unsnap_or_center then
				return M.unsnap_or_center()
			end
			hl.dispatch(hl.dsp.window.center({ active = true }))
			return true
		elseif cmd == "unsnap" and M.unsnap_or_center then
			return M.unsnap_or_center()
		elseif cmd:sub(1, 7) == "resize " and M.resize_active_split then
			return M.resize_active_split(tonumber(cmd:sub(8)) or 0.04)
		elseif cmd == "togglesplit" and M.toggle_split then
			return M.toggle_split()
		elseif cmd == "swapsplit" and M.swap_split then
			return M.swap_split()
		elseif cmd:sub(1, 5) == "snap " and M.snap_active then
			return M.snap_active(cmd:sub(6))
		elseif cmd:sub(1, 5) == "move " and M.move_in_direction then
			return M.move_in_direction(cmd:sub(6))
		elseif cmd:sub(1, 6) == "focus " and M.focus_in_direction then
			return M.focus_in_direction(cmd:sub(7))
		end
		return false
	end,
})

-- Auto-float new windows opened on a floating workspace, and place them into any active snap layout slot.
-- Transient/modal dialogs stay floating and raised above their parent without claiming snap slots.
local function is_modal_or_transient(win)
	if not win then
		return false
	end
	if win.xwayland and win.floating then
		local w, h = get_window_size(win)
		if w > 0 and h > 0 and (w < 520 and h < 420) then
			return true
		end
	end
	if win.floating then
		local title = tostring(win.title or ""):lower()
		if title:find("dialog", 1, true) or title:find("confirm", 1, true)
			or title:find("open file", 1, true) or title:find("save as", 1, true)
			or title:find("authentication", 1, true) or title:find("polkit", 1, true) then
			return true
		end
	end
	return false
end

local function focus_and_warp_to_window(win)
	if not win or not win.mapped then
		return
	end
	pcall(function()
		hl.dispatch(hl.dsp.focus({ window = win }))
		if win.floating then
			hl.dispatch(hl.dsp.window.bring_to_top())
		end
	end)
	local pos = win.position or win.at
	local sz = win.size
	if pos and sz then
		local px = pos.x or pos[1] or 0
		local py = pos.y or pos[2] or 0
		local pw = sz.x or sz.w or sz[1] or 0
		local ph = sz.y or sz.h or sz[2] or 0
		if pw > 20 and ph > 20 then
			local cx = math.floor(px + pw * 0.5)
			local cy = math.floor(py + ph * 0.5)
			pcall(hl.exec_cmd, "hyprctl dispatch movecursor " .. tostring(cx) .. " " .. tostring(cy))
		end
	end
end

hl.on("window.open", function(win)
	if not win then
		return
	end
	local key = win_key(win)
	local ws = win.workspace
	-- Focus newly opened windows and warp the cursor to them after placement settles.
	if key then
		hl.timer(function()
			local fresh = get_window_by_key(key)
			if fresh and fresh.mapped and not fresh.hidden then
				focus_and_warp_to_window(fresh)
			end
		end, { timeout = 65, type = "oneshot" })
	end
	if not workspace_is_floating(ws) then
		return
	end
	if is_modal_or_transient(win) then
		pcall(function()
			hl.dispatch(hl.dsp.window.center({ window = win }))
			hl.dispatch(hl.dsp.window.bring_to_top())
		end)
		return
	end
	if not win.floating then
		schedule_float_workspace(ws.addressable_name, nil, false)
	end
end)

-- Click-to-raise / focus-raise for floating windows on floating workspaces so they never get buried.
hl.on("window.active", function(win)
	if not win or not win.mapped then
		return
	end
	if win.floating and workspace_is_floating(win.workspace) then
		pcall(function()
			hl.dispatch(hl.dsp.window.bring_to_top())
		end)
	end
end)

-- Float windows moved into a floating workspace, and retile auto-floated windows moved out.
hl.on("window.move_to_workspace", function(win, ws)
	local key = win_key(win)
	if not key then
		return
	end
	local target_ws = ws or (win and win.workspace)
	if is_minimized_workspace(target_ws) then
		return
	end
	remove_from_minimized_stack(key)
	if workspace_is_floating(target_ws) then
		manually_tiled[key] = nil
		if not win.floating then
			schedule_float_workspace(target_ws.addressable_name, nil, false)
		end
	else
		manually_tiled[key] = nil
		if M.on_window_left_workspace then
			M.on_window_left_workspace(key, win)
		end
		if auto_floated[key] then
			hl.timer(function()
				local fresh = get_window_by_key(key)
				if fresh and not workspace_is_floating(fresh.workspace) then
					retile_single_window(fresh)
				end
			end, { timeout = 15, type = "oneshot" })
		end
	end
end)

-- Respect manual float/tile toggles made by the user.
hl.on("window.update_state", function(win, changes)
	local key = win_key(win)
	if not key or not changes or changes.float == nil then
		return
	end
	if internal_toggling[key] then
		return
	end
	if changes.float == false then
		auto_floated[key] = nil
		if (M.is_window_snapped and M.is_window_snapped(key))
			or (M.is_unsnapping_drop and M.is_unsnapping_drop(key)) then
			return
		end
		if M.release_snap_window then
			M.release_snap_window(key, win)
		end
		if workspace_is_floating(win.workspace) then
			manually_tiled[key] = true
		end
	elseif changes.float == true then
		manually_tiled[key] = nil
	end
end)

local function cleanup_window(win)
	local key = win_key(win)
	if not key then
		return
	end
	if win and win.floating then
		M.remember_window_size(win)
	end
	auto_floated[key] = nil
	manually_tiled[key] = nil
	internal_toggling[key] = nil
	win_float_sizes[key] = nil
	remove_from_minimized_stack(key)
	if M.cleanup_snap_window then
		M.cleanup_snap_window(key)
	end
	save_state()
end

hl.on("window.close", cleanup_window)
hl.on("window.destroy", cleanup_window)
hl.on("window.minimize", function(win)
	M.minimize_window(win)
end)

-- Initialize Windows 11-style drag-to-snap & directional split tiling in floating mode.
local floating_snap = require("conf.floating_snap")
floating_snap.init(M, {
	workspace_is_floating = workspace_is_floating,
	win_key = win_key,
	get_window_by_key = get_window_by_key,
	get_window_size = get_window_size,
	set_window_floating = set_window_floating,
	clear_manually_tiled = function(key)
		if key then
			manually_tiled[key] = nil
		end
	end,
	mark_auto_floated = function(key, val)
		if key then
			auto_floated[key] = val and true or nil
		end
	end,
})

local function restore_state()
	local loader = loadfile(STATE_PATH, "t", {}) or loadfile(LEGACY_STATE_PATH, "t", {})
	if not loader then
		state_restored = true
		return
	end
	local ok, data = pcall(loader)
	if not ok or type(data) ~= "table" then
		state_restored = true
		return
	end

	-- Collect live window addresses so stale keys from closed windows are pruned
	local live_wins = {}
	for _, w in ipairs(hl.get_windows() or {}) do
		local k = win_key(w)
		if k then
			live_wins[k] = w
		end
	end

	if type(data.auto_floated) == "table" then
		for k, on in pairs(data.auto_floated) do
			if on and live_wins[k] then
				auto_floated[k] = true
			end
		end
	end

	if type(data.app_float_sizes) == "table" then
		for akey, sz in pairs(data.app_float_sizes) do
			if type(akey) == "string" and akey ~= "" and not akey:match("^%-")
				and type(sz) == "table" and tonumber(sz.w) and tonumber(sz.h) then
				local rw = math.floor(tonumber(sz.w))
				local rh = math.floor(tonumber(sz.h))
				if rw >= 360 and rh >= 260 then
					app_float_sizes[akey] = { w = rw, h = rh }
				end
			end
		end
	end

	if type(data.win_float_sizes) == "table" then
		for k, sz in pairs(data.win_float_sizes) do
			if live_wins[k] and type(sz) == "table" and tonumber(sz.w) and tonumber(sz.h) then
				win_float_sizes[k] = { w = math.floor(tonumber(sz.w)), h = math.floor(tonumber(sz.h)) }
			end
		end
	end

	if type(data.minimized_stack) == "table" then
		minimized_stack = {}
		for _, k in ipairs(data.minimized_stack) do
			if live_wins[k] and is_minimized_workspace(live_wins[k].workspace) then
				minimized_stack[#minimized_stack + 1] = k
			end
		end
	end

	workspace_layouts = {}
	pinned_layouts = {}
	floating_workspaces = {}
	ruled_names = {}
	local migrated_legacy = false
	local has_layout_map = type(data.workspace_layouts) == "table"

	if type(data.workspace_layouts) == "table" then
		for ws_name, layout in pairs(data.workspace_layouts) do
			if type(ws_name) == "string" and ws_name ~= "" and not is_special_ws_name(ws_name) then
				local canon = M.canonical(layout)
				if canon then
					workspace_layouts[ws_name] = canon
				end
			end
		end
	end

	if type(data.pinned_layouts) == "table" then
		for ws_name, on in pairs(data.pinned_layouts) do
			if on and workspace_layouts[ws_name] ~= nil then
				pinned_layouts[ws_name] = true
			end
		end
	end

	-- Legacy state only stored floating workspaces; migrate them into workspace_layouts.
	if not has_layout_map and type(data.floating_workspaces) == "table" then
		for ws_name, on in pairs(data.floating_workspaces) do
			if on and type(ws_name) == "string" and ws_name ~= "" and not is_special_ws_name(ws_name) then
				if workspace_layouts[ws_name] == nil then
					workspace_layouts[ws_name] = M.LAYOUT_NAME
					migrated_legacy = true
				end
			end
		end
	end

	-- Keep the floating_workspaces mirror consistent with the canonical map.
	for ws_name, layout in pairs(workspace_layouts) do
		if M.is_floating(layout) then
			floating_workspaces[ws_name] = true
		end
	end

	-- Re-apply persisted explicit layouts so they survive reboots/reloads. Workspaces without an
	-- override are left alone so they keep following general.layout ("Same as Default").
	for ws_name, layout in pairs(workspace_layouts) do
		if type(ws_name) == "string" and ws_name ~= "" and not is_special_ws_name(ws_name) then
			pcall(hl.workspace_rule, {
				workspace = ws_name,
				layout = layout,
			})
			ruled_names[ws_name] = true
		end
	end

	if type(data.snap) == "table" and M._restore_snap_state then
		M._restore_snap_state(data.snap, live_wins)
	end

	state_restored = true
	if migrated_legacy then
		save_state(true)
	end
	M.schedule_export()
end

function M.resync_after_shell_restart()
	-- Ensure persisted workspace layouts are loaded even if Quickshell restarted right after a Hyprland reload
	if not state_restored or (next(workspace_layouts) == nil and next(floating_workspaces) == nil) then
		restore_state()
	end
	for ws_name, layout in pairs(workspace_layouts) do
		if type(ws_name) == "string" and ws_name ~= "" and not is_special_ws_name(ws_name) then
			if M.is_floating(layout) then
				floating_workspaces[ws_name] = true
			else
				floating_workspaces[ws_name] = nil
			end
			pcall(hl.workspace_rule, {
				workspace = ws_name,
				layout = layout,
			})
			ruled_names[ws_name] = true
		end
	end
	if M._resync_snap_after_shell_restart then
		M._resync_snap_after_shell_restart()
	end
	M.schedule_export()
	if M.refresh_focus_policy then
		M.refresh_focus_policy()
	end
end

hl.on("workspace.active", function(ws)
	M.sync_snap_watcher(ws)
end)

hl.on("monitor.focused", function(mon)
	local ws = (mon and mon.active_workspace) or hl.get_active_workspace()
	M.sync_snap_watcher(ws)
end)

local restore_pending = false
local last_restore_time = 0

local function schedule_restore(delay_ms)
	if restore_pending then
		return
	end
	restore_pending = true
	hl.timer(function()
		restore_pending = false
		local now = os.time()
		if not state_restored or (now - last_restore_time) >= 1 then
			restore_state()
			last_restore_time = now
		else
			if M.reload_snap_settings then
				M.reload_snap_settings()
			end
		end
		M.sync_snap_watcher()
	end, { timeout = delay_ms or 40, type = "oneshot" })
end

hl.on("config.reloaded", function()
	-- Detect Default Layout changes made outside Settings (manual overrides / reload)
	-- and propagate them to all non-pinned workspaces.
	local current = M.canonical(M.default_layout()) or M.DWINDLE_LAYOUT
	if tracked_default_layout == nil then
		tracked_default_layout = current
	elseif current ~= tracked_default_layout then
		tracked_default_layout = current
		if not applying_default_layout then
			M.apply_default_layout(current)
		end
	end
	-- Re-read snap settings and gently reconcile state without un-floating or cascading windows.
	schedule_restore(40)
end)

hl.on("hyprland.start", function()
	schedule_restore(60)
end)

-- Restore synchronously on module load so snapped_slots & floating_workspaces are populated
-- before Hyprland can invoke recalculate(ctx) during a config reload.
pcall(restore_state)
last_restore_time = os.time()
if M.sync_snap_watcher then
	pcall(M.sync_snap_watcher)
end
-- Fallback baseline capture once the full config (including overrides) has loaded.
hl.timer(function()
	if tracked_default_layout == nil then
		tracked_default_layout = M.canonical(M.default_layout()) or M.DWINDLE_LAYOUT
	end
end, { timeout = 800, type = "oneshot" })

-- Per-layout pointer focus policy (hover vs loose, snapped vs free floating windows).
local ok_fp, focus_policy = pcall(require, "conf.focus_policy")
if ok_fp and type(focus_policy) == "table" and focus_policy.init then
	pcall(focus_policy.init, M, {
		workspace_is_floating = workspace_is_floating,
		win_key = win_key,
		ws_key = ws_key,
		state_dir = STATE_PATH:match("^(.*)/[^/]*$"),
	})
end

hl.on("workspace.created", function()
	M.schedule_export()
end)
hl.on("workspace.removed", function()
	M.schedule_export()
end)

-- Expose globally for `hyprctl eval` callers (e.g. Quickshell LayoutModule & HyprSettings).
_G.hypr_floating_layout = M

return M
