-- Managed by Quickshell Settings -> Gesture Editor.
-- Safe to edit via Settings; overwritten automatically when gestures change.
-- Workspace swipe gesture is disabled unless explicitly added.

local G = _G.dshell_gestures or {}
_G.dshell_gestures = G

G.recording = false
G._started_while_recording = false
G._rec_guard_until = 0
G._last_ipc_t = 0
G._progress = 0

-- Active gesture bindings keyed by "<fingers>:<direction>"
G.bindings = {
	["3:up"] = { action = "overview", enabled = true, customCmd = "" },
	["4:right"] = { action = "move_ws_next", enabled = true, customCmd = "" },
	["4:left"] = { action = "move_ws_prev", enabled = true, customCmd = "" },
	["3:down"] = { action = "maximize", enabled = true, customCmd = "" },
}

local function emit_live(fingers, dir, phase, progress)
	local pct = math.max(0, math.min(100, math.floor((tonumber(progress) or 0) * 100 + 0.5)))
	pcall(hl.exec_cmd, string.format("quickshell ipc call gestures live %d %s %s %d", fingers, dir, phase, pct))
end

function G.run_action(action, custom_cmd)
	if not action or action == "" or action == "none" then
		return
	elseif action == "overview" then
		hl.exec_cmd("quickshell ipc call overview toggle")
	elseif action == "launcher" then
		hl.exec_cmd("quickshell ipc call launcher toggle all")
	elseif action == "switcher" then
		hl.exec_cmd("quickshell ipc call switcher next")
	elseif action == "ws_next" then
		hl.dispatch(hl.dsp.focus({ workspace = "r+1" }))
	elseif action == "ws_prev" then
		hl.dispatch(hl.dsp.focus({ workspace = "r-1" }))
	elseif action == "move_ws_next" then
		hl.dispatch(hl.dsp.window.move({ workspace = "r+1" }))
	elseif action == "move_ws_prev" then
		hl.dispatch(hl.dsp.window.move({ workspace = "r-1" }))
	elseif action == "close_window" then
		hl.dispatch(hl.dsp.window.close())
	elseif action == "fullscreen" then
		hl.dispatch(hl.dsp.window.fullscreen({ mode = 0 }))
	elseif action == "maximize" then
		hl.dispatch(hl.dsp.window.fullscreen({ mode = 1 }))
	elseif action == "toggle_float" then
		hl.dispatch(hl.dsp.window.toggle_floating())
	elseif action == "vol_up" then
		hl.exec_cmd("wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+")
	elseif action == "vol_down" then
		hl.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-")
	elseif action == "vol_mute" then
		hl.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle")
	elseif action == "bright_up" then
		hl.exec_cmd("brightnessctl set 5%+")
	elseif action == "bright_down" then
		hl.exec_cmd("brightnessctl set 5%-")
	elseif action == "media_toggle" then
		hl.exec_cmd("playerctl play-pause")
	elseif action == "media_next" then
		hl.exec_cmd("playerctl next")
	elseif action == "media_prev" then
		hl.exec_cmd("playerctl previous")
	elseif action == "lock" then
		hl.exec_cmd("pidof hyprlock || hyprlock --immediate-render")
	elseif action == "screenshot" then
		hl.exec_cmd("quickshell ipc call capture toggle smart")
	elseif action == "notifications" then
		hl.exec_cmd("quickshell ipc call notifications toggleCenter")
	elseif action == "dock" then
		hl.exec_cmd("quickshell ipc call dock peek")
	elseif action == "custom" and type(custom_cmd) == "string" and #custom_cmd > 0 then
		hl.exec_cmd(custom_cmd)
	end
end

local function register_active(fingers, dir, key)
	pcall(hl.gesture, {
		fingers = fingers,
		direction = dir,
		action = function()
			if G.recording or (os.clock() < G._rec_guard_until) then
				if G.recording then emit_live(fingers, dir, "finish", 1.0) end
				return
			end
			local b = G.bindings[key]
			if b and b.enabled ~= false and b.action and b.action ~= "none" then
				G.run_action(b.action, b.customCmd)
			end
		end,
	})
end

function G.set_recording(on)
	if on == true then
		G.recording = true
		G._started_while_recording = false
		G._rec_guard_until = 0
		local DIRS = { "left", "right", "up", "down", "pinchin", "pinchout" }
		for _, fingers in ipairs({ 3, 4 }) do
			for _, dir in ipairs(DIRS) do
				local k = tostring(fingers) .. ":" .. dir
				if not (G.bindings[k] and G.bindings[k].enabled ~= false and G.bindings[k].action ~= "none") then
					pcall(hl.gesture, {
						fingers = fingers,
						direction = dir,
						action = function()
							if G.recording then emit_live(fingers, dir, "finish", 1.0) end
						end,
					})
				end
			end
		end
	else
		G.recording = false
		G._rec_guard_until = os.clock() + 0.40
		pcall(hl.exec_cmd, "hyprctl reload")
	end
end

for key, b in pairs(G.bindings) do
	if b and b.enabled ~= false and b.action and b.action ~= "none" then
		local f, d = key:match("^(%d+):(.+)$")
		if f and d then register_active(tonumber(f), d, key) end
	end
end
