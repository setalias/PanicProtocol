-- The fight recorder: keeps your last fights as short timelines, so a fight can be looked at
-- afterwards. Nothing goes to chat and nothing leaves your computer: the text sits in this
-- addon's saved settings. /panic fights shows it, /panic fights off stops it, clear empties it.
--
-- One fight is one text: who, where and which version, then in order with the seconds into the
-- fight: your casts, what hit you and your target, loss of control, your death, and a "now" line
-- each time your upkeep, target, range or the glowing button changed. The game hides health and
-- damage numbers in a fight, so those are not in it.
--
-- Small on purpose: fights with an enemy player and the others have their own short lists, and a
-- long fight keeps its last part. All lists full of long fights stay near 110 KB.

local _, ns = ...
local D = ns.Describe

local Recorder = {}
ns.Recorder = Recorder

local MAX_PLAYER_FIGHTS = 10
local MAX_OTHER_FIGHTS = 4
local MAX_CHARS = 8000 -- one fight's timeline
local SHORTEST = 3 -- seconds: a shorter fight with no player in it is not kept
local OPENER = 5 -- seconds before the fight whose casts still belong to it

local fight -- the running fight: { start, lines, chars, dropped, player, now, head }
local ticker
local before = {} -- your casts just before a fight: { at, text }

-- A value for the timeline: names without quotes, "?" for what the game hides.
local function Show(v)
	if ns.IsSecret(v) then
		return "?"
	end
	if type(v) == "string" then
		return ns.Kit.PlainText(v)
	end
	return D(v)
end

-- The first result of fn(...), or nil when it is missing or fails.
local function Read(fn, ...)
	local ok, v = ns.Try(fn, ...)
	if ok then
		return v
	end
	return nil
end

-- Adds a line at a time into the fight. Too long: the oldest lines go, the end matters most.
local function Line(text, at)
	if not fight then
		return
	end
	local line = string.format("%+.1fs ", (at or ns.Now()) - fight.start) .. text
	local lines = fight.lines
	lines[#lines + 1] = line
	fight.chars = fight.chars + #line + 1
	while fight.chars > MAX_CHARS do
		fight.chars = fight.chars - #lines[1] - 1
		table.remove(lines, 1)
		fight.dropped = fight.dropped + 1
	end
end

-- "ready, no mana, out of range" for a spell you know; nil when you do not know it.
local function Spell(name, usable)
	local bits = { ns.HUD.Ready(name) and "ready" or "cooling" }
	if usable == false then
		bits[#bits + 1] = "not usable"
	end
	local near = Read(C_Spell and C_Spell.IsSpellInRange, ns.Loc(name), "target")
	if not ns.IsSecret(near) and near == false then
		bits[#bits + 1] = "out of range"
	end
	return name .. " " .. table.concat(bits, "/")
end

-- The Paladin's side: seal, aura and blessing, the strikes and the one that glows.
local function PaladinNow(parts)
	local P = ns.Paladin
	for _, kind in ipairs({ "seal", "aura", "blessing" }) do
		local b = P.Up(kind)
		parts[#parts + 1] = kind .. ": " .. (b and Show(b.name) or "none")
	end
	for _, list in ipairs({ P.STRIP, P.RESCUE }) do
		for _, name in ipairs(list) do
			if P.Known(name) then
				parts[#parts + 1] = Spell(name, not P.Unusable(name))
			end
		end
	end
	parts[#parts + 1] = "glows: " .. (P.NextPress() or "nothing")
end

-- The Shaman's side: shield, totems standing, the shock and strike, and what glows.
local function ShamanNow(parts)
	local shield = ns.Detect.Shield()
	parts[#parts + 1] = "mode: " .. Show(ns.Spec.Mode())
	parts[#parts + 1] = "shield: " .. Show(shield.state) .. " " .. Show(shield.key)
	local totems = {}
	for _, element in ipairs({ "earth", "fire", "water", "air" }) do
		local p = ns.Matchup.placed[element]
		if p and not p.gone and ns.Matchup.dropped[element] then
			totems[#totems + 1] = Show(ns.Matchup.dropped[element])
		end
	end
	parts[#parts + 1] = "totems: " .. (#totems > 0 and table.concat(totems, ", ") or "none")
	for _, name in ipairs({ "Stormstrike", "Earth Shock" }) do
		if ns.Spells.Info(name) then
			parts[#parts + 1] = Spell(name)
		end
	end
	local nextUp = ns.HUD.NextUp()
	parts[#parts + 1] = "glows: " .. (nextUp and Show(nextUp.name or nextUp.kind) or "nothing")
end

-- Who your target is: name, class and level.
local function Target()
	if Read(UnitExists, "target") ~= true then
		return "none"
	end
	local ok, _, class = ns.Try(UnitClass, "target")
	return Show(Read(UnitName, "target")) .. (Read(UnitIsPlayer, "target") == true and " (player " or " (")
		.. (ok and Show(class) or "?") .. " " .. Show(Read(_G.UnitLevel, "target")) .. ")"
end

-- Writes a "now" line when something in it changed, and notes an enemy player in the fight.
local function Look()
	if not fight then
		return
	end
	if not fight.player and ns.Matchup.PlayerInFight() then
		fight.player = true
	end
	local parts = { "target: " .. Target() }
	local ok, err = pcall(ns.IsPaladin() and PaladinNow or ShamanNow, parts)
	if not ok then
		parts[#parts + 1] = "ERROR " .. ns.Kit.PlainText(tostring(err)):sub(1, 120)
	end
	local text = table.concat(parts, "; ")
	if text ~= fight.now then
		fight.now = text
		Line("now " .. text)
	end
end

-- Adds a text to a list (newest last), dropping the oldest above max.
local function Push(list, text, max)
	list[#list + 1] = text
	while #list > max do
		table.remove(list, 1)
	end
end

-- The fight is over: its text goes to the saved lists.
local function Finish(why)
	if ticker then
		ticker:Cancel()
		ticker = nil
	end
	if not fight then
		return
	end
	local length = ns.Now() - fight.start
	if fight.player or length >= SHORTEST then
		Line(why)
		local store = ns.db.fights
		Push(fight.player and store.players or store.others,
			fight.head .. string.format("  %.0f s", length) .. (fight.player and "  with an enemy player" or "")
			.. (fight.dropped > 0 and ("\n(" .. fight.dropped .. " earlier lines left out)") or "")
			.. "\n" .. table.concat(fight.lines, "\n"),
			fight.player and MAX_PLAYER_FIGHTS or MAX_OTHER_FIGHTS)
	end
	fight = nil
end

-- A fight starts: its head line, the casts that opened it, and the first look.
local function Start()
	Finish("cut short")
	if not ns.db.fights.enabled then
		return
	end
	local ok, _, class = ns.Try(UnitClass, "player")
	fight = { start = ns.Now(), lines = {}, chars = 0, dropped = 0,
		head = "=== " .. date("%Y-%m-%d %H:%M:%S") .. "  " .. (ok and Show(class) or "?") .. " "
			.. Show(Read(_G.UnitLevel, "player")) .. "  " .. Show(Read(_G.GetRealZoneText)) .. "  "
			.. ns.Kit.Version(ns.ADDON) }
	for _, cast in ipairs(before) do
		if fight.start - cast.at <= OPENER then
			Line(cast.text, cast.at)
		end
	end
	before = {}
	Look()
	if C_Timer and C_Timer.NewTicker then
		ticker = C_Timer.NewTicker(1, Look)
	end
end

-- All kept fights as one text, newest first, the ones with players on top.
function Recorder.Text()
	local out = {}
	for _, list in ipairs({ ns.db.fights.players, ns.db.fights.others }) do
		for i = #list, 1, -1 do
			out[#out + 1] = list[i]
		end
	end
	return #out > 0 and table.concat(out, "\n\n") or "(empty)"
end

-- Empties both lists.
function Recorder.Clear()
	ns.db.fights.players, ns.db.fights.others = {}, {}
end

-- ------------------------------------------------------------------- events

ns.OnAwake("PLAYER_REGEN_DISABLED", function()
	if ns.db then
		Start()
	end
end)

ns.OnAwake("PLAYER_REGEN_ENABLED", function()
	Finish("fight over")
end)

-- (a /reload or logout in the middle of a fight: keep what there is)
ns.OnAwake("PLAYER_LOGOUT", function()
	Finish("logged out or reloaded")
end)

ns.OnAwake("PLAYER_DEAD", function()
	Line("YOU DIED")
end)

ns.OnAwake("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
	if unit ~= "player" then
		return
	end
	local name = Read(C_Spell and C_Spell.GetSpellName, spellID)
	local text = "cast " .. (name ~= nil and Show(name) or "?") .. " (" .. Show(spellID) .. ")"
	if fight then
		Line(text)
	else
		Push(before, { at = ns.Now(), text = text }, 3)
	end
end)

ns.OnAwake("UNIT_SPELLCAST_INTERRUPTED", function(_, unit)
	if unit == "player" or unit == "target" then
		Line((unit == "player" and "your" or "target's") .. " cast was cut off")
	end
end)

ns.OnAwake("UNIT_SPELLCAST_START", function(_, unit, _, spellID)
	if fight and unit == "target" then
		local name = Read(C_Spell and C_Spell.GetSpellName, spellID)
		Line("target starts " .. (name ~= nil and Show(name) or "a cast"))
	end
end)

ns.OnAwake("LOSS_OF_CONTROL_ADDED", function(_, unit)
	if fight and (unit == nil or (not ns.IsSecret(unit) and unit == "player")) then
		Line("YOU LOST CONTROL")
	end
end)

ns.OnAwake("UNIT_COMBAT", function(_, unit, action, extra, amount, school)
	if not fight or ns.IsSecret(unit) or (unit ~= "player" and unit ~= "target") then
		return
	end
	local parts = { unit == "player" and "on you:" or "on target:", Show(action) }
	if ns.IsSecret(extra) or (extra ~= nil and extra ~= "") then
		parts[#parts + 1] = Show(extra)
	end
	if ns.Num(amount) and amount > 0 then
		parts[#parts + 1] = tostring(amount)
	end
	parts[#parts + 1] = "school " .. Show(school)
	Line(table.concat(parts, " "))
end)
