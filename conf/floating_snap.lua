-- Windows 11-style Snap Layouts, Directional Split Tiling, Snap Assist, and Unsnap-on-Drag
-- for Hyprland's custom `lua:floating` workspace mode.
-- Loaded by `conf/floating_layout.lua` and visually paired with Quickshell's `SnapOverlay.qml`.

local S = {}

local QUICKSHELL_SETTINGS = (os.getenv("HOME") or "") .. "/.config/quickshell/settings.json"

-- Live snap settings (initialized from settings.json and updated live via Quickshell Control Center).
local cfg = {
	enabled = true,
	top_bar = true,
	directional = true,
	assist = true,
	unsnap_on_drag = true,
	side_mode = "halves",      -- "halves" | "thirds" | "columns"
	top_action = "layouts",    -- "layouts" | "maximize" | "top_half"
	edge_threshold = 24,       -- px from screen edge
	gap = 8,                   -- px outer & inner snap spacing
	auto_commit_ms = 1500,     -- ms to auto-snap while preview stays on the same zone (0 = off)
}

-- Geometry contract shared with SnapOverlay.qml (6 cards: 76x48, 8px gap, 12x10 pad -> 520x68).
local TOP_BAR_W = 520
local TOP_BAR_H = 68
local TOP_BAR_PAD_X = 12
local TOP_BAR_PAD_Y = 10
local TOP_CARD_W = 76
local TOP_CARD_H = 48
local TOP_CARD_GAP = 8

-- 0-indexed layout/slot IDs sent to QML match 1-indexed Lua tables (i - 1, j - 1).
local SNAP_LAYOUTS = {
	{
		name = "50 / 50 Split",
		slots = {
			{ rx = 0.0,   ry = 0.0, rw = 0.5,   rh = 1.0, label = "Left Half (50%)",      icon = "󰯌", comp = { 0.5, 0.0, 0.5, 1.0 } },
			{ rx = 0.5,   ry = 0.0, rw = 0.5,   rh = 1.0, label = "Right Half (50%)",     icon = "󰯌", comp = { 0.0, 0.0, 0.5, 1.0 } },
		},
	},
	{
		name = "67 / 33 Focus",
		slots = {
			{ rx = 0.0,   ry = 0.0, rw = 0.667, rh = 1.0, label = "Left Two-Thirds",      icon = "󰕴", comp = { 0.667, 0.0, 0.333, 1.0 } },
			{ rx = 0.667, ry = 0.0, rw = 0.333, rh = 1.0, label = "Right Third",          icon = "󰕴", comp = { 0.0, 0.0, 0.667, 1.0 } },
		},
	},
	{
		name = "50 / 25+25 Split",
		slots = {
			{ rx = 0.0,   ry = 0.0, rw = 0.5,   rh = 1.0, label = "Left Half (50%)",      icon = "󰕰", comp = { 0.5, 0.0, 0.5, 0.5 } },
			{ rx = 0.5,   ry = 0.0, rw = 0.5,   rh = 0.5, label = "Top-Right Quarter",    icon = "󰕰", comp = { 0.5, 0.5, 0.5, 0.5 } },
			{ rx = 0.5,   ry = 0.5, rw = 0.5,   rh = 0.5, label = "Bottom-Right Quarter", icon = "󰕰", comp = { 0.5, 0.0, 0.5, 0.5 } },
		},
	},
	{
		name = "3 Columns",
		slots = {
			{ rx = 0.0,   ry = 0.0, rw = 0.333, rh = 1.0, label = "Left Column (33%)",    icon = "󰌨", comp = { 0.333, 0.0, 0.334, 1.0 } },
			{ rx = 0.333, ry = 0.0, rw = 0.334, rh = 1.0, label = "Center Column (33%)",  icon = "󰌨", comp = { 0.667, 0.0, 0.333, 1.0 } },
			{ rx = 0.667, ry = 0.0, rw = 0.333, rh = 1.0, label = "Right Column (33%)",   icon = "󰌨", comp = { 0.0, 0.0, 0.333, 1.0 } },
		},
	},
	{
		name = "2×2 Grid",
		slots = {
			{ rx = 0.0,   ry = 0.0, rw = 0.5,   rh = 0.5, label = "Top-Left Quarter",     icon = "󰕰", comp = { 0.5, 0.0, 0.5, 0.5 } },
			{ rx = 0.5,   ry = 0.0, rw = 0.5,   rh = 0.5, label = "Top-Right Quarter",    icon = "󰕰", comp = { 0.0, 0.0, 0.5, 0.5 } },
			{ rx = 0.0,   ry = 0.5, rw = 0.5,   rh = 0.5, label = "Bottom-Left Quarter",  icon = "󰕰", comp = { 0.5, 0.5, 0.5, 0.5 } },
			{ rx = 0.5,   ry = 0.5, rw = 0.5,   rh = 0.5, label = "Bottom-Right Quarter", icon = "󰕰", comp = { 0.0, 0.5, 0.5, 0.5 } },
		},
	},
	{
		name = "Top / Bottom Stack",
		slots = {
			{ rx = 0.0,   ry = 0.0, rw = 1.0,   rh = 0.5, label = "Top Half (50%)",       icon = "󰯋", comp = { 0.0, 0.5, 1.0, 0.5 } },
			{ rx = 0.0,   ry = 0.5, rw = 1.0,   rh = 0.5, label = "Bottom Half (50%)",    icon = "󰯋", comp = { 0.0, 0.0, 1.0, 0.5 } },
		},
	},
}

local function json_escape(s)
	s = tostring(s or "")
	s = s:gsub("\\", "\\\\")
	s = s:gsub('"', '\\"')
	s = s:gsub("\n", " ")
	s = s:gsub("\r", " ")
	s = s:gsub("\t", " ")
	return s
end

local function shell_quote(s)
	return "'" .. tostring(s or ""):gsub("'", "'\\''") .. "'"
end

local function load_settings_from_disk()
	local f = io.open(QUICKSHELL_SETTINGS, "r")
	if not f then
		return
	end
	local raw = f:read("*a")
	f:close()
	if not raw or #raw == 0 then
		return
	end

	local function read_bool(key, default)
		local v = raw:match('"' .. key .. '"%s*:%s*(%a+)')
		if v == "true" then return true end
		if v == "false" then return false end
		return default
	end
	local function read_str(key, default)
		local v = raw:match('"' .. key .. '"%s*:%s*"([^"]*)"')
		return v or default
	end
	local function read_num(key, default)
		local v = raw:match('"' .. key .. '"%s*:%s*(%-?%d+)')
		return tonumber(v) or default
	end

	cfg.enabled = read_bool("floatSnapEnabled", cfg.enabled)
	cfg.top_bar = read_bool("floatSnapTopBar", cfg.top_bar)
	cfg.directional = read_bool("floatSnapDirectional", cfg.directional)
	cfg.assist = read_bool("floatSnapAssist", cfg.assist)
	cfg.unsnap_on_drag = read_bool("floatSnapUnsnapOnDrag", cfg.unsnap_on_drag)
	cfg.side_mode = read_str("floatSnapSideMode", cfg.side_mode)
	cfg.top_action = read_str("floatSnapTopAction", cfg.top_action)
	cfg.edge_threshold = math.max(8, math.min(80, read_num("floatSnapEdgeThreshold", cfg.edge_threshold)))
	cfg.gap = math.max(0, math.min(32, read_num("floatSnapGap", cfg.gap)))
	cfg.auto_commit_ms = math.max(0, math.min(6000, read_num("floatSnapAutoCommitMs", cfg.auto_commit_ms)))
end

local function get_vec2(v)
	if type(v) ~= "table" then
		return nil, nil
	end
	local x = tonumber(v.x or v[1])
	local y = tonumber(v.y or v[2])
	return x, y
end

local function get_monitor_metrics(mon)
	mon = mon or hl.get_monitor_at_cursor() or hl.get_active_monitor()
	if not mon then
		return {
			name = "",
			mx = 0, my = 0, mw = 1280, mh = 720,
			area = { x = 0, y = 0, w = 1280, h = 720 },
		}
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
		mon = mon,
		name = tostring(mon.name or ""),
		mx = math.floor(mx + 0.5),
		my = math.floor(my + 0.5),
		mw = lw,
		mh = lh,
		area = {
			x = math.floor(mx + r_left + 0.5),
			y = math.floor(my + r_top + 0.5),
			w = math.floor(math.max(320, lw - r_left - r_right) + 0.5),
			h = math.floor(math.max(240, lh - r_top - r_bottom) + 0.5),
		},
	}
end

local function has_adjacent_monitor(m, side)
	if not m or not m.name then
		return false
	end
	local ok, mons = pcall(hl.get_monitors)
	if not ok or type(mons) ~= "table" or #mons <= 1 then
		return false
	end
	local tol = 24
	for _, om in ipairs(mons) do
		if om and tostring(om.name or "") ~= m.name then
			local o = get_monitor_metrics(om)
			local overlap_y = math.min(m.my + m.mh, o.my + o.mh) - math.max(m.my, o.my) > 40
			local overlap_x = math.min(m.mx + m.mw, o.mx + o.mw) - math.max(m.mx, o.mx) > 40
			if side == "left" and overlap_y and math.abs((o.mx + o.mw) - m.mx) <= tol then
				return true
			elseif side == "right" and overlap_y and math.abs(o.mx - (m.mx + m.mw)) <= tol then
				return true
			elseif side == "top" and overlap_x and math.abs((o.my + o.mh) - m.my) <= tol then
				return true
			elseif side == "bottom" and overlap_x and math.abs(o.my - (m.my + m.mh)) <= tol then
				return true
			end
		end
	end
	return false
end

local function get_hypr_border_size()
	local ok, b = pcall(hl.get_config, "general.border_size")
	if ok and tonumber(b) then
		return math.max(0, math.floor(tonumber(b)))
	end
	return 0
end

local function get_hypr_gaps_out()
	local ok, g = pcall(hl.get_config, "general.gaps_out")
	if ok and type(g) == "table" then
		return {
			top = math.max(0, math.floor(tonumber(g.top or g[1]) or 0)),
			right = math.max(0, math.floor(tonumber(g.right or g[2]) or 0)),
			bottom = math.max(0, math.floor(tonumber(g.bottom or g[3]) or 0)),
			left = math.max(0, math.floor(tonumber(g.left or g[4]) or 0)),
		}
	elseif ok and tonumber(g) then
		local v = math.max(0, math.floor(tonumber(g)))
		return { top = v, right = v, bottom = v, left = v }
	end
	local v = math.max(0, math.floor(tonumber(cfg.gap) or 0))
	return { top = v, right = v, bottom = v, left = v }
end

local function get_hypr_gaps_in()
	local ok, g = pcall(hl.get_config, "general.gaps_in")
	if ok and type(g) == "table" then
		local v = tonumber(g.top or g[1]) or tonumber(cfg.gap) or 5
		return math.max(0, math.floor(v))
	elseif ok and tonumber(g) then
		return math.max(0, math.floor(tonumber(g)))
	end
	return math.max(0, math.floor((tonumber(cfg.gap) or 8) / 2))
end

local function maximized_box(area)
	local b = get_hypr_border_size()
	local go = get_hypr_gaps_out()
	return {
		x = math.floor(area.x + go.left + b),
		y = math.floor(area.y + go.top + b),
		w = math.max(240, math.floor(area.w - go.left - go.right - b * 2)),
		h = math.max(180, math.floor(area.h - go.top - go.bottom - b * 2)),
	}
end

local function slot_box(area, rx, ry, rw, rh, gap)
	local go = get_hypr_gaps_out()
	local gi = get_hypr_gaps_in()
	local seam = (gi > 0) and (gi * 2) or math.max(0, math.floor(tonumber(gap) or 0))
	local b = get_hypr_border_size()
	local ix = area.x + go.left
	local iy = area.y + go.top
	local iw = math.max(240, area.w - go.left - go.right)
	local ih = math.max(180, area.h - go.top - go.bottom)

	local pad_l = (rx > 0.001) and math.floor(seam / 2) or 0
	local pad_r = (rx + rw < 0.999) and math.ceil(seam / 2) or 0
	local pad_t = (ry > 0.001) and math.floor(seam / 2) or 0
	local pad_b = (ry + rh < 0.999) and math.ceil(seam / 2) or 0

	local x1 = ix + math.floor(rx * iw + 0.5)
	local x2 = ix + math.floor((rx + rw) * iw + 0.5)
	local y1 = iy + math.floor(ry * ih + 0.5)
	local y2 = iy + math.floor((ry + rh) * ih + 0.5)

	local bx = x1 + pad_l + b
	local by = y1 + pad_t + b
	local bw = math.max(200, (x2 - x1) - pad_l - pad_r - b * 2)
	local bh = math.max(160, (y2 - y1) - pad_t - pad_b - b * 2)
	return { x = bx, y = by, w = bw, h = bh }
end

local function clamp_box_to_area(box, area, pad)
	if not box or not area then
		return box
	end
	local p = pad or 12
	local max_w = math.max(320, area.w - p * 2)
	local max_h = math.max(240, area.h - p * 2)
	local w = math.floor(math.max(260, math.min(max_w, tonumber(box.w) or 800)))
	local h = math.floor(math.max(200, math.min(max_h, tonumber(box.h) or 600)))
	local min_x = area.x + p
	local min_y = area.y + p
	local max_x = math.max(min_x, area.x + area.w - w - p)
	local max_y = math.max(min_y, area.y + area.h - h - p)
	local x = math.floor(math.max(min_x, math.min(max_x, tonumber(box.x) or (area.x + math.floor((area.w - w) / 2)))))
	local y = math.floor(math.max(min_y, math.min(max_y, tonumber(box.y) or (area.y + math.floor((area.h - h) / 2)))))
	return { x = x, y = y, w = w, h = h }
end

local function box_roughly_matches(a, b, tol)
	if not a or not b then
		return false
	end
	local t = tol or 36
	return math.abs(a.x - b.x) <= t
		and math.abs(a.y - b.y) <= t
		and math.abs(a.w - b.w) <= t
		and math.abs(a.h - b.h) <= t
end

local function box_overlap_area(a, b)
	if not a or not b then
		return 0
	end
	local ix = math.min(a.x + a.w, b.x + b.w) - math.max(a.x, b.x)
	local iy = math.min(a.y + a.h, b.y + b.h) - math.max(a.y, b.y)
	if ix <= 0 or iy <= 0 then
		return 0
	end
	return ix * iy
end

local function is_corner_slot(slot)
	if not slot then
		return false
	end
	local rx, ry, rw, rh = slot[1], slot[2], slot[3], slot[4]
	return math.abs(rw - 0.5) < 0.02
		and math.abs(rh - 0.5) < 0.02
		and (math.abs(rx) < 0.02 or math.abs(rx - 0.5) < 0.02)
		and (math.abs(ry) < 0.02 or math.abs(ry - 0.5) < 0.02)
end

local function is_half_split_slot(slot)
	if not slot then
		return false
	end
	local rw, rh = slot[3], slot[4]
	-- Vertical two-way splits (50/50, 67/33, or custom resized ratios) or horizontal top/bottom splits
	local vertical_two_way = math.abs(rh - 1.0) < 0.03 and rw >= 0.20 and rw <= 0.80
	local horiz_two_way = math.abs(rw - 1.0) < 0.03 and rh >= 0.20 and rh <= 0.80
	return vertical_two_way or horiz_two_way
end

local STANDARD_SPLIT_SLOTS = {
	{ 0.0,   0.0, 0.5,   1.0 },
	{ 0.5,   0.0, 0.5,   1.0 },
	{ 0.0,   0.0, 1.0,   0.5 },
	{ 0.0,   0.5, 1.0,   0.5 },
	{ 0.0,   0.0, 0.5,   0.5 },
	{ 0.5,   0.0, 0.5,   0.5 },
	{ 0.0,   0.5, 0.5,   0.5 },
	{ 0.5,   0.5, 0.5,   0.5 },
	{ 0.0,   0.0, 0.667, 1.0 },
	{ 0.667, 0.0, 0.333, 1.0 },
	{ 0.333, 0.0, 0.667, 1.0 },
	{ 0.0,   0.0, 0.333, 1.0 },
	{ 0.333, 0.0, 0.334, 1.0 },
}

local function local_box(box, m)
	if not box then
		return nil
	end
	return {
		x = math.floor(box.x - m.mx),
		y = math.floor(box.y - m.my),
		w = math.floor(box.w),
		h = math.floor(box.h),
	}
end

local function encode_box_json(b)
	if not b then
		return "null"
	end
	return string.format('{"x":%d,"y":%d,"w":%d,"h":%d}', b.x, b.y, b.w, b.h)
end

function S.init(M, helpers)
	local workspace_is_floating = helpers.workspace_is_floating
	local win_key = helpers.win_key
	local get_window_by_key = helpers.get_window_by_key
	local get_window_size = helpers.get_window_size
	local set_window_floating = helpers.set_window_floating
	local clear_manually_tiled = helpers.clear_manually_tiled or function() end
	local mark_auto_floated = helpers.mark_auto_floated or function() end

	load_settings_from_disk()

	-- Per-window remembered pre-snap floating sizes { [win_key] = { w, h } }
	local pre_snap_sizes = {}
	-- Per-window tracked snapped split slot { [win_key] = { slot = {rx,ry,rw,rh}, box = {x,y,w,h} } }
	-- Snapped windows live as compositor-tiled (`floating = false`) targets inside `lua:floating`'s
	-- native `recalculate(ctx)` so apps (Spotifast, Electron, GTK, Qt) honor split bounds & F11/Super+F restore!
	local snapped_slots = {}
	-- Active top-bar snap layout template per workspace so newly opened windows fill remaining slots
	-- { [ws_id] = { layout_idx = number, slots = { { rx, ry, rw, rh, win_key = string|nil }, ... } } }
	local active_ws_layouts = {}
	-- Per-window border-respecting floating maximize & F11 fullscreen restore state (for free-floating windows)
	local maximized_windows = {}
	local pre_max_geom = {}
	local pre_fs_geom = {}
	local pre_fs_was_max = {}
	local last_float_geom = {}
	local internal_fs_guard = {}
	local settle_gen = {}
	-- Exact drop box when a snapped (tiled) window is dragged into open space (Windows 11 Unsnap-on-Drag)
	local pending_drop_boxes = {}
	-- Real mouse button state & live split-divider dragging
	local lmb_down = false
	local rmb_down = false
	local seam_drag = {
		active = false,
		ws = nil,
		area = nil,
		axis = nil,       -- "v" | "h"
		orig_seam = nil,
		last_seam = nil,
		panes = nil,      -- { { key = string, orig_slot = {rx,ry,rw,rh}, side = "left"|"right"|"top"|"bottom" }, ... }
	}
	-- Monotonic tick counter to suppress false drag detection right after programmatic snap moves
	local suppress_ticks = 0
	local last_ipc_sig = ""
	local overlay_visible = false
	-- If dwell auto-commit snaps while the mouse button is still held, re-lock the slot on button release
	local pending_reapply = nil -- { key = string, box = table, slot = table|nil, is_max = bool, ticks_left = number }

	local function trigger_recalc()
		local ws = hl.get_active_workspace()
		if not ws or not M.is_floating(ws.tiled_layout) then
			return
		end
		pcall(function()
			hl.dispatch(hl.dsp.layout("recalc"))
		end)
	end

	local function strip_legacy_snap_tags(live_wins)
		for _, w in pairs(live_wins or {}) do
			local tags = w and w.tags
			local to_remove = {}
			if type(tags) == "table" then
				for _, t in ipairs(tags) do
					local ts = tostring(t)
					if ts:sub(1, 6) == "fsnap_" then
						to_remove[#to_remove + 1] = ts
					end
				end
			end
			for _, ts in ipairs(to_remove) do
				pcall(function()
					hl.dispatch(hl.dsp.window.tag({ action = "remove", tag = ts, window = w }))
				end)
			end
		end
	end

	local prev = { key = nil, wx = 0, wy = 0, ww = 0, wh = 0, cx = 0, cy = 0, cur_moved = false, floating = true }
	local drag = {
		active = false,
		win_key = nil,
		prev_slot = nil,
		started_from_snapped = false,
		start_cx = 0,
		start_cy = 0,
		start_wx = 0,
		start_wy = 0,
		vx = 0,
		vy = 0,
		still_ticks = 0,
		top_bar_open = false,
		unsnapped_this_drag = false,
		started_with_super = false,
		dwell_sig = "",
		dwell_ticks = 0,
		candidate = nil, -- { mon, box, comp, label, sublabel, icon, hl, hs, show_top_bar, tbx, tby }
	}

	function M.is_window_snapped(key)
		return key ~= nil and snapped_slots[key] ~= nil
	end

	function M.get_snapped_slot(key)
		local rec = key and snapped_slots[key]
		return rec and rec.slot or nil
	end

	function M.update_snapped_slot_box(key, box)
		local rec = key and snapped_slots[key]
		if rec and box then
			rec.box = { x = math.floor(box.x), y = math.floor(box.y), w = math.floor(box.w), h = math.floor(box.h) }
		end
	end

	function M.is_unsnapping_drop(key)
		return key ~= nil and pending_drop_boxes[key] ~= nil
	end

	function M.peek_pending_drop_box(key)
		return key and pending_drop_boxes[key] or nil
	end

	function M.take_pending_drop_box(key)
		if not key then
			return nil
		end
		local b = pending_drop_boxes[key]
		pending_drop_boxes[key] = nil
		return b
	end

	function M.is_window_maximized(key)
		if not key then
			return false
		end
		if maximized_windows[key] ~= nil then
			return true
		end
		local w = get_window_by_key(key)
		return w ~= nil and w.fullscreen == 1
	end

	local function is_super_down()
		local ok1, l = pcall(hl.is_key_down, "Super_L")
		if ok1 and l then return true end
		local ok2, r = pcall(hl.is_key_down, "Super_R")
		if ok2 and r then return true end
		return false
	end

	local function send_hide()
		if not overlay_visible and last_ipc_sig == "" then
			return
		end
		overlay_visible = false
		last_ipc_sig = ""
		pcall(hl.exec_cmd, "quickshell ipc call snap hide")
	end

	local function send_preview(cand)
		if not cand or (not cand.box and not cand.show_top_bar) then
			send_hide()
			return
		end
		local m = cand.mon
		local lb = local_box(cand.box, m)
		local lc = local_box(cand.comp, m)
		local ltbx = math.floor((cand.tbx or 0) - m.mx)
		local ltby = math.floor((cand.tby or 8) - m.my)
		local sig = string.format(
			"%s|%d|%d|%d|%s|%s|%s|%s",
			m.name,
			cand.show_top_bar and 1 or 0,
			cand.hl or -1,
			cand.hs or -1,
			lb and (lb.x .. "," .. lb.y .. "," .. lb.w .. "," .. lb.h) or "-",
			lc and (lc.x .. "," .. lc.y .. "," .. lc.w .. "," .. lc.h) or "-",
			cand.label or "",
			cand.sublabel or ""
		)
		if sig == last_ipc_sig then
			return
		end
		last_ipc_sig = sig
		overlay_visible = true
		local payload = string.format(
			'{"active":true,"mon":"%s","topBar":%s,"tbx":%d,"tby":%d,"hl":%d,"hs":%d,"box":%s,"comp":%s,"label":"%s","sublabel":"%s","icon":"%s","autoCommitMs":%d}',
			json_escape(m.name),
			cand.show_top_bar and "true" or "false",
			ltbx,
			ltby,
			cand.hl or -1,
			cand.hs or -1,
			encode_box_json(lb),
			encode_box_json(lc),
			json_escape(cand.label or ""),
			json_escape(cand.sublabel or ""),
			json_escape(cand.icon or "󰯌"),
			(cand.box and cfg.auto_commit_ms > 0) and cfg.auto_commit_ms or 0
		)
		pcall(hl.exec_cmd, "quickshell ipc call snap update " .. shell_quote(payload))
	end

	local function get_win_box(win)
		if not win then
			return nil
		end
		local wx, wy = get_vec2(win.at)
		local ww, wh = get_window_size(win)
		if not wx or not wy or ww <= 0 or wh <= 0 then
			return nil
		end
		return { x = wx, y = wy, w = ww, h = wh }
	end

	local function record_float_geom(win, from_resize)
		if not win or not win.mapped or not win.floating then
			return
		end
		if win.fullscreen and win.fullscreen ~= 0 then
			return
		end
		local key = win_key(win)
		if not key or maximized_windows[key] or snapped_slots[key] then
			return
		end
		local wb = get_win_box(win)
		if wb and wb.w >= 200 and wb.h >= 150 then
			last_float_geom[key] = wb
			if M.remember_window_size then
				M.remember_window_size(win, wb.w, wb.h, from_resize)
			end
		end
	end

	local function detect_window_slot(win, area)
		if not win or not area then
			return nil
		end
		local key = win_key(win)
		local wb = get_win_box(win)
		if not wb then
			return nil
		end
		-- Check tracked slot first: compositor-tiled snapped windows are authoritative!
		if key and snapped_slots[key] then
			local rec = snapped_slots[key]
			local live_box = rec.slot and slot_box(area, rec.slot[1], rec.slot[2], rec.slot[3], rec.slot[4], cfg.gap) or rec.box
			if not win.floating or box_roughly_matches(wb, rec.box, 56) or box_roughly_matches(wb, live_box, 56) then
				return rec.slot, live_box
			else
				snapped_slots[key] = nil
			end
		end
		-- Fallback: geometric detection against standard split zones (survives config reloads & shell restarts)
		for _, s in ipairs(STANDARD_SPLIT_SLOTS) do
			local sb = slot_box(area, s[1], s[2], s[3], s[4], cfg.gap)
			if box_roughly_matches(wb, sb, 52) then
				return s, sb
			end
		end
		return nil
	end

	local function list_workspace_candidates(ws, exclude_keys)
		local out = {}
		if not ws then
			return out
		end
		local wins = hl.get_workspace_windows(ws) or {}
		for _, w in ipairs(wins) do
			local wk = win_key(w)
			if wk and not (exclude_keys and exclude_keys[wk])
				and w.mapped and not w.hidden
				and not w.pinned
				and (not w.fullscreen or w.fullscreen == 0) then
				local wb = get_win_box(w)
				-- Skip tiny utility dialogs / Picture-in-Picture popouts so auto-split never stretches them
				if not wb or wb.w >= 260 or wb.h >= 200 then
					out[#out + 1] = w
				end
			end
		end
		table.sort(out, function(a, b)
			return (tonumber(a.focus_history_id) or 9999) < (tonumber(b.focus_history_id) or 9999)
		end)
		return out
	end

	local function is_slot_occupied(ws, area, target_box, exclude_keys)
		if not ws or not area or not target_box then
			return nil
		end
		local target_area = math.max(1, target_box.w * target_box.h)
		local wins = list_workspace_candidates(ws, exclude_keys)
		for _, w in ipairs(wins) do
			local wb = get_win_box(w)
			if wb then
				if box_roughly_matches(wb, target_box, 36) then
					return w
				end
				-- Only treat partially-overlapping windows as occupants if they are already snapped
				local w_slot = detect_window_slot(w, area)
				if w_slot then
					local ov = box_overlap_area(wb, target_box)
					local win_area = math.max(1, wb.w * wb.h)
					if (ov / target_area) >= 0.40 or (ov / win_area) >= 0.40 then
						return w
					end
				end
			end
		end
		return nil
	end

	-- When snapping to any corner, check if another window currently occupies a half-split
	-- containing that corner so it can shrink into the sibling quarter and share the split.
	local function find_half_split_to_share(ws, area, corner_slot, snapped_key)
		if not ws or not area or not is_corner_slot(corner_slot) then
			return nil, nil
		end
		local rx, ry = corner_slot[1], corner_slot[2]
		local sib_y = (ry < 0.25) and 0.5 or 0.0
		local sib_x = (rx < 0.25) and 0.5 or 0.0
		local checks = {
			-- Vertical half containing this corner (Left Half or Right Half)
			{ half = { rx, 0.0, 0.5, 1.0 }, sibling = { rx, sib_y, 0.5, 0.5 } },
			-- Horizontal half containing this corner (Top Half or Bottom Half)
			{ half = { 0.0, ry, 1.0, 0.5 }, sibling = { sib_x, ry, 0.5, 0.5 } },
		}
		-- Also support 67/33 vertical half-splits while preserving their actual pane width
		if rx < 0.25 then
			checks[#checks + 1] = { half = { 0.0, 0.0, 0.667, 1.0 }, sibling = { 0.0, sib_y, 0.667, 0.5 } }
			checks[#checks + 1] = { half = { 0.0, 0.0, 0.333, 1.0 }, sibling = { 0.0, sib_y, 0.333, 0.5 } }
		else
			checks[#checks + 1] = { half = { 0.667, 0.0, 0.333, 1.0 }, sibling = { 0.667, sib_y, 0.333, 0.5 } }
		end

		local exclude = snapped_key and { [snapped_key] = true } or nil
		local wins = list_workspace_candidates(ws, exclude)
		for _, chk in ipairs(checks) do
			local half_box = slot_box(area, chk.half[1], chk.half[2], chk.half[3], chk.half[4], cfg.gap)
			for _, w in ipairs(wins) do
				local wb = get_win_box(w)
				if wb and box_roughly_matches(wb, half_box, 38) then
					return w, chk.sibling
				end
			end
		end
		return nil, nil
	end

	local function resolve_smart_comp_slot(ws, area, slot, default_comp_slot, exclude_keys)
		if not area or not slot then
			return nil
		end
		if is_corner_slot(slot) then
			local rx, ry = slot[1], slot[2]
			local sib_y = (ry < 0.25) and 0.5 or 0.0
			local sib_x = (rx < 0.25) and 0.5 or 0.0
			local same_col = { rx, sib_y, 0.5, 0.5 }
			local same_row = { sib_x, ry, 0.5, 0.5 }
			local candidates = {}
			if default_comp_slot then
				candidates[#candidates + 1] = default_comp_slot
			end
			candidates[#candidates + 1] = same_col
			candidates[#candidates + 1] = same_row
			for _, cslot in ipairs(candidates) do
				local cbox = slot_box(area, cslot[1], cslot[2], cslot[3], cslot[4], cfg.gap)
				if not is_slot_occupied(ws, area, cbox, exclude_keys) then
					return cslot
				end
			end
			return nil
		end
		if not default_comp_slot then
			return nil
		end
		local cbox = slot_box(area, default_comp_slot[1], default_comp_slot[2], default_comp_slot[3], default_comp_slot[4], cfg.gap)
		if is_slot_occupied(ws, area, cbox, exclude_keys) then
			return nil
		end
		return default_comp_slot
	end

	local function apply_box_to_window(win, box, record_presnap, focus_win, slot_meta, is_max, from_settle, opts)
		if not win or not box then
			return false
		end
		opts = opts or {}
		local key = win_key(win)
		if key then
			if not from_settle then
				settle_gen[key] = (settle_gen[key] or 0) + 1
			end
			if not is_max then
				maximized_windows[key] = nil
				pre_max_geom[key] = nil
			end
			if record_presnap and not pre_snap_sizes[key] and win.floating then
				local cw, ch = get_window_size(win)
				if cw >= 360 and ch >= 260 then
					pre_snap_sizes[key] = { w = cw, h = ch }
				end
			end
			pending_drop_boxes[key] = nil
		end

		suppress_ticks = opts.suppress_ticks or 8

		local adj_box = { x = math.floor(box.x), y = math.floor(box.y), w = math.floor(box.w), h = math.floor(box.h) }

		if key and hl.plugin and hl.plugin.hyprbars and hl.plugin.hyprbars.bar_height_for then
			local ok_bh, bh = pcall(hl.plugin.hyprbars.bar_height_for, key)
			bh = (ok_bh and tonumber(bh)) or 0
			if bh > 0 then
				local m = get_monitor_metrics(win.workspace and win.workspace.monitor)
				local go = get_hypr_gaps_out()
				local b = get_hypr_border_size()
				local min_top = math.floor(m.area.y + go.top + b + bh)
				if adj_box.y < min_top then
					local delta = min_top - adj_box.y
					adj_box.y = min_top
					adj_box.h = math.max(160, adj_box.h - delta)
				end
			end
		end

		-- Keep EVERY window on a `lua:floating` workspace genuinely `floating = true` (even when snapped!)
		-- so z-order (`bring_to_top`) works naturally between snapped and free-floating windows without burial.
		if key then
			if slot_meta then
				snapped_slots[key] = {
					slot = { slot_meta[1], slot_meta[2], slot_meta[3], slot_meta[4] },
					box = { x = adj_box.x, y = adj_box.y, w = adj_box.w, h = adj_box.h },
				}
			elseif not is_max then
				snapped_slots[key] = nil
			end
			if not opts.skip_save and M._save_state then M._save_state() end
		end
		if win.fullscreen == 1 then
			pcall(function()
				hl.dispatch(hl.dsp.window.fullscreen_state({ internal = 0, client = 0, window = win }))
			end)
		end
		if not win.floating then
			if key then
				clear_manually_tiled(key)
				mark_auto_floated(key, true)
			end
			if set_window_floating then
				set_window_floating(win, true)
			else
				pcall(function()
					hl.dispatch(hl.dsp.window.float({ action = "set", window = win }))
				end)
			end
		end
		local ok = pcall(function()
			hl.dispatch(hl.dsp.window.resize({
				x = adj_box.w,
				y = adj_box.h,
				relative = false,
				window = win,
			}))
			hl.dispatch(hl.dsp.window.move({
				x = adj_box.x,
				y = adj_box.y,
				relative = false,
				window = win,
			}))
			if focus_win then
				hl.dispatch(hl.dsp.focus({ window = win }))
				hl.dispatch(hl.dsp.window.bring_to_top())
			end
		end)
		return ok
	end

	local function apply_box_with_settle(win, box, record_presnap, focus_win, slot_meta, is_max)
		local key = win_key(win)
		local was_tiled = (win and not win.floating)
		local target_box = { x = math.floor(box.x), y = math.floor(box.y), w = math.floor(box.w), h = math.floor(box.h) }
		local ok = apply_box_to_window(win, target_box, record_presnap, focus_win, slot_meta, is_max)
		-- Only re-apply at 45ms when transitioning out of tiled state (`was_tiled`); re-applying on an
		-- already-floating window mid-flight interrupts Hyprland's Windows 11 `windowsMove` animation!
		if ok and key and was_tiled then
			local gen = settle_gen[key] or 0
			hl.timer(function()
				if settle_gen[key] ~= gen then
					return
				end
				local fresh = get_window_by_key(key)
				if fresh and fresh.mapped and workspace_is_floating(fresh.workspace) then
					apply_box_to_window(fresh, target_box, false, false, slot_meta, is_max, true, { skip_save = true })
				end
			end, { timeout = 45, type = "oneshot" })
		end
		return ok
	end

	local function ws_layout_id(ws)
		if not ws then
			return nil
		end
		if ws.addressable_name and tostring(ws.addressable_name) ~= "" then
			return tostring(ws.addressable_name)
		end
		if ws.id ~= nil then
			return tostring(ws.id)
		end
		return nil
	end

	local function prune_ws_layout(ws)
		local wid = ws_layout_id(ws)
		if not wid then
			return nil
		end
		local rec = active_ws_layouts[wid]
		if not rec or type(rec.slots) ~= "table" then
			return nil
		end
		local m = get_monitor_metrics(ws.monitor)
		local occupied = 0
		local empty = 0
		for _, sl in ipairs(rec.slots) do
			if sl.win_key then
				local w = get_window_by_key(sl.win_key)
				local w_ws_id = w and ws_layout_id(w.workspace) or nil
				local still_valid = false
				if w and w.mapped and not w.hidden and w_ws_id == wid and (not w.fullscreen or w.fullscreen == 0) then
					local sb = slot_box(m.area, sl.rx, sl.ry, sl.rw, sl.rh, cfg.gap)
					local wb = get_win_box(w)
					if snapped_slots[sl.win_key] or (wb and box_roughly_matches(wb, sb, 56)) then
						still_valid = true
					end
				end
				if still_valid then
					occupied = occupied + 1
				else
					sl.win_key = nil
					empty = empty + 1
				end
			else
				empty = empty + 1
			end
		end
		if occupied == 0 or empty == 0 then
			active_ws_layouts[wid] = nil
			return nil
		end
		return rec
	end

	local function record_ws_snap_layout(ws, m, layout_idx, chosen_slot_idx, wkey)
		local wid = ws_layout_id(ws)
		local lay = SNAP_LAYOUTS[layout_idx]
		if not wid or not lay or type(lay.slots) ~= "table" or #lay.slots < 2 then
			return
		end
		local slots = {}
		local area = m and m.area or get_monitor_metrics(ws.monitor).area
		local others = list_workspace_candidates(ws, wkey and { [wkey] = true } or nil)
		for i, sl in ipairs(lay.slots) do
			local occ_key = nil
			if i == chosen_slot_idx then
				occ_key = wkey
			else
				local sb = slot_box(area, sl.rx, sl.ry, sl.rw, sl.rh, cfg.gap)
				for _, ow in ipairs(others) do
					local ok_key = win_key(ow)
					local wb = get_win_box(ow)
					if ok_key and wb and (snapped_slots[ok_key] or detect_window_slot(ow, area))
						and box_roughly_matches(wb, sb, 48) then
						occ_key = ok_key
						break
					end
				end
			end
			slots[i] = { rx = sl.rx, ry = sl.ry, rw = sl.rw, rh = sl.rh, win_key = occ_key }
		end
		active_ws_layouts[wid] = { layout_idx = layout_idx, slots = slots }
		prune_ws_layout(ws)
	end

	local function mark_ws_layout_slot_occupied(ws, area, slot_meta, wkey)
		local wid = ws_layout_id(ws)
		if not wid or not slot_meta or not wkey then
			return
		end
		local rec = active_ws_layouts[wid]
		if not rec or type(rec.slots) ~= "table" then
			return
		end
		for _, sl in ipairs(rec.slots) do
			if math.abs(sl.rx - slot_meta[1]) < 0.03 and math.abs(sl.ry - slot_meta[2]) < 0.03
				and math.abs(sl.rw - slot_meta[3]) < 0.03 and math.abs(sl.rh - slot_meta[4]) < 0.03 then
				sl.win_key = wkey
				break
			end
		end
		prune_ws_layout(ws)
	end

	local function remove_key_from_ws_layouts(key)
		if not key then
			return
		end
		for wid, rec in pairs(active_ws_layouts) do
			if rec and type(rec.slots) == "table" then
				local changed = false
				local occupied = 0
				for _, sl in ipairs(rec.slots) do
					if sl.win_key == key then
						sl.win_key = nil
						changed = true
					elseif sl.win_key ~= nil then
						occupied = occupied + 1
					end
				end
				if changed and occupied == 0 then
					active_ws_layouts[wid] = nil
				end
			end
		end
	end

	function M.release_snap_window(key, win)
		if not key then
			return
		end
		snapped_slots[key] = nil
		maximized_windows[key] = nil
		pre_max_geom[key] = nil
		pre_fs_geom[key] = nil
		pre_fs_was_max[key] = nil
		pre_snap_sizes[key] = nil
		pending_drop_boxes[key] = nil
		remove_key_from_ws_layouts(key)
		if seam_drag.active then
			seam_drag.active = false
		end
	end

	function M.snapshot_workspace_snap_state(ws)
		if not ws then
			return nil
		end
		local wid = ws_layout_id(ws)
		local snapped = {}
		local floating_boxes = {}
		local has_any = false
		local wins = hl.get_workspace_windows(ws) or {}
		for _, w in ipairs(wins) do
			local k = win_key(w)
			if k and w.mapped and not w.hidden then
				local rec = snapped_slots[k]
				if rec and rec.slot then
					snapped[k] = {
						slot = { rec.slot[1], rec.slot[2], rec.slot[3], rec.slot[4] },
					}
					has_any = true
				elseif w.floating then
					local wb = get_win_box(w)
					if wb and wb.w >= 160 and wb.h >= 120 then
						floating_boxes[k] = { x = wb.x, y = wb.y, w = wb.w, h = wb.h }
						has_any = true
					end
				end
			end
		end
		local ws_lay = nil
		if wid and active_ws_layouts[wid] and type(active_ws_layouts[wid].slots) == "table" then
			local slots_copy = {}
			for i, sl in ipairs(active_ws_layouts[wid].slots) do
				slots_copy[i] = { rx = sl.rx, ry = sl.ry, rw = sl.rw, rh = sl.rh, win_key = sl.win_key }
			end
			ws_lay = { layout_idx = active_ws_layouts[wid].layout_idx, slots = slots_copy }
		end
		if not has_any then
			return nil
		end
		return {
			snapped = snapped,
			floating_boxes = floating_boxes,
			ws_layout = ws_lay,
		}
	end

	function M.restore_workspace_snap_state(ws, snap)
		if not ws or type(snap) ~= "table" then
			return false
		end
		local wid = ws_layout_id(ws)
		local m = get_monitor_metrics(ws.monitor)
		local area = m and m.area
		if not area then
			return false
		end
		local restored_snapped = 0
		local restored_floating = 0
		local wins = hl.get_workspace_windows(ws) or {}
		local by_key = {}
		for _, w in ipairs(wins) do
			local k = win_key(w)
			if k and w.mapped and not w.hidden then
				by_key[k] = w
			end
		end

		if type(snap.snapped) == "table" then
			for k, rec in pairs(snap.snapped) do
				local w = by_key[k]
				if w and rec and rec.slot then
					local sb = slot_box(area, rec.slot[1], rec.slot[2], rec.slot[3], rec.slot[4], cfg.gap)
					apply_box_to_window(w, sb, false, false, rec.slot, false, false, { skip_recalc = true, skip_save = true })
					restored_snapped = restored_snapped + 1
				end
			end
		end

		if wid and snap.ws_layout and type(snap.ws_layout.slots) == "table" then
			local slots_copy = {}
			for i, sl in ipairs(snap.ws_layout.slots) do
				local occ = (sl.win_key and by_key[sl.win_key] and snapped_slots[sl.win_key]) and sl.win_key or nil
				slots_copy[i] = { rx = sl.rx, ry = sl.ry, rw = sl.rw, rh = sl.rh, win_key = occ }
			end
			active_ws_layouts[wid] = { layout_idx = snap.ws_layout.layout_idx, slots = slots_copy }
		end

		if type(snap.floating_boxes) == "table" then
			for k, fb in pairs(snap.floating_boxes) do
				local w = by_key[k]
				if w and not snapped_slots[k] and fb then
					apply_box_to_window(w, fb, false, false, nil, false, false, { skip_recalc = true, skip_save = true })
					restored_floating = restored_floating + 1
				end
			end
		end

		if restored_snapped > 0 then
			trigger_recalc()
		end
		return (restored_snapped + restored_floating) > 0
	end

	-- Adapt/reflow sibling snapped windows on the workspace whenever a window's snap slot or layout changes,
	-- so remaining snapped windows expand/contract to fill complementary slots without leaving dead gaps.
	local function adapt_sibling_snapped_windows(ws, mon, moved_key, new_slot, layout_idx, chosen_slot_idx, comp_slot)
		if not ws or not mon or not mon.area or not moved_key or not new_slot then
			return false
		end
		local area = mon.area
		local siblings = {}
		local wins = hl.get_workspace_windows(ws) or {}
		for _, w in ipairs(wins) do
			local k = win_key(w)
			if k and k ~= moved_key and w.mapped and not w.hidden
				and (not w.fullscreen or w.fullscreen == 0)
				and snapped_slots[k] and snapped_slots[k].slot then
				local sl = snapped_slots[k].slot
				siblings[#siblings + 1] = {
					win = w,
					key = k,
					slot = sl,
					cx = sl[1] + sl[3] * 0.5,
					cy = sl[2] + sl[4] * 0.5,
				}
			end
		end
		if #siblings == 0 then
			return false
		end

		-- Build candidate remaining slots for the new layout.
		local rem_slots = {}
		if layout_idx and SNAP_LAYOUTS[layout_idx] and type(SNAP_LAYOUTS[layout_idx].slots) == "table" then
			for i, sl in ipairs(SNAP_LAYOUTS[layout_idx].slots) do
				if i ~= chosen_slot_idx then
					rem_slots[#rem_slots + 1] = { sl.rx, sl.ry, sl.rw, sl.rh }
				end
			end
		elseif comp_slot then
			if #siblings == 1 then
				rem_slots[1] = { comp_slot[1], comp_slot[2], comp_slot[3], comp_slot[4] }
			elseif #siblings >= 2 then
				-- Split the complementary region into stacked or side-by-side panes to fit existing snapped siblings.
				if comp_slot[3] >= comp_slot[4] then
					local half_w = comp_slot[3] * 0.5
					rem_slots[1] = { comp_slot[1], comp_slot[2], half_w, comp_slot[4] }
					rem_slots[2] = { comp_slot[1] + half_w, comp_slot[2], comp_slot[3] - half_w, comp_slot[4] }
				else
					local half_h = comp_slot[4] * 0.5
					rem_slots[1] = { comp_slot[1], comp_slot[2], comp_slot[3], half_h }
					rem_slots[2] = { comp_slot[1], comp_slot[2] + half_h, comp_slot[3], comp_slot[4] - half_h }
				end
			end
		end

		if #rem_slots == 0 then
			return false
		end

		-- Greedily assign each remaining slot to the spatially closest sibling snapped window.
		local used = {}
		local adapted = false
		for _, target_sl in ipairs(rem_slots) do
			local tcx = target_sl[1] + target_sl[3] * 0.5
			local tcy = target_sl[2] + target_sl[4] * 0.5
			local best_idx = nil
			local best_dist = math.huge
			for si, sib in ipairs(siblings) do
				if not used[si] then
					local dx = sib.cx - tcx
					local dy = sib.cy - tcy
					local d = dx * dx + dy * dy
					if d < best_dist then
						best_dist = d
						best_idx = si
					end
				end
			end
			if best_idx then
				used[best_idx] = true
				local sib = siblings[best_idx]
				local same = math.abs(sib.slot[1] - target_sl[1]) < 0.015
					and math.abs(sib.slot[2] - target_sl[2]) < 0.015
					and math.abs(sib.slot[3] - target_sl[3]) < 0.015
					and math.abs(sib.slot[4] - target_sl[4]) < 0.015
				if not same then
					local sb = slot_box(area, target_sl[1], target_sl[2], target_sl[3], target_sl[4], cfg.gap)
					apply_box_to_window(sib.win, sb, false, false, target_sl, false, false, { skip_recalc = true, skip_save = true })
					adapted = true
				end
			end
		end

		if adapted then
			trigger_recalc()
			if M._save_state then M._save_state() end
		end
		return adapted
	end

	function M.clear_workspace_snap_state(ws)
		if not ws then
			return
		end
		local wid = ws_layout_id(ws)
		if wid then
			active_ws_layouts[wid] = nil
		end
		local wins = hl.get_workspace_windows(ws) or {}
		for _, w in ipairs(wins) do
			local k = win_key(w)
			if k then
				snapped_slots[k] = nil
				maximized_windows[k] = nil
				pre_max_geom[k] = nil
				pre_snap_sizes[k] = nil
				pending_drop_boxes[k] = nil
			end
		end
		if seam_drag.active then
			seam_drag.active = false
		end
		send_hide()
	end

	function M.on_window_left_workspace(key, win)
		M.release_snap_window(key, win)
	end

	local function trigger_snap_assist(snapped_key, ws, m, slot, default_comp_slot)
		if not ws or not m then
			return
		end

		-- 1. If snapping to a corner and another window is split half on that side,
		--    automatically shrink the half-split window into the sibling quarter to share the split.
		if is_corner_slot(slot) then
			local half_win, sib_slot = find_half_split_to_share(ws, m.area, slot, snapped_key)
			if half_win and sib_slot then
				local sib_box = slot_box(m.area, sib_slot[1], sib_slot[2], sib_slot[3], sib_slot[4], cfg.gap)
				apply_box_with_settle(half_win, sib_box, true, false, sib_slot, false)
				send_hide()
				return
			end
		end

		if not cfg.assist then
			send_hide()
			return
		end

		local exclude = snapped_key and { [snapped_key] = true } or nil
		-- 2. Resolve an actually-empty complementary pane (never trigger Snap Assist if already occupied)
		local comp_slot = resolve_smart_comp_slot(ws, m.area, slot, default_comp_slot, exclude)
		if not comp_slot then
			send_hide()
			return
		end
		local comp_box = slot_box(m.area, comp_slot[1], comp_slot[2], comp_slot[3], comp_slot[4], cfg.gap)

		-- 3. Gather other windows on this workspace that are NOT already snapped into another pane
		local others = list_workspace_candidates(ws, exclude)
		local unsnapped = {}
		local has_snapped_other = false
		for _, w in ipairs(others) do
			if detect_window_slot(w, m.area) then
				has_snapped_other = true
			else
				unsnapped[#unsnapped + 1] = w
			end
		end

		if #unsnapped == 0 then
			send_hide()
			return
		end

		-- 4. Smart auto-split: if doing a half split (or filling the last remaining pane)
		--    and there is only ONE other unsnapped window, automatically split it into the complementary pane!
		if #unsnapped == 1 and (is_half_split_slot(slot) or has_snapped_other) then
			local partner = unsnapped[1]
			apply_box_with_settle(partner, comp_box, true, false, comp_slot, false)
			mark_ws_layout_slot_occupied(ws, m.area, comp_slot, win_key(partner))
			send_hide()
			return
		end

		local entries = {}
		for _, w in ipairs(unsnapped) do
			local wk = win_key(w)
			if wk then
				entries[#entries + 1] = string.format(
					'{"addr":"%s","title":"%s","cls":"%s"}',
					json_escape(wk),
					json_escape(w.title or w.class or "Window"),
					json_escape(w.class or "")
				)
			end
		end
		if #entries == 0 then
			send_hide()
			return
		end
		local lb = local_box(comp_box, m)
		local payload = string.format(
			'{"mon":"%s","box":%s,"gbox":%s,"windows":[%s]}',
			json_escape(m.name),
			encode_box_json(lb),
			encode_box_json(comp_box),
			table.concat(entries, ",")
		)
		overlay_visible = true
		last_ipc_sig = "assist"
		pcall(hl.exec_cmd, "quickshell ipc call snap assist " .. shell_quote(payload))
	end

	-- Inspect existing snapped windows on `ws` so snapping to a side smartly fills
	-- the remaining open space (e.g., 33% right when a 67% left window exists, or the
	-- empty bottom-right quarter when left 50% + top-right 25% exist).
	local function find_remaining_side_slot(ws, area, side, exclude_keys)
		if not ws or not area then
			return nil
		end
		local wins = list_workspace_candidates(ws, exclude_keys)
		local occupied = {}
		for _, w in ipairs(wins) do
			local sl = detect_window_slot(w, area)
			if sl then
				occupied[#occupied + 1] = sl
			end
		end
		if #occupied == 0 then
			return nil
		end

		local function has_slot(rx, ry, rw, rh)
			for _, s in ipairs(occupied) do
				if math.abs(s[1] - rx) < 0.03 and math.abs(s[2] - ry) < 0.03
					and math.abs(s[3] - rw) < 0.03 and math.abs(s[4] - rh) < 0.03 then
					return true
				end
			end
			return false
		end

		if side == "right" then
			if has_slot(0.0, 0.0, 0.667, 1.0) and not has_slot(0.667, 0.0, 0.333, 1.0) then
				return { 0.667, 0.0, 0.333, 1.0 }, { 0.0, 0.0, 0.667, 1.0 }, "Right Third (33%)", "Fits beside Left 67%"
			end
			if has_slot(0.0, 0.0, 0.333, 1.0) and has_slot(0.333, 0.0, 0.334, 1.0) and not has_slot(0.667, 0.0, 0.333, 1.0) then
				return { 0.667, 0.0, 0.333, 1.0 }, nil, "Right Column (33%)", "Completes 3-Column layout"
			end
			if has_slot(0.0, 0.0, 0.333, 1.0) and not has_slot(0.333, 0.0, 0.667, 1.0) and not has_slot(0.333, 0.0, 0.334, 1.0) then
				return { 0.333, 0.0, 0.667, 1.0 }, { 0.0, 0.0, 0.333, 1.0 }, "Right Two-Thirds (67%)", "Fits beside Left 33%"
			end
			if has_slot(0.5, 0.0, 0.5, 0.5) and not has_slot(0.5, 0.5, 0.5, 0.5) then
				return { 0.5, 0.5, 0.5, 0.5 }, nil, "Bottom-Right Quarter", "Fills remaining right pane"
			end
			if has_slot(0.5, 0.5, 0.5, 0.5) and not has_slot(0.5, 0.0, 0.5, 0.5) then
				return { 0.5, 0.0, 0.5, 0.5 }, nil, "Top-Right Quarter", "Fills remaining right pane"
			end
			-- Support arbitrary custom-resized left panes (e.g. 58/42 split)
			for _, s in ipairs(occupied) do
				if s[1] < 0.03 and s[4] > 0.95 and s[3] >= 0.20 and s[3] <= 0.80 then
					local rem = { s[3], 0.0, 1.0 - s[3], 1.0 }
					local rbox = slot_box(area, rem[1], rem[2], rem[3], rem[4], cfg.gap)
					if not is_slot_occupied(ws, area, rbox, exclude_keys) then
						local pct = math.floor((1.0 - s[3]) * 100 + 0.5)
						return rem, s, string.format("Right (%d%%)", pct), "Fits beside custom left split"
					end
				end
			end
		elseif side == "left" then
			if has_slot(0.667, 0.0, 0.333, 1.0) and not has_slot(0.0, 0.0, 0.667, 1.0) and not has_slot(0.333, 0.0, 0.334, 1.0) then
				return { 0.0, 0.0, 0.667, 1.0 }, { 0.667, 0.0, 0.333, 1.0 }, "Left Two-Thirds (67%)", "Fits beside Right 33%"
			end
			if has_slot(0.333, 0.0, 0.334, 1.0) and has_slot(0.667, 0.0, 0.333, 1.0) and not has_slot(0.0, 0.0, 0.333, 1.0) then
				return { 0.0, 0.0, 0.333, 1.0 }, nil, "Left Column (33%)", "Completes 3-Column layout"
			end
			if has_slot(0.0, 0.0, 0.5, 0.5) and not has_slot(0.0, 0.5, 0.5, 0.5) then
				return { 0.0, 0.5, 0.5, 0.5 }, nil, "Bottom-Left Quarter", "Fills remaining left pane"
			end
			if has_slot(0.0, 0.5, 0.5, 0.5) and not has_slot(0.0, 0.0, 0.5, 0.5) then
				return { 0.0, 0.0, 0.5, 0.5 }, nil, "Top-Left Quarter", "Fills remaining left pane"
			end
			-- Support arbitrary custom-resized right panes
			for _, s in ipairs(occupied) do
				if (s[1] + s[3]) > 0.97 and s[4] > 0.95 and s[1] >= 0.20 and s[1] <= 0.80 then
					local rem = { 0.0, 0.0, s[1], 1.0 }
					local rbox = slot_box(area, rem[1], rem[2], rem[3], rem[4], cfg.gap)
					if not is_slot_occupied(ws, area, rbox, exclude_keys) then
						local pct = math.floor(s[1] * 100 + 0.5)
						return rem, s, string.format("Left (%d%%)", pct), "Fits beside custom right split"
					end
				end
			end
		end
		return nil
	end

	local function build_candidate(m, slot, comp_slot, label, sublabel, icon, opts)
		opts = opts or {}
		local a = m.area
		local is_max = opts.is_max or false
		local box = is_max and maximized_box(a) or slot_box(a, slot[1], slot[2], slot[3], slot[4], cfg.gap)
		local preview_comp_box = nil
		local effective_sublabel = sublabel

		local ws = (m.mon and m.mon.active_workspace) or hl.get_active_workspace()
		local exclude = drag.win_key and { [drag.win_key] = true } or nil
		if ws and not is_max then
			local occ = is_slot_occupied(ws, a, box, exclude)
			if occ and drag.prev_slot and drag.prev_slot.slot then
				effective_sublabel = "Swap with " .. tostring(occ.class or occ.title or "window")
			elseif is_corner_slot(slot) then
				local half_win, sib_slot = find_half_split_to_share(ws, a, slot, drag.win_key)
				if half_win and sib_slot then
					preview_comp_box = slot_box(a, sib_slot[1], sib_slot[2], sib_slot[3], sib_slot[4], cfg.gap)
					effective_sublabel = "Shares split with half window"
				else
					local smart_c = resolve_smart_comp_slot(ws, a, slot, comp_slot, exclude)
					if smart_c then
						preview_comp_box = slot_box(a, smart_c[1], smart_c[2], smart_c[3], smart_c[4], cfg.gap)
					end
				end
			elseif comp_slot then
				local smart_c = resolve_smart_comp_slot(ws, a, slot, comp_slot, exclude)
				if smart_c then
					preview_comp_box = slot_box(a, smart_c[1], smart_c[2], smart_c[3], smart_c[4], cfg.gap)
				end
			end
		end

		return {
			mon = m,
			slot = slot,
			comp_slot = comp_slot,
			is_max = is_max,
			box = box,
			comp = preview_comp_box,
			label = label,
			sublabel = effective_sublabel,
			icon = icon,
			hl = opts.hl,
			hs = opts.hs,
			show_top_bar = opts.show_top_bar or false,
			tbx = opts.tbx,
			tby = opts.tby,
		}
	end

	local function evaluate_drag_candidate(cx, cy)
		local m = get_monitor_metrics(hl.get_monitor_at_cursor())
		local a = m.area
		local edge = cfg.edge_threshold
		local target_ws = (m.mon and m.mon.active_workspace) or hl.get_active_workspace()
		local exclude = drag.win_key and { [drag.win_key] = true } or nil

		-- Match SnapOverlay.qml width/card clamping on narrower screens so hitboxes align 1:1
		local eff_bar_w = math.min(TOP_BAR_W, math.max(320, a.w - 32))
		local eff_card_w = math.floor((eff_bar_w - TOP_BAR_PAD_X * 2 - TOP_CARD_GAP * (#SNAP_LAYOUTS - 1)) / #SNAP_LAYOUTS)
		local bar_x = a.x + math.floor((a.w - eff_bar_w) / 2)
		local bar_y = a.y + 8
		local top_bar_enabled = cfg.top_bar and cfg.top_action == "layouts"
		local trigger_pad = math.min(48, math.floor(a.w * 0.04))

		-- 1. Check Windows 11-style Top Snap Layouts Bar (with hover hysteresis once opened)
		local in_top_trigger = (cy <= a.y + edge + 14) and (cx >= bar_x - trigger_pad) and (cx <= bar_x + eff_bar_w + trigger_pad)
		local in_top_open_band = drag.top_bar_open and (cy <= bar_y + TOP_BAR_H + 28) and (cx >= bar_x - 32) and (cx <= bar_x + eff_bar_w + 32)

		if top_bar_enabled and (in_top_trigger or in_top_open_band) then
			drag.top_bar_open = true

			-- Hit-test against the 6 layout cards and their exact mini-slots
			for li, lay in ipairs(SNAP_LAYOUTS) do
				local card_x = bar_x + TOP_BAR_PAD_X + (li - 1) * (eff_card_w + TOP_CARD_GAP)
				local card_y = bar_y + TOP_BAR_PAD_Y
				if cx >= card_x and cx <= card_x + eff_card_w and cy >= card_y and cy <= card_y + TOP_CARD_H then
					local pad = 3
					local inner_w = math.max(12, eff_card_w - pad * 2)
					local inner_h = TOP_CARD_H - pad * 2
					local rel_x = (cx - (card_x + pad)) / inner_w
					local rel_y = (cy - (card_y + pad)) / inner_h
					for si, sl in ipairs(lay.slots) do
						if rel_x >= sl.rx - 0.04 and rel_x <= sl.rx + sl.rw + 0.04
							and rel_y >= sl.ry - 0.04 and rel_y <= sl.ry + sl.rh + 0.04 then
							return build_candidate(
								m,
								{ sl.rx, sl.ry, sl.rw, sl.rh },
								sl.comp,
								sl.label,
								lay.name,
								sl.icon,
								{ hl = li - 1, hs = si - 1, show_top_bar = true, tbx = bar_x, tby = bar_y }
							)
						end
					end
				end
			end

			-- Dragging hard to top edge outside a card slot -> Maximize preview while bar stays visible
			if cy <= a.y + 8 then
				return build_candidate(
					m,
					{ 0.0, 0.0, 1.0, 1.0 },
					nil,
					"Maximize",
					"Drop into bar below for split layouts",
					"󰊓",
					{ is_max = true, hl = -1, hs = -1, show_top_bar = true, tbx = bar_x, tby = bar_y }
				)
			end

			-- Bar open, waiting for cursor to enter a layout slot
			return {
				mon = m,
				box = nil,
				comp = nil,
				label = "",
				sublabel = "",
				icon = "󰕰",
				hl = -1,
				hs = -1,
				show_top_bar = true,
				tbx = bar_x,
				tby = bar_y,
			}
		else
			drag.top_bar_open = false
		end

		-- 2. Differentiated Half-Split vs Corner Hot Zones (suppressing shared inner borders between monitors)
		local half_edge = math.max(32, math.floor(edge * 1.6))
		local corner_y_top = a.y + math.floor(a.h * 0.24)
		local corner_y_bot = a.y + math.floor(a.h * 0.76)
		local corner_x_left = a.x + math.floor(a.w * 0.22)
		local corner_x_right = a.x + math.floor(a.w * 0.78)

		local shared_left = has_adjacent_monitor(m, "left")
		local shared_right = has_adjacent_monitor(m, "right")
		local shared_top = has_adjacent_monitor(m, "top")
		local shared_bottom = has_adjacent_monitor(m, "bottom")

		local in_mid_y = (cy > corner_y_top) and (cy < corner_y_bot)
		local at_left_half = (not shared_left) and in_mid_y and (cx <= a.x + half_edge)
		local at_right_half = (not shared_right) and in_mid_y and (cx >= a.x + a.w - half_edge)
		local at_left_edge = (not shared_left) and (cx <= a.x + edge)
		local at_right_edge = (not shared_right) and (cx >= a.x + a.w - edge)
		local at_top = (not shared_top) and (cy <= a.y + edge)
		local at_bottom = (not shared_bottom) and (cy >= a.y + a.h - edge)

		if not (at_left_half or at_right_half or at_left_edge or at_right_edge or at_top or at_bottom) then
			return nil
		end

		-- Left Middle Band -> Smart remaining-space fill, or configured side_mode
		if at_left_half then
			local rem_slot, rem_comp, rem_lbl, rem_sub = find_remaining_side_slot(target_ws, a, "left", exclude)
			if rem_slot then
				return build_candidate(m, rem_slot, rem_comp, rem_lbl, rem_sub, "󰕴")
			end
			if cfg.side_mode == "thirds" then
				return build_candidate(m, { 0.0, 0.0, 0.667, 1.0 }, { 0.667, 0.0, 0.333, 1.0 },
					"Left Two-Thirds (67%)", "Focus Split · Release to tile", "󰕴")
			elseif cfg.side_mode == "columns" then
				return build_candidate(m, { 0.0, 0.0, 0.333, 1.0 }, { 0.333, 0.0, 0.334, 1.0 },
					"Left Column (33%)", "3-Column Split · Release to tile", "󰌨")
			end
			return build_candidate(m, { 0.0, 0.0, 0.5, 1.0 }, { 0.5, 0.0, 0.5, 1.0 },
				"Left Half (50%)", "50 / 50 Split · Release to tile", "󰯌")
		end

		-- Right Middle Band -> Smart remaining-space fill, or configured side_mode
		if at_right_half then
			local rem_slot, rem_comp, rem_lbl, rem_sub = find_remaining_side_slot(target_ws, a, "right", exclude)
			if rem_slot then
				return build_candidate(m, rem_slot, rem_comp, rem_lbl, rem_sub, "󰕴")
			end
			if cfg.side_mode == "thirds" then
				return build_candidate(m, { 0.667, 0.0, 0.333, 1.0 }, { 0.0, 0.0, 0.667, 1.0 },
					"Right Third (33%)", "Focus Split · Release to tile", "󰕴")
			elseif cfg.side_mode == "columns" then
				return build_candidate(m, { 0.667, 0.0, 0.333, 1.0 }, { 0.333, 0.0, 0.334, 1.0 },
					"Right Column (33%)", "3-Column Split · Release to tile", "󰌨")
			end
			return build_candidate(m, { 0.5, 0.0, 0.5, 1.0 }, { 0.0, 0.0, 0.5, 1.0 },
				"Right Half (50%)", "50 / 50 Split · Release to tile", "󰯌")
		end

		-- Corner Splits (Top-Left, Bottom-Left, Top-Right, Bottom-Right)
		if cfg.directional then
			if (at_left_edge and cy <= corner_y_top) or (at_top and cx <= corner_x_left) then
				return build_candidate(m, { 0.0, 0.0, 0.5, 0.5 }, { 0.5, 0.0, 0.5, 0.5 },
					"Top-Left Quarter", "2×2 Corner Split", "󰕰")
			elseif (at_left_edge and cy >= corner_y_bot) or (at_bottom and cx <= corner_x_left) then
				return build_candidate(m, { 0.0, 0.5, 0.5, 0.5 }, { 0.5, 0.5, 0.5, 0.5 },
					"Bottom-Left Quarter", "2×2 Corner Split", "󰕰")
			elseif (at_right_edge and cy <= corner_y_top) or (at_top and cx >= corner_x_right) then
				return build_candidate(m, { 0.5, 0.0, 0.5, 0.5 }, { 0.0, 0.0, 0.5, 0.5 },
					"Top-Right Quarter", "2×2 Corner Split", "󰕰")
			elseif (at_right_edge and cy >= corner_y_bot) or (at_bottom and cx >= corner_x_right) then
				return build_candidate(m, { 0.5, 0.5, 0.5, 0.5 }, { 0.0, 0.5, 0.5, 0.5 },
					"Bottom-Right Quarter", "2×2 Corner Split", "󰕰")
			end
		elseif at_left_edge then
			return build_candidate(m, { 0.0, 0.0, 0.5, 1.0 }, { 0.5, 0.0, 0.5, 1.0 },
				"Left Half (50%)", "50 / 50 Split", "󰯌")
		elseif at_right_edge then
			return build_candidate(m, { 0.5, 0.0, 0.5, 1.0 }, { 0.0, 0.0, 0.5, 1.0 },
				"Right Half (50%)", "50 / 50 Split", "󰯌")
		end

		-- Top Edge middle (when top_action is maximize / top_half or top bar disabled)
		if at_top then
			if cfg.top_action == "top_half" then
				return build_candidate(m, { 0.0, 0.0, 1.0, 0.5 }, { 0.0, 0.5, 1.0, 0.5 },
					"Top Half (50%)", "Horizontal Split · Release or hold to tile", "󰯋")
			else
				return build_candidate(m, { 0.0, 0.0, 1.0, 1.0 }, nil,
					"Maximize", "Full Workspace Area", "󰊓", { is_max = true })
			end
		end

		-- Bottom Edge middle (horizontal split or center column)
		if at_bottom and cfg.directional then
			if cfg.side_mode == "columns" and cx >= a.x + a.w * 0.33 and cx <= a.x + a.w * 0.67 then
				return build_candidate(m, { 0.333, 0.0, 0.334, 1.0 }, { 0.667, 0.0, 0.333, 1.0 },
					"Center Column (33%)", "3-Column Split · Release or hold to tile", "󰌨")
			else
				return build_candidate(m, { 0.0, 0.5, 1.0, 0.5 }, { 0.0, 0.0, 1.0, 0.5 },
					"Bottom Half (50%)", "Horizontal Split · Release or hold to tile", "󰯋")
			end
		end

		return nil
	end

	local function apply_floating_maximize(win, want_max)
		if not win or not win.mapped or not workspace_is_floating(win.workspace) then
			return false
		end
		local key = win_key(win)
		if not key then
			return false
		end
		local m = get_monitor_metrics(win.workspace and win.workspace.monitor)
		local a = m.area

		if want_max then
			local orig = last_float_geom[key]
			if not orig then
				local wb = get_win_box(win)
				if wb and wb.w < a.w * 0.92 and wb.h < a.h * 0.92 and wb.w >= 200 and wb.h >= 150 then
					orig = wb
				else
					local bw = math.floor(math.max(480, math.min(a.w - 40, a.w * 0.68)))
					local bh = math.floor(math.max(360, math.min(a.h - 40, a.h * 0.72)))
					orig = {
						x = a.x + math.floor((a.w - bw) / 2),
						y = a.y + math.floor((a.h - bh) / 2),
						w = bw,
						h = bh,
					}
				end
			end
			pre_max_geom[key] = { x = orig.x, y = orig.y, w = orig.w, h = orig.h }
			pre_snap_sizes[key] = { w = orig.w, h = orig.h }
			local target_box = maximized_box(a)
			maximized_windows[key] = { box = target_box, mon = m.name }
			snapped_slots[key] = nil
			suppress_ticks = 12
			return apply_box_with_settle(win, target_box, false, false, nil, true)
		else
			local restore = pre_max_geom[key]
			if not restore and pre_snap_sizes[key] then
				local s = pre_snap_sizes[key]
				restore = {
					x = a.x + math.floor((a.w - s.w) / 2),
					y = a.y + math.floor((a.h - s.h) / 2),
					w = s.w,
					h = s.h,
				}
			end
			if not restore then
				local bw = math.floor(math.max(480, math.min(a.w - 40, a.w * 0.68)))
				local bh = math.floor(math.max(360, math.min(a.h - 40, a.h * 0.72)))
				restore = {
					x = a.x + math.floor((a.w - bw) / 2),
					y = a.y + math.floor((a.h - bh) / 2),
					w = bw,
					h = bh,
				}
			end
			maximized_windows[key] = nil
			pre_max_geom[key] = nil
			pre_snap_sizes[key] = nil
			snapped_slots[key] = nil
			restore = clamp_box_to_area(restore, a, 12)
			suppress_ticks = 12
			return apply_box_with_settle(win, restore, false, false, nil, false)
		end
	end

	local function finish_drag(commit, from_dwell)
		if not drag.active then
			return
		end
		local wkey = drag.win_key
		local cand = drag.candidate
		local prev_slot = drag.prev_slot
		local started_from_snapped = drag.started_from_snapped
		drag.active = false
		drag.win_key = nil
		drag.prev_slot = nil
		drag.started_from_snapped = false
		drag.top_bar_open = false
		drag.still_ticks = 0
		drag.unsnapped_this_drag = false
		drag.started_with_super = false
		drag.dwell_sig = ""
		drag.dwell_ticks = 0
		drag.candidate = nil

		if commit and wkey and cand and cand.box then
			local win = get_window_by_key(wkey)
			local target_ws = (cand.mon and cand.mon.mon and cand.mon.mon.active_workspace) or (win and win.workspace)
			if win and win.mapped and (workspace_is_floating(win.workspace) or workspace_is_floating(target_ws)) then
				-- Move window to target monitor's workspace when dragging across monitors
				if target_ws and win.workspace and target_ws.addressable_name
					and target_ws.addressable_name ~= win.workspace.addressable_name then
					pcall(function()
						hl.dispatch(hl.dsp.window.move({
							workspace = target_ws.addressable_name,
							silent = true,
							window = win,
						}))
					end)
					win = get_window_by_key(wkey) or win
				end

				local target_box = { x = cand.box.x, y = cand.box.y, w = cand.box.w, h = cand.box.h }
				local slot_meta = (not cand.is_max) and cand.slot or nil
				local swapped_other = false
				-- Smart slot swap: if dropping into an occupied snapped slot from another snapped slot, swap them!
				if not cand.is_max and slot_meta and target_ws and prev_slot and prev_slot.slot then
					local occ = is_slot_occupied(target_ws, cand.mon.area, target_box, { [wkey] = true })
					if occ then
						local swap_box = slot_box(cand.mon.area, prev_slot.slot[1], prev_slot.slot[2], prev_slot.slot[3], prev_slot.slot[4], cfg.gap)
						apply_box_with_settle(occ, swap_box, true, false, prev_slot.slot, false)
						swapped_other = true
					end
				end

				suppress_ticks = 14
				local adapted_siblings = false
				if cand.is_max then
					remove_key_from_ws_layouts(wkey)
					apply_floating_maximize(win, true)
				else
					apply_box_to_window(win, target_box, true, false, slot_meta, false)
					local ws_for_adapt = target_ws or win.workspace
					local lay_idx = (cand.hl ~= nil and cand.hl >= 0 and cand.hs ~= nil and cand.hs >= 0) and (cand.hl + 1) or nil
					local sl_idx = lay_idx and (cand.hs + 1) or nil
					if not swapped_other and slot_meta then
						adapted_siblings = adapt_sibling_snapped_windows(
							ws_for_adapt, cand.mon, wkey, slot_meta, lay_idx, sl_idx, cand.comp_slot
						)
					end
					if lay_idx and sl_idx then
						record_ws_snap_layout(ws_for_adapt, cand.mon, lay_idx, sl_idx, wkey)
					end
				end
				if from_dwell then
					pending_reapply = { key = wkey, box = target_box, slot = slot_meta, is_max = cand.is_max, ticks_left = 45 }
				else
					pending_reapply = nil
				end
				-- Follow-up settle after Hyprland's dragEnd() completes
				if not cand.is_max then
					hl.timer(function()
						local fresh = get_window_by_key(wkey)
						if fresh and fresh.mapped and workspace_is_floating(fresh.workspace) then
							apply_box_to_window(fresh, target_box, false, false, slot_meta, false, true)
						end
					end, { timeout = 45, type = "oneshot" })
				end
				if not cand.is_max and cand.slot and not swapped_other and not adapted_siblings then
					local ws = target_ws or win.workspace
					local mon = cand.mon
					local slot = cand.slot
					local comp_slot = cand.comp_slot
					send_hide()
					hl.timer(function()
						trigger_snap_assist(wkey, ws, mon, slot, comp_slot)
					end, { timeout = 95, type = "oneshot" })
					return
				end
			end
		elseif started_from_snapped and wkey then
			-- Dropped a previously-snapped (tiled) window in open space -> Windows 11 Unsnap-on-Drag!
			-- Hyprland's dragEnd() may re-tile a drag that started on a tiled target; capture exact drop
			-- box so recalculate(ctx) + follow-up timer keep it cleanly floating right where it was dropped.
			local win = get_window_by_key(wkey)
			if win and win.mapped and workspace_is_floating(win.workspace) then
				local m = get_monitor_metrics(win.workspace and win.workspace.monitor)
				local wb = get_win_box(win)
				local orig = pre_snap_sizes[wkey]
				local drop = wb
				if orig and orig.w >= 360 and orig.h >= 260 and wb
					and (math.abs(wb.w - orig.w) > 24 or math.abs(wb.h - orig.h) > 24) then
					drop = {
						x = wb.x + math.floor((wb.w - orig.w) / 2),
						y = wb.y,
						w = orig.w,
						h = orig.h,
					}
				end
				if drop then
					drop = clamp_box_to_area(drop, m.area, 10)
					snapped_slots[wkey] = nil
					pre_snap_sizes[wkey] = nil
					remove_key_from_ws_layouts(wkey)
					pending_drop_boxes[wkey] = drop
					if M._save_state then M._save_state() end
					hl.timer(function()
						local fresh = get_window_by_key(wkey)
						local saved_drop = pending_drop_boxes[wkey]
						if fresh and fresh.mapped and workspace_is_floating(fresh.workspace) and not snapped_slots[wkey] then
							if not fresh.floating then
								pending_drop_boxes[wkey] = nil
								apply_box_to_window(fresh, saved_drop or drop, false, true, nil, false, true)
							elseif saved_drop then
								pending_drop_boxes[wkey] = nil
								mark_auto_floated(wkey, true)
								record_float_geom(fresh, false)
							end
						else
							pending_drop_boxes[wkey] = nil
						end
					end, { timeout = 55, type = "oneshot" })
				end
			end
		end
		send_hide()
	end

	local FAST_POLL_MS = 20
	local IDLE_POLL_MS = 160

	local function update_dwell_and_maybe_commit(cand, is_still)
		if not cand or not cand.box or not is_still then
			if not cand or not cand.box then
				drag.dwell_sig = ""
			end
			drag.dwell_ticks = 0
			return false
		end
		local dsig = string.format("%s|%d,%d,%d,%d", cand.mon.name, cand.box.x, cand.box.y, cand.box.w, cand.box.h)
		if dsig ~= drag.dwell_sig then
			drag.dwell_sig = dsig
			drag.dwell_ticks = 0
			return false
		end
		drag.dwell_ticks = drag.dwell_ticks + 1
		if cfg.auto_commit_ms > 0 and (drag.dwell_ticks * FAST_POLL_MS) >= cfg.auto_commit_ms then
			finish_drag(true, true)
			return true
		end
		return false
	end

	local snap_timer = nil
	local current_poll_ms = IDLE_POLL_MS
	local idle_ticks = 0

	local function set_poll_interval(ms)
		if current_poll_ms == ms then
			return
		end
		current_poll_ms = ms
		if snap_timer and snap_timer.set_timeout then
			pcall(snap_timer.set_timeout, snap_timer, ms)
		end
	end

	local function collect_seam_panes(ws, area, axis, seam_val)
		local panes = {}
		local wins = list_workspace_candidates(ws, nil)
		for _, w in ipairs(wins) do
			local wk = win_key(w)
			local sl = detect_window_slot(w, area)
			if wk and sl and snapped_slots[wk] then
				if axis == "v" then
					if math.abs(sl[1] - seam_val) < 0.03 then
						panes[#panes + 1] = { key = wk, orig_slot = { sl[1], sl[2], sl[3], sl[4] }, side = "right" }
					elseif math.abs((sl[1] + sl[3]) - seam_val) < 0.03 then
						panes[#panes + 1] = { key = wk, orig_slot = { sl[1], sl[2], sl[3], sl[4] }, side = "left" }
					end
				elseif axis == "h" then
					if math.abs(sl[2] - seam_val) < 0.03 then
						panes[#panes + 1] = { key = wk, orig_slot = { sl[1], sl[2], sl[3], sl[4] }, side = "bottom" }
					elseif math.abs((sl[2] + sl[4]) - seam_val) < 0.03 then
						panes[#panes + 1] = { key = wk, orig_slot = { sl[1], sl[2], sl[3], sl[4] }, side = "top" }
					end
				end
			end
		end
		return panes
	end

	local function apply_seam_to_panes(area, axis, panes, new_seam, save_now)
		local changed = false
		for _, p in ipairs(panes or {}) do
			local rec = snapped_slots[p.key]
			if rec then
				local os = p.orig_slot
				local ns = nil
				if axis == "v" then
					if p.side == "right" then
						local right_edge = os[1] + os[3]
						if right_edge - new_seam >= 0.16 then
							ns = { new_seam, os[2], right_edge - new_seam, os[4] }
						end
					elseif p.side == "left" then
						if new_seam - os[1] >= 0.16 then
							ns = { os[1], os[2], new_seam - os[1], os[4] }
						end
					end
				elseif axis == "h" then
					if p.side == "bottom" then
						local bot_edge = os[2] + os[4]
						if bot_edge - new_seam >= 0.16 then
							ns = { os[1], new_seam, os[3], bot_edge - new_seam }
						end
					elseif p.side == "top" then
						if new_seam - os[2] >= 0.16 then
							ns = { os[1], os[2], os[3], new_seam - os[2] }
						end
					end
				end
				if ns then
					rec.slot = ns
					rec.box = slot_box(area, ns[1], ns[2], ns[3], ns[4], cfg.gap)
					changed = true
				end
			end
		end
		if changed then
			trigger_recalc()
			if save_now and M._save_state then
				M._save_state()
			end
		end
		return changed
	end

	-- Find a shared inner split seam between snapped tiled windows (for Super+RMB or inner-divider drag)
	local function start_seam_drag(ws, cx, cy, active_win, from_super_rmb)
		if not ws or not cx or not cy or not workspace_is_floating(ws) then
			return false
		end
		local m = get_monitor_metrics(ws.monitor)
		local a = m.area
		local go = get_hypr_gaps_out()
		local ix = a.x + go.left
		local iy = a.y + go.top
		local iw = math.max(240, a.w - go.left - go.right)
		local ih = math.max(180, a.h - go.top - go.bottom)

		if from_super_rmb and active_win then
			local ak = win_key(active_win)
			local sl = ak and snapped_slots[ak] and snapped_slots[ak].slot or nil
			if not sl then
				return false
			end
			local axis, seam_val = nil, nil
			if sl[3] < 0.95 then
				axis = "v"
				if sl[1] < 0.03 then
					seam_val = sl[1] + sl[3]
				elseif (sl[1] + sl[3]) > 0.97 then
					seam_val = sl[1]
				else
					-- Middle column: pick whichever seam is closer to cursor
					local left_px = ix + sl[1] * iw
					local right_px = ix + (sl[1] + sl[3]) * iw
					seam_val = (math.abs(cx - left_px) <= math.abs(cx - right_px)) and sl[1] or (sl[1] + sl[3])
				end
			elseif sl[4] < 0.95 then
				axis = "h"
				seam_val = (sl[2] < 0.03) and (sl[2] + sl[4]) or sl[2]
			end
			if axis and seam_val then
				local panes = collect_seam_panes(ws, a, axis, seam_val)
				if #panes >= 1 then
					seam_drag.active = true
					seam_drag.ws = ws
					seam_drag.area = a
					seam_drag.axis = axis
					seam_drag.orig_seam = seam_val
					seam_drag.last_seam = seam_val
					seam_drag.panes = panes
					return true
				end
			end
			return false
		end

		-- Plain LMB: ONLY activate strictly within 8px of an INNER shared seam that has snapped panes on BOTH sides
		-- (never triggers on outer screen edges or app bottom toolbars like Spotifast's Lyrics button!).
		local tol = 8
		local seen_v, seen_h = {}, {}
		for _, w in ipairs(list_workspace_candidates(ws, nil)) do
			local wk = win_key(w)
			local rec = wk and snapped_slots[wk]
			if rec and rec.slot then
				local sl = rec.slot
				if sl[1] > 0.05 and sl[1] < 0.95 then
					local sx = ix + math.floor(sl[1] * iw + 0.5)
					if math.abs(cx - sx) <= tol and not seen_v[sx] then
						seen_v[sx] = true
						local panes = collect_seam_panes(ws, a, "v", sl[1])
						local has_l, has_r = false, false
						for _, p in ipairs(panes) do
							if p.side == "left" then has_l = true end
							if p.side == "right" then has_r = true end
						end
						if has_l and has_r then
							seam_drag.active = true
							seam_drag.ws = ws
							seam_drag.area = a
							seam_drag.axis = "v"
							seam_drag.orig_seam = sl[1]
							seam_drag.last_seam = sl[1]
							seam_drag.panes = panes
							return true
						end
					end
				end
				if sl[2] > 0.05 and sl[2] < 0.95 then
					local sy = iy + math.floor(sl[2] * ih + 0.5)
					if math.abs(cy - sy) <= tol and not seen_h[sy] then
						seen_h[sy] = true
						local panes = collect_seam_panes(ws, a, "h", sl[2])
						local has_t, has_b = false, false
						for _, p in ipairs(panes) do
							if p.side == "top" then has_t = true end
							if p.side == "bottom" then has_b = true end
						end
						if has_t and has_b then
							seam_drag.active = true
							seam_drag.ws = ws
							seam_drag.area = a
							seam_drag.axis = "h"
							seam_drag.orig_seam = sl[2]
							seam_drag.last_seam = sl[2]
							seam_drag.panes = panes
							return true
						end
					end
				end
			end
		end
		return false
	end

	local function poll_drag()
		if not cfg.enabled then
			if drag.active then
				finish_drag(false)
			end
			seam_drag.active = false
			set_poll_interval(IDLE_POLL_MS)
			return
		end

		if pending_reapply then
			idle_ticks = 0
			set_poll_interval(FAST_POLL_MS)
			if not lmb_down then
				pending_reapply.ticks_left = pending_reapply.ticks_left - 1
				if pending_reapply.ticks_left <= 0 then
					pending_reapply = nil
				end
			end
		end

		-- Live Windows 11 / Dwindle split-divider dragging
		if seam_drag.active then
			if not lmb_down and not rmb_down then
				seam_drag.active = false
				if M._save_state then M._save_state() end
			else
				local cur = hl.get_cursor_pos()
				local cx, cy = get_vec2(cur)
				if cx and cy and seam_drag.area then
					local a = seam_drag.area
					local go = get_hypr_gaps_out()
					local ix = a.x + go.left
					local iy = a.y + go.top
					local iw = math.max(240, a.w - go.left - go.right)
					local ih = math.max(180, a.h - go.top - go.bottom)
					local raw = (seam_drag.axis == "v") and ((cx - ix) / iw) or ((cy - iy) / ih)
					local clamped = math.max(0.22, math.min(0.78, raw))
					if not seam_drag.last_seam or math.abs(clamped - seam_drag.last_seam) >= 0.004 then
						seam_drag.last_seam = clamped
						apply_seam_to_panes(a, seam_drag.axis, seam_drag.panes, clamped, false)
					end
				end
				idle_ticks = 0
				set_poll_interval(FAST_POLL_MS)
				return
			end
		end

		if suppress_ticks > 0 then
			idle_ticks = 0
			set_poll_interval(FAST_POLL_MS)
			suppress_ticks = suppress_ticks - 1
			prev.key = nil
			prev.cur_moved = false
			return
		end

		local win = hl.get_active_window()
		local cur = hl.get_cursor_pos()
		if not win or not cur or not win.mapped or (win.fullscreen and win.fullscreen ~= 0) then
			if drag.active then
				finish_drag(false)
			end
			prev.key = nil
			prev.cur_moved = false
			set_poll_interval(IDLE_POLL_MS)
			return
		end

		if not workspace_is_floating(win.workspace) then
			if drag.active then
				finish_drag(false)
			end
			prev.key = nil
			prev.cur_moved = false
			set_poll_interval(IDLE_POLL_MS)
			return
		end

		local key = win_key(win)
		local wx, wy = get_vec2(win.at)
		local ww, wh = get_window_size(win)
		local cx, cy = get_vec2(cur)
		if not key or not wx or not wy or not cx or not cy then
			set_poll_interval(IDLE_POLL_MS)
			return
		end

		local cur_moved = false
		local win_moved = false
		local is_float = (win.floating == true)

		if not drag.active and is_float then
			if maximized_windows[key] then
				local cur_m = get_monitor_metrics(win.workspace and win.workspace.monitor)
				local live_max = maximized_box(cur_m.area)
				if not box_roughly_matches({ x = wx, y = wy, w = ww, h = wh }, maximized_windows[key].box, 58)
					and not box_roughly_matches({ x = wx, y = wy, w = ww, h = wh }, live_max, 58) then
					if lmb_down or rmb_down or is_super_down() then
						maximized_windows[key] = nil
						pre_max_geom[key] = nil
					end
				end
			elseif not snapped_slots[key] then
				record_float_geom(win)
			end
		end

		if prev.key == key then
			local dx_w = wx - prev.wx
			local dy_w = wy - prev.wy
			local dx_c = cx - prev.cx
			local dy_c = cy - prev.cy
			local same_size = (math.abs(ww - prev.ww) <= 2 and math.abs(wh - prev.wh) <= 2)
			win_moved = (math.abs(dx_w) + math.abs(dy_w)) >= 2
			cur_moved = (math.abs(dx_c) + math.abs(dy_c)) >= 2

			-- Remember user-initiated manual resizes on free-floating windows
			if not drag.active and is_float and not same_size and (lmb_down or rmb_down or is_super_down()) then
				if maximized_windows[key] then
					maximized_windows[key] = nil
					pre_max_geom[key] = nil
				end
				if not snapped_slots[key] then
					record_float_geom(win, true)
				end
			end

			if not drag.active then
				-- Detect drag start:
				-- 1. Free-floating window moves without resizing alongside pointer movement
				-- 2. Snapped (tiled) window auto-floated by Hyprland's CDragStateController::updateDragWindow() during drag!
				local tiled_drag_started = (prev.floating == false and is_float and (lmb_down or is_super_down()) and (cur_moved or win_moved))
				local float_drag_started = (is_float and same_size and win_moved and (cur_moved or prev.cur_moved))
				if float_drag_started or tiled_drag_started then
					drag.active = true
					drag.win_key = key
					drag.prev_slot = snapped_slots[key]
					drag.started_from_snapped = (snapped_slots[key] ~= nil) or tiled_drag_started
					drag.start_cx = prev.cx
					drag.start_cy = prev.cy
					drag.start_wx = prev.wx
					drag.start_wy = prev.wy
					drag.vx = dx_c
					drag.vy = dy_c
					drag.still_ticks = 0
					drag.top_bar_open = false
					drag.unsnapped_this_drag = false
					drag.started_with_super = is_super_down()
					drag.dwell_sig = ""
					drag.dwell_ticks = 0
					drag.candidate = nil
				end
			else
				if drag.win_key ~= key then
					finish_drag(false)
				elseif drag.started_with_super and not is_super_down() then
					finish_drag(true)
				elseif win_moved then
					drag.vx = drag.vx * 0.65 + dx_c * 0.35
					drag.vy = drag.vy * 0.65 + dy_c * 0.35
					drag.still_ticks = 0

					-- Windows 11-style Unsnap-on-Drag with proportional cursor anchoring
					local dist = math.abs(cx - drag.start_cx) + math.abs(cy - drag.start_cy)
					if dist >= 24 then
						snapped_slots[key] = nil
						maximized_windows[key] = nil
						pre_max_geom[key] = nil
					end
					if cfg.unsnap_on_drag and not drag.unsnapped_this_drag and pre_snap_sizes[key] and dist >= 24 then
						local orig = pre_snap_sizes[key]
						pre_snap_sizes[key] = nil
						maximized_windows[key] = nil
						pre_max_geom[key] = nil
						snapped_slots[key] = nil
						drag.unsnapped_this_drag = true
						if orig and orig.w and orig.h and (math.abs(ww - orig.w) > 20 or math.abs(wh - orig.h) > 20) then
							local frac_x = (ww > 1) and math.max(0.15, math.min(0.85, (cx - wx) / ww)) or 0.5
							local nx = math.floor(cx - frac_x * orig.w)
							local ny = math.floor(math.max(0, cy - 18))
							pcall(function()
								hl.dispatch(hl.dsp.window.resize({
									x = math.floor(orig.w),
									y = math.floor(orig.h),
									relative = false,
									window = win,
								}))
								hl.dispatch(hl.dsp.window.move({
									x = nx,
									y = ny,
									relative = false,
									window = win,
								}))
							end)
						end
					end

					drag.candidate = evaluate_drag_candidate(cx, cy)
					send_preview(drag.candidate)
					update_dwell_and_maybe_commit(drag.candidate, false)
				elseif cur_moved then
					-- Cursor moved while window stayed put -> drag button was already released!
					finish_drag(true)
				else
					drag.still_ticks = drag.still_ticks + 1
					drag.candidate = evaluate_drag_candidate(cx, cy)
					send_preview(drag.candidate)
					if not update_dwell_and_maybe_commit(drag.candidate, true) then
						if not lmb_down and drag.still_ticks >= 150 then
							finish_drag(drag.candidate ~= nil and drag.candidate.box ~= nil)
						end
					end
				end
			end
		elseif drag.active then
			finish_drag(false)
		end

		if drag.active or lmb_down or rmb_down or win_moved or cur_moved or pending_reapply then
			idle_ticks = 0
			set_poll_interval(FAST_POLL_MS)
		else
			idle_ticks = idle_ticks + 1
			if idle_ticks >= 18 then
				set_poll_interval(IDLE_POLL_MS)
			end
		end

		prev.key = key
		prev.wx = wx
		prev.wy = wy
		prev.ww = ww
		prev.wh = wh
		prev.cx = cx
		prev.cy = cy
		prev.cur_moved = cur_moved
		prev.floating = is_float
	end

	snap_timer = hl.timer(poll_drag, { timeout = IDLE_POLL_MS, type = "repeat" })
	snap_timer:set_enabled(false)

	local function seed_prev_from_active()
		local win = hl.get_active_window()
		local cur = hl.get_cursor_pos()
		if not win or not cur or not win.mapped then
			return
		end
		local key = win_key(win)
		local wx, wy = get_vec2(win.at)
		local ww, wh = get_window_size(win)
		local cx, cy = get_vec2(cur)
		if key and wx and wy and cx and cy then
			prev.key = key
			prev.wx = wx
			prev.wy = wy
			prev.ww = ww
			prev.wh = wh
			prev.cx = cx
			prev.cy = cy
			prev.cur_moved = false
			prev.floating = (win.floating == true)
		end
	end

	local function on_lmb_press()
		lmb_down = true
		local ws = hl.get_active_workspace()
		if not cfg.enabled or not workspace_is_floating(ws) then
			return
		end
		idle_ticks = 0
		set_poll_interval(FAST_POLL_MS)
		seed_prev_from_active()
		local cur = hl.get_cursor_pos()
		local cx, cy = get_vec2(cur)
		-- Only start divider drag if clicking strictly on the inner gap between two snapped panes
		if not is_super_down() then
			start_seam_drag(ws, cx, cy, hl.get_active_window(), false)
		end
	end

	local function on_drag_release()
		if drag.active then
			finish_drag(true, false)
		elseif pending_reapply then
			local pr = pending_reapply
			pending_reapply = nil
			hl.timer(function()
				local fresh = get_window_by_key(pr.key)
				if fresh and fresh.mapped and workspace_is_floating(fresh.workspace) then
					apply_box_to_window(fresh, pr.box, false, false, pr.slot, pr.is_max)
				end
			end, { timeout = 30, type = "oneshot" })
		end
	end

	local function on_lmb_release()
		lmb_down = false
		if seam_drag.active then
			seam_drag.active = false
			if M._save_state then M._save_state() end
			return
		end
		on_drag_release()
	end

	local function on_rmb_press()
		rmb_down = true
		local ws = hl.get_active_workspace()
		if not cfg.enabled or not workspace_is_floating(ws) then
			return
		end
		idle_ticks = 0
		set_poll_interval(FAST_POLL_MS)
		seed_prev_from_active()
		if is_super_down() then
			local cur = hl.get_cursor_pos()
			local cx, cy = get_vec2(cur)
			start_seam_drag(ws, cx, cy, hl.get_active_window(), true)
		end
	end

	local function on_rmb_release()
		rmb_down = false
		if seam_drag.active then
			seam_drag.active = false
			if M._save_state then M._save_state() end
		end
	end

	-- Preserve exact window geometry across F11 fullscreen and client-initiated maximize on BOTH
	-- snapped (tiled) windows and free-floating windows!
	hl.on("window.fullscreen", function(win)
		if not win or not win.mapped then
			return
		end
		if not workspace_is_floating(win.workspace) then
			return
		end
		local key = win_key(win)
		if not key or internal_fs_guard[key] then
			return
		end

		-- Snapped (compositor-tiled) windows: Hyprland natively manages maximize (fs=1) & fullscreen (fs=2)
		-- and calls `recalculate(ctx)` on exit. Trigger one safety recalc on exit (fs=0) to guarantee exact restore.
		if not win.floating then
			if not win.fullscreen or win.fullscreen == 0 then
				if snapped_slots[key] then
					hl.timer(function()
						local fresh = get_window_by_key(key)
						if fresh and fresh.mapped and not fresh.floating and (not fresh.fullscreen or fresh.fullscreen == 0)
							and workspace_is_floating(fresh.workspace) then
							trigger_recalc()
						end
					end, { timeout = 30, type = "oneshot" })
				end
			end
			return
		end

		-- Free-floating windows:
		-- 1. True fullscreen (F11 / Super+Shift+F, fs == 2): snapshot prior floating/max state from last_float_geom
		if win.fullscreen == 2 then
			if maximized_windows[key] then
				pre_fs_was_max[key] = true
			elseif not pre_fs_geom[key] then
				local saved = last_float_geom[key]
				if saved and saved.w >= 260 and saved.h >= 200 then
					pre_fs_geom[key] = { x = saved.x, y = saved.y, w = saved.w, h = saved.h }
				end
			end
			return
		end

		-- 2. Exiting fullscreen (fs == 0): restore exact prior maximized or floating geometry (with settle for Electron/Chromium)
		if not win.fullscreen or win.fullscreen == 0 then
			if pre_fs_was_max[key] then
				pre_fs_was_max[key] = nil
				local m = get_monitor_metrics(win.workspace and win.workspace.monitor)
				local target_box = maximized_box(m.area)
				maximized_windows[key] = { box = target_box, mon = m.name }
				apply_box_with_settle(win, target_box, false, false, nil, true)
			elseif pre_fs_geom[key] then
				local saved = pre_fs_geom[key]
				pre_fs_geom[key] = nil
				local m = get_monitor_metrics(win.workspace and win.workspace.monitor)
				local target_box = clamp_box_to_area(saved, m.area, 12)
				apply_box_with_settle(win, target_box, false, false, nil, false)
			end
			return
		end

		-- 3. Client-initiated maximize button on a free-floating window (fs == 1): convert to border/gap-respecting maximize
		if win.fullscreen ~= 1 then
			return
		end
		internal_fs_guard[key] = true
		hl.timer(function()
			internal_fs_guard[key] = nil
		end, { timeout = 120, type = "oneshot" })

		pcall(function()
			hl.dispatch(hl.dsp.window.fullscreen_state({ internal = 0, client = 0, window = win }))
		end)

		local want_max = (maximized_windows[key] == nil)
		hl.timer(function()
			local fresh = get_window_by_key(key)
			if fresh and fresh.mapped and fresh.floating and workspace_is_floating(fresh.workspace) then
				apply_floating_maximize(fresh, want_max)
			end
		end, { timeout = 10, type = "oneshot" })
	end)

	hl.on("window.active", function(win)
		if win and win.mapped and workspace_is_floating(win.workspace) then
			if win.floating and (not win.fullscreen or win.fullscreen == 0) then
				record_float_geom(win)
			end
			idle_ticks = 0
			set_poll_interval(FAST_POLL_MS)
		end
	end)

	function M.toggle_maximize(win)
		local target = win or hl.get_active_window()
		if not target or not target.mapped or not workspace_is_floating(target.workspace) then
			return false
		end
		local key = win_key(target)
		if not key then
			return false
		end
		-- Snapped (compositor-tiled) window: use Hyprland's native maximized mode so Super+F toggle
		-- respects borders/gaps AND restores the exact prior split slot via recalculate(ctx)!
		if not target.floating then
			pcall(function()
				hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }))
			end)
			return true
		end
		-- If currently snapped to a split slot, remember that slot in pre_max_geom so unmaximize restores cleanly
		if snapped_slots[key] and maximized_windows[key] == nil then
			local sb = snapped_slots[key].box
			if sb then
				last_float_geom[key] = { x = sb.x, y = sb.y, w = sb.w, h = sb.h }
			end
		end
		if target.fullscreen == 1 then
			internal_fs_guard[key] = true
			hl.timer(function() internal_fs_guard[key] = nil end, { timeout = 120, type = "oneshot" })
			pcall(function()
				hl.dispatch(hl.dsp.window.fullscreen_state({ internal = 0, client = 0, window = target }))
			end)
		end
		return apply_floating_maximize(target, maximized_windows[key] == nil)
	end

	function M.set_maximized(want_max, win)
		local target = win or hl.get_active_window()
		if not target or not target.mapped or not workspace_is_floating(target.workspace) then
			return false
		end
		local key = win_key(target)
		if not target.floating then
			pcall(function()
				hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = want_max and "set" or "unset" }))
			end)
			return true
		end
		if key and target.fullscreen == 1 then
			internal_fs_guard[key] = true
			hl.timer(function() internal_fs_guard[key] = nil end, { timeout = 120, type = "oneshot" })
			pcall(function()
				hl.dispatch(hl.dsp.window.fullscreen_state({ internal = 0, client = 0, window = target }))
			end)
		end
		return apply_floating_maximize(target, want_max and true or false)
	end

	pcall(function()
		hl.bind("mouse:272", on_lmb_press, {
			non_consuming = true,
			ignore_mods = true,
			transparent = true,
			description = "Wake floating snap / inner divider drag on LMB press",
		})
		hl.bind("mouse:272", on_lmb_release, {
			release = true,
			non_consuming = true,
			ignore_mods = true,
			transparent = true,
			description = "Commit floating snap or split divider drag on LMB release",
		})
		hl.bind("mouse:273", on_rmb_press, {
			non_consuming = true,
			ignore_mods = true,
			transparent = true,
			description = "Start split divider drag on Super+RMB press",
		})
		hl.bind("mouse:273", on_rmb_release, {
			release = true,
			non_consuming = true,
			ignore_mods = true,
			transparent = true,
			description = "Finish split divider drag on RMB release",
		})
	end)
	pcall(function()
		hl.bind("Super_L", on_drag_release, {
			release = true,
			non_consuming = true,
			ignore_mods = true,
			transparent = true,
			description = "Commit floating snap on Super release",
		})
		hl.bind("Super_R", on_drag_release, {
			release = true,
			non_consuming = true,
			ignore_mods = true,
			transparent = true,
			description = "Commit floating snap on Super release",
		})
	end)

	-- Super + = / Super + - in lua:floating: resize shared split divider across adjacent snapped panes,
	-- or adjust width smoothly for free-floating windows.
	function M.resize_active_split(delta_ratio)
		local win = hl.get_active_window()
		if not win or not win.mapped or not workspace_is_floating(win.workspace) then
			return false
		end
		if win.fullscreen and win.fullscreen ~= 0 then
			return false
		end
		local key = win_key(win)
		if not key or maximized_windows[key] then
			return false
		end
		local ws = win.workspace
		local m = get_monitor_metrics(ws and ws.monitor)
		local a = m.area
		local delta = tonumber(delta_ratio) or 0.04
		local cur_slot = detect_window_slot(win, a)

		if cur_slot then
			local rx, ry, rw, rh = cur_slot[1], cur_slot[2], cur_slot[3], cur_slot[4]
			if rw < 0.95 then
				local old_seam, new_seam = nil, nil
				if rx < 0.03 then
					old_seam = rx + rw
					new_seam = math.max(0.22, math.min(0.78, old_seam + delta))
				elseif (rx + rw) > 0.97 then
					old_seam = rx
					new_seam = math.max(0.22, math.min(0.78, old_seam - delta))
				else
					old_seam = rx + rw
					new_seam = math.max(rx + 0.18, math.min(0.84, old_seam + delta))
				end
				if old_seam and new_seam and math.abs(new_seam - old_seam) > 0.001 then
					local panes = collect_seam_panes(ws, a, "v", old_seam)
					return apply_seam_to_panes(a, "v", panes, new_seam, true)
				end
			elseif rh < 0.95 then
				local old_seam, new_seam = nil, nil
				if ry < 0.03 then
					old_seam = ry + rh
					new_seam = math.max(0.22, math.min(0.78, old_seam + delta))
				elseif (ry + rh) > 0.97 then
					old_seam = ry
					new_seam = math.max(0.22, math.min(0.78, old_seam - delta))
				end
				if old_seam and new_seam and math.abs(new_seam - old_seam) > 0.001 then
					local panes = collect_seam_panes(ws, a, "h", old_seam)
					return apply_seam_to_panes(a, "h", panes, new_seam, true)
				end
			end
			return false
		end

		-- Free-floating window: resize width cleanly and keep inside workspace area
		local wb = get_win_box(win)
		if not wb then
			return false
		end
		local px_step = (delta >= 0) and 48 or -48
		local nw = math.max(360, math.min(a.w - 24, wb.w + px_step))
		local nx = wb.x - math.floor((nw - wb.w) / 2)
		local target = clamp_box_to_area({ x = nx, y = wb.y, w = nw, h = wb.h }, a, 12)
		apply_box_to_window(win, target, false, false, nil, false)
		record_float_geom(win, true)
		return true
	end

	-- Super + V in lua:floating: unsnap/unmaximize cleanly to a comfortable centered floating window
	function M.unsnap_or_center(win)
		local target = win or hl.get_active_window()
		if not target or not target.mapped or not workspace_is_floating(target.workspace) then
			return false
		end
		if target.fullscreen == 2 then
			return false
		end
		local key = win_key(target)
		if target.fullscreen == 1 then
			pcall(function()
				hl.dispatch(hl.dsp.window.fullscreen_state({ internal = 0, client = 0, window = target }))
			end)
		end
		local m = get_monitor_metrics(target.workspace and target.workspace.monitor)
		local a = m.area

		local was_snapped_or_max = (not target.floating)
			or (key and (snapped_slots[key] ~= nil or maximized_windows[key] ~= nil))
		local orig = nil
		if was_snapped_or_max then
			orig = (key and pre_max_geom[key])
				or (key and pre_snap_sizes[key])
				or (key and last_float_geom[key])
				or (M.get_remembered_size and M.get_remembered_size(target))
		else
			local wb = get_win_box(target)
			if wb and wb.w >= 360 and wb.h >= 260 then
				orig = wb
			else
				orig = (M.get_remembered_size and M.get_remembered_size(target))
			end
		end

		local rw, rh
		if orig and orig.w and orig.h and orig.w >= 360 and orig.h >= 260 then
			rw = math.min(a.w - 40, math.floor(orig.w))
			rh = math.min(a.h - 40, math.floor(orig.h))
		else
			rw = math.floor(math.max(520, math.min(a.w - 40, a.w * 0.68)))
			rh = math.floor(math.max(380, math.min(a.h - 40, a.h * 0.72)))
		end

		if key then
			pre_snap_sizes[key] = nil
			pre_max_geom[key] = nil
			maximized_windows[key] = nil
			snapped_slots[key] = nil
			pending_drop_boxes[key] = nil
			remove_key_from_ws_layouts(key)
		end

		local centered = {
			x = a.x + math.floor((a.w - rw) / 2),
			y = a.y + math.floor((a.h - rh) / 2),
			w = rw,
			h = rh,
		}
		return apply_box_with_settle(target, centered, false, true, nil, false)
	end

	function M.sync_snap_watcher(ws, override_floating)
		local is_float
		if override_floating ~= nil then
			is_float = override_floating and true or false
		else
			local target_ws = ws or hl.get_active_workspace()
			is_float = workspace_is_floating(target_ws)
		end
		local should_run = cfg.enabled and is_float
		if snap_timer then
			idle_ticks = 0
			set_poll_interval(IDLE_POLL_MS)
			snap_timer:set_enabled(should_run)
		end
		if not should_run then
			if drag.active then
				finish_drag(false)
			else
				send_hide()
			end
			prev.key = nil
		end
	end

	function M.configure_snap(opts)
		if type(opts) ~= "table" then
			return
		end
		if opts.enabled ~= nil then cfg.enabled = not not opts.enabled end
		if opts.top_bar ~= nil then cfg.top_bar = not not opts.top_bar end
		if opts.directional ~= nil then cfg.directional = not not opts.directional end
		if opts.assist ~= nil then cfg.assist = not not opts.assist end
		if opts.unsnap_on_drag ~= nil then cfg.unsnap_on_drag = not not opts.unsnap_on_drag end
		if type(opts.side_mode) == "string" and opts.side_mode ~= "" then cfg.side_mode = opts.side_mode end
		if type(opts.top_action) == "string" and opts.top_action ~= "" then cfg.top_action = opts.top_action end
		if tonumber(opts.edge_threshold) then
			cfg.edge_threshold = math.max(8, math.min(80, math.floor(tonumber(opts.edge_threshold))))
		end
		if tonumber(opts.gap) then
			cfg.gap = math.max(0, math.min(32, math.floor(tonumber(opts.gap))))
		end
		if tonumber(opts.auto_commit_ms) then
			cfg.auto_commit_ms = math.max(0, math.min(6000, math.floor(tonumber(opts.auto_commit_ms))))
		end
		M.sync_snap_watcher()
	end

	function M.snap_window_box(addr, x, y, w, h, focus_win)
		local win = get_window_by_key(addr)
		if not win then
			return false
		end
		local m = get_monitor_metrics(win.workspace and win.workspace.monitor)
		local box = { x = x, y = y, w = w, h = h }
		local matched_slot = nil
		for _, s in ipairs(STANDARD_SPLIT_SLOTS) do
			if box_roughly_matches(box, slot_box(m.area, s[1], s[2], s[3], s[4], cfg.gap), 36) then
				matched_slot = s
				break
			end
		end
		local ok = apply_box_with_settle(win, box, true, focus_win, matched_slot, false)
		if ok and matched_slot and win.workspace then
			mark_ws_layout_slot_occupied(win.workspace, m.area, matched_slot, addr)
		end
		return ok
	end

	function M.try_snap_new_window(win)
		if not cfg.enabled or not win or not win.mapped or win.hidden or win.pinned then
			return false
		end
		if win.fullscreen and win.fullscreen ~= 0 then
			return false
		end
		local ws = win.workspace
		if not ws or not workspace_is_floating(ws) then
			return false
		end
		local key = win_key(win)
		if not key or snapped_slots[key] or maximized_windows[key] then
			return false
		end
		-- Skip tiny transient/utility popups so dialogs never hijack a snap slot
		local wb = get_win_box(win)
		if wb and wb.w > 0 and wb.h > 0 and wb.w < 260 and wb.h < 200 then
			return false
		end
		local rec = prune_ws_layout(ws)
		if not rec then
			return false
		end
		local m = get_monitor_metrics(ws.monitor)
		local target_slot = nil
		local target_box = nil
		for _, sl in ipairs(rec.slots) do
			if not sl.win_key then
				local sb = slot_box(m.area, sl.rx, sl.ry, sl.rw, sl.rh, cfg.gap)
				if not is_slot_occupied(ws, m.area, sb, { [key] = true }) then
					target_slot = sl
					target_box = sb
					break
				end
			end
		end
		if not target_slot or not target_box then
			prune_ws_layout(ws)
			return false
		end
		-- Remember natural/preferred floating size before snapping so unsnap restores nicely
		if not pre_snap_sizes[key] then
			local rem = M.get_remembered_size and M.get_remembered_size(win) or nil
			if rem and rem.w >= 200 and rem.h >= 150 then
				pre_snap_sizes[key] = { w = rem.w, h = rem.h }
			elseif wb and wb.w >= 260 and wb.h >= 200 and not (wb.w >= m.area.w * 0.90 and wb.h >= m.area.h * 0.90) then
				pre_snap_sizes[key] = { w = wb.w, h = wb.h }
			end
		end
		local slot_vec = { target_slot.rx, target_slot.ry, target_slot.rw, target_slot.rh }
		target_slot.win_key = key
		suppress_ticks = 14
		apply_box_with_settle(win, target_box, false, true, slot_vec, false)
		prune_ws_layout(ws)
		return true
	end

	function M.try_claim_layout_slot_for_target(win, area)
		if not cfg.enabled or not win or not win.mapped or win.hidden or win.pinned then
			return nil
		end
		if win.fullscreen and win.fullscreen ~= 0 then
			return nil
		end
		local ws = win.workspace
		if not ws or not workspace_is_floating(ws) then
			return nil
		end
		local key = win_key(win)
		if not key or snapped_slots[key] or maximized_windows[key] then
			return nil
		end
		local wb = get_win_box(win)
		if wb and wb.w > 0 and wb.h > 0 and wb.w < 260 and wb.h < 200 then
			return nil
		end
		local rec = prune_ws_layout(ws)
		if not rec then
			return nil
		end
		local m = get_monitor_metrics(ws.monitor)
		local check_area = area or m.area
		for _, sl in ipairs(rec.slots) do
			if not sl.win_key then
				local sb = slot_box(m.area, sl.rx, sl.ry, sl.rw, sl.rh, cfg.gap)
				if not is_slot_occupied(ws, check_area, sb, { [key] = true }) then
					local slot_vec = { sl.rx, sl.ry, sl.rw, sl.rh }
					sl.win_key = key
					snapped_slots[key] = { slot = slot_vec, box = sb }
					clear_manually_tiled(key)
					mark_auto_floated(key, false)
					prune_ws_layout(ws)
					if M._save_state then M._save_state() end
					return slot_vec
				end
			end
		end
		prune_ws_layout(ws)
		return nil
	end

	local NAMED_ZONES = {
		left    = { 0.0,   0.0, 0.5,   1.0, comp = { 0.5, 0.0, 0.5, 1.0 } },
		right   = { 0.5,   0.0, 0.5,   1.0, comp = { 0.0, 0.0, 0.5, 1.0 } },
		top     = { 0.0,   0.0, 1.0,   0.5, comp = { 0.0, 0.5, 1.0, 0.5 } },
		bottom  = { 0.0,   0.5, 1.0,   0.5, comp = { 0.0, 0.0, 1.0, 0.5 } },
		tl      = { 0.0,   0.0, 0.5,   0.5, comp = { 0.5, 0.0, 0.5, 0.5 } },
		tr      = { 0.5,   0.0, 0.5,   0.5, comp = { 0.0, 0.0, 0.5, 0.5 } },
		bl      = { 0.0,   0.5, 0.5,   0.5, comp = { 0.5, 0.5, 0.5, 0.5 } },
		br      = { 0.5,   0.5, 0.5,   0.5, comp = { 0.0, 0.5, 0.5, 0.5 } },
		max     = { 0.0,   0.0, 1.0,   1.0, comp = nil },
		left23  = { 0.0,   0.0, 0.667, 1.0, comp = { 0.667, 0.0, 0.333, 1.0 } },
		right13 = { 0.667, 0.0, 0.333, 1.0, comp = { 0.0, 0.0, 0.667, 1.0 } },
		col1    = { 0.0,   0.0, 0.333, 1.0, comp = { 0.333, 0.0, 0.334, 1.0 } },
		col2    = { 0.333, 0.0, 0.334, 1.0, comp = { 0.667, 0.0, 0.333, 1.0 } },
		col3    = { 0.667, 0.0, 0.333, 1.0, comp = { 0.0, 0.0, 0.333, 1.0 } },
	}

	local function slot_matches(s, rx, ry, rw, rh)
		return s ~= nil
			and math.abs(s[1] - rx) < 0.03 and math.abs(s[2] - ry) < 0.03
			and math.abs(s[3] - rw) < 0.03 and math.abs(s[4] - rh) < 0.03
	end

	function M.snap_active(zone_name)
		local win = hl.get_active_window()
		if not win or not win.mapped or not workspace_is_floating(win.workspace) then
			return false
		end
		local key = win_key(win)
		local z = tostring(zone_name or ""):lower()
		local m = get_monitor_metrics(win.workspace and win.workspace.monitor)
		local a = m.area
		local ws = win.workspace
		local exclude = key and { [key] = true } or nil

		local function do_unsnap()
			if win.fullscreen == 1 then
				return M.set_maximized(false, win)
			end
			if key and maximized_windows[key] then
				return apply_floating_maximize(win, false)
			end
			local orig = (key and pre_snap_sizes[key])
				or (key and last_float_geom[key])
				or (M.get_remembered_size and M.get_remembered_size(win))
			if key then
				pre_snap_sizes[key] = nil
				snapped_slots[key] = nil
				remove_key_from_ws_layouts(key)
			end
			local rw, rh
			if orig and orig.w and orig.h and orig.w >= 360 and orig.h >= 260 then
				rw = math.min(a.w - 40, math.floor(orig.w))
				rh = math.min(a.h - 40, math.floor(orig.h))
			else
				rw = math.floor(math.max(520, math.min(a.w - 40, a.w * 0.68)))
				rh = math.floor(math.max(380, math.min(a.h - 40, a.h * 0.72)))
			end
			local bx = a.x + math.floor((a.w - rw) / 2)
			local by = a.y + math.floor((a.h - rh) / 2)
			return apply_box_with_settle(win, { x = bx, y = by, w = rw, h = rh }, false, false, nil, false)
		end

		if z == "unsnap" then
			return do_unsnap()
		end

		if z == "max" then
			return M.set_maximized(true, win)
		end

		local cur_slot = detect_window_slot(win, a)
		local is_maxed = (win.fullscreen == 1) or (key and maximized_windows[key] ~= nil)
		local is_left_full = cur_slot ~= nil and cur_slot[1] < 0.03 and cur_slot[4] > 0.95 and cur_slot[3] < 0.95
		local is_right_full = cur_slot ~= nil and (cur_slot[1] + cur_slot[3]) > 0.97 and cur_slot[4] > 0.95 and cur_slot[3] < 0.95

		-- Stateful directional keyboard snapping (Left/Right/Up/Down combine into corners, unsnap in between, & cycle widths)
		if z == "up" then
			if is_left_full then
				z = "tl"
			elseif is_right_full then
				z = "tr"
			elseif slot_matches(cur_slot, 0.0, 0.5, 0.5, 0.5) then
				z = "left"
			elseif slot_matches(cur_slot, 0.5, 0.5, 0.5, 0.5) then
				z = "right"
			elseif cur_slot and cur_slot[3] > 0.95 and cur_slot[2] > 0.15 and cur_slot[4] < 0.95 then
				return do_unsnap()
			else
				return M.set_maximized(true, win)
			end
		elseif z == "down" then
			if is_maxed then
				return M.set_maximized(false, win)
			elseif slot_matches(cur_slot, 0.0, 0.0, 0.5, 0.5) then
				z = "left"
			elseif slot_matches(cur_slot, 0.5, 0.0, 0.5, 0.5) then
				z = "right"
			elseif is_left_full then
				z = "bl"
			elseif is_right_full then
				z = "br"
			elseif (cur_slot and cur_slot[3] > 0.95 and cur_slot[4] < 0.95)
				or slot_matches(cur_slot, 0.0, 0.5, 0.5, 0.5) or slot_matches(cur_slot, 0.5, 0.5, 0.5, 0.5) then
				return do_unsnap()
			else
				z = "bottom"
			end
		elseif z == "left" then
			if is_right_full then
				return do_unsnap()
			elseif slot_matches(cur_slot, 0.5, 0.0, 0.5, 0.5) then
				z = "tl"
			elseif slot_matches(cur_slot, 0.5, 0.5, 0.5, 0.5) then
				z = "bl"
			elseif slot_matches(cur_slot, 0.0, 0.0, 0.5, 1.0) then
				z = "left23"
			elseif slot_matches(cur_slot, 0.0, 0.0, 0.667, 1.0) then
				z = "col1"
			elseif is_left_full then
				z = "left"
			else
				local rem_slot, rem_comp = find_remaining_side_slot(ws, a, "left", exclude)
				if rem_slot then
					local box = slot_box(a, rem_slot[1], rem_slot[2], rem_slot[3], rem_slot[4], cfg.gap)
					local ok = apply_box_with_settle(win, box, true, false, rem_slot, false)
					if ok and rem_comp then
						hl.timer(function() trigger_snap_assist(key, ws, m, rem_slot, rem_comp) end, { timeout = 70, type = "oneshot" })
					end
					return ok
				end
				if cfg.side_mode == "thirds" then z = "left23"
				elseif cfg.side_mode == "columns" then z = "col1" end
			end
		elseif z == "right" then
			if is_left_full then
				return do_unsnap()
			elseif slot_matches(cur_slot, 0.0, 0.0, 0.5, 0.5) then
				z = "tr"
			elseif slot_matches(cur_slot, 0.0, 0.5, 0.5, 0.5) then
				z = "br"
			elseif slot_matches(cur_slot, 0.5, 0.0, 0.5, 1.0) then
				z = "right13"
			elseif is_right_full then
				z = "right"
			else
				local rem_slot, rem_comp = find_remaining_side_slot(ws, a, "right", exclude)
				if rem_slot then
					local box = slot_box(a, rem_slot[1], rem_slot[2], rem_slot[3], rem_slot[4], cfg.gap)
					local ok = apply_box_with_settle(win, box, true, false, rem_slot, false)
					if ok and rem_comp then
						hl.timer(function() trigger_snap_assist(key, ws, m, rem_slot, rem_comp) end, { timeout = 70, type = "oneshot" })
					end
					return ok
				end
				if cfg.side_mode == "thirds" or cfg.side_mode == "columns" then z = "right13" end
			end
		end

		local spec = NAMED_ZONES[z]
		if not spec then
			return false
		end
		local slot = { spec[1], spec[2], spec[3], spec[4] }
		local box = slot_box(a, slot[1], slot[2], slot[3], slot[4], cfg.gap)
		local ok = apply_box_with_settle(win, box, true, false, slot, false)
		if ok then
			hl.timer(function()
				trigger_snap_assist(key, ws, m, slot, spec.comp)
			end, { timeout = 70, type = "oneshot" })
		end
		return ok
	end

	-- Find the best snapped partner window for `win` on `ws` (complementary pane first, else most recent snapped window)
	local function find_split_partner(ws, area, win, cur_slot)
		local key = win_key(win)
		local exclude = key and { [key] = true } or nil
		local others = list_workspace_candidates(ws, exclude)
		local snapped_others = {}
		for _, w in ipairs(others) do
			local sl = detect_window_slot(w, area)
			if sl then
				snapped_others[#snapped_others + 1] = { win = w, slot = sl }
			end
		end
		if #snapped_others == 0 then
			return nil, nil
		end
		if cur_slot then
			-- Prefer complementary opposite-side/row partner
			for _, item in ipairs(snapped_others) do
				local s = item.slot
				local horiz_pair = math.abs(cur_slot[4] - 1.0) < 0.03 and math.abs(s[4] - 1.0) < 0.03
					and math.abs(cur_slot[1] - s[1]) > 0.15
				local vert_pair = math.abs(cur_slot[3] - 1.0) < 0.03 and math.abs(s[3] - 1.0) < 0.03
					and math.abs(cur_slot[2] - s[2]) > 0.15
				local same_col = math.abs(cur_slot[1] - s[1]) < 0.03 and math.abs(cur_slot[2] - s[2]) > 0.15
				local same_row = math.abs(cur_slot[2] - s[2]) < 0.03 and math.abs(cur_slot[1] - s[1]) > 0.15
				if horiz_pair or vert_pair or same_col or same_row then
					return item.win, item.slot
				end
			end
		end
		return snapped_others[1].win, snapped_others[1].slot
	end

	-- Super+J in lua:floating: toggle split orientation (Left/Right <-> Top/Bottom, or split two unsnapped windows)
	function M.toggle_split()
		local win = hl.get_active_window()
		if not win or not win.mapped or not workspace_is_floating(win.workspace) then
			return false
		end
		local ws = win.workspace
		local m = get_monitor_metrics(ws and ws.monitor)
		local a = m.area
		local cur_slot = detect_window_slot(win, a)
		local partner, p_slot = find_split_partner(ws, a, win, cur_slot)

		if cur_slot then
			local is_vert = math.abs(cur_slot[4] - 1.0) < 0.03 and cur_slot[3] < 0.95
			local is_horiz = math.abs(cur_slot[3] - 1.0) < 0.03 and cur_slot[4] < 0.95

			if is_vert then
				-- Vertical split (Left/Right) -> Horizontal split (Top/Bottom)
				local active_is_left = cur_slot[1] < 0.25
				local new_a = active_is_left and { 0.0, 0.0, 1.0, 0.5 } or { 0.0, 0.5, 1.0, 0.5 }
				local new_b = active_is_left and { 0.0, 0.5, 1.0, 0.5 } or { 0.0, 0.0, 1.0, 0.5 }
				apply_box_with_settle(win, slot_box(a, new_a[1], new_a[2], new_a[3], new_a[4], cfg.gap), true, true, new_a, false)
				if partner then
					apply_box_with_settle(partner, slot_box(a, new_b[1], new_b[2], new_b[3], new_b[4], cfg.gap), true, false, new_b, false)
				end
				return true
			elseif is_horiz then
				-- Horizontal split (Top/Bottom) -> Vertical split (Left/Right)
				local active_is_top = cur_slot[2] < 0.25
				local new_a = active_is_top and { 0.0, 0.0, 0.5, 1.0 } or { 0.5, 0.0, 0.5, 1.0 }
				local new_b = active_is_top and { 0.5, 0.0, 0.5, 1.0 } or { 0.0, 0.0, 0.5, 1.0 }
				apply_box_with_settle(win, slot_box(a, new_a[1], new_a[2], new_a[3], new_a[4], cfg.gap), true, true, new_a, false)
				if partner then
					apply_box_with_settle(partner, slot_box(a, new_b[1], new_b[2], new_b[3], new_b[4], cfg.gap), true, false, new_b, false)
				end
				return true
			elseif is_corner_slot(cur_slot) then
				-- Corner split: if sharing a column with partner, flip to sharing a row (and vice versa)
				local rx, ry = cur_slot[1], cur_slot[2]
				local sib_x = (rx < 0.25) and 0.5 or 0.0
				local sib_y = (ry < 0.25) and 0.5 or 0.0
				if partner and p_slot and is_corner_slot(p_slot) then
					local same_col = math.abs(p_slot[1] - rx) < 0.03
					local new_p = same_col and { sib_x, ry, 0.5, 0.5 } or { rx, sib_y, 0.5, 0.5 }
					apply_box_with_settle(partner, slot_box(a, new_p[1], new_p[2], new_p[3], new_p[4], cfg.gap), true, false, new_p, false)
					return true
				end
				-- Single corner window: expand into its vertical half
				local new_a = { rx, 0.0, 0.5, 1.0 }
				apply_box_with_settle(win, slot_box(a, new_a[1], new_a[2], new_a[3], new_a[4], cfg.gap), true, true, new_a, false)
				return true
			end
		end

		-- Unsnapped active window: split active window Left and next window Right
		local key = win_key(win)
		local others = list_workspace_candidates(ws, key and { [key] = true } or nil)
		local left_slot = { 0.0, 0.0, 0.5, 1.0 }
		local right_slot = { 0.5, 0.0, 0.5, 1.0 }
		apply_box_with_settle(win, slot_box(a, left_slot[1], left_slot[2], left_slot[3], left_slot[4], cfg.gap), true, true, left_slot, false)
		if #others >= 1 then
			apply_box_with_settle(others[1], slot_box(a, right_slot[1], right_slot[2], right_slot[3], right_slot[4], cfg.gap), true, false, right_slot, false)
		end
		return true
	end

	-- Super+K in lua:floating: swap split panes with partner (or mirror opposite side if alone)
	function M.swap_split()
		local win = hl.get_active_window()
		if not win or not win.mapped or not workspace_is_floating(win.workspace) then
			return false
		end
		local ws = win.workspace
		local m = get_monitor_metrics(ws and ws.monitor)
		local a = m.area
		local cur_slot = detect_window_slot(win, a)
		local partner, p_slot = find_split_partner(ws, a, win, cur_slot)

		if cur_slot and partner and p_slot then
			local box_for_win = slot_box(a, p_slot[1], p_slot[2], p_slot[3], p_slot[4], cfg.gap)
			local box_for_partner = slot_box(a, cur_slot[1], cur_slot[2], cur_slot[3], cur_slot[4], cfg.gap)
			apply_box_with_settle(partner, box_for_partner, true, false, cur_slot, false)
			apply_box_with_settle(win, box_for_win, true, true, p_slot, false)
			return true
		end

		if cur_slot then
			-- Alone in a snapped slot -> mirror to opposite slot
			local rx, ry, rw, rh = cur_slot[1], cur_slot[2], cur_slot[3], cur_slot[4]
			local opp = nil
			if math.abs(rh - 1.0) < 0.03 and rw < 0.95 then
				opp = { math.max(0.0, 1.0 - rx - rw), 0.0, rw, 1.0 }
			elseif math.abs(rw - 1.0) < 0.03 and rh < 0.95 then
				opp = { 0.0, math.max(0.0, 1.0 - ry - rh), 1.0, rh }
			elseif is_corner_slot(cur_slot) then
				opp = { (rx < 0.25) and 0.5 or 0.0, ry, 0.5, 0.5 }
			end
			if opp then
				apply_box_with_settle(win, slot_box(a, opp[1], opp[2], opp[3], opp[4], cfg.gap), true, true, opp, false)
				return true
			end
		end

		-- Neither snapped: swap floating geometries with the next floating window on the workspace
		local key = win_key(win)
		local others = list_workspace_candidates(ws, key and { [key] = true } or nil)
		if #others >= 1 then
			local wb1 = get_win_box(win)
			local wb2 = get_win_box(others[1])
			if wb1 and wb2 then
				apply_box_with_settle(others[1], wb1, false, false, nil, false)
				apply_box_with_settle(win, wb2, false, true, nil, false)
				return true
			end
		end
		return false
	end

	-- ---------------------------------------------------------------------------
	-- Dwindle-style directional focus & window movement for splits in lua:floating
	-- ---------------------------------------------------------------------------
	local function normalize_dir(dir)
		local d = tostring(dir or ""):lower()
		if d == "l" or d == "left" then return "l" end
		if d == "r" or d == "right" then return "r" end
		if d == "u" or d == "up" then return "u" end
		if d == "d" or d == "down" then return "d" end
		return nil
	end

	local function list_visible_workspace_windows(ws, exclude_keys)
		local out = {}
		if not ws then
			return out
		end
		local wins = hl.get_workspace_windows(ws) or {}
		for _, w in ipairs(wins) do
			local wk = win_key(w)
			if wk and not (exclude_keys and exclude_keys[wk])
				and w.mapped and not w.hidden
				and (not w.fullscreen or w.fullscreen == 0) then
				out[#out + 1] = w
			end
		end
		table.sort(out, function(a, b)
			return (tonumber(a.focus_history_id) or 9999) < (tonumber(b.focus_history_id) or 9999)
		end)
		return out
	end

	local function find_directional_neighbor(ws, area, win, cur_box, dir, opts)
		opts = opts or {}
		if not ws or not area or not win or not cur_box or not dir then
			return nil, nil, nil
		end
		local key = win_key(win)
		local exclude = key and { [key] = true } or nil
		local pool = opts.include_all
			and list_visible_workspace_windows(ws, exclude)
			or list_workspace_candidates(ws, exclude)

		local cx = cur_box.x + cur_box.w * 0.5
		local cy = cur_box.y + cur_box.h * 0.5
		local cands = {}

		for _, w in ipairs(pool) do
			local oslot, olive = detect_window_slot(w, area)
			if not opts.snapped_only or oslot then
				local ob = olive or get_win_box(w)
				if ob then
					local ocx = ob.x + ob.w * 0.5
					local ocy = ob.y + ob.h * 0.5
					local prim_dist, ortho_dist, gap, ov = nil, nil, nil, nil

					if dir == "l" and ocx < cx - 8 then
						prim_dist = cx - ocx
						ortho_dist = math.abs(ocy - cy)
						gap = cur_box.x - (ob.x + ob.w)
						ov = math.min(cur_box.y + cur_box.h, ob.y + ob.h) - math.max(cur_box.y, ob.y)
					elseif dir == "r" and ocx > cx + 8 then
						prim_dist = ocx - cx
						ortho_dist = math.abs(ocy - cy)
						gap = ob.x - (cur_box.x + cur_box.w)
						ov = math.min(cur_box.y + cur_box.h, ob.y + ob.h) - math.max(cur_box.y, ob.y)
					elseif dir == "u" and ocy < cy - 8 then
						prim_dist = cy - ocy
						ortho_dist = math.abs(ocx - cx)
						gap = cur_box.y - (ob.y + ob.h)
						ov = math.min(cur_box.x + cur_box.w, ob.x + ob.w) - math.max(cur_box.x, ob.x)
					elseif dir == "d" and ocy > cy + 8 then
						prim_dist = ocy - cy
						ortho_dist = math.abs(ocx - cx)
						gap = ob.y - (cur_box.y + cur_box.h)
						ov = math.min(cur_box.x + cur_box.w, ob.x + ob.w) - math.max(cur_box.x, ob.x)
					end

					if prim_dist then
						local has_ov = ov > 8
						local ok = true
						if opts.require_overlap then
							ok = has_ov and gap >= -56
						elseif not has_ov then
							ok = (prim_dist >= ortho_dist * 0.45)
						end
						if ok then
							cands[#cands + 1] = {
								win = w,
								slot = oslot,
								box = ob,
								has_ov = has_ov,
								gap = math.max(0, gap),
								raw_gap = gap,
								prim_dist = prim_dist,
								ortho_dist = ortho_dist,
								fhist = tonumber(w.focus_history_id) or 9999,
							}
						end
					end
				end
			end
		end

		if #cands == 0 then
			return nil, nil, nil
		end

		table.sort(cands, function(a, b)
			if a.has_ov ~= b.has_ov then
				return a.has_ov
			end
			if a.has_ov then
				-- Prefer directly adjacent panes (edge gap tier within 48px), then closest orthogonal alignment,
				-- then most recently focused (matches Hyprland Dwindle tie-breaking on asymmetric splits).
				if math.abs(a.gap - b.gap) > 48 then
					return a.gap < b.gap
				end
				if math.abs(a.ortho_dist - b.ortho_dist) > 40 then
					return a.ortho_dist < b.ortho_dist
				end
				if a.fhist ~= b.fhist then
					return a.fhist < b.fhist
				end
				return a.prim_dist < b.prim_dist
			else
				local sa = a.prim_dist + a.ortho_dist * 1.35
				local sb = b.prim_dist + b.ortho_dist * 1.35
				if math.abs(sa - sb) > 32 then
					return sa < sb
				end
				return a.fhist < b.fhist
			end
		end)

		return cands[1].win, cands[1].slot, cands[1].box
	end

	-- Super + Left/Right/Up/Down in lua:floating: Dwindle-style directional focus across splits & floating windows
	function M.focus_in_direction(dir)
		local d = normalize_dir(dir)
		if not d then
			return false
		end
		local ws = hl.get_active_workspace()
		if not workspace_is_floating(ws) then
			hl.dispatch(hl.dsp.focus({ direction = d }))
			return true
		end
		local win = hl.get_active_window()
		if not win or not win.mapped then
			hl.dispatch(hl.dsp.focus({ direction = d }))
			return true
		end
		local m = get_monitor_metrics(ws and ws.monitor)
		local a = m.area
		local _, cur_live = detect_window_slot(win, a)
		local cur_box = cur_live or get_win_box(win)
		if not cur_box then
			hl.dispatch(hl.dsp.focus({ direction = d }))
			return true
		end

		local target = find_directional_neighbor(ws, a, win, cur_box, d, { include_all = true })
		if target then
			pcall(function()
				hl.dispatch(hl.dsp.focus({ window = target }))
				hl.dispatch(hl.dsp.window.bring_to_top())
			end)
			return true
		end

		-- No window in that direction on this workspace: fall back to Hyprland directional focus (cross-monitor)
		hl.dispatch(hl.dsp.focus({ direction = d }))
		return true
	end

	-- Super + Shift + Left/Right/Up/Down in lua:floating:
	-- Dwindle-like directional swapping, split morphing, and split joining when splits exist.
	function M.move_in_direction(dir)
		local d = normalize_dir(dir)
		if not d then
			return false
		end
		local ws = hl.get_active_workspace()
		if not workspace_is_floating(ws) then
			hl.dispatch(hl.dsp.window.swap({ direction = d }))
			return true
		end
		local win = hl.get_active_window()
		if not win or not win.mapped or (win.fullscreen and win.fullscreen ~= 0) then
			return false
		end

		local m = get_monitor_metrics(ws and ws.monitor)
		local a = m.area
		local key = win_key(win)
		local exclude = key and { [key] = true } or nil
		local cur_slot, cur_live = detect_window_slot(win, a)
		local cur_box = cur_live or get_win_box(win)
		if not cur_box then
			return false
		end

		local function place(target_win, slot, focus_w)
			local box = slot_box(a, slot[1], slot[2], slot[3], slot[4], cfg.gap)
			return apply_box_with_settle(target_win, box, true, focus_w, slot, false)
		end

		-- Gather distinct snapped split windows on this workspace (excluding active window & stacked duplicates)
		local others = list_workspace_candidates(ws, exclude)
		local snapped_others = {}
		for _, w in ipairs(others) do
			local sl, lb = detect_window_slot(w, a)
			if sl then
				local dup = (cur_slot ~= nil and slot_matches(sl, cur_slot[1], cur_slot[2], cur_slot[3], cur_slot[4]))
				if not dup then
					for _, prev_item in ipairs(snapped_others) do
						if slot_matches(sl, prev_item.slot[1], prev_item.slot[2], prev_item.slot[3], prev_item.slot[4]) then
							dup = true
							break
						end
					end
				end
				if not dup then
					snapped_others[#snapped_others + 1] = { win = w, slot = sl, box = lb or get_win_box(w) }
				end
			end
		end

		local function find_snapped_matching(rx, ry, rw, rh)
			for _, item in ipairs(snapped_others) do
				if slot_matches(item.slot, rx, ry, rw, rh) then
					return item
				end
			end
			return nil
		end

		local function sort_items_by_axis(items, horizontal)
			local copy = {}
			for i, it in ipairs(items) do
				copy[i] = it
			end
			table.sort(copy, function(x, y)
				if horizontal then
					if math.abs(x.slot[1] - y.slot[1]) > 0.05 then
						return x.slot[1] < y.slot[1]
					end
					return x.slot[2] < y.slot[2]
				else
					if math.abs(x.slot[2] - y.slot[2]) > 0.05 then
						return x.slot[2] < y.slot[2]
					end
					return x.slot[1] < y.slot[1]
				end
			end)
			return copy
		end

		-- CASE 1: Active window is currently in a snapped split pane
		if cur_slot then
			-- 1A: Direct Dwindle swap with adjacent snapped neighbor in `d`
			local nbr, nbr_slot = find_directional_neighbor(ws, a, win, cur_box, d, {
				snapped_only = true,
				require_overlap = true,
			})
			if nbr and nbr_slot then
				place(nbr, cur_slot, false)
				place(win, nbr_slot, true)
				return true
			end

			-- 1B: Active window is in a corner and the adjacent corner in `d` is empty -> slide into it
			if is_corner_slot(cur_slot) then
				local rx, ry = cur_slot[1], cur_slot[2]
				local adj = nil
				if d == "r" and rx < 0.25 then adj = { 0.5, ry, 0.5, 0.5 }
				elseif d == "l" and rx > 0.25 then adj = { 0.0, ry, 0.5, 0.5 }
				elseif d == "d" and ry < 0.25 then adj = { rx, 0.5, 0.5, 0.5 }
				elseif d == "u" and ry > 0.25 then adj = { rx, 0.0, 0.5, 0.5 }
				end
				if adj and not find_snapped_matching(adj[1], adj[2], adj[3], adj[4]) then
					place(win, adj, true)
					-- If moving out of a 3-quarter layout filled the target half and left a lone sibling corner
					-- in the vacated half, expand that sibling to form a gapless Dwindle 50 / 25+25 split.
					if #snapped_others == 2 then
						local dest_sib_y = (adj[2] < 0.25) and 0.5 or 0.0
						local dest_sib_x = (adj[1] < 0.25) and 0.5 or 0.0
						if d == "l" or d == "r" then
							local old_sib = find_snapped_matching(rx, (ry < 0.25) and 0.5 or 0.0, 0.5, 0.5)
							local dest_sib = find_snapped_matching(adj[1], dest_sib_y, 0.5, 0.5)
							if old_sib and dest_sib then
								place(old_sib.win, { rx, 0.0, 0.5, 1.0 }, false)
							end
						else
							local old_sib = find_snapped_matching((rx < 0.25) and 0.5 or 0.0, ry, 0.5, 0.5)
							local dest_sib = find_snapped_matching(dest_sib_x, adj[2], 0.5, 0.5)
							if old_sib and dest_sib then
								place(old_sib.win, { 0.0, ry, 1.0, 0.5 }, false)
							end
						end
					end
					return true
				end
			end

			local at_full_left = (cur_slot[1] < 0.03 and cur_slot[4] > 0.95)
			local at_full_right = (cur_slot[1] + cur_slot[3] > 0.97 and cur_slot[4] > 0.95)
			local at_full_top = (cur_slot[2] < 0.03 and cur_slot[3] > 0.95)
			local at_full_bottom = (cur_slot[2] + cur_slot[4] > 0.97 and cur_slot[3] > 0.95)

			-- 1C: 3-pane Dwindle split morphing (promote active window to half in `d`, stack the other 2 opposite)
			if #snapped_others == 2 then
				if d == "u" and not at_full_top then
					local pair = sort_items_by_axis(snapped_others, true)
					place(pair[1].win, { 0.0, 0.5, 0.5, 0.5 }, false)
					place(pair[2].win, { 0.5, 0.5, 0.5, 0.5 }, false)
					place(win, { 0.0, 0.0, 1.0, 0.5 }, true)
					return true
				elseif d == "d" and not at_full_bottom then
					local pair = sort_items_by_axis(snapped_others, true)
					place(pair[1].win, { 0.0, 0.0, 0.5, 0.5 }, false)
					place(pair[2].win, { 0.5, 0.0, 0.5, 0.5 }, false)
					place(win, { 0.0, 0.5, 1.0, 0.5 }, true)
					return true
				elseif d == "l" and not at_full_left then
					local pair = sort_items_by_axis(snapped_others, false)
					place(pair[1].win, { 0.5, 0.0, 0.5, 0.5 }, false)
					place(pair[2].win, { 0.5, 0.5, 0.5, 0.5 }, false)
					place(win, { 0.0, 0.0, 0.5, 1.0 }, true)
					return true
				elseif d == "r" and not at_full_right then
					local pair = sort_items_by_axis(snapped_others, false)
					place(pair[1].win, { 0.0, 0.0, 0.5, 0.5 }, false)
					place(pair[2].win, { 0.0, 0.5, 0.5, 0.5 }, false)
					place(win, { 0.5, 0.0, 0.5, 1.0 }, true)
					return true
				end
				return true
			end

			-- 1D: 2-pane Dwindle split morphing (Left/Right <-> Top/Bottom when pressing orthogonal direction)
			if #snapped_others == 1 then
				local p = snapped_others[1].win
				if d == "u" and not at_full_top then
					place(p, { 0.0, 0.5, 1.0, 0.5 }, false)
					place(win, { 0.0, 0.0, 1.0, 0.5 }, true)
					return true
				elseif d == "d" and not at_full_bottom then
					place(p, { 0.0, 0.0, 1.0, 0.5 }, false)
					place(win, { 0.0, 0.5, 1.0, 0.5 }, true)
					return true
				elseif d == "l" and not at_full_left then
					place(p, { 0.5, 0.0, 0.5, 1.0 }, false)
					place(win, { 0.0, 0.0, 0.5, 1.0 }, true)
					return true
				elseif d == "r" and not at_full_right then
					place(p, { 0.0, 0.0, 0.5, 1.0 }, false)
					place(win, { 0.5, 0.0, 0.5, 1.0 }, true)
					return true
				end
				return true
			end

			-- 1E: Solo snapped window -> slide to the half in `d`
			if #snapped_others == 0 then
				local target = nil
				if d == "l" and not at_full_left then target = { 0.0, 0.0, 0.5, 1.0 }
				elseif d == "r" and not at_full_right then target = { 0.5, 0.0, 0.5, 1.0 }
				elseif d == "u" and not at_full_top then target = { 0.0, 0.0, 1.0, 0.5 }
				elseif d == "d" and not at_full_bottom then target = { 0.0, 0.5, 1.0, 0.5 }
				end
				if target then
					place(win, target, true)
					return true
				end
			end
			return true
		end

		-- CASE 2: Active window is NOT snapped, but the workspace already has snapped splits -> join them Dwindle-style!
		if #snapped_others >= 1 then
			local half_map = {
				l = { target = { 0.0, 0.0, 0.5, 1.0 }, opp = { 0.5, 0.0, 0.5, 1.0 }, side = "left" },
				r = { target = { 0.5, 0.0, 0.5, 1.0 }, opp = { 0.0, 0.0, 0.5, 1.0 }, side = "right" },
				u = { target = { 0.0, 0.0, 1.0, 0.5 }, opp = { 0.0, 0.5, 1.0, 0.5 }, side = nil },
				d = { target = { 0.0, 0.5, 1.0, 0.5 }, opp = { 0.0, 0.0, 1.0, 0.5 }, side = nil },
			}
			local hm = half_map[d]

			-- 2A: Fill an existing open remaining slot on that side (e.g. 33% right beside 67% left, or empty quarter)
			if hm.side then
				local rem_slot = find_remaining_side_slot(ws, a, hm.side, exclude)
				if rem_slot then
					place(win, rem_slot, true)
					return true
				end
			elseif d == "u" then
				local has_tl = find_snapped_matching(0.0, 0.0, 0.5, 0.5)
				local has_tr = find_snapped_matching(0.5, 0.0, 0.5, 0.5)
				if has_tl and not has_tr then
					place(win, { 0.5, 0.0, 0.5, 0.5 }, true)
					return true
				elseif has_tr and not has_tl then
					place(win, { 0.0, 0.0, 0.5, 0.5 }, true)
					return true
				end
			elseif d == "d" then
				local has_bl = find_snapped_matching(0.0, 0.5, 0.5, 0.5)
				local has_br = find_snapped_matching(0.5, 0.5, 0.5, 0.5)
				if has_bl and not has_br then
					place(win, { 0.5, 0.5, 0.5, 0.5 }, true)
					return true
				elseif has_br and not has_bl then
					place(win, { 0.0, 0.5, 0.5, 0.5 }, true)
					return true
				end
			end

			-- 2B: Target half is completely open -> snap right into it
			local target_box = slot_box(a, hm.target[1], hm.target[2], hm.target[3], hm.target[4], cfg.gap)
			if not is_slot_occupied(ws, a, target_box, exclude) then
				place(win, hm.target, true)
				return true
			end

			-- 2C: Target half is occupied by a single half-split pane -> either push it opposite (if open) or split it into quarters!
			local occ_item = nil
			for _, item in ipairs(snapped_others) do
				local s = item.slot
				if d == "l" and s[1] < 0.03 and s[4] > 0.95 and s[3] < 0.95 then
					occ_item = item
					break
				elseif d == "r" and (s[1] + s[3]) > 0.97 and s[4] > 0.95 and s[3] < 0.95 then
					occ_item = item
					break
				elseif d == "u" and s[2] < 0.03 and s[3] > 0.95 and s[4] < 0.95 then
					occ_item = item
					break
				elseif d == "d" and (s[2] + s[4]) > 0.97 and s[3] > 0.95 and s[4] < 0.95 then
					occ_item = item
					break
				end
			end

			if occ_item then
				local opp_box = slot_box(a, hm.opp[1], hm.opp[2], hm.opp[3], hm.opp[4], cfg.gap)
				if #snapped_others == 1 and not is_slot_occupied(ws, a, opp_box, exclude) then
					place(occ_item.win, hm.opp, false)
					place(win, hm.target, true)
					return true
				end
				-- Split that half into two stacked/side-by-side quarters (preserving pane width on 67/33 splits)
				local s = occ_item.slot
				if d == "l" or d == "r" then
					place(occ_item.win, { s[1], 0.0, s[3], 0.5 }, false)
					place(win, { s[1], 0.5, s[3], 0.5 }, true)
					return true
				else
					place(occ_item.win, { 0.0, s[2], 0.5, s[4] }, false)
					place(win, { 0.5, s[2], 0.5, s[4] }, true)
					return true
				end
			end

			-- 2D: Joining orthogonally against a 2-pane split (e.g. pressing Up/Down on a floating window over Left+Right)
			if #snapped_others == 2 then
				if d == "u" then
					local pair = sort_items_by_axis(snapped_others, true)
					place(pair[1].win, { 0.0, 0.5, 0.5, 0.5 }, false)
					place(pair[2].win, { 0.5, 0.5, 0.5, 0.5 }, false)
					place(win, { 0.0, 0.0, 1.0, 0.5 }, true)
					return true
				elseif d == "d" then
					local pair = sort_items_by_axis(snapped_others, true)
					place(pair[1].win, { 0.0, 0.0, 0.5, 0.5 }, false)
					place(pair[2].win, { 0.5, 0.0, 0.5, 0.5 }, false)
					place(win, { 0.0, 0.5, 1.0, 0.5 }, true)
					return true
				elseif d == "l" then
					local pair = sort_items_by_axis(snapped_others, false)
					place(pair[1].win, { 0.5, 0.0, 0.5, 0.5 }, false)
					place(pair[2].win, { 0.5, 0.5, 0.5, 0.5 }, false)
					place(win, { 0.0, 0.0, 0.5, 1.0 }, true)
					return true
				elseif d == "r" then
					local pair = sort_items_by_axis(snapped_others, false)
					place(pair[1].win, { 0.0, 0.0, 0.5, 0.5 }, false)
					place(pair[2].win, { 0.0, 0.5, 0.5, 0.5 }, false)
					place(win, { 0.5, 0.0, 0.5, 1.0 }, true)
					return true
				end
			end
			return false
		end

		-- CASE 3: No snapped splits exist on this floating workspace -> swap positions with floating neighbor in `d`
		local fnbr, _, fbox = find_directional_neighbor(ws, a, win, cur_box, d, {})
		if fnbr and fbox then
			apply_box_with_settle(fnbr, cur_box, false, false, nil, false)
			apply_box_with_settle(win, fbox, false, true, nil, false)
			return true
		end
		return false
	end

	function M._serialize_snap_state()
		local out = { "{" }
		out[#out + 1] = "pre_snap_sizes = {"
		for k, s in pairs(pre_snap_sizes) do
			if type(k) == "string" and type(s) == "table" and tonumber(s.w) and tonumber(s.h) then
				out[#out + 1] = string.format("[%q]={w=%d,h=%d},", k, math.floor(s.w), math.floor(s.h))
			end
		end
		out[#out + 1] = "}, last_float_geom = {"
		for k, b in pairs(last_float_geom) do
			if type(k) == "string" and type(b) == "table" and tonumber(b.w) and tonumber(b.h) then
				out[#out + 1] = string.format(
					"[%q]={x=%d,y=%d,w=%d,h=%d},",
					k, math.floor(b.x or 0), math.floor(b.y or 0), math.floor(b.w), math.floor(b.h)
				)
			end
		end
		out[#out + 1] = "}, pre_max_geom = {"
		for k, b in pairs(pre_max_geom) do
			if type(k) == "string" and type(b) == "table" and tonumber(b.w) and tonumber(b.h) then
				out[#out + 1] = string.format(
					"[%q]={x=%d,y=%d,w=%d,h=%d},",
					k, math.floor(b.x or 0), math.floor(b.y or 0), math.floor(b.w), math.floor(b.h)
				)
			end
		end
		out[#out + 1] = "}, snapped_slots = {"
		for k, rec in pairs(snapped_slots) do
			if type(k) == "string" and type(rec) == "table" and type(rec.slot) == "table" and type(rec.box) == "table" then
				local sl = rec.slot
				local b = rec.box
				out[#out + 1] = string.format(
					"[%q]={slot={%.4f,%.4f,%.4f,%.4f},box={x=%d,y=%d,w=%d,h=%d}},",
					k, tonumber(sl[1]) or 0, tonumber(sl[2]) or 0, tonumber(sl[3]) or 0.5, tonumber(sl[4]) or 1,
					math.floor(b.x or 0), math.floor(b.y or 0), math.floor(b.w or 0), math.floor(b.h or 0)
				)
			end
		end
		out[#out + 1] = "}, maximized_windows = {"
		for k, rec in pairs(maximized_windows) do
			if type(k) == "string" and type(rec) == "table" and type(rec.box) == "table" then
				local b = rec.box
				out[#out + 1] = string.format(
					"[%q]={mon=%q,box={x=%d,y=%d,w=%d,h=%d}},",
					k, tostring(rec.mon or ""),
					math.floor(b.x or 0), math.floor(b.y or 0), math.floor(b.w or 0), math.floor(b.h or 0)
				)
			end
		end
		out[#out + 1] = "}}"
		return table.concat(out, "")
	end

	function M._restore_snap_state(data, live_wins)
		if type(data) ~= "table" then return end
		if type(data.pre_snap_sizes) == "table" then
			for k, s in pairs(data.pre_snap_sizes) do
				if live_wins[k] and type(s) == "table" then
					pre_snap_sizes[k] = { w = tonumber(s.w) or 800, h = tonumber(s.h) or 600 }
				end
			end
		end
		if type(data.last_float_geom) == "table" then
			for k, b in pairs(data.last_float_geom) do
				if live_wins[k] and type(b) == "table" and tonumber(b.w) and tonumber(b.h) then
					last_float_geom[k] = {
						x = tonumber(b.x) or 0, y = tonumber(b.y) or 0,
						w = tonumber(b.w), h = tonumber(b.h),
					}
				end
			end
		end
		if type(data.pre_max_geom) == "table" then
			for k, b in pairs(data.pre_max_geom) do
				if live_wins[k] and type(b) == "table" and tonumber(b.w) and tonumber(b.h) then
					pre_max_geom[k] = {
						x = tonumber(b.x) or 0, y = tonumber(b.y) or 0,
						w = tonumber(b.w), h = tonumber(b.h),
					}
				end
			end
		end
		if type(data.snapped_slots) == "table" then
			for k, rec in pairs(data.snapped_slots) do
				if live_wins[k] and type(rec) == "table" and type(rec.slot) == "table" and type(rec.box) == "table" then
					snapped_slots[k] = rec
				end
			end
		end
		if type(data.maximized_windows) == "table" then
			for k, rec in pairs(data.maximized_windows) do
				if live_wins[k] and type(rec) == "table" and type(rec.box) == "table" then
					maximized_windows[k] = rec
				end
			end
		end
		-- Keep restored snapped windows floating (`floating = true`, matching `apply_box_to_window`)
		-- without moving windows at module load (before decorations.lua & dshell-overrides.lua run).
		strip_legacy_snap_tags(live_wins)
		for k, rec in pairs(snapped_slots) do
			local win = live_wins[k]
			if win and win.mapped and workspace_is_floating(win.workspace) and rec.slot
				and (not win.fullscreen or win.fullscreen == 0) then
				clear_manually_tiled(k)
				mark_auto_floated(k, true)
			end
		end
	end

	function M.reload_snap_settings()
		load_settings_from_disk()
	end

	function M._resync_snap_after_shell_restart()
		-- Clear any stale overlay/drag state left behind by a Quickshell crash
		overlay_visible = false
		last_ipc_sig = ""
		pending_reapply = nil
		suppress_ticks = 0
		lmb_down = false
		rmb_down = false
		seam_drag.active = false
		if drag.active then
			drag.active = false
			drag.win_key = nil
			drag.started_from_snapped = false
			drag.top_bar_open = false
			drag.candidate = nil
		end
		prev.key = nil
		load_settings_from_disk()
		-- Gently realign snapped/maximized windows ONLY if their geometry actually drifted (e.g. bar height changed)
		for k, rec in pairs(snapped_slots) do
			local win = get_window_by_key(k)
			if win and win.mapped and win.floating and (not win.fullscreen or win.fullscreen == 0)
				and workspace_is_floating(win.workspace) and rec.slot then
				local m = get_monitor_metrics(win.workspace and win.workspace.monitor)
				local target_box = slot_box(m.area, rec.slot[1], rec.slot[2], rec.slot[3], rec.slot[4], cfg.gap)
				local wb = get_win_box(win)
				if wb and not box_roughly_matches(wb, target_box, 6) and box_roughly_matches(wb, target_box, 72) then
					apply_box_to_window(win, target_box, false, false, rec.slot, false, true, { skip_save = true })
				else
					rec.box = target_box
				end
			end
		end
		for k, rec in pairs(maximized_windows) do
			local win = get_window_by_key(k)
			if win and win.mapped and win.floating and workspace_is_floating(win.workspace) then
				local m = get_monitor_metrics(win.workspace and win.workspace.monitor)
				local target_box = maximized_box(m.area)
				local wb = get_win_box(win)
				if wb and not box_roughly_matches(wb, target_box, 6) and box_roughly_matches(wb, target_box, 72) then
					apply_box_to_window(win, target_box, false, false, nil, true, true, { skip_save = true })
				else
					rec.box = target_box
				end
			end
		end
		M.sync_snap_watcher()
	end

	function M.cleanup_snap_window(key)
		if key then
			pre_snap_sizes[key] = nil
			snapped_slots[key] = nil
			maximized_windows[key] = nil
			pre_max_geom[key] = nil
			pre_fs_geom[key] = nil
			pre_fs_was_max[key] = nil
			last_float_geom[key] = nil
			internal_fs_guard[key] = nil
			settle_gen[key] = nil
			pending_drop_boxes[key] = nil
			seam_drag.active = false
			remove_key_from_ws_layouts(key)
			if drag.active and drag.win_key == key then
				finish_drag(false)
			end
		end
	end
end

return S
