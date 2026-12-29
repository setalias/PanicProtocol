-- The matchup HUD: a panel below your character that changes with who you are fighting.
--
--   header    the target's class (icon, name in class color) and the game plan against it
--   bars      your health and mana, the target's health (the game draws hidden values itself)
--   totems    the totems this matchup wants; bright and glowing while missing, dim once down
--   fire      Searing, Magma and Fire Nova totems, the same in every matchup
--   offense   your attack spells in a fixed order, cooldown sweeps, keybinds; Earth Shock
--             glows while Stormstrike is on the target
--
-- It shows in combat, or out of combat while you target an enemy player, and fades away
-- otherwise. At most three things glow at once. Rows never reorder inside a matchup.

local _, ns = ...
local L = ns.L
local Kit = ns.Kit
local Matchup = ns.Matchup

local HUD = {}
ns.HUD = HUD

local MEDIA = "Interface\\AddOns\\" .. ns.ADDON .. "\\media\\"
local FONT = "Fonts\\FRIZQT__.TTF"
local BAR = "Interface\\TargetingFrame\\UI-StatusBar"
local CLASS_ICONS = "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes" -- CLASS_ICON_TCOORDS fit this
local FIGHT_ICON = "Interface\\Icons\\Ability_DualWield"
local MAX_GLOWS = 3

local WIDTH = 330
local ROW_X = 14 -- tiles start here, lined up with the bars (no row labels)
local GAP = 7
local TILE_ROWS = { "totems", "offense", "fire", "survival" } -- survival: the trinket slot on the fire row
local ROWS = { "totems", "offense", "fire" } -- survive row dropped, fire totems added (2026-12-08)
local DEFAULT_POINT = { "TOP", "CENTER", 0, -140 }
local HEADER_H = 36 -- class icon, name and plan on one line
-- As Restoration there is no header at all (asked 2026-12-18: the "Restoration" line, its icon
-- and the plan were clutter): the bars move up to the top.
local HEADER_HEAL = 10
local function HeaderH()
	return (ns.Spec and ns.Spec.Resto()) and HEADER_HEAL or HEADER_H
end
local BARS_H = 32 -- health, mana and target bars with the target's name (optional)
local ROW_GAP = 8
local TITLE_MAX = 130 -- the class or monster name gives the plan room past this
local STRIP_H = 12 -- the time strip under a tile (cooldown or totem time left)
-- Space under each row: wider while the time strips are on.
local function RowGap()
	return ROW_GAP + (ns.db.hud.times ~= false and STRIP_H or 0)
end
local OFF_SCALE = 0.7 -- a tile the fight does not ask for is drawn smaller (its click spot stays)
local ELEMENT_COLOR = {
	earth = { 0.72, 0.5, 0.24 }, fire = { 0.95, 0.33, 0.16 }, water = { 0.3, 0.6, 1 }, air = { 0.82, 0.9, 1 },
}

local hud -- the frame
local parts = {}
HUD.parts = parts -- (tests look inside)
local tiles = { totems = {}, offense = {}, fire = {}, survival = {} }
HUD.tiles = tiles -- (tests look inside)
local current = {} -- key, profile, sig (what is laid out), armed
local fighting = false -- between PLAYER_REGEN_DISABLED and PLAYER_REGEN_ENABLED
local mode = "live" -- live, test, unlocked
local testUntil = 0

-- -------------------------------------------------------------------- small helpers

-- First result of fn(...) when the call works, else nil (secret values pass through).
local function Get(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	local ok, v = pcall(fn, ...)
	if ok then
		return v
	end
	return nil
end

-- Class color r, g, b for a class file (falls back to soft white).
local function ClassColor(classFile)
	local c = classFile and _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[classFile]
	if c then
		return c.r, c.g, c.b
	end
	return 0.95, 0.9, 0.8
end

-- Spell texture by name, or nil when the spell is not in your spellbook.
local function SpellTexture(name)
	if not (C_Spell and type(C_Spell.GetSpellTexture) == "function") then
		return nil
	end
	local tex = Get(C_Spell.GetSpellTexture, ns.Loc(name))
	if tex == nil or ns.IsSecret(tex) then
		return nil
	end
	return tex
end

-- Your on-use trinkets, both slots (2026-12-12): a list of { slot, id, tex, name }.
local function Trinkets()
	local out = {}
	for _, slot in ipairs({ 13, 14 }) do
		local id = Get(GetInventoryItemID, "player", slot)
		if type(id) == "number" and not ns.IsSecret(id) then
			local spell = C_Item and Get(C_Item.GetItemSpell, id)
			if spell ~= nil then
				local tex = Get(GetInventoryItemTexture, "player", slot)
				local name = C_Item and Get(C_Item.GetItemNameByID, id)
				out[#out + 1] = { slot = slot, id = id, tex = tex, name = (not ns.IsSecret(name)) and name or nil }
			end
		end
	end
	return out
end

-- The PvP trinket that breaks stuns and fears (Insignia, Medallion), by name, or by its tooltip
-- ("loss of control" effects) for other names. Only these: the Transformative Cocoon stuns
-- yourself and Luffa only clears a bleed, so "any on-use trinket" pointed at the wrong button
-- while stunned (2026-12-16).
local cachedBreaks = {} -- item ID -> true/false from its tooltip
local function BreaksCC(name, id)
	if type(name) == "string" and (name:find("Insignia", 1, true) or name:find("Medallion", 1, true)) then
		return true
	end
	if type(id) ~= "number" then
		return false
	end
	if cachedBreaks[id] == nil then
		local found = false
		local TI = _G.C_TooltipInfo
		local data = TI and type(TI.GetItemByID) == "function" and Get(TI.GetItemByID, id)
		if type(data) == "table" and type(data.lines) == "table" then
			for _, line in ipairs(data.lines) do
				local text = type(line) == "table" and line.leftText
				if type(text) == "string" and not ns.IsSecret(text) and text:lower():find("loss of control", 1, true) then
					found = true
				end
			end
			cachedBreaks[id] = found
		end
		return found
	end
	return cachedBreaks[id]
end
HUD.Trinkets = function()
	return Trinkets()
end
HUD.BreaksCC = BreaksCC

-- -------------------------------------------------------------------- tiles

-- One HUD icon: the polished alert icon, plus a keybind in the corner. Cooldown sweeps count up.
-- A button tile: the icon with its keybind in the corner and the time strip under it. Every
-- class's button row is made of these (the Paladin's strikes since 2026-12-24).
-- parent: the frame the tile and its strip belong to.
function HUD.MakeTile(name, size, parent)
	local icon = ns.NewIcon(name, size)
	icon.name = name
	local f = icon.frame
	f:SetParent(parent)
	f:SetFrameStrata("MEDIUM")
	f:SetClampedToScreen(false)
	icon.cooldown:SetReverse(false)
	icon.shadow:SetAlpha(0.6)

	local over = CreateFrame("Frame", nil, f)
	over:SetAllPoints()
	over:SetFrameLevel(icon.cooldown:GetFrameLevel() + 3)
	local key = over:CreateFontString(nil, "OVERLAY")
	key:SetFont(FONT, math.max(9, math.floor(size * 0.27)), "OUTLINE")
	key:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -2)
	key:SetTextColor(0.92, 0.92, 0.92)
	icon.key = key
	-- Priority number (top left, gold), only shown where the spot no longer says it.
	local rank = over:CreateFontString(nil, "OVERLAY")
	rank:SetFont(FONT, math.max(10, math.floor(size * 0.32)), "OUTLINE")
	rank:SetPoint("TOPLEFT", f, "TOPLEFT", 2, -2)
	rank:SetTextColor(1, 0.82, 0.2)
	icon.rankText = rank
	-- A thin line under a totem tile in its element's color.
	local pip = over:CreateTexture(nil, "ARTWORK")
	pip:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 4, -2)
	pip:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", -4, -2)
	pip:SetHeight(2)
	pip:Hide()
	icon.pip = pip
	-- Time strip under the tile: a dark plate with the seconds (or m:ss) left. It hangs off the
	-- panel, not the tile, so it stays readable while a standing totem's tile is dimmed.
	local strip = CreateFrame("Frame", nil, parent)
	strip:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 0, 0)
	strip:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", 0, 0)
	strip:SetHeight(STRIP_H)
	local plate = strip:CreateTexture(nil, "BACKGROUND")
	plate:SetAllPoints()
	plate:SetColorTexture(0.03, 0.02, 0.06, 0.92)
	local time = strip:CreateFontString(nil, "OVERLAY")
	time:SetFont(FONT, 10, "OUTLINE")
	time:SetPoint("CENTER", 0, 0)
	time:SetTextColor(0.95, 0.95, 0.95)
	-- Out of range of your own totem: a red dot at the strip's left. The game draws a green one
	-- over it while the totem's buff is on you (TotemRange.lua).
	local far = strip:CreateTexture(nil, "ARTWORK")
	far:SetTexture("Interface\\COMMON\\Indicator-Red")
	far:SetSize(7, 7)
	far:SetPoint("LEFT", strip, "LEFT", 1, 0)
	far:Hide()
	icon.farDot = far
	-- In range of a totem whose buff can't be watched (Tremor, the cleansing totems: they put no
	-- buff on you): the same green dot, from your distance to it (2026-12-12).
	local near = strip:CreateTexture(nil, "OVERLAY")
	near:SetTexture("Interface\\COMMON\\Indicator-Green")
	near:SetSize(7, 7)
	near:SetPoint("LEFT", strip, "LEFT", 1, 0)
	near:Hide()
	icon.nearDot = near
	-- Yards to the totem you dropped, just under the strip (2026-12-21): white, orange when you
	-- are near Totemic Call's learned reach, red past it.
	local yards = strip:CreateFontString(nil, "OVERLAY")
	yards:SetFont(FONT, 9, "OUTLINE")
	yards:SetPoint("TOP", strip, "BOTTOM", 0, -1)
	yards:SetTextColor(0.95, 0.95, 0.95)
	icon.yardsText = yards
	strip:Hide()
	icon.strip, icon.timeText, icon.plate = strip, time, plate
	icon:SetTip(function()
		return icon.spell or (icon.options and icon.options[1]), icon.trinketSlot
	end)
	return icon
end

local function NewTile(row, index)
	local icon = HUD.MakeTile("PanicProtocolHUD_" .. row .. index, ns.db.hud.size, hud)
	icon.row = row
	return icon
end

-- Draws a tile at a share of its full size, centered on its spot (the click button over it
-- keeps the full spot).
local function Draw(icon, s)
	if icon.drawn == s then
		return
	end
	icon.drawn = s
	-- A spare tile in the fight grid has a small spot of its own (icon.spot) and keeps it.
	local k = icon.spot or s
	local f = icon.frame
	f:SetScale(k)
	f:ClearAllPoints()
	if icon.row == "totems" and icon.spareIndex and HUD.SpareGroup() then
		-- Spare totems in a group of their own (2026-12-11): a line at its own angle.
		local db = ns.db.spareGroup
		local small = ns.db.hud.size * (icon.spot or 1)
		local n = math.max(1, parts.spareCount or 1)
		local along = (icon.spareIndex - (n - 1) / 2) * (small + (db.spacing or 4))
		local a = math.rad(db.angle or 0)
		if f:GetParent() ~= parts.spares then
			f:SetParent(parts.spares)
		end
		f:SetPoint("CENTER", parts.spares, "CENTER", along * math.cos(a) / k, along * math.sin(a) / k)
		return
	end
	if icon.row == "totems" and HUD.TotemGroup() then
		-- The totem group (2026-12-11): the same line of tiles, laid along any angle around
		-- the group's center, in a frame of its own you can move and size.
		local size = ns.db.hud.size
		local main = math.max(1, parts.totemMain or 4)
		local along = icon.x + size * (icon.spot or 1) / 2 - (ROW_X + (main * (size + GAP) - GAP) / 2)
		local across = icon.y or 0
		local a = math.rad(ns.db.totemGroup.angle or 0)
		along = along * HUD.GroupStretch() -- upright tiles on a slant need more room to not overlap
		local gx = along * math.cos(a) - across * math.sin(a)
		local gy = along * math.sin(a) + across * math.cos(a)
		if f:GetParent() ~= parts.group then
			f:SetParent(parts.group)
		end
		f:SetPoint("CENTER", parts.group, "CENTER", gx / k, gy / k)
		return
	end
	if f:GetParent() ~= hud then
		f:SetParent(hud)
	end
	f:SetPoint("CENTER", parts.rows[icon.row], "LEFT", (icon.x + ns.db.hud.size * (icon.spot or 1) / 2) / k,
		(icon.y or 0) / k)
end

-- The tile at row/index, built on first use and placed in its fixed spot.
local function Tile(row, index)
	local list = tiles[row]
	if not list[index] then
		list[index] = NewTile(row, index)
	end
	local icon = list[index]
	icon.x = ROW_X + (index - 1) * (ns.db.hud.size + GAP)
	icon.y, icon.spot, icon.spareIndex = nil, nil, nil
	icon.drawn = nil
	Draw(icon, 1)
	return icon
end

-- Spare tiles in the fight grid (the ones the fight may need if you switch targets): half size,
-- two to a column, packed after the main tiles so the panel keeps its width.
local SPARE = 0.5
local function Spare(row, index, first)
	local icon = Tile(row, index)
	local size = ns.db.hud.size
	local small = size * SPARE
	local j = index - first -- 0, 1, 2 ...
	icon.spot = SPARE
	icon.x = ROW_X + (first - 1) * (size + GAP) + math.floor(j / 2) * (small + 3)
	icon.y = (j % 2 == 0) and (small / 2 + 1) or -(small / 2 + 1)
	icon.spareIndex = row == "totems" and j or nil
	icon.drawn = nil
	Draw(icon, 1)
	return icon
end

-- Right edge of the last tile shown in a row, from the row's left.
local function RowRight(row)
	local right = 0
	if row == "totems" and HUD.TotemGroup() then
		return 0 -- in their own group, outside the panel
	end
	for _, icon in ipairs(tiles[row]) do
		if icon.frame:IsShown() then
			right = math.max(right, icon.x + ns.db.hud.size * (icon.spot or 1))
		end
	end
	return right
end

-- Resets a tile to plain, ready, not glowing, fully visible.
local function Plain(icon)
	icon:EndFlagMode()
	icon.flagMode = nil
	icon.frame:SetAlpha(1)
	icon.glowFrame:SetAlpha(1)
	icon.icon:SetDesaturated(false)
	icon.icon:SetVertexColor(1, 1, 1)
	icon:Glow(false)
	icon:SetCount(nil)
	icon:SetLabel(nil)
	icon.frame:Show()
end

-- Shows the keybind for a spell or item name on a tile.
local function ShowKey(icon, name)
	icon.key:SetText(name and ns.Keybinds.For(name) or "")
end

-- Cooldown sweep and dimming for a spell tile (or the trinket tile).
-- Real cooldowns (not the 1.5 s global cooldown). In combat the game says isActive=true for every
-- spell during the GCD, isOnGCD is missing and the times are secret, so a spell counts as on
-- cooldown only until its own cooldown would end, timed from your cast (readable in combat).
-- Lengths are learned out of combat, where the numbers are readable. Shocks share a cooldown.
local CD_DEFAULT = { ["Earth Shock"] = 6, ["Flame Shock"] = 6, ["Frost Shock"] = 6, ["Stormstrike"] = 8,
	["Fire Nova Totem"] = 15, ["Fire Nova"] = 10,
	-- Totems with a cooldown of their own (classic values, UNVERIFIED on Forever; the game's
	-- own numbers replace them once read out of combat).
	["Grounding Totem"] = 15, ["Earthbind Totem"] = 15, ["Stoneclaw Totem"] = 30,
	["Nature's Swiftness"] = 180, ["Mana Tide Totem"] = 300, ["Riptide"] = 6,
	-- Paladin (2026-12-24; Judgement and Holy Strike read on Forever, the rest classic).
	["Judgement"] = 10, ["Holy Strike"] = 10, ["Hammer of Justice"] = 60, ["Lay on Hands"] = 1200,
	["Divine Protection"] = 300, ["Divine Shield"] = 300, ["Consecration"] = 8, ["Exorcism"] = 15,
	["Repentance"] = 60, ["Turn Undead"] = 30, ["Blessing of Freedom"] = 20, ["Blessing of Protection"] = 300,
	-- Racials on the Paladin's row (classic values).
	["Will of the Forsaken"] = 120, ["Stoneform"] = 180, ["Perception"] = 180, ["Blood Fury"] = 120,
	["Berserking"] = 180, ["War Stomp"] = 120, ["Escape Artist"] = 60 }
local SHOCKS = { ["Earth Shock"] = true, ["Flame Shock"] = true, ["Frost Shock"] = true }
local cdUntil = {} -- spell name -> GetTime when its cooldown ends (from your casts)
local sceneFakes = nil -- what a settings preview faked (HUD.Preview), to take back
-- Shocks that leave an effect on the enemy: no point pressing them again while it lasts.
local DOT = { ["Flame Shock"] = 12, ["Frost Shock"] = 8 }
local applied = {} -- enemy guid -> { spell name -> GetTime when your effect on them ends }
-- Your target is casting or channeling until this time (0 = not). The game tells addons that
-- a cast began and on whom, not which spell (probe, priest fight 2026-12-08).
local castingTill = 0
local nextUp -- in a fight: { kind, name } to press now, or false for nothing; nil outside fights
HUD.NextUp = function()
	return nextUp
end

-- How long a spell's own cooldown is, in seconds, or nil when it has none worth showing.
local function CooldownLength(name)
	local learned = ns.db.cooldowns and ns.db.cooldowns[name]
	return learned or CD_DEFAULT[name]
end

-- True while the spell is on its own cooldown. Also returns the cooldown info table.
local function Busy(name)
	if sceneFakes and sceneFakes.cooling[name] then
		return ns.Now() < (cdUntil[name] or 0), nil
	end
	local info = Get(C_Spell.GetSpellCooldown, ns.Loc(name))
	if type(info) ~= "table" then
		return false, info
	end
	local active, duration = info.isActive, info.duration
	if ns.IsSecret(active) or not active then
		return false, info
	end
	if not ns.IsSecret(duration) and type(duration) == "number" then
		if duration > 1.5 then
			ns.db.cooldowns = ns.db.cooldowns or {}
			ns.db.cooldowns[name] = math.floor(duration + 0.5)
		end
		return duration > 1.5 and info.isOnGCD ~= true, info
	end
	-- In a fight the times are hidden, but the game still says whether this is only the global
	-- cooldown (true) or the spell's own (false); when it says neither, your casts keep time.
	local gcd = info.isOnGCD
	if not ns.IsSecret(gcd) then
		if gcd == true then
			return false, info
		elseif gcd == false then
			return true, info
		end
	end
	return ns.Now() < (cdUntil[name] or 0), info
end

HUD.Busy = Busy

-- Seconds left on a spell's own cooldown (not the global one), or nil when it is ready.
function HUD.CooldownLeft(name)
	local busy, info = Busy(name)
	if not busy then
		return nil
	end
	local now = ns.Now()
	local left = (cdUntil[name] or 0) - now
	if left <= 0 and type(info) == "table" and type(info.startTime) == "number" and type(info.duration) == "number"
		and not ns.IsSecret(info.startTime) and not ns.IsSecret(info.duration) then
		left = info.startTime + info.duration - now
	end
	return left > 0 and left or nil
end

-- True when a spell you know is off cooldown right now (false while it, or the shock it shares a
-- cooldown with, is still cooling down).
function HUD.Ready(name)
	if Get(C_Spell.GetSpellTexture, ns.Loc(name)) == nil then
		return false
	end
	return not Busy(name)
end

-- The spell a tile casts: its own spell, or the totem it drops.
local function TileSpell(icon)
	return icon.spell or (icon.element and icon.options and icon.options[1]) or nil
end

-- Grey for a totem tile: sitting out, walked out of, or on its own cooldown (solid grey until it
-- can be cast again, standing or not: on 2026-12-12 it blinked between grey and color).
local function TotemGrey(icon, busy)
	return icon.off == true or icon.far == true or busy == true
end

local function RefreshCooldown(icon)
	if icon.trinketSlot then
		local start, duration = Get(GetInventoryItemCooldown, "player", icon.trinketSlot)
		if start ~= nil and not ns.IsSecret(start) and not ns.IsSecret(duration) then
			icon:SetTimer(start, duration)
			icon.icon:SetDesaturated(type(duration) == "number" and duration > 1.5)
		end
		return
	end
	local name = TileSpell(icon)
	if not (name and C_Spell) then
		return
	end
	local busy, info = Busy(name)
	icon.busy = busy
	if busy then
		if icon.gcd then
			icon.gcd:Clear() -- its own cooldown sweep takes over
		end
		local dur = Get(C_Spell.GetSpellCooldownDuration, ns.Loc(name))
		if not icon:SetDuration(dur) and type(info) == "table" then
			local ok = pcall(icon.cooldown.SetCooldown, icon.cooldown, info.startTime, info.duration)
			if not ok then
				icon.cooldown:Clear()
			end
		end
	else
		icon.cooldown:Clear()
	end
	if icon.element then
		icon.icon:SetDesaturated(TotemGrey(icon, busy))
		if busy then
			icon:Glow(false)
		end
	else
		icon.icon:SetDesaturated(busy)
	end
end
HUD.RefreshTile = RefreshCooldown

-- Your casts start the faint global cooldown sweep on every icon.
ns.OnAwake("UNIT_SPELLCAST_START", function(_, unit, _, spellID)
	if unit == "player" then
		ns.SweepGCD(spellID)
	end
end)

-- Your casts start the cooldown timers (shocks start all three). On every class.
ns.OnAwake("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
	if unit == "player" then
		ns.SweepGCD(spellID)
	end
	if unit ~= "player" or ns.IsSecret(spellID) or not (C_Spell and C_Spell.GetSpellName) then
		return
	end
	local name = Get(C_Spell.GetSpellName, spellID)
	if type(name) == "string" and not ns.IsSecret(name) then
		name = ns.Eng(name)
	end
	if type(name) ~= "string" or ns.IsSecret(name) then
		return
	end
	if DOT[name] then
		-- Remember which enemy it went on, and until when (their debuffs are hidden in combat).
		local guid = Get(UnitGUID, "target")
		if type(guid) == "string" and not ns.IsSecret(guid) then
			applied[guid] = applied[guid] or {}
			applied[guid][name] = ns.Now() + DOT[name]
		end
	end
	local length = CooldownLength(name)
	if length then
		local untilAt = ns.Now() + length
		if SHOCKS[name] then
			for shock in pairs(SHOCKS) do
				cdUntil[shock] = untilAt
			end
		else
			cdUntil[name] = untilAt
		end
	end
end)

-- The one thing to press now, by the matchup's order: the first step that is ready (a spell off
-- cooldown, where a shock whose effect is still on this enemy is skipped; or your 1st/2nd totem
-- when it is not standing), else the most important totem that is not standing. Purge is left
-- to you: their buffs are hidden. Returns { kind, name } or false.
local function Priority(profile, advice, target)
	local function Missing(name)
		local element = name and Matchup.TOTEM_ELEMENT[name]
		local standing = element and Matchup.dropped[element] == name and Matchup.SlotFilled(element) == true
		-- Earthbind behind you no longer slows whoever chases you: drop it again (2026-12-16).
		if standing and name == "Earthbind Totem" and ns.TotemRange and ns.TotemRange.Away(element, name) == true then
			standing = false
		end
		return element and not standing and not Busy(name) -- (still cooling down: can't drop it yet)
	end
	local enemy = target.exists and target.hostile
	-- They are casting: Earth Shock stops it, ahead of everything else. Not on a monster that
	-- can't be interrupted (or shrugs off Nature): then Grounding, when it is one of your totems,
	-- may eat the spell instead (UNVERIFIED which casts it catches).
	if enemy and ns.db.hud.interrupt ~= false and ns.Now() < castingTill and not profile.heal then
		local immune = profile.immune or {}
		if not profile.noInterrupt and not immune.nature
			and Get(C_Spell.GetSpellTexture, ns.Loc("Earth Shock")) ~= nil and not Busy("Earth Shock") then
			return { kind = "spell", name = "Earth Shock", interrupt = true }
		end
		local ground = "Grounding Totem"
		for _, name in ipairs(advice) do
			if name == ground and Missing(ground) and not Busy(ground) then
				return { kind = "totem", name = ground, interrupt = true }
			end
		end
	end
	-- Poison or disease on your group, or fire / frost / nature damage landing on it (healer): its
	-- totem is the one glow while it is not down (2026-12-17, Cave Creepers).
	if profile.heal and profile.ailments then
		for _, pair in ipairs({ { "poison", "Poison Cleansing Totem" }, { "disease", "Disease Cleansing Totem" },
			{ "fire", "Fire Resistance Totem" }, { "frost", "Frost Resistance Totem" },
			{ "nature", "Nature Resistance Totem" } }) do
			local pick = profile.ailments[pair[1]] and Matchup.Pick(pair[2], Matchup.Known)
			local listed = false
			for _, n in ipairs(advice or {}) do
				listed = listed or n == pick
			end
			if pick and listed and Missing(pick) then
				return { kind = "totem", name = pick }
			end
		end
	end
	-- A big pull as a healer: Nature's Swiftness, then Mana Tide, light up while ready (no alert,
	-- just the glow; asked 2026-12-17 after a 13-mob overpull).
	if profile.heal and ns.InCombat() and Matchup.EnemyCount() >= Matchup.BIG_PULL then
		for _, name in ipairs({ "Nature's Swiftness", "Mana Tide Totem" }) do
			if Get(C_Spell.GetSpellTexture, ns.Loc(name)) ~= nil and not Busy(name) then
				return { kind = "spell", name = name }
			end
		end
	end
	for _, step in ipairs(profile.priority or profile.offense) do
		local nth = type(step) == "string" and tonumber(step:match("^totem(%d)$"))
		if nth then
			if Missing(advice[nth]) then
				return { kind = "totem", name = advice[nth] }
			end
		elseif enemy and type(step) == "string" and step ~= "Purge" and step ~= "trinket"
			and Get(C_Spell.GetSpellTexture, ns.Loc(step)) ~= nil and not Busy(step) then
			local mine = DOT[step] and type(target.guid) == "string" and applied[target.guid]
			local till = mine and mine[step]
			if not till or till - ns.Now() < 1.5 then
				return { kind = "spell", name = step }
			end
		end
	end
	for _, name in ipairs(advice) do
		if Missing(name) then
			return { kind = "totem", name = name }
		end
	end
	return false
end

-- Cast events for your target: a start opens the interrupt window, a stop closes it. The
-- window also closes by itself (the stop can be missed), and on a new target.
local CAST_WINDOW = 3.5
local function TargetCast(open)
	return function(_, unit)
		if unit == "target" and not ns.IsSecret(unit) then
			castingTill = open and (ns.Now() + CAST_WINDOW) or 0
		end
	end
end
ns.On("UNIT_SPELLCAST_START", TargetCast(true))
ns.On("UNIT_SPELLCAST_CHANNEL_START", TargetCast(true))
ns.On("UNIT_SPELLCAST_STOP", TargetCast(false))
ns.On("UNIT_SPELLCAST_CHANNEL_STOP", TargetCast(false))
ns.On("UNIT_SPELLCAST_INTERRUPTED", TargetCast(false))
ns.On("PLAYER_TARGET_CHANGED", function()
	castingTill = 0
end)

-- Learning whether Earth Shock stops a monster's casts: a stop reported right after your shock
-- means yes; two shocks into a cast with no stop mean it can't be interrupted. Only judged once
-- the game has shown it reports target interrupts at all.
local interruptSeen = false
local kick -- { t = target, at = time } while a shock into a cast waits for its answer
local kickFails = {} -- monster key -> shocks that did not stop a cast (this session)
HUD.KickFails = kickFails
local function KickResult()
	local k = kick
	kick = nil
	if not (k and interruptSeen) then
		return
	end
	local key = Matchup.MonsterKey(k.t)
	if not key then
		return
	end
	kickFails[key] = (kickFails[key] or 0) + 1
	local traits = Matchup.Traits(k.t) or {}
	if kickFails[key] >= 2 and not traits.noInterrupt then
		Matchup.Learn(k.t, "noInterrupt", true)
		ns.Log("Learned: " .. Matchup.Who(k.t) .. " can't be interrupted")
		HUD.Relayout()
	end
end
ns.On("UNIT_SPELLCAST_INTERRUPTED", function(_, unit)
	if unit ~= "target" or ns.IsSecret(unit) then
		return
	end
	interruptSeen = true
	if kick and ns.Now() - kick.at < 1 then
		local t = kick.t
		kick = nil
		local key = Matchup.MonsterKey(t)
		if key then
			kickFails[key] = 0
		end
		local traits = Matchup.Traits(t) or {}
		if traits.noInterrupt then
			Matchup.Learn(t, "noInterrupt", false)
			ns.Log("Learned: " .. Matchup.Who(t) .. " can be interrupted")
			HUD.Relayout()
		end
	end
end)
ns.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
	if unit ~= "player" or ns.IsSecret(spellID) or ns.Now() >= castingTill then
		return
	end
	local name = C_Spell and Get(C_Spell.GetSpellName, spellID)
	if type(name) ~= "string" or ns.IsSecret(name) or ns.Eng(name) ~= "Earth Shock" then
		return
	end
	local t = Matchup.ReadTarget()
	if t.exists and not t.player then
		kick = { t = t, at = ns.Now() }
		if C_Timer and type(C_Timer.After) == "function" then
			C_Timer.After(1.2, function()
				if kick and kick.t == t then
					KickResult()
				end
			end)
		end
	end
end)

-- Re-checks gray/color each tick: redraws a tile only when it changed (a cooldown ending fires
-- no event of its own).
local function RefreshBusy()
	for _, row in ipairs({ "totems", "offense", "fire", "survival" }) do
		for _, icon in ipairs(tiles[row]) do
			local name = TileSpell(icon)
			if name and icon.frame:IsShown() and Busy(name) ~= (icon.busy or false) then
				RefreshCooldown(icon)
			end
		end
	end
end

-- -------------------------------------------------------------------- building

-- Builds the panel once.
local function Build()
	if not ns.db then
		return
	end
	if hud then
		return
	end
	local size = ns.db.hud.size
	local height = HEADER_H + BARS_H + #ROWS * (size + RowGap()) + 6
	hud = CreateFrame("Frame", "PanicProtocolHUD", UIParent)
	local sinceTimes = 0
	hud:SetScript("OnUpdate", function(_, dt)
		sinceTimes = sinceTimes + (dt or 0)
		if sinceTimes >= 0.2 then
			sinceTimes = 0
			HUD.UpdateTimes()
		end
	end)
	hud:SetSize(WIDTH, height)
	hud:SetFrameStrata("MEDIUM")
	hud:SetClampedToScreen(true)
	hud:Hide()

	-- Soft backdrop: the radial plate stretched past the edges, so nothing ends in a hard line.
	local bg = hud:CreateTexture(nil, "BACKGROUND", nil, -3)
	bg:SetTexture(MEDIA .. "plate.tga")
	bg:SetPoint("TOPLEFT", -60, 30)
	bg:SetPoint("BOTTOMRIGHT", 60, -30)
	bg:SetAlpha(0.9)
	parts.bg = bg

	-- Header: class icon, class name, plan.
	local classIcon = hud:CreateTexture(nil, "ARTWORK")
	classIcon:SetSize(24, 24)
	classIcon:SetPoint("TOPLEFT", 14, -6)
	parts.classIcon = classIcon

	local title = hud:CreateFontString(nil, "OVERLAY")
	title:SetFont(FONT, 14, "OUTLINE")
	title:SetPoint("LEFT", classIcon, "RIGHT", 8, 0)
	title:SetShadowColor(0, 0, 0, 0.9)
	title:SetShadowOffset(1, -1)
	parts.title = title
	local plan = hud:CreateFontString(nil, "OVERLAY")
	plan:SetFont(FONT, 11, "")
	plan:SetPoint("LEFT", title, "RIGHT", 10, -1)
	plan:SetJustifyH("LEFT")
	plan:SetWordWrap(false)
	plan:SetTextColor(0.85, 0.82, 0.75)
	plan:SetShadowColor(0, 0, 0, 1)
	plan:SetShadowOffset(1, -1)
	parts.plan = plan

	-- Bars: you (health + mana) on the left, the target on the right.
	local function Bar(x, y, w, h, r, g, b)
		local bar = CreateFrame("StatusBar", nil, hud)
		bar:SetStatusBarTexture(BAR)
		bar:SetStatusBarColor(r, g, b)
		bar:SetSize(w, h)
		bar:SetPoint("TOPLEFT", x, y)
		bar:SetMinMaxValues(0, 1)
		bar:SetValue(1)
		local back = bar:CreateTexture(nil, "BACKGROUND")
		back:SetAllPoints()
		back:SetColorTexture(0, 0, 0, 0.55)
		local text = bar:CreateFontString(nil, "OVERLAY")
		text:SetFont(FONT, 9, "OUTLINE")
		text:SetPoint("CENTER", 0, 0)
		bar.text = text
		return bar
	end
	local barW = (WIDTH - 28 - 10) / 2
	parts.health = Bar(14, -HEADER_H, barW, 11, 0.25, 0.8, 0.3)
	parts.mana = Bar(14, -HEADER_H - 13, barW, 4, 0.2, 0.45, 1)
	parts.mana.text:Hide()
	parts.target = Bar(14 + barW + 10, -HEADER_H, barW, 11, 0.8, 0.2, 0.2)
	local who = parts.target:CreateFontString(nil, "OVERLAY")
	who:SetFont(FONT, 9, "OUTLINE")
	who:SetPoint("TOPRIGHT", parts.target, "BOTTOMRIGHT", 0, -2)
	who:SetTextColor(0.8, 0.8, 0.8)
	parts.targetName = who

	-- Rows, unlabeled.
	parts.rows = {}
	for i, row in ipairs(ROWS) do
		local holder = CreateFrame("Frame", nil, hud)
		holder:SetSize(WIDTH, size)
		holder.top = HEADER_H + BARS_H + (i - 1) * (size + RowGap())
		holder:SetPoint("TOPLEFT", 0, -holder.top)
		parts.rows[row] = holder
	end
	parts.rows.survival = parts.rows.fire -- the trinket slot shares the fire row
	parts.group = CreateFrame("Frame", "PanicProtocolTotems", hud)
	parts.group:SetSize(size * 4, size)
	parts.group:SetMovable(true)
	parts.group:SetClampedToScreen(true)
	-- While unlocked: a soft dark field under the group and a word above it, so you can see
	-- what to grab (2026-12-11: nothing showed it could move).
	local handle = parts.group:CreateTexture(nil, "BACKGROUND")
	handle:SetPoint("TOPLEFT", -8, 8)
	handle:SetPoint("BOTTOMRIGHT", 8, -12)
	handle:SetColorTexture(0.02, 0.01, 0.05, 0.85)
	handle:Hide()
	local hint = parts.group:CreateFontString(nil, "OVERLAY")
	hint:SetFont(FONT, 12, "OUTLINE")
	hint:SetPoint("BOTTOM", parts.group, "TOP", 0, 12)
	hint:SetTextColor(1, 0.92, 0.7)
	hint:SetText(L["totems: drag here"])
	hint:Hide()
	parts.groupHandle, parts.groupHint = handle, hint
	-- The spare totems' own group (the ones the fight may need if you switch targets).
	parts.spares = CreateFrame("Frame", "PanicProtocolSpareTotems", hud)
	parts.spares:SetSize(size * 3, size * 0.5)
	parts.spares:SetMovable(true)
	parts.spares:SetClampedToScreen(true)
	local sHandle = parts.spares:CreateTexture(nil, "BACKGROUND")
	sHandle:SetPoint("TOPLEFT", -8, 8)
	sHandle:SetPoint("BOTTOMRIGHT", 8, -8)
	sHandle:SetColorTexture(0.02, 0.01, 0.05, 0.85)
	sHandle:Hide()
	local sHint = parts.spares:CreateFontString(nil, "OVERLAY")
	sHint:SetFont(FONT, 12, "OUTLINE")
	sHint:SetPoint("BOTTOM", parts.spares, "TOP", 0, 12)
	sHint:SetTextColor(1, 0.92, 0.7)
	sHint:SetText(L["spare totems: drag here"])
	sHint:Hide()
	parts.sparesHandle, parts.sparesHint = sHandle, sHint

	-- Fades.
	local fadeIn = hud:CreateAnimationGroup()
	local a = fadeIn:CreateAnimation("Alpha")
	a:SetFromAlpha(0)
	a:SetToAlpha(1)
	a:SetDuration(0.2)
	fadeIn:SetScript("OnFinished", function()
		hud:SetAlpha(1)
	end)
	parts.fadeIn = fadeIn
	local fadeOut = hud:CreateAnimationGroup()
	local o = fadeOut:CreateAnimation("Alpha")
	o:SetFromAlpha(1)
	o:SetToAlpha(0)
	o:SetDuration(0.4)
	fadeOut:SetScript("OnFinished", function()
		hud:Hide()
		hud:SetAlpha(1)
		HUD.ApplyClicks()
	end)
	parts.fadeOut = fadeOut

	HUD.Place()
end

HUD.Build = Build

-- Puts the panel at its saved spot (or the default) and scale.
function HUD.Place()
	if not hud then
		return
	end
	if not Kit.RestorePoint(ns.db.hud, hud, "point") then
		hud:ClearAllPoints()
		hud:SetPoint(DEFAULT_POINT[1], UIParent, DEFAULT_POINT[2], DEFAULT_POINT[3], DEFAULT_POINT[4])
	end
	hud:SetScale(ns.Scale("hud"))
	if HUD.ApplyClicks then
		HUD.ApplyClicks()
	end
end

-- -------------------------------------------------------------------- the totem group
-- The totems to drop can live in a group of their own (db.totemGroup): moved anywhere (near
-- your character, where the mouse sits), laid along any angle, sized on its own. It is a child
-- of the panel, so it fades in and out with it.

-- True when the totems sit in their own group.
function HUD.TotemGroup()
	return parts.group ~= nil and ns.db.totemGroup and ns.db.totemGroup.enabled ~= false or false
end

-- The tiles stay upright whatever the angle (2026-12-11); how far apart they sit along the
-- line is yours to set (db.totemGroup.spacing, pixels between tiles). Returns the factor on the
-- usual spacing.
function HUD.GroupStretch()
	local size = ns.db.hud.size
	local gap = ns.db.totemGroup.spacing or 28
	return (size + gap) / (size + GAP)
end

-- Puts the group at its saved spot (or the default) and size, and sizes its drag area.
function HUD.PlaceGroup()
	local g = parts.group
	if not g then
		return
	end
	local db = ns.db.totemGroup
	g:SetScale(db.scale or 1)
	if not Kit.RestorePoint(db, g, "point") then
		g:ClearAllPoints()
		g:SetPoint("CENTER", UIParent, "CENTER", 0, -60)
	end
	local size = ns.db.hud.size
	local len = math.max(1, parts.totemMain or 4) * (size + GAP) * HUD.GroupStretch()
	local a = math.rad(db.angle or 0)
	g:SetSize(math.abs(len * math.cos(a)) + size, math.abs(len * math.sin(a)) + size)
end

-- True when the spare totems sit in their own group (needs the totem group on too).
function HUD.SpareGroup()
	return parts.spares ~= nil and HUD.TotemGroup() and ns.db.spareGroup.enabled ~= false or false
end

-- Puts the spare group at its saved spot (or under the totem group) and size.
function HUD.PlaceSpares()
	local g = parts.spares
	if not g then
		return
	end
	local db = ns.db.spareGroup
	g:SetScale(db.scale or 1)
	if not Kit.RestorePoint(db, g, "point") then
		g:ClearAllPoints()
		g:SetPoint("CENTER", UIParent, "CENTER", 0, -110)
	end
	local small = ns.db.hud.size * SPARE
	local len = math.max(3, parts.spareCount or 0) * (small + (db.spacing or 4))
	local a = math.rad(db.angle or 0)
	g:SetSize(math.abs(len * math.cos(a)) + small, math.abs(len * math.sin(a)) + small)
end

-- -------------------------------------------------------------------- the dock
-- The fire row carries the upkeep slots right after Fire Nova: shield, main hand buff, off hand
-- buff, then your trinket. The shield and weapon popups move in here
-- (Display and Reminders place them); the trinket is a HUD tile.

-- True when the popups live inside the panel.
function HUD.Docked()
	return hud ~= nil and ns.db.hud.enabled and ns.db.hud.dock ~= false and true or false
end

-- True when the shield popup takes the first upkeep slot (else it has its own spot in front of you).
function HUD.ShieldDocked()
	return HUD.Docked() and ns.db.shield.dock == true
end

-- The dock slot of an upkeep popup ("main", "off"): they close up when the shield is not docked.
function HUD.DockSlot(key)
	local base = key == "main" and 2 or key == "off" and 3 or 1
	return HUD.ShieldDocked() and base or base - 1
end

-- Left edge of dock slot n, from the row's left: right after the fire row's tiles, in order.
local function DockX(n)
	local size = ns.db.hud.size
	return ROW_X + ((parts.fireCount or 1) + n - 1) * (size + GAP)
end

-- The scale that draws a popup of frameSize as big as a HUD tile.
function HUD.DockScale(frameSize)
	return ns.Scale("hud") * ns.db.hud.size / frameSize
end

-- Point args that center a frame drawn at scale on dock slot n.
function HUD.DockSpot(n, scale)
	local size = ns.db.hud.size
	local k = ns.Scale("hud") / scale -- offsets are in the frame's own scale
	return "CENTER", hud, "TOPLEFT", (DockX(n) + size / 2) * k, -(parts.rows.fire.top + size / 2) * k
end

-- The dock slot your trinket takes: after the weapon slots in use.
local function TrinketSlot()
	if not HUD.Docked() then
		return 1
	end
	local n = ns.Reminders and ns.Reminders.HandUsable(2) and 4 or 3
	return HUD.ShieldDocked() and n or n - 1
end

-- Closes the panel up: bars only when wanted, and rows without tiles take no room.
local function Arrange()
	local size = ns.db.hud.size
	local bars = ns.db.hud.bars ~= false
	for _, part in ipairs({ parts.health, parts.mana, parts.target, parts.targetName }) do
		part:SetShown(bars)
	end
	local top = HeaderH()
	local barW = (WIDTH - 28 - 10) / 2
	parts.health:ClearAllPoints()
	parts.health:SetPoint("TOPLEFT", 14, -top)
	parts.mana:ClearAllPoints()
	parts.mana:SetPoint("TOPLEFT", 14, -top - 13)
	parts.target:ClearAllPoints()
	parts.target:SetPoint("TOPLEFT", 14 + barW + 10, -top)
	local y = top + (bars and BARS_H or 0)
	for _, row in ipairs(ROWS) do
		local holder = parts.rows[row]
		local used = false
		for _, icon in ipairs(tiles[row]) do
			used = used or icon.frame:IsShown()
		end
		if row == "totems" and HUD.TotemGroup() then
			used = false -- the totems sit in their own group
		end
		if row == "fire" then
			used = used or HUD.Docked() or (tiles.survival[1] and tiles.survival[1].frame:IsShown()) or false
		end
		holder.top = y
		holder:ClearAllPoints()
		holder:SetPoint("TOPLEFT", 0, -y)
		if used then
			y = y + size + RowGap()
		end
	end
	hud:SetHeight(y + 6)
	local sig = parts.rows.offense.top .. ":" .. parts.rows.fire.top .. ":" .. tostring(HUD.Docked())
		.. tostring(HUD.ShieldDocked())
		.. ":" .. tostring(parts.fireCount)
	if sig ~= parts.arranged and ns.Display and ns.Display.Dock then
		parts.arranged = sig
		ns.Display.Dock() -- the docked popups and the Stormstrike cue follow the rows
	end
end

-- True when you have a totem or spell (always in a preview, so the art shows).
local function Known(name)
	return SpellTexture(name) ~= nil or mode ~= "live"
end

-- A list with the names of extra added after it (no repeats).
local function With(list, extra)
	local seen, out = {}, {}
	for _, source in ipairs({ list, extra }) do
		for _, name in ipairs(source) do
			local id = type(name) == "table" and name[1] or name
			if not seen[id] then
				seen[id] = true
				out[#out + 1] = name
			end
		end
	end
	return out
end

-- Fills the rows. advice: your totems for the fight, most important first. armed: the click
-- grid for a fight, where every totem and shock any matchup uses also gets a spot (after the
-- advised ones), because spots and clicks cannot change until the fight ends.
-- Spells you do not know are left out; order otherwise fixed.
local function Layout(profile, advice, armed)
	for _, row in ipairs(TILE_ROWS) do
		for _, icon in ipairs(tiles[row]) do
			icon:HideNow()
			icon.spell, icon.element, icon.options, icon.trinketSlot, icon.racial = nil, nil, nil, nil, nil
			icon.breaksCC = nil
			icon.busy = nil
			icon.rank, icon.off = nil, nil
			icon.rankText:SetText("")
			icon.pip:Hide()
			icon.wantPip = nil
		end
	end
	-- Your totems, most important on the left.
	local totems = advice
	local offense = profile.offense
	if armed then
		totems = With(advice, Matchup.TotemKit(Known))
		if not profile.heal then -- a healer's row has no spare shocks
			offense = With(profile.offense, Matchup.OffenseKit())
		end
	end
	local n = 0
	local main = #advice -- your four keep full spots; the rest of the grid packs small
	parts.totemMain = main
	local count = 0
	for _, name in ipairs(totems) do
		if Matchup.TOTEM_ELEMENT[name] then
			count = count + 1
		end
	end
	parts.spareCount = math.max(0, count - main)
	HUD.PlaceGroup()
	HUD.PlaceSpares()
	for _, name in ipairs(totems) do
		local element = Matchup.TOTEM_ELEMENT[name]
		if element then
			n = n + 1
			local icon = n > main and Spare("totems", n, main + 1) or Tile("totems", n)
			Plain(icon)
			icon.element, icon.options = element, { name }
			icon:SetIcon(SpellTexture(name) or "Interface\\Icons\\Spell_Nature_StoneSkinTotem")
			ShowKey(icon, name)
			local c = ELEMENT_COLOR[element]
			icon.pip:SetColorTexture(c[1], c[2], c[3], 0.85)
			icon.pip:SetShown(not icon.spot)
			icon.wantPip = not icon.spot
		end
	end
	-- Offense, then the fire totems (the same in every matchup).
	local mainOffense = #profile.offense
	for _, row in ipairs({ "offense", "fire" }) do
		local i = 0
		for _, entry in ipairs(row == "offense" and offense or profile.fireRow or Matchup.FIRE_ROW) do
			-- An entry may list alternatives ({ "Fire Nova Totem", "Fire Nova" }): the first one you know.
			local name = entry
			if type(entry) == "table" then
				name = entry[1]
				for _, alt in ipairs(entry) do
					if SpellTexture(alt) then
						name = alt
						break
					end
				end
			end
			if name == "trinket" then
				local list = Trinkets()
				local t = list[1]
				for _, each in ipairs(list) do
					if BreaksCC(each.name, each.id) then
						t = each
						break
					end
				end
				if t then
					i = i + 1
					local icon = Tile(row, i)
					Plain(icon)
					icon.trinketSlot = t.slot
					icon:SetIcon(t.tex or "Interface\\Icons\\INV_Jewelry_TrinketPVP_02")
					ShowKey(icon, t.name)
					RefreshCooldown(icon)
				end
			else
				local tex = SpellTexture(name)
				if tex or mode ~= "live" then
					i = i + 1
					local icon = (row == "offense" and i > mainOffense) and Spare(row, i, mainOffense + 1)
						or Tile(row, i)
					Plain(icon)
					icon.spell = name
					icon:SetIcon(tex or "Interface\\Icons\\INV_Misc_QuestionMark")
					ShowKey(icon, name)
					RefreshCooldown(icon)
				end
			end
		end
		if row == "fire" then
			parts.fireCount = i
		end
	end
	-- Your on-use trinket, in the dock: it glows while you are stunned, feared or otherwise held.
	if ns.db.hud.trinket ~= false then
		local list = Trinkets()
		for i, t in ipairs(list) do
			local icon = Tile("survival", i)
			icon.x = DockX(TrinketSlot() + i - 1)
			icon.drawn = nil
			Draw(icon, 1)
			Plain(icon)
			icon.trinketSlot = t.slot
			-- Only a trinket that frees you glows while you are held; none when you have none.
			icon.breaksCC = BreaksCC(t.name, t.id)
			icon:SetIcon(t.tex or "Interface\\Icons\\INV_Jewelry_TrinketPVP_02")
			ShowKey(icon, t.name)
			RefreshCooldown(icon)
		end
	end
	-- How many dock tiles are taken so far (trinkets), for the tiles after them.
	local function NextAt()
		local at = 1
		for i, t in ipairs(tiles.survival) do
			if t.frame:IsShown() then
				at = i + 1
			end
		end
		return at
	end
	-- Totemic Call at the bottom right, after the dock: its cooldown on the strip (2026-12-11).
	if ns.db.hud.recall ~= false then
		local tex = Get(C_Spell.GetSpellTexture, ns.Loc("Totemic Call"))
		if tex or mode ~= "live" then
			local at = NextAt()
			local icon = Tile("survival", at)
			icon.x = DockX(TrinketSlot() + at - 1)
			icon.drawn = nil
			Draw(icon, 1)
			Plain(icon)
			icon.trinketSlot = nil
			icon.spell = "Totemic Call"
			icon:SetIcon(tex or "Interface\\Icons\\INV_Misc_QuestionMark")
			ShowKey(icon, "Totemic Call")
			RefreshCooldown(icon)
		end
	end
	-- Your racial, after them: it lights up when you target an enemy player and it is ready.
	local racial = ns.db.hud.racial ~= false and HUD.Racial()
	if racial then
		local at = NextAt()
		local icon = Tile("survival", at)
		icon.x = DockX(TrinketSlot() + at - 1)
		icon.drawn = nil
		Draw(icon, 1)
		Plain(icon)
		icon.trinketSlot = nil
		icon.spell, icon.racial = racial, true
		icon:SetIcon(Get(C_Spell.GetSpellTexture, ns.Loc(racial)) or "Interface\\Icons\\INV_Misc_QuestionMark")
		ShowKey(icon, racial)
		RefreshCooldown(icon)
	end
	Arrange()
	-- The soft plate reaches further right when the fight grid needs more room than usual
	-- (the panel itself keeps its size and spot).
	local right = math.max(RowRight("totems"), RowRight("offense"), RowRight("fire"), RowRight("survival"))
	parts.bg:SetPoint("BOTTOMRIGHT", 60 + math.max(0, right + 7 - WIDTH), -30)
	if ns.TotemRange then
		ns.TotemRange.Place(tiles.totems)
	end
end

-- -------------------------------------------------------------------- clicks
-- Click an icon to cast it: one secure action button over each tile. The game only lets addons
-- set up, move, show or hide those buttons out of combat, so they are placed (by absolute screen
-- spot, never anchored to the HUD, so the HUD itself stays free to fade) out of combat and right
-- as a fight starts, and the layout holds for the whole fight while clicks are on.

local clicks = {} -- tile icon -> secure button
local clicksPending = false

-- True while addons may not touch secure frames.
local function Locked()
	return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false
end

local ClickAction -- (below)

-- The secure button for a tile, made on first use.
local function ClickButton(icon)
	local b = clicks[icon]
	if b then
		return b
	end
	b = CreateFrame("Button", icon.name .. "Click", UIParent, "SecureActionButtonTemplate")
	b:RegisterForClicks("AnyUp", "AnyDown")
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(icon.frame:GetFrameLevel() + 20)
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 0.9, 0.7, 0.12)
	b:SetScript("OnEnter", function(self)
		ns.ShowTip(self, icon.tip())
	end)
	b:SetScript("OnLeave", ns.HideTip)
	-- Shift + right click: "my party covers this totem" (casts nothing), works in a fight too.
	b:SetAttribute("shift-type2", "panicskip")
	b:HookScript("PostClick", function(_, button, down)
		if down or button ~= "RightButton" or not (type(_G.IsShiftKeyDown) == "function" and _G.IsShiftKeyDown()) then
			return
		end
		local _, value = ClickAction(icon)
		HUD.ToggleCovered(value and ns.Eng(value))
	end)
	b:Hide()
	clicks[icon] = b
	return b
end

-- Marks or unmarks a totem as kept up by your party, says so, and re-lays out when it can.
function HUD.ToggleCovered(name)
	local on = Matchup.SetCovered(name)
	if on == nil then
		return
	end
	local shown = ns.Loc(name)
	print("|cff7fd4ffPanicProtocol|r: " .. (on
		and (L["%s: your party keeps it up, left out until the group changes."]):format(shown)
		or (L["%s: suggested again."]):format(shown)))
	if not Locked() and HUD.Relayout then
		HUD.Relayout()
	end
	if HUD.Refresh then
		HUD.Refresh(ns.InCombat())
	end
end

-- What a tile casts: type, value for the secure button; nil when nothing.
function ClickAction(icon)
	if icon.trinketSlot then
		return "item", tostring(icon.trinketSlot)
	end
	if icon.spell then
		return "spell", ns.Loc(icon.spell)
	end
	if icon.options then
		local dropped = Matchup.dropped[icon.element]
		for _, name in ipairs(icon.options) do
			if name == dropped then
				return "spell", ns.Loc(name)
			end
		end
		return "spell", ns.Loc(icon.options[1])
	end
	return nil
end

-- Sets up, places, shows or hides every click button to match the tiles. Out of combat only;
-- in combat it waits for the fight to end.
function HUD.ApplyClicks()
	if Locked() then
		clicksPending = true
		return
	end
	clicksPending = false
	local on = ns.db.hud.clickable and hud and hud:IsShown() and (mode == "live" or HUD.Held())
	local uiScale = UIParent:GetEffectiveScale()
	for _, row in ipairs(TILE_ROWS) do
		for _, icon in ipairs(tiles[row]) do
			local kind, value = ClickAction(icon)
			local f = icon.frame
			if on and kind and f:IsShown() then
				local b = ClickButton(icon)
				-- The full spot, whatever size the tile is drawn at right now.
				local x, y = f:GetCenter()
				local k = (f:GetEffectiveScale() or 1) / (uiScale or 1)
				local side = ns.db.hud.size * (icon.spot or 1) * ((f:GetParent() or hud):GetEffectiveScale() or 1)
					/ (uiScale or 1)
				b:ClearAllPoints()
				if x and y then
					b:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * k, y * k)
				end
				b:SetSize(side, side)
				b:SetAttribute("type", kind)
				b:SetAttribute(kind, value)
				b:Show()
			elseif clicks[icon] then
				clicks[icon]:Hide()
			end
		end
	end
end

-- -------------------------------------------------------------------- refresh

-- What the monster does, as small icons at the header's right end (out of combat only, so you
-- can plan the pull). Most urgent first, at most three. Hover for what it means.
local THREATS = {
	{ "noInterrupt", "Spell_Nature_EarthShock", L["Can't be interrupted"], L["Earth Shock won't stop its casts."], true },
	{ "fear", "Spell_Shadow_Possession", L["Fears"], L["Drop Tremor Totem before the pull."] },
	{ "poison", "Spell_Nature_NullifyPoison", L["Poisons"], L["Poison Cleansing Totem clears it."] },
	{ "disease", "Spell_Holy_NullifyDisease", L["Spreads disease"], L["Disease Cleansing Totem clears it."] },
	{ "heals", "Spell_Holy_Heal", L["Heals"], L["Save Earth Shock for the heal."] },
	{ "runner", "Ability_Rogue_Sprint", L["Runs when low"], L["Frost Shock or Earthbind keeps it from pulling more."] },
	{ "buff", "Spell_Nature_Purge", L["Buffs itself"], L["Purge it."] },
}
HUD.THREATS = THREATS
local THREAT_SIZE = 18

local function ThreatIcon(i)
	parts.threats = parts.threats or {}
	local f = parts.threats[i]
	if f then
		return f
	end
	f = CreateFrame("Frame", nil, hud)
	f:SetSize(THREAT_SIZE, THREAT_SIZE)
	f:SetPoint("TOPRIGHT", hud, "TOPRIGHT", -14 - (i - 1) * (THREAT_SIZE + 4), -9)
	f.tex = f:CreateTexture(nil, "ARTWORK")
	f.tex:SetAllPoints()
	f.tex:SetTexCoord(ns.ICON_CROP or 0.07, 1 - (ns.ICON_CROP or 0.07), ns.ICON_CROP or 0.07, 1 - (ns.ICON_CROP or 0.07))
	f:EnableMouse(true)
	f:SetScript("OnEnter", function(self)
		local tip = _G.GameTooltip
		if tip and self.what and ns.db.tooltips ~= false then
			tip:SetOwner(self, "ANCHOR_RIGHT")
			tip:SetText(self.what[3], 1, 0.82, 0)
			tip:AddLine(self.what[4], 0.9, 0.9, 0.9, true)
			tip:AddLine(L["From classic data and your fights. Forever may differ."], 0.6, 0.6, 0.6, true)
			tip:Show()
		end
	end)
	f:SetScript("OnLeave", function(self)
		ns.HideTip(self)
	end)
	parts.threats[i] = f
	return f
end

-- Shows the monster's threat icons; returns how many show.
local function RefreshThreats(profile, show)
	local n = 0
	show = show and not (ns.Spec and ns.Spec.Resto()) -- (no header as Restoration)
	local traits = show and profile and profile.traits
	if traits and ns.db.hud.threats ~= false then
		for _, th in ipairs(THREATS) do
			if traits[th[1]] and n < 3 then
				n = n + 1
				local f = ThreatIcon(n)
				f.what = th
				f.tex:SetTexture("Interface\\Icons\\" .. th[2])
				f.tex:SetDesaturated(th[5] == true)
				if th[5] then
					f.tex:SetVertexColor(1, 0.45, 0.45)
				else
					f.tex:SetVertexColor(1, 1, 1)
				end
				f:Show()
			end
		end
	end
	for i, f in ipairs(parts.threats or {}) do
		if i > n then
			f:Hide()
			f.what = nil
		end
	end
	return n
end
HUD.RefreshThreats = RefreshThreats

local HEAL_ICON = "Interface\\Icons\\Spell_Nature_MagicImmunity" -- Healing Wave

-- Header text and art for the matchup.
local function RefreshHeader(key, profile, target)
	local icon = parts.classIcon
	local healer = ns.Spec and ns.Spec.Resto()
	icon:SetShown(not healer)
	parts.title:SetShown(not healer)
	parts.plan:SetShown(not healer)
	if Matchup.HEAL[key] then
		icon:SetTexture(SpellTexture("Healing Wave") or HEAL_ICON)
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		parts.title:SetText(L["Restoration"])
		parts.title:SetTextColor(ClassColor("SHAMAN"))
	elseif not Matchup.MONSTER[key] and _G.CLASS_ICON_TCOORDS and _G.CLASS_ICON_TCOORDS[key] then
		if not pcall(icon.SetAtlas, icon, "classicon-" .. key:lower()) or not icon:GetAtlas() then
			local c = _G.CLASS_ICON_TCOORDS[key]
			icon:SetTexture(CLASS_ICONS)
			icon:SetTexCoord(c[1] + 0.012, c[2] - 0.012, c[3] + 0.012, c[4] - 0.012)
		else
			icon:SetTexCoord(0, 1, 0, 1)
		end
		local name = (target.class == key and target.className) or (key:sub(1, 1) .. key:sub(2):lower())
		parts.title:SetText(name)
		parts.title:SetTextColor(ClassColor(key))
	else
		icon:SetTexture(FIGHT_ICON)
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		parts.title:SetText(target.exists and target.name or L["Fight"])
		parts.title:SetTextColor(0.95, 0.85, 0.6)
	end
	parts.plan:SetText(profile.plan)
	parts.title:SetWidth(0)
	local used = parts.title:GetStringWidth()
	if type(used) == "number" and used > TITLE_MAX then
		parts.title:SetWidth(TITLE_MAX) -- a long monster name gives way to the plan
		used = TITLE_MAX
	end
	local threats = RefreshThreats(profile, Matchup.MONSTER[key] and not ns.InCombat() and target.exists)
	parts.plan:SetWidth(math.max(40, WIDTH - 14 - 24 - 8 - (type(used) == "number" and used or 80) - 10 - 14
		- threats * (THREAT_SIZE + 4)))
end

-- Fills a bar from the game's numbers (secret values are passed straight to the bar).
local function FillBar(bar, unit, power)
	if not Get(UnitExists, unit) then
		bar:SetMinMaxValues(0, 1)
		bar:SetValue(0)
		bar.text:SetText("")
		return
	end
	local max = power and Get(UnitPowerMax, unit, 0) or Get(UnitHealthMax, unit)
	local now = power and Get(UnitPower, unit, 0) or Get(UnitHealth, unit)
	if max ~= nil and now ~= nil then
		pcall(bar.SetMinMaxValues, bar, 0, max)
		pcall(bar.SetValue, bar, now)
	end
	if power then
		return
	end
	local pct
	if type(UnitHealthPercent) == "function" then
		local curve = _G.CurveConstants and _G.CurveConstants.ScaleTo100
		pct = Get(UnitHealthPercent, unit, true, curve)
	end
	if pct == nil and not ns.IsSecret(now) and not ns.IsSecret(max) and type(max) == "number" and max > 0 then
		pct = now / max * 100
	end
	local ok = pct ~= nil and pcall(bar.text.SetFormattedText, bar.text, "%.0f%%", pct)
	if not ok then
		bar.text:SetText("")
	end
end

-- Bars for you and the target.
local function RefreshBars(key)
	FillBar(parts.health, "player")
	FillBar(parts.mana, "player", true)
	FillBar(parts.target, "target")
	if Matchup.HEAL[key] then
		parts.target:SetStatusBarColor(0.2, 0.75, 0.3) -- healer mode: your target is who you heal
	elseif not Matchup.MONSTER[key] then
		parts.target:SetStatusBarColor(ClassColor(key))
	else
		parts.target:SetStatusBarColor(0.8, 0.2, 0.2)
	end
end

-- Marks every tile for the fight's advice: a totem tile gets its rank (1 = most important) or
-- sits out (off); an offense tile sits out when the current matchup does not use that spell.
-- A rank shows as a small number only where the spot no longer says it (after a target swap
-- in a fight, when tiles cannot move).
local function Mark(advice, profile)
	local rank, byElement = {}, {}
	for i, name in ipairs(advice) do
		rank[name] = i
		local element = Matchup.TOTEM_ELEMENT[name]
		if element and not byElement[element] then
			byElement[element] = i
		end
	end
	for _, icon in ipairs(tiles.totems) do
		local name = icon.options and icon.options[1]
		local element = name and rank[name] and Matchup.TOTEM_ELEMENT[name]
		if element then
			byElement[element] = nil -- the advised totem has a tile of its own
		end
	end
	for i, icon in ipairs(tiles.totems) do
		if icon.options then
			-- Mid-fight the tiles can't change, so a new target may want another totem of the same
			-- element than the tile holds (Grounding vs a caster, the tile still Grace of Air from
			-- the last pull). An empty slot still wants a totem: the tile keeps that element's rank
			-- instead of going grey (2026-12-11, Firegut Ogre Mage).
			icon.rank = rank[icon.options[1]]
			if not icon.rank and icon.element and byElement[icon.element] then
				icon.rank = byElement[icon.element]
				byElement[icon.element] = nil -- one tile per element stands in
			end
			-- A totem you have standing never fades out, advised or not: mid-fight the tiles
			-- can't change, so a new target's pick may have no tile (2026-12-11, Grace of
			-- Air went grey and small vs an Incendosaur until the fight ended).
			local standing = icon.element and Matchup.dropped[icon.element] == icon.options[1]
				and Matchup.TimeLeft(icon.element, icon.options[1]) ~= nil
			icon.off = icon.rank == nil and not standing
			icon.rankText:SetText(icon.rank and icon.rank ~= i and icon.rank or "")
		end
	end
	local want = {}
	for _, name in ipairs(profile.offense) do
		if type(name) == "string" then
			want[name] = true
		end
	end
	for _, icon in ipairs(tiles.offense) do
		if icon.spell then
			icon.off = not want[icon.spell]
		end
	end
end

local OFF_ALPHA = 0.28 -- a tile the current fight does not ask for (still clickable)

-- How visible a tile is while the fight doesn't ask for it: not at all in the live HUD
-- (2026-12-11: invisible until needed, in its spot, still clickable), faint in previews and while
-- unlocked so you can see the layout.
local function OffAlpha()
	if mode == "live" and ns.db.hud.hideOff ~= false then
		return 0
	end
	return OFF_ALPHA
end

-- Totem tiles: needed = bright + glow, standing = dim, not advised = faint. Glows go out in
-- rank order. Returns how many glows were used.
local function RefreshTotems(glows)
	local ranked = {}
	for _, icon in ipairs(tiles.totems) do
		if icon.element and icon.frame:IsShown() then
			Draw(icon, icon.off and OFF_SCALE or 1)
			if icon.off then
				icon:EndFlagMode()
				icon.frame:SetAlpha(OffAlpha())
				icon.icon:SetDesaturated(true)
				icon:Glow(false)
			else
				ranked[#ranked + 1] = icon
			end
		end
	end
	table.sort(ranked, function(a, b)
		return (a.rank or 9) < (b.rank or 9)
	end)
	-- A spare totem wins its element while it is the one to press or the one you put down (asked
	-- 2026-12-20: "grey out the main totem if an aux one is needed instead"). The main tile of that
	-- element then greys, with no glow.
	local spareWins = {}
	for _, icon in ipairs(ranked) do
		local name = icon.options[1]
		if icon.spot and icon.element and name then
			local pressed = nextUp and nextUp.kind == "totem" and nextUp.name == name
			if pressed or Matchup.dropped[icon.element] == name then
				spareWins[icon.element] = true
			end
		end
	end
	HUD.spareWins = spareWins -- (tests look)
	for _, icon in ipairs(ranked) do
		local name = icon.options[1]
		local mine = Matchup.dropped[icon.element] == name
		local filled = mine and Matchup.SlotFilled(icon.element) or false
		local canGlow = glows < MAX_GLOWS
		icon.outranked = nil
		if nextUp ~= nil then -- in a fight only the one thing to press glows
			canGlow = nextUp and nextUp.kind == "totem" and nextUp.name == name or false
		end
		if not icon.spot and spareWins[icon.element] and not mine then
			-- A spare of this element is needed instead: grey, quiet.
			icon.frame:SetAlpha(0.5)
			icon.glowFrame:SetAlpha(1)
			icon.icon:SetDesaturated(true)
			icon:Glow(false)
			icon.outranked = true -- (tests look)
		elseif ns.IsSecret(filled) then
			-- The game decides: dim and no glow while the totem stands.
			icon.frame:SetAlphaFromBoolean(filled, 0.4, 1)
			icon.glowFrame:SetAlphaFromBoolean(filled, 0, 1)
			icon.icon:SetDesaturated(icon.busy == true)
			canGlow = canGlow and not icon.busy
			icon:Glow(canGlow)
			glows = glows + (canGlow and 1 or 0)
		elseif filled then
			-- Standing: dim but in color, so it reads apart from the grey tiles that sit out
			-- (grey when you have walked out of its range).
			icon.frame:SetAlpha(0.45)
			icon.icon:SetDesaturated(icon.far == true or icon.busy == true)
			icon:Glow(false)
		elseif icon.busy then
			-- On its own cooldown (Grounding, Earthbind...): grey with the sweep, no glow.
			icon.frame:SetAlpha(1)
			icon.glowFrame:SetAlpha(1)
			icon.icon:SetDesaturated(true)
			icon:Glow(false)
		else
			icon.frame:SetAlpha(1)
			icon.glowFrame:SetAlpha(1)
			icon.icon:SetDesaturated(false)
			icon:Glow(canGlow)
			glows = glows + (canGlow and 1 or 0)
		end
	end
	return glows
end

-- Offense cues: Earth Shock glows while Stormstrike is on the target and Earth Shock is ready.
local function RefreshOffense(glows)
	local storm = ns.Detect.Storm()
	local stormOn = storm.state == "on"
	for _, icon in ipairs(tiles.offense) do
		if icon.spell and icon.frame:IsShown() then
			icon.frame:SetAlpha(icon.off and OffAlpha() or 1)
			Draw(icon, icon.off and OFF_SCALE or 1)
			if icon.off then
				icon:Glow(false)
			elseif nextUp ~= nil then -- in a fight only the one thing to press glows
				icon:Glow(nextUp and nextUp.kind == "spell" and nextUp.name == icon.spell or false)
			elseif icon.spell == "Earth Shock" then
				-- Only while you can actually press it: on cooldown it stays quiet even if the
				-- debuff still has its second charge (it lights up again when Earth Shock is back).
				local ready = not icon.icon:IsDesaturated()
				local on = stormOn and ready and glows < MAX_GLOWS
				icon:Glow(on)
				glows = glows + (on and 1 or 0)
			end
		end
	end
	return glows
end

-- True while the game says you are crowd controlled (the count is readable in combat on Forever).
local previewCC = false -- a preview shows you held (trinket lights up)
local function CrowdControlled()
	if previewCC then
		return true
	end
	local LoC = _G.C_LossOfControl
	local n = LoC and Get(LoC.GetActiveLossOfControlDataCount)
	return type(n) == "number" and not ns.IsSecret(n) and n > 0
end
HUD.CrowdControlled = CrowdControlled

-- Racials worth a press in a fight, the first one you know wins (Blood Fury, Berserking first).
local RACIALS = { "Blood Fury", "Berserking", "War Stomp", "Stoneform", "Will of the Forsaken", "Escape Artist",
	"Shadowmeld", "Perception", "Cannibalize" }
HUD.RACIALS = RACIALS

-- Your racial (our English name), or nil when you know none of them.
function HUD.Racial()
	for _, name in ipairs(RACIALS) do
		if Get(C_Spell.GetSpellTexture, ns.Loc(name)) ~= nil then
			return name
		end
	end
	return nil
end

-- The racial tile: bright with a soft glow when your target is an enemy player and it is ready,
-- quiet otherwise. Returns the glows used.
local function RefreshRacial(glows, target)
	for _, icon in ipairs(tiles.survival) do
		if icon.racial and icon.frame:IsShown() then
			local vsPlayer = target and target.exists and target.player and target.hostile and not target.dead
			local on = vsPlayer and not icon.busy and HUD.Ready(icon.spell) and glows < MAX_GLOWS and true or false
			icon.frame:SetAlpha(on and 1 or math.min(0.35, OffAlpha()))
			icon:Glow(on)
			icon.lit = on
			glows = glows + (on and 1 or 0)
		end
	end
	return glows
end

-- Survival cues: your trinket glows while you are stunned, feared or otherwise controlled.
local function RefreshSurvival(glows)
	local cc = CrowdControlled()
	for _, icon in ipairs(tiles.survival) do
		if icon.trinketSlot and icon.frame:IsShown() then
			local on = cc and icon.breaksCC ~= false and not icon.icon:IsDesaturated() and glows < MAX_GLOWS
			icon.frame:SetAlpha(on and 1 or 0.55) -- quiet until you need it
			icon:Glow(on)
			glows = glows + (on and 1 or 0)
		end
	end
	return glows
end

-- Seconds as the strip shows them: 27, or 4:40 from a minute up.
local function Clock(left)
	left = math.ceil(left)
	if left < 60 then
		return tostring(left)
	end
	return string.format("%d:%02d", math.floor(left / 60), left % 60)
end
HUD.Clock = Clock

-- Seconds left to show under a tile, or nil: a standing totem's time, a spell's own cooldown
-- (both timed from your casts, so they read in combat), or the trinket's cooldown.
local function TimeLeft(icon)
	local now = ns.Now()
	if icon.trinketSlot then
		local start, duration = Get(GetInventoryItemCooldown, "player", icon.trinketSlot)
		if type(start) == "number" and type(duration) == "number" and not ns.IsSecret(start)
			and not ns.IsSecret(duration) and duration > 1.5 then
			return start + duration - now
		end
		return nil
	end
	if icon.element then
		local name = icon.options and icon.options[1]
		local left = name and Matchup.TimeLeft(icon.element, name) or nil
		if left then
			return left
		end
		-- Not standing but cooling down (Grounding, Earthbind...): its cooldown, in plain white.
		if name and icon.busy then
			left = (cdUntil[name] or 0) - now
			return left > 0 and left or nil, true
		end
		return nil
	end
	if icon.spell and icon.busy then
		return (cdUntil[icon.spell] or 0) - now
	end
	return nil
end

-- Yards under a standing totem's strip, or nothing (name nil, setting off, position hidden).
local NEAR_CALL = 5 -- yards before Totemic Call's reach where the number turns orange
function HUD.ShowYards(icon, name)
	local R = ns.TotemRange
	local d = name and icon.element and R and ns.db.hud.yards ~= false and R.Distance(icon.element, name) or nil
	if not d then
		if icon.yardsShown then
			icon.yardsShown = nil
			icon.yardsText:SetText("")
		end
		return
	end
	local text = math.floor(d + 0.5) .. "y"
	if icon.yardsShown ~= text then
		icon.yardsShown = text
		icon.yardsText:SetText(text)
	end
	local limit = R.CallLimit()
	local tint = not limit and "plain" or (d >= limit and "past") or (d >= limit - NEAR_CALL and "near") or "plain"
	if icon.yardsTint ~= tint then
		icon.yardsTint = tint
		if tint == "past" then
			icon.yardsText:SetTextColor(1, 0.35, 0.3)
		elseif tint == "near" then
			icon.yardsText:SetTextColor(1, 0.7, 0.25)
		else
			icon.yardsText:SetTextColor(0.95, 0.95, 0.95)
		end
	end
	icon.yardsFont = icon.yardsFont or 9
	local size = icon.spot and 8 or 9
	if icon.yardsFont ~= size then
		icon.yardsFont = size
		icon.yardsText:SetFont(FONT, size, "OUTLINE")
	end
end

-- Writes the time strips (a few times a second while the panel is up).
function HUD.UpdateTimes()
	if not hud then
		return
	end
	local on = ns.db.hud.times ~= false and hud:IsShown()
	for _, row in ipairs(TILE_ROWS) do
		for _, icon in ipairs(tiles[row]) do
			local left, cooling
			-- Spare totems get the strip too once one is down or cooling (asked 2026-12-20: "put
			-- timers under the aux totems when they're used"); other spare tiles stay bare.
			if on and (not icon.spot or icon.row == "totems") and icon.frame:IsShown() then
				left, cooling = TimeLeft(icon)
			end
			if left and left > 0 then
				-- A half-size spare gets a smaller number so m:ss fits its narrow strip.
				local fontSize = icon.spot and 8 or 10
				if icon.timeFont ~= fontSize then
					icon.timeFont = fontSize
					icon.timeText:SetFont(FONT, fontSize, "OUTLINE")
				end
				local text = Clock(left)
				if icon.timeShown ~= text then
					icon.timeShown = text
					icon.timeText:SetText(text)
				end
				-- The element's color moves into the number while the strip is up, so the color
				-- line never runs through the text.
				local c = icon.element and ELEMENT_COLOR[icon.element]
				local tint = c and not cooling and icon.element or "plain"
				-- Walked out of your own totem: red number on a red plate, and the tile greys.
				local far = icon.element and ns.TotemRange
					and ns.TotemRange.Far(icon.element, icon.options and icon.options[1]) == true or false
				if far then
					tint = "far"
				end
				if icon.far ~= far then
					icon.far = far
					icon.icon:SetDesaturated(far or icon.busy == true)
					icon.plate:SetColorTexture(far and 0.4 or 0.03, far and 0.04 or 0.02, far and 0.04 or 0.06, 0.92)
				end
				if icon.timeTint ~= tint then
					icon.timeTint = tint
					if far then
						icon.timeText:SetTextColor(1, 0.35, 0.3)
					elseif c and not cooling then
						icon.timeText:SetTextColor(c[1] * 0.6 + 0.4, c[2] * 0.6 + 0.4, c[3] * 0.6 + 0.4)
					else
						icon.timeText:SetTextColor(0.95, 0.95, 0.95)
					end
				end
				icon.strip:Show()
				icon.pip:Hide()
				-- Where your position reads, the dots come from your distance, at once
				-- (2026-12-13: the game's buff dot lagged a second or two, since the buff only
				-- comes and goes on the totem's pulse). Elsewhere the game's buff dot stays.
				local name = icon.options and icon.options[1]
				local dist = icon.element and ns.TotemRange and ns.TotemRange.Far(icon.element, name)
				if ns.TotemRange then
					ns.TotemRange.GameDot(name, dist == nil)
				end
				icon.farDot:SetShown(dist == true or (dist == nil and icon.element ~= nil and ns.TotemRange ~= nil
					and ns.TotemRange.Tracks(name)) or false)
				icon.nearDot:SetShown(dist == false and not cooling or false)
				HUD.ShowYards(icon, not cooling and name or nil)
			elseif icon.strip then
				icon.timeShown = nil
				icon.far = nil
				HUD.ShowYards(icon, nil)
				icon.strip:Hide()
				icon.nearDot:Hide()
				icon.pip:SetShown(icon.wantPip and icon.frame:IsShown() or false)
			end
			-- The strip carries the number, so the game's own countdown stays off the art.
			if icon.numbersOff ~= on then
				icon.numbersOff = on
				icon.cooldown:SetHideCountdownNumbers(on)
			end
		end
	end
end

-- Cooldowns on every tile (on cooldown events and layout, not every tick).
function HUD.RefreshCooldowns()
	if not hud or not hud:IsShown() then
		return
	end
	for _, row in ipairs({ "totems", "offense", "fire", "survival" }) do
		for _, icon in ipairs(tiles[row]) do
			if icon.frame:IsShown() then
				RefreshCooldown(icon)
			end
		end
	end
	HUD.UpdateTimes()
end

local pullUntil = 0 -- GetTime until which a pull keeps the panel up out of combat

-- Should the panel be up right now?
local function Wanted(combat, target)
	local db = ns.db.hud
	if not (ns.db.enabled and db.enabled) then
		return false
	end
	if combat then
		return true
	end
	if db.showOnPull ~= false and ns.Now() < pullUntil and target.exists and target.hostile then
		return true -- you have started an attack spell on it: the fight is about to start
	end
	if Matchup.Incoming() then
		return true -- an enemy player has you targeted
	end
	-- Any enemy you target (2026-12-11: see what to drop before you engage), not critters or corpses.
	-- As Restoration also the enemy your focus targets (2026-12-19: "come up when the target
	-- targets, not when I start acting"), within the same "follow your focus's target" setting.
	if db.showOnTarget == false then
		return false
	end
	if ns.Spec.Resto() then
		return Matchup.HealerEnemy(target) ~= nil
	end
	return target.exists and target.hostile and not target.dead and not target.critter and true or false
end

-- True while the panel is wanted up (a fight, a pull, or an enemy targeted), test aside.
function HUD.Up()
	if not (ns.db and hud) then
		return false
	end
	return Wanted(ns.InCombat(), Matchup.ReadTarget())
end

-- You start casting a harmful spell at something you can attack (Lightning Bolt at a bear):
-- the panel comes up for the pull without waiting for combat.
local PULL_CAST, PULL_AFTER = 8, 3 -- seconds held from the cast's start / after it ends
local function Pull(seconds)
	return function(_, unit, _, spellID)
		if unit ~= "player" or ns.InCombat() then
			return
		end
		if seconds == PULL_CAST then
			local harmful = not ns.IsSecret(spellID) and C_Spell and Get(C_Spell.IsSpellHarmful, spellID)
			if harmful ~= true or Get(UnitCanAttack, "player", "target") ~= true
				or Get(UnitIsDead, "target") == true then
				return
			end
			pullUntil = ns.Now() + seconds
		elseif pullUntil > 0 then
			pullUntil = math.min(pullUntil, ns.Now() + seconds)
		end
		if ns.Refresh then
			ns.Refresh()
		end
	end
end
-- True while a pull holds the panel up.
function HUD.Pulling()
	return ns.Now() < pullUntil
end
ns.On("UNIT_SPELLCAST_START", Pull(PULL_CAST))
ns.On("UNIT_SPELLCAST_STOP", Pull(PULL_AFTER))
ns.On("UNIT_SPELLCAST_INTERRUPTED", Pull(0))
ns.On("PLAYER_TARGET_CHANGED", function()
	pullUntil = 0
end)

local function FadeIn()
	parts.fadeOut:Stop()
	if not hud:IsShown() then
		hud:SetAlpha(0)
		hud:Show()
		parts.fadeIn:Play()
	elseif not parts.fadeIn:IsPlaying() then
		-- A fade in cut short by a fade out, then that cut short too (target, untarget, target
		-- again quickly) left the panel shown at alpha 0 for the whole fight (2026-12-12).
		hud:SetAlpha(1)
	end
end

local function FadeOut()
	if hud:IsShown() and not parts.fadeOut:IsPlaying() then
		parts.fadeIn:Stop()
		parts.fadeOut:Play()
	end
end

-- Re-checks the whole panel. Called from the display ticker and on events.
function HUD.Refresh(combat)
	if not ns.db then
		return
	end
	Build()
	if mode == "unlocked" then
		return
	end
	if mode == "test" then
		if ns.Now() < testUntil then
			return
		end
		mode = "live"
		current.key, current.sig = nil, nil
		hud:Hide()
	end
	local profile, key, target = Matchup.Current()
	Matchup.Note(target, combat)
	-- Worked out even while the HUD is hidden: the four-totems button reads it (2026-12-17: a
	-- totem your party covers stayed in its rotation because the advice was stale).
	local advice = Matchup.Advice(key, Known, profile)
	HUD.advice = advice -- your totems in the recommended order
	if not Wanted(combat, target) then
		nextUp = nil
		FadeOut()
		if not Locked() then
			HUD.ApplyClicks()
		end
		return
	end
	-- Spots and clicks hold for a fight (the game locks clickable buttons in combat); what is
	-- lit, dimmed and ranked follows the fight. Without clicks the tiles simply re-sort.
	-- The full grid (spare tiles for every totem and shock) only when an enemy player is in the
	-- fight: against monsters your four totems and your shocks are all you need.
	-- Also when the fight starts without a live enemy targeted (jumped by a rogue right after the
	-- last fight, 2026-12-11): who it is can't be known yet, and the grid can't grow later.
	local engaged = target.exists and target.hostile and not target.dead
	local armed = ns.db.hud.clickable and (combat or fighting)
		and (ns.db.spareGroup.everyFight ~= false or not Matchup.MONSTER[key]
			or next(Matchup.RosterClasses()) ~= nil or not engaged) and true or false
	local frozen = ns.db.hud.clickable and Locked() and current.key ~= nil
	if not frozen then
		local sig = key .. (armed and "+" or "-") .. table.concat(advice, ",")
			.. ((profile and (profile.immune or profile.traits)) and ("!" .. table.concat(profile.offense, ",")) or "")
		if sig ~= current.sig then
			current.key, current.profile, current.sig, current.armed = key, profile, sig, armed
			Layout(profile, advice, armed)
			clicksPending = true
		end
	end
	Mark(advice, profile)
	local wasShown = hud:IsShown()
	FadeIn()
	if clicksPending or not wasShown then
		HUD.ApplyClicks()
	end
	RefreshHeader(key, profile, target)
	-- "+2": other enemies this fight whose totem needs are counted too.
	local others = 0
	for guid in pairs(Matchup.roster) do
		if guid ~= target.guid then
			others = others + 1
		end
	end
	local title = parts.title:GetText()
	if others > 0 and type(title) == "string" and not ns.versus then
		parts.title:SetText(title .. "  |cff999999+" .. others .. "|r")
	end
	RefreshBars(key)
	RefreshBusy()
	nextUp = nil
	local glows = RefreshSurvival(0)
	if combat then
		-- One glow in a fight: your trinket while you are held, else the next thing to press.
		nextUp = glows > 0 and { kind = "trinket" } or Priority(profile, advice, target)
	end
	glows = RefreshOffense(glows) -- the shock cue first: missing totems must not use up its glow
	glows = RefreshRacial(glows, target)
	RefreshTotems(glows)
end

-- True while the panel is up and showing a totem row (the loose totem popups step aside then).
function HUD.OwnsTotems()
	return hud ~= nil and hud:IsShown() and ns.db.hud.enabled and true or false
end

-- Re-lays out the current matchup (spells learned, keybinds changed, size changed).
function HUD.Relayout()
	if hud and current.key and current.profile and not (ns.db.hud.clickable and Locked()) then
		-- Picks may have changed; a monster keeps what it does (its threats, immunities).
		if Matchup.MONSTER[current.key] or Matchup.HEAL[current.key] -- (a healer's totems follow the target)
			or Matchup.InBattleground() then
			current.profile = select(1, Matchup.Current()) or current.profile
		else
			current.profile = Matchup.Profile(current.key) or current.profile
		end
		local advice = Matchup.Advice(current.key, Known, current.profile)
		current.sig = nil -- the next refresh settles the layout for the live fight
		Layout(current.profile, advice, current.armed)
		Mark(advice, current.profile)
		HUD.ApplyClicks()
	end
end
HUD.KeybindsChanged = HUD.Relayout

-- A preview against a class (default Rogue) for a few seconds.
local HELD = 1e9 -- a preview that stays until ended

-- True while a preview is held up (/panic vs, Matchups page) until Test or /panic clear.
function HUD.Held()
	return mode == "test" and testUntil - ns.Now() > HELD / 2
end

-- Ends a preview now and goes back to the live HUD.
-- Takes back everything a scene preview faked (standing totems, enemies, cooldowns, being held).
local function ClearScene()
	if not sceneFakes then
		return
	end
	Matchup.preview = nil
	for element, name in pairs(sceneFakes.dropped) do
		Matchup.dropped[element] = name or nil
	end
	for guid in pairs(sceneFakes.roster) do
		Matchup.roster[guid] = nil
	end
	for name in pairs(sceneFakes.cooling) do
		cdUntil[name] = nil
	end
	previewCC = false
	sceneFakes = nil
end

function HUD.EndPreview()
	ClearScene()
	if mode == "test" then
		testUntil = 0
		HUD.Refresh(ns.InCombat())
	end
end

-- Shows the HUD for a class. seconds: how long, or nil to hold it until HUD.EndPreview.
-- Shows the panel as it looks in a fight, without one. classFile: the matchup (default Rogue).
-- scene (optional, see Display.SCENES): what to fake: grid (the full fight grid), roster (enemy
-- classes in the fight), name (target name), glow ({ kind, name }: the one thing that glows),
-- standing (seconds left per totem pick, by rank), far (rank of the totem you walked out of),
-- cooling (spell -> seconds of cooldown left), cc (you are held). It stays up until ended.
function HUD.Preview(seconds, classFile, scene)
	Build()
	ClearScene()
	scene = scene or {}
	mode = "test"
	testUntil = ns.Now() + (seconds or HELD)
	-- No pick: a Rogue, or your party's healer matchup as Restoration.
	local key = scene.key or classFile or ns.versus or (ns.Spec.Resto() and Matchup.HealKey()) or "ROGUE"
	if not Matchup.PROFILES[key] then
		key = "ROGUE"
	end
	sceneFakes = { dropped = {}, roster = {}, cooling = {} }
	for i, class in ipairs(scene.roster or {}) do
		local guid = "Preview-" .. i
		Matchup.roster[guid] = { class = class, seen = ns.Now() + HELD }
		sceneFakes.roster[guid] = true
	end
	local profile = Matchup.Profile(key)
	if scene.traits then -- what the monster does, as if read from the list
		profile = Matchup.ForTraits(profile, nil, scene.traits)
	end
	local picks
	if scene.roster or scene.grid then
		picks = Matchup.Advice(key, Known)
	else
		picks = {}
		for _, pick in ipairs(profile.totems) do
			picks[#picks + 1] = Matchup.Pick(pick, Known) -- nil when you lack it and its stand-ins
		end
	end
	-- Totems you "dropped": standing, with time left, maybe one you walked out of.
	if scene.standing then
		Matchup.preview = {}
		for rank, left in pairs(scene.standing) do
			local name = picks[rank]
			local element = name and Matchup.TOTEM_ELEMENT[name]
			if element then
				sceneFakes.dropped[element] = Matchup.dropped[element] or false
				Matchup.dropped[element] = name
				Matchup.preview[element] = { name = name, left = left, far = scene.far == rank }
			end
		end
	end
	previewCC = scene.cc == true
	current.key, current.profile, current.sig, current.armed = key, profile, nil, scene.grid == true
	Layout(profile, picks, scene.grid == true)
	Mark(picks, profile)
	parts.fadeOut:Stop()
	hud:SetAlpha(1)
	hud:Show()
	RefreshHeader(key, profile, { exists = scene.name ~= nil, name = scene.name })
	RefreshBars(key)
	nextUp = nil
	if scene.glow then -- a fight: exactly one thing glows
		nextUp = scene.glow.kind and scene.glow or false
		if scene.glow.kind == "totem" and not scene.glow.name then
			nextUp = { kind = "totem", name = picks[1] }
		end
	end
	local glows = RefreshSurvival(0)
	glows = RefreshOffense(glows) -- the shock cue first: missing totems must not use up its glow
	RefreshTotems(glows)
	-- Cooldowns the scene puts you on.
	local now = ns.Now()
	for name, left in pairs(scene.cooling or {}) do
		cdUntil[name] = now + left
		sceneFakes.cooling[name] = true
		for _, icon in ipairs(tiles.totems) do
			if icon.element and TileSpell(icon) == name and icon.frame:IsShown() then
				icon.busy = true
				icon.icon:SetDesaturated(true)
				icon.cooldown:SetCooldown(now, left)
				icon:Glow(false)
			end
		end
		for _, icon in ipairs(tiles.offense) do
			if icon.spell == name and icon.frame:IsShown() then
				icon.busy = true
				icon.icon:SetDesaturated(true)
				icon.cooldown:SetCooldown(now, left)
				icon:Glow(false)
			end
		end
	end
	HUD.UpdateTimes()
	HUD.ApplyClicks() -- no clicks on a timed preview; a held one clicks like live
end

-- Unlocks the panel for dragging (true) or locks it (false).
function HUD.SetUnlocked(unlocked)
	Build()
	hud:SetMovable(true)
	hud:EnableMouse(unlocked)
	if unlocked then
		HUD.Preview(1e9, nil, { grid = true }) -- spares show, to place their group
		mode = "unlocked"
		hud:RegisterForDrag("LeftButton")
		hud:SetScript("OnDragStart", hud.StartMoving)
		hud:SetScript("OnDragStop", function(f)
			f:StopMovingOrSizing()
			ns.Snap(f)
			Kit.SavePoint(ns.db.hud, f, "point")
		end)
		local g = parts.group
		g:EnableMouse(HUD.TotemGroup())
		parts.groupHandle:SetShown(HUD.TotemGroup())
		-- Grab the group anywhere, the totem icons too (2026-12-11).
		for _, icon in ipairs(tiles.totems) do
			local f = icon.frame
			f:EnableMouse(HUD.TotemGroup())
			f:RegisterForDrag("LeftButton")
			f:SetScript("OnDragStart", function()
				local spare = icon.spareIndex and HUD.SpareGroup()
				local which = spare and parts.spares or g
				which:StartMoving()
			end)
			f:SetScript("OnDragStop", function()
				local spare = icon.spareIndex and HUD.SpareGroup()
				local which = spare and parts.spares or g
				which:StopMovingOrSizing()
				ns.Snap(which)
				Kit.SavePoint(spare and ns.db.spareGroup or ns.db.totemGroup, which, "point")
			end)
		end
		local sp = parts.spares
		sp:EnableMouse(HUD.SpareGroup())
		parts.sparesHandle:SetShown(HUD.SpareGroup())
		parts.sparesHint:SetShown(HUD.SpareGroup())
		sp:SetFrameLevel(hud:GetFrameLevel() + 20)
		sp:RegisterForDrag("LeftButton")
		sp:SetScript("OnDragStart", sp.StartMoving)
		sp:SetScript("OnDragStop", function(f)
			f:StopMovingOrSizing()
			ns.Snap(f)
			Kit.SavePoint(ns.db.spareGroup, f, "point")
		end)
		parts.groupHint:SetShown(HUD.TotemGroup())
		g:SetFrameLevel(hud:GetFrameLevel() + 20)
		g:RegisterForDrag("LeftButton")
		g:SetScript("OnDragStart", g.StartMoving)
		g:SetScript("OnDragStop", function(f)
			f:StopMovingOrSizing()
			ns.Snap(f)
			Kit.SavePoint(ns.db.totemGroup, f, "point")
		end)
	else
		mode = "live"
		current.key, current.sig = nil, nil
		hud:SetScript("OnDragStart", nil)
		hud:SetScript("OnDragStop", nil)
		parts.group:EnableMouse(false)
		parts.groupHandle:Hide()
		parts.groupHint:Hide()
		parts.spares:EnableMouse(false)
		parts.sparesHandle:Hide()
		parts.sparesHint:Hide()
		parts.spares:SetScript("OnDragStart", nil)
		parts.spares:SetScript("OnDragStop", nil)
		for _, icon in ipairs(tiles.totems) do
			icon.frame:SetScript("OnDragStart", nil)
			icon.frame:SetScript("OnDragStop", nil)
			icon:SetMovable(false) -- back to hover only (tooltips), clicks pass through
		end
		parts.group:SetScript("OnDragStart", nil)
		parts.group:SetScript("OnDragStop", nil)
		hud:Hide()
	end
	HUD.ApplyClicks()
end

-- Back to the default spot.
function HUD.ResetSpot()
	ns.db.hud.point = nil
	ns.db.totemGroup.point = nil
	ns.db.spareGroup.point = nil
	HUD.Place()
	HUD.PlaceGroup()
	HUD.PlaceSpares()
end

-- A fight is starting: the last moment to set up the click buttons for it.
ns.On("PLAYER_REGEN_DISABLED", function()
	fighting = true
	if ns.db and hud then
		if HUD.Held() then
			testUntil = 0 -- a fight ends a held preview: the live HUD takes over
		end
		HUD.Refresh(true)
		HUD.ApplyClicks()
	end
end)
ns.On("PLAYER_REGEN_ENABLED", function()
	fighting = false
	applied = {}
	nextUp = nil
	if ns.db and hud then
		HUD.Refresh(false)
		HUD.ApplyClicks()
	end
end)

ns.On("SPELL_UPDATE_COOLDOWN", HUD.RefreshCooldowns)
ns.On("BAG_UPDATE_COOLDOWN", HUD.RefreshCooldowns)
ns.On("PLAYER_EQUIPMENT_CHANGED", HUD.Relayout)
ns.On("SPELLS_CHANGED", HUD.Relayout)
ns.On("PLAYER_TARGET_CHANGED", function()
	if ns.db then
		HUD.Refresh(ns.InCombat())
	end
end)
-- Your focus, or what it targets, changed (the healer's totems can follow it).
ns.On("PLAYER_FOCUS_CHANGED", function()
	Matchup.RememberTank()
	if ns.db then
		HUD.Refresh(ns.InCombat())
	end
end)
ns.On("UNIT_TARGET", function(_, unit)
	if (unit == "focus" or (type(unit) == "string" and unit:match("^party%d$"))) and ns.db and ns.Spec.Resto() then
		HUD.Refresh(ns.InCombat())
	end
end)
