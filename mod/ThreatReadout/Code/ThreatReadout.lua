-- Threat Readout: the game's own wave strength on the HUD, with a breakdown tooltip.
--
-- Display only: it reads values the game already keeps and changes nothing.
--   Lua/Moon.lua             EventProgress* globals, recalculated every game hour
--   Data/StoryBitCategory.lua  "Attacks": tried hourly at 10% once the Attack and
--                            MinTimeBetweenAttacks cooldowns have run out
-- See NOTES.md for how these work.
--
-- The readout is the last item of the season strip's inner row
-- (Lua/XTemplates/HUDTimeControls.lua). The strip is sized by its contents and its
-- background stretches, so it grows to fit.
--
-- The mod sandbox has no math library and errors on undefined globals, so engine
-- globals are read with rawget, and arithmetic avoids "/" (MulDivRound).

local TR = rawget(_G, "ThreatReadout")
if not TR then TR = {}; rawset(_G, "ThreatReadout", TR) end

TR.Version = "0.1.0"

TR.Config = TR.Config or {
	icon = "UI/Hud/st_combat",
	icon_size = 24,
	number_width = 42,      -- fits 4 digits, so the strip doesn't resize
	end_margin = 20,        -- clears the strip's angled right end
	gap = 8,                -- between the Indoors/Outdoors label and the readout
	tooltip_cache_ms = 500, -- the engine asks for tooltip text many times a second
}

local function global(name)
	local ok, v = pcall(rawget, _G, name)
	if ok then return v end
end

local function num(v)
	return type(v) == "number" and v or 0
end

local function progress(name)
	return num(global("EventProgress" .. name))
end

---------------------------------------------------------------- the numbers

-- True when the regular attack waves can happen in this game.
function TR.active()
	if not global("MoonInstance") or not global("Game") then return false end
	local state = global("GameState")
	if state and state.Tutorial then return false end
	local rule = global("IsGameRuleActive")
	return not (rule and rule("PeacefulMode"))
end

-- min, max variation in percent (Jason: 150, 150; Chaos: 50, 150; others 100, 100)
local function variation()
	local moon = global("MoonInstance")
	return num(moon.ProgressVariationMin), num(moon.ProgressVariationMax)
end

-- The number on the HUD. On a moon that rerolls hourly (Chaos) this is the steady
-- value before the reroll.
function TR.total()
	local min, max = variation()
	return min == max and progress("") or progress("NoVar")
end

-- Points from the "progress" surcharge on defenses and special items
-- (GetProgressBuildings in Lua/Moon.lua).
local function surcharge_points()
	local sum, is_virtual = 0, global("IsVirtual")
	for _, player in ipairs(global("Players") or {}) do
		for _, label in ipairs(const.Gameplay.BuildingEventProgressLabels or {}) do
			for _, bld in ipairs(player.labels and player.labels[label] or {}) do
				if not (is_virtual and is_virtual(bld)) then sum = sum + num(bld.progress) end
			end
		end
	end
	return MulDivRound(sum, num(MoonInstance.ProgressBuildingsFactor), 100000)
end

-- Points from what survivors wear and carry (GetProgressResources in Lua/Moon.lua).
local function equipment_points()
	local sum, resources = 0, global("Resources") or {}
	for _, player in ipairs(global("Players") or {}) do
		for _, survivor in ipairs(player.labels and player.labels.Survivors or {}) do
			if not survivor:IsDead() then
				for _, slot in ipairs(global("EquipSlots") or {}) do
					local item = survivor:GetEquipment(slot)
					if type(item) == "string" then item = resources[item] end
					sum = sum + num(item and item.progress)
				end
			end
		end
	end
	local scaled = MulDivRound(sum, num(const.ResourceScale), 10000)
	return MulDivRound(scaled, num(MoonInstance.ProgressResourcesFactor), 100000)
end

-- Splits an hourly total into a live part and the rest, so the details always add
-- up to the header.
local function split(total, part)
	part = Min(Max(part, 0), total)
	return part, total - part
end

-- "x1.25" from 125
local function times(pct)
	local frac = pct % 100
	local s = "x" .. MulDivRound(pct - frac, 1, 100)
	if frac == 0 then return s end
	if frac % 10 == 0 then return s .. "." .. MulDivRound(frac, 1, 10) end
	return s .. "." .. (frac < 10 and "0" or "") .. frac
end
TR.times = times

local function name_of(preset, fallback)
	local translate = global("_InternalTranslate")
	local name = preset and preset.display_name
	if name and translate then
		local ok, s = pcall(translate, name)
		if ok and type(s) == "string" and s ~= "" then return s end
	end
	return tostring(fallback or "")
end

-- A moon setting before difficulty, as the game really uses it. A setting the
-- difficulty modifies starts from the class default, not the moon's own value
-- (Modifiable's base_<prop>, CommonLua/Classes/Modifiers.lua), so e.g. Concordia's
-- resources x0.4 only applies on a difficulty that leaves that setting alone.
local function moon_base(prop)
	local moon = MoonInstance
	if moon.modifications and moon.modifications[prop] then return num(moon["base_" .. prop]) end
	return num(moon[prop])
end

-- Difficulty multipliers per source, in percent.
local function difficulty_multipliers(def)
	local mul = {}
	for _, group in ipairs(def and def.effects or {}) do
		for _, effect in ipairs(group.Effects or {}) do
			if effect.prop and effect.obj_class == "MoonProps" and effect.mul then
				mul[effect.prop] = MulDivRound(effect.mul, 1, 10)
			end
		end
	end
	return mul
end

local function difficulty_section()
	local id = Game.game_difficulty
	local def = (global("GameDifficulties") or {})[id]
	local mul = difficulty_multipliers(def)
	local sources = {
		{ "Survivors", mul.ProgressSurvivor or 100 },
		{ "Buildings", mul.ProgressBuildingsFactor or 100 },
		{ "Resources", mul.ProgressResourcesFactor or 100 },
	}
	if moon_base("ProgressYear") > 0 then
		table.insert(sources, 1, { "Time", mul.ProgressYear or 100 })
	end
	local same = true
	for _, s in ipairs(sources) do same = same and s[2] == sources[1][2] end
	local details = {}
	if same then
		if sources[1][2] ~= 100 then details[1] = { "All sources", times(sources[1][2]) } end
	else
		for _, s in ipairs(sources) do
			if s[2] ~= 100 then details[#details + 1] = { s[1], times(s[2]) } end
		end
	end
	return { "Difficulty", name_of(def, id), details }
end

local function moon_section()
	local def = (global("Moons") or {})[Game.moon]
	local details = {}
	local buildings, resources = moon_base("ProgressBuildingsFactor"), moon_base("ProgressResourcesFactor")
	if buildings ~= 100 then details[#details + 1] = { "Buildings", times(buildings) } end
	if resources ~= 100 then details[#details + 1] = { "Resources", times(resources) } end
	local min, max = variation()
	if min ~= max then
		details[#details + 1] = { "Total, changes hourly", times(min) .. " to " .. times(max) }
	elseif min ~= 100 then
		details[#details + 1] = { "Total", times(min) }
	end
	return { "Moon", name_of(def, Game.moon), details }
end

-- { { header, amount, { { detail, amount }, ... } }, ... } from the least to the most
-- volatile. Sources at 0 are left out.
function TR.sections()
	local moon = MoonInstance
	local list = { difficulty_section(), moon_section() }
	local function add(name, amount, details)
		if amount > 0 then list[#list + 1] = { name, amount, details or {} } end
	end

	add("Hope's sentience", progress("Bonus"))

	local time = progress("Time")
	add("Time", time, { { num(moon.ProgressYear) .. " per year", time } })

	local survivors, each = progress("Survivors"), num(moon.ProgressSurvivor)
	local count = each > 0 and MulDivRound(survivors, 1, each) or 0
	add("Survivors", survivors,
		{ { count .. (count == 1 and " survivor x " or " survivors x ") .. each, survivors } })

	local buildings = progress("Buildings")
	if buildings > 0 then
		local special, materials = split(buildings, surcharge_points())
		add("Buildings", buildings,
			{ { "Construction materials", materials }, { "Defenses and special items", special } })
	end

	local resources = progress("Resources")
	if resources > 0 then
		local equipped, stored = split(resources, equipment_points())
		add("Resources", resources, { { "Equipped gear", equipped }, { "In storage", stored } })
	end
	return list
end

-- When the next regular wave may come, in whole days: the end of the longer
-- cooldown to a day later. nil if the game doesn't say.
function TR.next_wave()
	local left = 0
	for _, id in ipairs({ "Attack", "MinTimeBetweenAttacks" }) do
		local t = Game:GetCooldown(id)
		if t == true then return end  -- open-ended
		left = Max(left, num(t))
	end
	if left <= 0 then
		return Game.moon == "Nyx" and "Next wave could come any night."
			or "Next wave could come at any time."
	end
	local day = const.DayDuration
	if left < day then return "Next wave within about 2 days." end
	local days = MulDivRound(left, 1, day)
	return "Next wave in about " .. days .. "-" .. (days + 1) .. " days."
end

---------------------------------------------------------------- the tooltip

-- Same row format as the resource bar's tooltips
-- (StrandedInfobar:FormatRolloverTextLine, Lua/UI/Infobar.lua).
local function row(indent, name, amount, em)
	if em then amount = "<em>" .. amount .. "</em>" end
	return indent .. "<color HUDAmount>" .. name .. "</color><right>" .. amount .. "<left>"
end

function TR.tooltip()
	local lines = {}
	local wave = TR.next_wave()
	if wave then lines[1] = wave; lines[2] = "" end
	for _, s in ipairs(TR.sections()) do
		lines[#lines + 1] = row("", s[1], s[2])
		for _, d in ipairs(s[3]) do lines[#lines + 1] = row("\t", d[1], d[2], true) end
	end
	return table.concat(lines, "\n")
end

local cached_text, cached_at

local function rollover_text()
	local now = RealTime()
	if not cached_text or now - cached_at >= TR.Config.tooltip_cache_ms or now < cached_at then
		local ok, text = pcall(TR.tooltip)
		if not ok then
			print("[ThreatReadout] " .. tostring(text))
			text = "Not available."
		end
		cached_text, cached_at = Untranslated(text), now
	end
	return cached_text
end

---------------------------------------------------------------- the HUD control

local function is_open(win)
	-- XWindow states: "new" (before Open), "open"/nil, "closing", "destroying"
	return win and win.window_state ~= "destroying" and win.window_state ~= "closing"
end

-- The strip's inner row (research, temperature, indoors/outdoors) has no Id. The
-- research button is the first plain XButton in the time controls.
local function find_row(win)
	for _, child in ipairs(win) do
		if child.class == "XButton" and child.Id ~= "idThreatReadout" then return win end
		local found = find_row(child)
		if found then return found end
	end
end

function TR.build(strip_row)
	local cfg = TR.Config
	local last = strip_row[#strip_row]
	local transparent = RGBA(255, 255, 255, 0)
	local button = XButton:new({
		Id = "idThreatReadout",
		Margins = box(0, 0, cfg.end_margin, 0),
		VAlign = "center",
		LayoutMethod = "HList",
		LayoutHSpacing = 4,
		FoldWhenHidden = true,
		Background = transparent,
		FocusedBackground = transparent,
		RolloverBackground = transparent,
		PressedBackground = transparent,
		RolloverTemplate = "Rollover",
		RolloverAnchor = "bottom",
		RolloverTitle = Untranslated("Threat"),
		OnPress = function() end,
	}, strip_row)
	button.GetRolloverText = rollover_text
	XImage:new({
		Image = cfg.icon,
		ImageFit = "smallest",
		VAlign = "center",
		MinWidth = cfg.icon_size, MaxWidth = cfg.icon_size,
		MinHeight = cfg.icon_size, MaxHeight = cfg.icon_size,
	}, button)
	local text = XText:new({
		Margins = box(0, 2, 0, 0),
		VAlign = "center",
		MinWidth = cfg.number_width,
		Clip = false,
		TextStyle = "HUDTitle",
		Translate = false,
	}, button)
	TR.ui = { button = button, text = text, row = strip_row, last = last, last_margins = last and last.Margins }
	return button
end

function TR.update()
	local ui = TR.ui
	if not ui or not is_open(ui.button) then return end
	local show = TR.active() and true or false
	if show then ui.text:SetText(tostring(TR.total())) end
	ui.button:SetVisible(show)
	-- The last vanilla item carries the margin that clears the strip's angled end:
	-- hand it to the readout while that is showing.
	if ui.last and ui.last_margins and is_open(ui.last) then
		local m = ui.last_margins
		ui.last:SetMargins(show and box(m:minx(), m:miny(), TR.Config.gap, m:maxy()) or m)
	end
	cached_text = nil
end

-- Add the readout to the HUD (once per InGameInterface).
function TR.attach(igi)
	igi = igi or (global("GetInGameInterface") and global("GetInGameInterface")())
	local top_left = igi and igi.idTopLeft
	if not top_left then return end
	local strip_row = find_row(top_left)
	if not strip_row then
		print("[ThreatReadout] season strip not found")
		return
	end
	local ui = TR.ui
	if ui and is_open(ui.button) and ui.row == strip_row then return TR.update() end
	TR.ui = nil
	TR.build(strip_row):Open()
	TR.update()
end

local function guarded(fn)
	return function(...)
		local ok, err = pcall(fn, ...)
		if not ok then print("[ThreatReadout] " .. tostring(err)) end
	end
end

local function on_msg(name, fn)
	local OnMsg = global("OnMsg")
	if type(OnMsg) == "table" then pcall(function() OnMsg[name] = fn end) end
end

on_msg("InGameInterfaceCreated", guarded(TR.attach))
on_msg("EventProgressChanged", guarded(function() TR.update() end))
-- Also hourly: EventProgressChanged isn't sent when the rerolled total stays the same.
on_msg("NewHour", guarded(function() TR.update() end))
on_msg("PostLoadGame", guarded(function() TR.attach() end))

guarded(TR.attach)()   -- mod enabled with a game already running
