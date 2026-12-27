local mod = "SUPER"

local rep_lock = { repeating = true, locked = true }
local lock_only = { locked = true }
local lock_any_mod = { locked = true, ignore_mods = true }
local lock_watch = { release = true, non_consuming = true, locked = true, ignore_mods = true }
local lock_cmd =
	"sh -c 'timeout 3 quickshell ipc call lockscreen lock || [ \"$(timeout 1 quickshell ipc call lockscreen isLocked 2>/dev/null)\" = \"true\" ] || pidof hyprlock >/dev/null || exec hyprlock --immediate-render'"

-- Remember expanded scrolling columns per window, not globally.
-- This state lasts for the current Hyprland session.
local expanded_columns = {}

local function active_window_key()
	local win = hl.get_active_window()
	if not win then
		return nil
	end
	return win.address and tostring(win.address) or nil
end

local function active_layout()
	local ws = hl.get_active_workspace()
	return ws and ws.tiled_layout or nil
end

local function set_active_column_width(width)
	local key = active_window_key()
	if not key then
		return
	end
	expanded_columns[key] = (width == 1.0)
	pcall(hl.dispatch, hl.dsp.layout("colresize " .. tostring(width)))
end

local floating_layout = require("conf.floating_layout")

-- 1. Cycle the active workspace through Dwindle -> Master -> Scrolling -> Floating
--    with native Quickshell OSD feedback. Layouts persist in Hyprland's state file.
local function cycle_workspace_layout(step)
	local workspace = hl.get_active_workspace()
	if not workspace or not workspace.addressable_name then
		return
	end

	local next_layout = floating_layout.toggle_workspace_layout(workspace, step)
	if next_layout then
		hl.exec_cmd("quickshell ipc call osd layout " .. next_layout)
	end
end

-- ---------------------------------------------------------------------------
-- Editable Keybind Registry (backed by Quickshell Settings > Keyboard Shortcuts)
-- ---------------------------------------------------------------------------
local HOME = os.getenv("HOME") or ""
local OVERRIDES_PATH = HOME .. "/.config/hypr/conf/dshell-keybind-overrides.lua"
local STATE_DIR = HOME ~= "" and (HOME .. "/.local/state/quickshell") or (os.getenv("XDG_RUNTIME_DIR") or "/tmp")
local CATALOG_PATH = STATE_DIR .. "/hypr_keybinds_catalog.json"

local user_overrides = {}
do
	local loader = loadfile(OVERRIDES_PATH, "t", {})
	if loader then
		local ok, data = pcall(loader)
		if ok and type(data) == "table" then
			user_overrides = data
		end
	end
end

local catalog = {}

local function json_str(s)
	local escaped = tostring(s or ""):gsub('[%c"\\]', function(c)
		return string.format("\\u%04x", c:byte())
	end)
	return '"' .. escaped .. '"'
end

local function reg(spec)
	local ov = user_overrides[spec.id]
	local enabled = true
	if type(ov) == "table" and ov.enabled == false then
		enabled = false
	end

	local default_combo = tostring(spec.combo or "")
	local eff_combo = default_combo
	if type(ov) == "table" and type(ov.combo) == "string" and ov.combo ~= "" then
		eff_combo = ov.combo
	end

	local editable_cmd = (type(spec.cmd) == "string" and spec.cmd ~= "")
	local default_cmd = editable_cmd and spec.cmd or ""
	local eff_cmd = default_cmd
	if editable_cmd and type(ov) == "table" and type(ov.cmd) == "string" and ov.cmd ~= "" then
		eff_cmd = ov.cmd
	end

	local eff_opts = {}
	if type(spec.opts) == "table" then
		for k, v in pairs(spec.opts) do
			eff_opts[k] = v
		end
	end
	if not eff_opts.description or eff_opts.description == "" then
		eff_opts.description = spec.label
	end

	if enabled and eff_combo ~= "" then
		local handler = editable_cmd and hl.dsp.exec_cmd(eff_cmd) or spec.handler
		if handler then
			hl.bind(eff_combo, handler, eff_opts)
		end
	end

	catalog[#catalog + 1] = {
		id = spec.id,
		category = spec.category or "General",
		label = spec.label or spec.id,
		defaultCombo = default_combo,
		combo = eff_combo,
		enabled = enabled,
		editableCmd = editable_cmd,
		defaultCmd = default_cmd,
		cmd = eff_cmd,
	}
end

local function export_catalog()
	if HOME ~= "" then
		os.execute('mkdir -p "' .. STATE_DIR .. '" >/dev/null 2>&1')
	end
	local items = {}
	for i = 1, #catalog do
		local c = catalog[i]
		items[i] = '{"id":' .. json_str(c.id)
			.. ',"category":' .. json_str(c.category)
			.. ',"label":' .. json_str(c.label)
			.. ',"defaultCombo":' .. json_str(c.defaultCombo)
			.. ',"combo":' .. json_str(c.combo)
			.. ',"enabled":' .. (c.enabled and "true" or "false")
			.. ',"editableCmd":' .. (c.editableCmd and "true" or "false")
			.. ',"defaultCmd":' .. json_str(c.defaultCmd)
			.. ',"cmd":' .. json_str(c.cmd)
			.. "}"
	end
	local tmp = CATALOG_PATH .. ".tmp"
	local f = io.open(tmp, "w")
	if not f then
		return
	end
	f:write("[\n" .. table.concat(items, ",\n") .. "\n]\n")
	f:close()
	os.rename(tmp, CATALOG_PATH)
end

-- ===========================================================================
-- LAYOUT & SNAPPING
-- ===========================================================================
reg({
	id = "cycle_layout",
	category = "Layout & Snapping",
	label = "Cycle Workspace Layout",
	combo = mod .. " + comma",
	handler = function()
		cycle_workspace_layout(1)
	end,
	opts = { description = "Cycle Dwindle / Master / Scrolling / Floating layout" },
})

reg({
	id = "snap_left",
	category = "Layout & Snapping",
	label = "Smart Snap Window Left",
	combo = mod .. " + ALT + left",
	handler = function()
		if floating_layout.snap_active then
			floating_layout.snap_active("left")
		end
	end,
	opts = { description = "Smart snap window left" },
})

reg({
	id = "snap_right",
	category = "Layout & Snapping",
	label = "Smart Snap Window Right",
	combo = mod .. " + ALT + right",
	handler = function()
		if floating_layout.snap_active then
			floating_layout.snap_active("right")
		end
	end,
	opts = { description = "Smart snap window right" },
})

reg({
	id = "snap_up",
	category = "Layout & Snapping",
	label = "Smart Snap Window Up / Maximize",
	combo = mod .. " + ALT + up",
	handler = function()
		if floating_layout.snap_active then
			floating_layout.snap_active("up")
		end
	end,
	opts = { description = "Smart snap window up / corner / maximize" },
})

reg({
	id = "snap_down",
	category = "Layout & Snapping",
	label = "Smart Snap Window Down / Restore",
	combo = mod .. " + ALT + down",
	handler = function()
		if floating_layout.snap_active then
			floating_layout.snap_active("down")
		end
	end,
	opts = { description = "Smart snap window down / corner / restore" },
})

reg({
	id = "split_toggle",
	category = "Layout & Snapping",
	label = "Toggle Split Orientation",
	combo = mod .. " + J",
	handler = function()
		local layout = floating_layout.canonical(active_layout())
		if layout == floating_layout.LAYOUT_NAME then
			if floating_layout.toggle_split then
				floating_layout.toggle_split()
			end
		elseif layout == floating_layout.DWINDLE_LAYOUT then
			pcall(hl.dispatch, hl.dsp.layout("togglesplit"))
		end
	end,
	opts = { description = "Toggle split orientation" },
})

reg({
	id = "split_swap",
	category = "Layout & Snapping",
	label = "Swap Split Windows",
	combo = mod .. " + K",
	handler = function()
		local layout = floating_layout.canonical(active_layout())
		if layout == floating_layout.LAYOUT_NAME then
			if floating_layout.swap_split then
				floating_layout.swap_split()
			end
		elseif layout == floating_layout.DWINDLE_LAYOUT then
			pcall(hl.dispatch, hl.dsp.layout("swapsplit"))
		end
	end,
	opts = { description = "Swap split windows" },
})

reg({
	id = "resize_grow",
	category = "Layout & Snapping",
	label = "Grow Window / Split Pane",
	combo = mod .. " + equal",
	handler = function()
		if
			floating_layout.is_active_floating
			and floating_layout.is_active_floating()
			and floating_layout.resize_active_split
		then
			floating_layout.resize_active_split(0.04)
		else
			hl.dispatch(hl.dsp.window.resize({ x = 20, y = 0, relative = true }))
		end
	end,
	opts = { repeating = true, description = "Grow active window / split pane" },
})

reg({
	id = "resize_shrink",
	category = "Layout & Snapping",
	label = "Shrink Window / Split Pane",
	combo = mod .. " + minus",
	handler = function()
		if
			floating_layout.is_active_floating
			and floating_layout.is_active_floating()
			and floating_layout.resize_active_split
		then
			floating_layout.resize_active_split(-0.04)
		else
			hl.dispatch(hl.dsp.window.resize({ x = -20, y = 0, relative = true }))
		end
	end,
	opts = { repeating = true, description = "Shrink active window / split pane" },
})

-- ===========================================================================
-- WINDOW MANAGEMENT
-- ===========================================================================
reg({
	id = "window_close",
	category = "Window Management",
	label = "Close Active Window",
	combo = mod .. " + Q",
	handler = hl.dsp.window.close(),
	opts = { description = "Close active window" },
})

reg({
	id = "window_maximize_m",
	category = "Window Management",
	label = "Toggle Maximize Window",
	combo = mod .. " + SHIFT + M",
	handler = function()
		local act = hl.get_active_window()
		if not act or not act.mapped then
			if floating_layout.restore_minimized then
				floating_layout.restore_minimized()
			end
			return
		end
		if floating_layout.is_scrolling(active_layout()) then
			local key = active_window_key()
			if not key then
				return
			end
			local expanded = not expanded_columns[key]
			expanded_columns[key] = expanded
			pcall(hl.dispatch, hl.dsp.layout(expanded and "colresize 1.0" or "colresize 0.5"))
		elseif floating_layout.is_floating(active_layout()) and floating_layout.toggle_maximize then
			floating_layout.toggle_maximize(act)
		else
			hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }))
		end
	end,
	opts = { description = "Toggle maximize window" },
})

reg({
	id = "window_restore_min_m",
	category = "Window Management",
	label = "Restore Minimized Window (Alt)",
	combo = mod .. " + CTRL + M",
	handler = function()
		if floating_layout.restore_minimized then
			floating_layout.restore_minimized()
		end
	end,
	opts = { description = "Restore minimized window" },
})

reg({
	id = "window_maximize_f",
	category = "Window Management",
	label = "Toggle Maximize / Column Width",
	combo = mod .. " + F",
	handler = function()
		if floating_layout.is_scrolling(active_layout()) then
			local key = active_window_key()
			if not key then
				return
			end
			local expanded = not expanded_columns[key]
			expanded_columns[key] = expanded
			pcall(hl.dispatch, hl.dsp.layout(expanded and "colresize 1.0" or "colresize 0.5"))
		elseif floating_layout.is_floating(active_layout()) and floating_layout.toggle_maximize then
			floating_layout.toggle_maximize()
		else
			hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }))
		end
	end,
	opts = { description = "Toggle maximize / column width" },
})

reg({
	id = "window_fullscreen",
	category = "Window Management",
	label = "Toggle True Fullscreen",
	combo = mod .. " + SHIFT + F",
	handler = hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }),
	opts = { description = "Toggle true fullscreen" },
})

reg({
	id = "window_restore_f",
	category = "Window Management",
	label = "Restore Window / Half Column",
	combo = mod .. " + CTRL + F",
	handler = function()
		if floating_layout.is_scrolling(active_layout()) then
			set_active_column_width(0.5)
		elseif floating_layout.is_floating(active_layout()) and floating_layout.set_maximized then
			floating_layout.set_maximized(false)
		else
			hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "unset" }))
		end
	end,
	opts = { description = "Restore window / half column" },
})

reg({
	id = "window_float_center",
	category = "Window Management",
	label = "Unsnap & Center / Toggle Float",
	combo = mod .. " + V",
	handler = function()
		if
			floating_layout.is_active_floating
			and floating_layout.is_active_floating()
			and floating_layout.unsnap_or_center
		then
			floating_layout.unsnap_or_center()
		else
			hl.dispatch(hl.dsp.window.float({ active = true }))
			hl.dispatch(hl.dsp.window.resize({ x = 900, y = 620, relative = false }))
			hl.dispatch(hl.dsp.window.center({ active = true }))
		end
	end,
	opts = { description = "Unsnap & center / toggle float" },
})

reg({
	id = "window_minimize",
	category = "Window Management",
	label = "Minimize Active Window",
	combo = mod .. " + M",
	handler = function()
		if floating_layout.minimize_window then
			floating_layout.minimize_window()
		end
	end,
	opts = { description = "Minimize active window" },
})

reg({
	id = "window_restore_min",
	category = "Window Management",
	label = "Restore Minimized Window",
	combo = mod .. " + SHIFT + H",
	handler = function()
		if floating_layout.restore_minimized then
			floating_layout.restore_minimized()
		end
	end,
	opts = { description = "Restore minimized window" },
})

reg({
	id = "cycle_same_app",
	category = "Window Management",
	label = "Cycle Windows of Current App",
	combo = mod .. " + grave",
	handler = function()
		local cur = hl.get_active_window()
		if not cur or not cur.class then
			return
		end
		local cls = tostring(cur.class):lower()
		local wins = hl.get_windows() or {}
		local same = {}
		for _, w in ipairs(wins) do
			if w and w.mapped and not w.hidden and tostring(w.class or ""):lower() == cls then
				same[#same + 1] = w
			end
		end
		if #same < 2 then
			return
		end
		for i, w in ipairs(same) do
			if w.address == cur.address then
				local nxt = same[(i % #same) + 1]
				hl.dispatch(hl.dsp.focus({ window = nxt }))
				return
			end
		end
	end,
	opts = { description = "Cycle windows of current app" },
})

reg({
	id = "switcher_next",
	category = "Window Management",
	label = "Window Switcher (Next)",
	combo = mod .. " + Tab",
	cmd = "quickshell ipc call switcher next",
})

reg({
	id = "switcher_prev",
	category = "Window Management",
	label = "Window Switcher (Previous)",
	combo = mod .. " + SHIFT + Tab",
	cmd = "quickshell ipc call switcher prev",
})

local function register_dir_focus(key, dir, label)
	reg({
		id = "focus_" .. key,
		category = "Window Management",
		label = label,
		combo = mod .. " + " .. key,
		handler = function()
			if
				floating_layout.is_active_floating
				and floating_layout.is_active_floating()
				and floating_layout.focus_in_direction
			then
				floating_layout.focus_in_direction(dir)
			else
				hl.dispatch(hl.dsp.focus({ direction = dir }))
			end
		end,
		opts = { description = "Focus window " .. key },
	})
end

local function register_dir_move(key, dir, label)
	local dx = (dir == "l" and -48) or (dir == "r" and 48) or 0
	local dy = (dir == "u" and -48) or (dir == "d" and 48) or 0
	reg({
		id = "move_" .. key,
		category = "Window Management",
		label = label,
		combo = mod .. " + SHIFT + " .. key,
		handler = function()
			if floating_layout.is_active_floating and floating_layout.is_active_floating() then
				local act = hl.get_active_window()
				local act_key = act and act.address and tostring(act.address) or nil
				local is_snapped = act_key and floating_layout.is_window_snapped and floating_layout.is_window_snapped(act_key)
				if is_snapped and floating_layout.move_in_direction then
					floating_layout.move_in_direction(dir)
				elseif act and act.floating then
					hl.dispatch(hl.dsp.window.move({ x = dx, y = dy, relative = true, window = act }))
				end
			else
				hl.dispatch(hl.dsp.window.swap({ direction = dir }))
			end
		end,
		opts = { description = "Move / swap window " .. key },
	})
end

register_dir_focus("left", "l", "Focus Window Left")
register_dir_focus("right", "r", "Focus Window Right")
register_dir_focus("up", "u", "Focus Window Up")
register_dir_focus("down", "d", "Focus Window Down")

register_dir_move("left", "l", "Move / Swap Window Left")
register_dir_move("right", "r", "Move / Swap Window Right")
register_dir_move("up", "u", "Move / Swap Window Up")
register_dir_move("down", "d", "Move / Swap Window Down")

reg({
	id = "focus_mon_left",
	category = "Window Management",
	label = "Focus Left Monitor",
	combo = mod .. " + CTRL + left",
	handler = hl.dsp.focus({ monitor = "l" }),
	opts = { description = "Focus left monitor" },
})

reg({
	id = "focus_mon_right",
	category = "Window Management",
	label = "Focus Right Monitor",
	combo = mod .. " + CTRL + right",
	handler = hl.dsp.focus({ monitor = "r" }),
	opts = { description = "Focus right monitor" },
})

reg({
	id = "move_mon_left",
	category = "Window Management",
	label = "Move Window to Left Monitor",
	combo = mod .. " + CTRL + SHIFT + left",
	handler = hl.dsp.window.move({ monitor = "l" }),
	opts = { description = "Move window to left monitor" },
})

reg({
	id = "move_mon_right",
	category = "Window Management",
	label = "Move Window to Right Monitor",
	combo = mod .. " + CTRL + SHIFT + right",
	handler = hl.dsp.window.move({ monitor = "r" }),
	opts = { description = "Move window to right monitor" },
})

-- ===========================================================================
-- APPLICATIONS & UTILITIES
-- ===========================================================================
reg({ id = "app_terminal", category = "Applications", label = "Terminal", combo = mod .. " + RETURN", cmd = "ghostty" })
reg({ id = "app_terminal_alt", category = "Applications", label = "Terminal (Alt)", combo = mod .. " + X", cmd = "ghostty" })
reg({ id = "app_files", category = "Applications", label = "File Manager", combo = mod .. " + E", cmd = "nautilus" })
reg({ id = "app_browser", category = "Applications", label = "Web Browser", combo = mod .. " + A", cmd = "helium-browser" })
reg({ id = "app_music", category = "Applications", label = "Music Player", combo = mod .. " + ALT + S", cmd = "spotifast" })
reg({ id = "app_reader", category = "Applications", label = "E-Book Reader", combo = mod .. " + R", cmd = "foliate" })
reg({ id = "app_whatsapp", category = "Applications", label = "Messaging (Zapfast)", combo = mod .. " + Z", cmd = "zapfast" })
reg({ id = "app_localsend", category = "Applications", label = "LocalSend", combo = mod .. " + period", cmd = "localsend" })

-- ===========================================================================
-- SHELL & OVERLAYS
-- ===========================================================================
reg({ id = "shell_overview", category = "Shell & Overlays", label = "Mission Control Overview", combo = mod .. " + O", cmd = "quickshell ipc call overview toggle" })
reg({ id = "shell_launcher", category = "Shell & Overlays", label = "App Launcher", combo = mod .. " + D", cmd = "quickshell ipc call launcher toggle all" })
reg({ id = "shell_clipboard", category = "Shell & Overlays", label = "Clipboard History", combo = mod .. " + semicolon", cmd = "quickshell ipc call launcher toggle clipboard" })
reg({ id = "shell_emoji", category = "Shell & Overlays", label = "Emoji Picker", combo = mod .. " + apostrophe", cmd = "quickshell ipc call launcher toggle emoji" })
reg({ id = "shell_file_search", category = "Shell & Overlays", label = "File Search", combo = mod .. " + slash", cmd = "quickshell ipc call launcher toggle files" })
reg({ id = "shell_wallpapers", category = "Shell & Overlays", label = "Wallpaper Picker", combo = mod .. " + W", cmd = "quickshell ipc call wallpaper toggle" })
reg({ id = "shell_widgets", category = "Shell & Overlays", label = "Desktop Widgets Picker", combo = mod .. " + ALT + W", cmd = "quickshell ipc call widgets picker" })
reg({ id = "shell_theme", category = "Shell & Overlays", label = "Toggle Light / Dark Theme", combo = mod .. " + T", cmd = "quickshell ipc call theme toggle" })
reg({ id = "shell_settings", category = "Shell & Overlays", label = "Control Center / Quick Settings", combo = mod .. " + S", cmd = "quickshell ipc call popup toggle settings" })
reg({ id = "shell_bar", category = "Shell & Overlays", label = "Toggle Top Bar", combo = mod .. " + B", cmd = "quickshell ipc call bar toggle" })
reg({ id = "shell_bar_autohide", category = "Shell & Overlays", label = "Toggle Bar Auto-Hide", combo = mod .. " + ALT + B", cmd = "quickshell ipc call bar toggleAutoHide" })
reg({ id = "shell_dock_peek", category = "Shell & Overlays", label = "Peek Dock Temporarily", combo = mod .. " + space", cmd = "quickshell ipc call dock peek" })
reg({ id = "shell_bluetooth", category = "Shell & Overlays", label = "Bluetooth Popup", combo = mod .. " + SHIFT + B", cmd = "quickshell ipc call popup toggle bluetooth" })
reg({ id = "shell_wifi", category = "Shell & Overlays", label = "Wi-Fi Popup", combo = mod .. " + SHIFT + W", cmd = "quickshell ipc call popup toggle wifi" })
reg({ id = "shell_notifications", category = "Shell & Overlays", label = "Notification Center", combo = mod .. " + N", cmd = "quickshell ipc call notifications toggleCenter" })
reg({ id = "shell_keybinds_cheat", category = "Shell & Overlays", label = "Keybinds Cheatsheet", combo = mod .. " + SHIFT + slash", cmd = "quickshell ipc call keybinds toggle" })
reg({ id = "shell_powermenu", category = "Shell & Overlays", label = "Power Menu", combo = mod .. " + Escape", cmd = "quickshell ipc call powermenu toggle" })
reg({ id = "shell_caffeine", category = "Shell & Overlays", label = "Toggle Caffeine", combo = mod .. " + C", cmd = "~/.config/hypr/scripts/caffeine.sh toggle" })
reg({ id = "shell_colorpicker", category = "Shell & Overlays", label = "Color Picker", combo = mod .. " + SHIFT + C", cmd = "quickshell ipc call capture colorpicker" })
reg({ id = "shell_phone_connect", category = "Shell & Overlays", label = "Phone Connect", combo = mod .. " + backslash", cmd = "~/.config/hypr/scripts/phone_connect.sh" })
reg({ id = "shell_lock", category = "Shell & Overlays", label = "Lock Screen", combo = mod .. " + L", cmd = lock_cmd })
reg({ id = "shell_screenshot", category = "Shell & Overlays", label = "Smart Screenshot", combo = "Print", cmd = "quickshell ipc call capture toggle smart" })
reg({ id = "shell_dictation_toggle", category = "Shell & Overlays", label = "Voice Dictation (Toggle)", combo = mod .. " + SHIFT + V", cmd = "quickshell ipc call dictation toggle" })
reg({ id = "shell_dictation_hold", category = "Shell & Overlays", label = "Voice Dictation (Hold to Talk)", combo = mod .. " + ALT + V", cmd = "quickshell ipc call dictation holdStart" })
hl.bind(mod .. " + ALT + V", hl.dsp.exec_cmd("quickshell ipc call dictation holdStop"), { release = true, description = "Release push-to-talk voice dictation" })
reg({
	id = "shell_restart",
	category = "Shell & Overlays",
	label = "Restart Quickshell Service",
	combo = mod .. " + SHIFT + F5",
	cmd = "systemctl --user reset-failed quickshell.service; systemctl --user restart quickshell.service",
	opts = { locked = true, description = "Restart Quickshell service" },
})

-- Zero-polling Caps Lock / Num Lock native OSD & LockScreen state sync
reg({ id = "osd_caps_lock", category = "Media & Hardware", label = "Caps Lock OSD Watcher", combo = "Caps_Lock", cmd = "quickshell ipc call osd checkCaps", opts = lock_watch })
reg({ id = "osd_num_lock", category = "Media & Hardware", label = "Num Lock OSD Watcher", combo = "Num_Lock", cmd = "quickshell ipc call osd checkNum", opts = lock_watch })

-- ===========================================================================
-- MEDIA & HARDWARE (laptop direct keys)
-- ===========================================================================
reg({ id = "hw_vol_mute", category = "Media & Hardware", label = "Audio Mute", combo = "XF86AudioMute", cmd = "timeout 2 quickshell ipc call osd volumeToggle || wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle", opts = lock_only })
reg({ id = "hw_vol_down", category = "Media & Hardware", label = "Volume Down", combo = "XF86AudioLowerVolume", cmd = "timeout 2 quickshell ipc call osd volumeDown || wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-", opts = rep_lock })
reg({ id = "hw_vol_up", category = "Media & Hardware", label = "Volume Up", combo = "XF86AudioRaiseVolume", cmd = "timeout 2 quickshell ipc call osd volumeUp || wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+", opts = rep_lock })
reg({ id = "hw_mic_mute", category = "Media & Hardware", label = "Microphone Mute", combo = "XF86AudioMicMute", cmd = "timeout 2 quickshell ipc call osd micToggle || wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle", opts = lock_any_mod })
reg({ id = "hw_mic_mute_f20", category = "Media & Hardware", label = "Microphone Mute (F20)", combo = "F20", cmd = "timeout 2 quickshell ipc call osd micToggle || wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle", opts = lock_any_mod })
reg({ id = "hw_bright_down", category = "Media & Hardware", label = "Brightness Down", combo = "XF86MonBrightnessDown", cmd = "timeout 2 quickshell ipc call osd brightnessDown || brightnessctl -c backlight set 5%-", opts = rep_lock })
reg({ id = "hw_bright_up", category = "Media & Hardware", label = "Brightness Up", combo = "XF86MonBrightnessUp", cmd = "timeout 2 quickshell ipc call osd brightnessUp || brightnessctl -c backlight set 5%+", opts = rep_lock })
reg({ id = "hw_display", category = "Media & Hardware", label = "Display / Projection Toggle", combo = "XF86Display", cmd = '~/.config/hypr/scripts/sysnotifier.sh "display-toggle"' })
reg({ id = "hw_lock", category = "Media & Hardware", label = "Lock Screen (Hardware Key)", combo = "XF86ScreenSaver", cmd = lock_cmd, opts = lock_only })
reg({ id = "hw_airplane", category = "Media & Hardware", label = "Airplane Mode Toggle", combo = "XF86RFKill", cmd = '~/.config/hypr/scripts/sysnotifier.sh "airplane-toggle"', opts = lock_only })
reg({ id = "hw_touchpad_toggle", category = "Media & Hardware", label = "Touchpad Toggle", combo = "XF86TouchpadToggle", cmd = '~/.config/hypr/scripts/sysnotifier.sh "touchpad-toggle"', opts = lock_any_mod })
reg({ id = "hw_touchpad_on", category = "Media & Hardware", label = "Touchpad On", combo = "XF86TouchpadOn", cmd = '~/.config/hypr/scripts/sysnotifier.sh "touchpad-on"', opts = lock_any_mod })
reg({ id = "hw_touchpad_off", category = "Media & Hardware", label = "Touchpad Off", combo = "XF86TouchpadOff", cmd = '~/.config/hypr/scripts/sysnotifier.sh "touchpad-off"', opts = lock_any_mod })
reg({ id = "hw_touchpad_f24", category = "Media & Hardware", label = "Touchpad Toggle (F24)", combo = "CTRL + SUPER + F24", cmd = '~/.config/hypr/scripts/sysnotifier.sh "touchpad-toggle"', opts = lock_only })
reg({ id = "hw_media_next", category = "Media & Hardware", label = "Media Next Track", combo = "XF86AudioNext", cmd = "playerctl next", opts = lock_only })
reg({ id = "hw_media_pause", category = "Media & Hardware", label = "Media Pause", combo = "XF86AudioPause", cmd = "playerctl play-pause", opts = lock_only })
reg({ id = "hw_media_play", category = "Media & Hardware", label = "Media Play / Pause", combo = "XF86AudioPlay", cmd = "playerctl play-pause", opts = lock_only })
reg({ id = "hw_media_prev", category = "Media & Hardware", label = "Media Previous Track", combo = "XF86AudioPrev", cmd = "playerctl previous", opts = lock_only })

-- ===========================================================================
-- EXTERNAL KEYBOARD F-KEYS (SUPER + F1..F12)
-- ===========================================================================
reg({ id = "ext_f1_mute", category = "External F-Keys", label = "Audio Mute (Ext)", combo = mod .. " + F1", cmd = "timeout 2 quickshell ipc call osd volumeToggle || wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle", opts = lock_only })
reg({ id = "ext_f2_voldown", category = "External F-Keys", label = "Volume Down (Ext)", combo = mod .. " + F2", cmd = "timeout 2 quickshell ipc call osd volumeDown || wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-", opts = rep_lock })
reg({ id = "ext_f3_volup", category = "External F-Keys", label = "Volume Up (Ext)", combo = mod .. " + F3", cmd = "timeout 2 quickshell ipc call osd volumeUp || wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+", opts = rep_lock })
reg({ id = "ext_f4_mic", category = "External F-Keys", label = "Microphone Mute (Ext)", combo = mod .. " + F4", cmd = "timeout 2 quickshell ipc call osd micToggle || wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle", opts = lock_only })
reg({ id = "ext_f5_reload", category = "External F-Keys", label = "Reload Hyprland (Ext)", combo = mod .. " + F5", cmd = '~/.config/hypr/scripts/sysnotifier.sh "reload"' })
reg({ id = "ext_f6_touchpad", category = "External F-Keys", label = "Touchpad Toggle (Ext)", combo = mod .. " + F6", cmd = '~/.config/hypr/scripts/sysnotifier.sh "touchpad-toggle"' })
reg({ id = "ext_f7_airplane", category = "External F-Keys", label = "Airplane Mode (Ext)", combo = mod .. " + F7", cmd = '~/.config/hypr/scripts/sysnotifier.sh "airplane-toggle"', opts = lock_only })
reg({ id = "ext_f9_lock", category = "External F-Keys", label = "Lock Screen (Ext)", combo = mod .. " + F9", cmd = lock_cmd, opts = lock_only })
reg({ id = "ext_f10_display", category = "External F-Keys", label = "Display Toggle (Ext)", combo = mod .. " + F10", cmd = '~/.config/hypr/scripts/sysnotifier.sh "display-toggle"' })
reg({ id = "ext_f11_brightdown", category = "External F-Keys", label = "Brightness Down (Ext)", combo = mod .. " + F11", cmd = "timeout 2 quickshell ipc call osd brightnessDown || brightnessctl -c backlight set 5%-", opts = rep_lock })
reg({ id = "ext_f12_brightup", category = "External F-Keys", label = "Brightness Up (Ext)", combo = mod .. " + F12", cmd = "timeout 2 quickshell ipc call osd brightnessUp || brightnessctl -c backlight set 5%+", opts = rep_lock })

-- ===========================================================================
-- WORKSPACES
-- ===========================================================================
for i = 1, 10 do
	local key = i % 10
	reg({
		id = "ws_focus_" .. i,
		category = "Workspaces",
		label = "Switch to Workspace " .. i,
		combo = mod .. " + " .. key,
		handler = hl.dsp.focus({ workspace = i }),
	})
	reg({
		id = "ws_move_" .. i,
		category = "Workspaces",
		label = "Move Window to Workspace " .. i,
		combo = mod .. " + SHIFT + " .. key,
		handler = hl.dsp.window.move({ workspace = i }),
	})
end

-- ===========================================================================
-- MOUSE BINDINGS
-- ===========================================================================
reg({
	id = "mouse_drag",
	category = "Mouse",
	label = "Drag Window",
	combo = mod .. " + mouse:272",
	handler = hl.dsp.window.drag(),
	opts = { mouse = true, description = "Drag window" },
})

reg({
	id = "mouse_resize",
	category = "Mouse",
	label = "Resize Window",
	combo = mod .. " + mouse:273",
	handler = hl.dsp.window.resize(),
	opts = { mouse = true, description = "Resize window" },
})

reg({
	id = "mouse_scroll_prev",
	category = "Mouse",
	label = "Previous Column / Workspace",
	combo = mod .. " + mouse_up",
	handler = function()
		if floating_layout.is_scrolling(active_layout()) then
			if not pcall(hl.dispatch, hl.dsp.layout("move -col")) then
				pcall(hl.dispatch, hl.dsp.focus({ direction = "l" }))
			end
		else
			hl.dispatch(hl.dsp.focus({ workspace = "e-1" }))
		end
	end,
	opts = { description = "Previous column / workspace" },
})

reg({
	id = "mouse_scroll_next",
	category = "Mouse",
	label = "Next Column / Workspace",
	combo = mod .. " + mouse_down",
	handler = function()
		if floating_layout.is_scrolling(active_layout()) then
			if not pcall(hl.dispatch, hl.dsp.layout("move +col")) then
				pcall(hl.dispatch, hl.dsp.focus({ direction = "r" }))
			end
		else
			hl.dispatch(hl.dsp.focus({ workspace = "e+1" }))
		end
	end,
	opts = { description = "Next column / workspace" },
})

hl.define_submap("dshell_key_capture", function()
	hl.bind("CTRL + ALT + Escape", hl.dsp.submap("reset"))
end)

pcall(export_catalog)
