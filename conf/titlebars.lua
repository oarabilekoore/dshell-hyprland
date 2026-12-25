local WORKSPACE_TAG = "omarchy-floating-workspace"
local HOME = os.getenv("HOME") or ""

local function find_plugin()
	local candidates = {
		HOME .. "/.local/lib/omarchy-hyprland-titlebars/titlebars.so",
		"/usr/lib/omarchy-hyprland-titlebars/titlebars.so",
	}
	for _, p in ipairs(candidates) do
		local f = io.open(p, "r")
		if f then
			f:close()
			return p
		end
	end
	return nil
end

local function parse_hex_rgb(raw, fb_r, fb_g, fb_b)
	local s = tostring(raw or "")
	local six = s:match("0x%x%x(%x%x%x%x%x%x)$") or s:match("#(%x%x%x%x%x%x)$") or s:match("(%x%x%x%x%x%x)$")
	if six then
		return tonumber(six:sub(1, 2), 16), tonumber(six:sub(3, 4), 16), tonumber(six:sub(5, 6), 16)
	end
	return fb_r, fb_g, fb_b
end

local function rgb_str(r, g, b)
	r = math.max(0, math.min(255, math.floor(r + 0.5)))
	g = math.max(0, math.min(255, math.floor(g + 0.5)))
	b = math.max(0, math.min(255, math.floor(b + 0.5)))
	return string.format("rgb(%02x%02x%02x)", r, g, b)
end

local function read_dshell_settings()
	local font = "JetBrainsMono Nerd Font"
	local scale = 0.85
	local enabled = true
	local f = io.open(HOME .. "/.config/quickshell/settings.json", "r")
	if not f then
		return font, scale, enabled
	end
	local raw = f:read("*a") or ""
	f:close()
	local ff = raw:match('"fontFamily"%s*:%s*"([^"]+)"')
	if ff and ff ~= "" then
		font = ff
	end
	local fs = tonumber(raw:match('"fontScale"%s*:%s*([%d%.]+)'))
	if fs and fs >= 0.5 and fs <= 2.0 then
		scale = fs
	end
	local ft = raw:match('"floatingTitlebars"%s*:%s*(true|false)')
	if ft == nil then
		if raw:match('"floatingTitlebars"%s*:%s*false') then
			enabled = false
		elseif raw:match('"floatingTitlebars"%s*:%s*true') then
			enabled = true
		end
	end
	return font, scale, enabled
end

local function load_theme()
	local ok, colors = pcall(require, "conf.colors")
	local c = (ok and type(colors) == "table") and colors or {}
	local bgr, bgg, bgb = parse_hex_rgb(c.background, 5, 5, 5)
	local srf_r, srf_g, srf_b = parse_hex_rgb(c.color0, bgr, bgg, bgb)
	local fgr, fgg, fgb = parse_hex_rgb(c.foreground, 237, 237, 237)
	return {
		bar_active = rgb_str(bgr, bgg, bgb),
		bar_inactive = rgb_str(srf_r, srf_g, srf_b),
		fg = rgb_str(fgr, fgg, fgb),
	}
end

local plugin_path = find_plugin()
if not plugin_path then
	return
end

hl.plugin.load(plugin_path)

if not hl.plugin.hyprbars then
	return
end

local theme = load_theme()
local font_family, font_scale, titlebars_enabled = read_dshell_settings()
local text_size = math.max(9, math.floor(11 * font_scale + 0.5))
local win_arg = [[window = "address:%WINDOW%"]]

hl.config({
	plugin = {
		hyprbars = {
			enabled = titlebars_enabled,
			workspace_tag = WORKSPACE_TAG,
			bar_height = 28,
			bar_color = theme.bar_active,
			bar_color_inactive = theme.bar_inactive,
			col = { text = theme.fg },
			inactive_button_color = "rgba(00000000)",
			bar_text_font = font_family,
			bar_text_size = text_size,
			bar_text_weight = "normal",
			bar_text_align = "left",
			bar_title_enabled = true,
			bar_app_icon = true,
			bar_buttons_alignment = "right",
			bar_part_of_window = true,
			bar_precedence_over_border = true,
			bar_padding = 10,
			bar_button_padding = 8,
			button_rounding = 0,
			icon_on_hover = false,
			on_double_click = [[hyprctl eval 'local w = hl.get_window("address:%WINDOW%"); if w and hypr_floating_layout and hypr_floating_layout.is_active_floating() and hypr_floating_layout.toggle_maximize then hypr_floating_layout.toggle_maximize(w) else hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle", ]] .. win_arg .. [[ })) end']],
		},
	},
})

hl.window_rule({
	name = "dshell-floating-titlebar-tag",
	match = { class = ".*" },
	tag = "+" .. WORKSPACE_TAG,
})

local CHROMIUM_BROWSERS = "^((google-)?[cC]hrom(e|ium)|[bB]rave-(browser|origin)|[mM]icrosoft-edge|Vivaldi-stable|[hH]elium(-browser)?)$"

hl.window_rule({
	name = "dshell-floating-titlebar-csd",
	match = { class = CHROMIUM_BROWSERS },
	["hyprbars:no_bar"] = "csd",
})

hl.window_rule({
	name = "dshell-floating-titlebar-nobar-fullscreen",
	match = { fullscreen = true },
	["hyprbars:no_bar"] = true,
})

hl.window_rule({
	name = "dshell-floating-titlebar-nobar-quickshell",
	match = { class = "^(org\\.quickshell)$" },
	["hyprbars:no_bar"] = true,
})

hl.window_rule({
	name = "dshell-floating-titlebar-nobar-pip",
	match = { title = "Picture-in-Picture" },
	["hyprbars:no_bar"] = true,
})

hl.window_rule({
	name = "dshell-floating-titlebar-nobar-portals",
	match = { class = "^(xdg-desktop-portal-gtk|Xdg-desktop-portal-gtk|xdg-desktop-portal-hyprland)$" },
	["hyprbars:no_bar"] = true,
})

for _, btn in ipairs({
	{
		icon = "×",
		shape = "close",
		action = [[hyprctl dispatch 'hl.dsp.window.close({ ]] .. win_arg .. [[ })']],
	},
	{
		icon = "□",
		shape = "maximize",
		action = [[hyprctl eval 'local w = hl.get_window("address:%WINDOW%"); if w and hypr_floating_layout and hypr_floating_layout.is_active_floating() and hypr_floating_layout.toggle_maximize then hypr_floating_layout.toggle_maximize(w) else hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle", ]] .. win_arg .. [[ })) end']],
	},
	{
		icon = "◫",
		shape = "tile",
		action = [[hyprctl dispatch 'hl.dsp.window.float({ action = "toggle", ]] .. win_arg .. [[ })']],
	},
	{
		icon = "−",
		shape = "minimize",
		action = [[hyprctl eval 'local w = hl.get_window("address:%WINDOW%"); if w and hypr_floating_layout and hypr_floating_layout.minimize_window then hypr_floating_layout.minimize_window(w) end']],
	},
}) do
	hl.plugin.hyprbars.add_button({
		bg_color = "rgba(00000000)",
		fg_color = theme.fg,
		size = 18,
		icon = btn.icon,
		shape = btn.shape,
		action = btn.action,
	})
end
