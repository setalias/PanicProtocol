-- The probe: records what WoW: Forever lets an addon read, out of combat and in combat, so we
-- can decide what the helper can rely on. Nothing goes to chat. Reports are kept in saved
-- variables and shown in a copyable window with /panic probe.
--
-- When it runs (while db.probe.enabled):
--   * a snapshot out of combat, 3 seconds after login and on /panic probe now
--   * in each fight: 1.5 s after combat starts and every 6 s after (at most 4 per fight)
--   * an event tally for each fight (which events fired and whether their data was readable),
--     with your casts in order and when each one landed, and what hit you
-- It runs on both classes; a Paladin's snapshots read the Paladin's pieces.
-- A fight with an enemy player in it moves to its own list (db.probe.playerReports) when it ends,
-- so the monster fights after it never push it out (2026-12-23).

local _, ns = ...
local Spells = ns.Spells
local D = ns.Describe

local Probe = {}
ns.Probe = Probe

local MAX_REPORTS = 12
local PER_FIGHT = 4
local PER_PLAYER_FIGHT = 10 -- the first minute
local MAX_PLAYER_REPORTS = 36 -- three long fights or more
local MAX_TIMELINE = 80 -- casts

-- -------------------------------------------------------------------- snapshot pieces

-- Appends "label = value" lines.
local function Add(lines, label, ...)
	local parts = {}
	for i = 1, select("#", ...) do
		parts[#parts + 1] = D((select(i, ...)))
	end
	lines[#lines + 1] = "  " .. label .. " = " .. table.concat(parts, ", ")
end

-- Count and table of all values (keeps nils in place).
local function Pack(...)
	return select("#", ...), { ... }
end

-- Calls a function by path ("C_Secrets.HasSecretRestrictions") and records what it returned.
local function Call(lines, label, fn, ...)
	if type(fn) ~= "function" then
		lines[#lines + 1] = "  " .. label .. " = (no such function)"
		return
	end
	local n, results = Pack(pcall(fn, ...))
	if not results[1] then
		lines[#lines + 1] = "  " .. label .. " = ERROR " .. ns.Kit.PlainText(tostring(results[2])):sub(1, 120)
		return
	end
	if n == 1 then
		lines[#lines + 1] = "  " .. label .. " = (nothing)"
		return
	end
	Add(lines, label, unpack(results, 2, n))
end

-- The result of a guarded call, or an error note for the report.
local function Res(ok, value)
	if ok then
		return value
	end
	return "ERR " .. tostring(value)
end

-- Records the readable fields of an aura table.
local function AuraFields(lines, label, aura)
	if type(aura) ~= "table" then
		Add(lines, label, aura)
		return
	end
	local fields = { "name", "spellId", "auraInstanceID", "applications", "duration", "expirationTime", "sourceUnit",
		"isFromPlayerOrPlayerPet", "icon" }
	local parts = {}
	for _, f in ipairs(fields) do
		local ok, v = pcall(function()
			return aura[f]
		end)
		parts[#parts + 1] = f .. "=" .. (ok and D(v) or "ERR")
	end
	lines[#lines + 1] = "  " .. label .. " = table{" .. table.concat(parts, " ") .. "}"
end

-- Client facts and the game's own secrecy switches.
local function Client(lines)
	lines[#lines + 1] = "[client]"
	Call(lines, "GetBuildInfo", GetBuildInfo)
	Call(lines, "InCombatLockdown", InCombatLockdown)
	Call(lines, "UnitAffectingCombat(player)", UnitAffectingCombat, "player")
	local S = C_Secrets or {}
	Call(lines, "C_Secrets.HasSecretRestrictions", S.HasSecretRestrictions)
	Call(lines, "C_Secrets.ShouldAurasBeSecret", S.ShouldAurasBeSecret)
	Call(lines, "C_Secrets.ShouldCooldownsBeSecret", S.ShouldCooldownsBeSecret)
	Call(lines, "C_CombatLog.IsCombatLogRestricted", C_CombatLog and C_CombatLog.IsCombatLogRestricted)
	Add(lines, "CombatLogGetCurrentEventInfo exists", type(CombatLogGetCurrentEventInfo) == "function")
	Call(lines, "GetSpecialization", GetSpecialization)
	Call(lines, "GetActiveTalentGroup", GetActiveTalentGroup)
end

-- Each spell: known ID, icon, and what C_Secrets says about its aura, cast and cooldown.
local function SpellFacts(lines)
	lines[#lines + 1] = "[spells]"
	local S = C_Secrets or {}
	for _, key in ipairs({ "water", "lightning", "earthShield", "stormstrike", "earthShock", "flameShock",
		"frostShock" }) do
		local id = Spells.ID(key)
		lines[#lines + 1] = "  " .. Spells.Name(key) .. ": id=" .. D(id) .. " icon=" .. D(Spells.Icon(key))
		if id then
			Call(lines, "    auraSecret", S.ShouldSpellAuraBeSecret, id)
			Call(lines, "    auraSecrecy", S.GetSpellAuraSecrecy, id)
			Call(lines, "    castSecrecy", S.GetSpellCastSecrecy, id)
			Call(lines, "    cooldownSecret", S.ShouldSpellCooldownBeSecret, id)
			local ok, cd = ns.Try(C_Spell and C_Spell.GetSpellCooldown, id)
			if ok and type(cd) == "table" then
				AuraFields(lines, "    GetSpellCooldown", cd)
				Add(lines, "    cd.startTime, cd.duration, cd.isEnabled", cd.startTime, cd.duration, cd.isEnabled)
			else
				Add(lines, "    GetSpellCooldown", cd)
			end
			Call(lines, "    GetSpellCooldownDuration", C_Spell and C_Spell.GetSpellCooldownDuration, id)
			Call(lines, "    FindSpellActionButtons", C_ActionBar and C_ActionBar.FindSpellActionButtons, id)
		end
	end
end

-- Your buffs: shield lookups three ways, and a walk of the first buffs.
local function PlayerAuras(lines)
	lines[#lines + 1] = "[player auras]"
	local U = C_UnitAuras or {}
	for _, key in ipairs({ "water", "lightning", "earthShield" }) do
		local id = Spells.ID(key)
		local name = Spells.Name(key)
		if id then
			local ok, a = ns.Try(U.GetPlayerAuraBySpellID, id)
			AuraFields(lines, name .. " GetPlayerAuraBySpellID", Res(ok, a))
			if ok and type(a) == "table" then
				local okI, iid = pcall(function()
					return a.auraInstanceID
				end)
				if okI and ns.Num(iid) then
					Call(lines, name .. " GetAuraDuration", U.GetAuraDuration, "player", iid)
					Call(lines, name .. " GetAuraDataByAuraInstanceID", function()
						return type(U.GetAuraDataByAuraInstanceID("player", iid))
					end)
				end
			end
		end
		local ok, a = ns.Try(U.GetAuraDataBySpellName, "player", name, "HELPFUL")
		AuraFields(lines, name .. " GetAuraDataBySpellName", Res(ok, a))
	end
	Call(lines, "GetUnitAuraInstanceIDs(player,HELPFUL) count", function()
		local ids = U.GetUnitAuraInstanceIDs("player", "HELPFUL")
		if type(ids) ~= "table" then
			return ids
		end
		return #ids, ids[1]
	end)
	for i = 1, 6 do
		local ok, a = ns.Try(U.GetBuffDataByIndex, "player", i)
		if not ok or a == nil then
			break
		end
		AuraFields(lines, "buff " .. i, a)
	end
	Call(lines, "GetWeaponEnchantInfo", GetWeaponEnchantInfo)
	Call(lines, "C_Item.GetWeaponEnchantInfo(main) first", function()
		local list = C_Item.GetWeaponEnchantInfo(Enum.WeaponSlot.MainHand)
		local first = type(list) == "table" and list[1]
		if type(first) ~= "table" then
			return list
		end
		return first.hasEnchant, first.timeLeft, first.enchantID, first.enchantIconID, first.enchantType
	end)
end

-- Your target: who it is, and Stormstrike lookups.
local function TargetAuras(lines)
	lines[#lines + 1] = "[target]"
	if type(UnitExists) ~= "function" or not UnitExists("target") then
		lines[#lines + 1] = "  (no target)"
		return
	end
	Call(lines, "UnitName", UnitName, "target")
	Call(lines, "UnitIsPlayer", UnitIsPlayer, "target")
	Call(lines, "UnitClass", UnitClass, "target")
	Call(lines, "UnitCanAttack(player,target)", UnitCanAttack, "player", "target")
	Call(lines, "UnitGUID", UnitGUID, "target")
	Call(lines, "UnitHealth, UnitHealthMax", function()
		return UnitHealth("target"), UnitHealthMax("target")
	end)
	Call(lines, "UnitIsDead", UnitIsDead, "target")
	local U = C_UnitAuras or {}
	local id = Spells.ID("stormstrike")
	if id then
		local ok, a = ns.Try(U.GetUnitAuraBySpellID, "target", id, "HARMFUL|PLAYER")
		AuraFields(lines, "Stormstrike GetUnitAuraBySpellID", Res(ok, a))
	end
	local ok, a = ns.Try(U.GetAuraDataBySpellName, "target", "Stormstrike", "HARMFUL|PLAYER")
	AuraFields(lines, "Stormstrike GetAuraDataBySpellName", Res(ok, a))
	ok, a = ns.Try(U.GetAuraDataBySpellName, "target", "Flame Shock", "HARMFUL|PLAYER")
	AuraFields(lines, "Flame Shock GetAuraDataBySpellName", Res(ok, a))
	Call(lines, "GetUnitAuraInstanceIDs(target,HARMFUL|PLAYER) count", function()
		local ids = U.GetUnitAuraInstanceIDs("target", "HARMFUL|PLAYER")
		if type(ids) ~= "table" then
			return ids
		end
		return #ids, ids[1]
	end)
	for i = 1, 4 do
		local okI, d = ns.Try(U.GetDebuffDataByIndex, "target", i, "PLAYER")
		if not okI or d == nil then
			break
		end
		AuraFields(lines, "my debuff " .. i, d)
	end
end

-- Totems in each slot.
local function Totems(lines)
	lines[#lines + 1] = "[totems]"
	for slot = 1, 4 do
		Call(lines, "GetTotemInfo(" .. slot .. ")", GetTotemInfo, slot)
		Call(lines, "  ShouldTotemSlotBeSecret", C_Secrets and C_Secrets.ShouldTotemSlotBeSecret, slot)
		Call(lines, "  GetTotemTimeLeft", GetTotemTimeLeft, slot)
	end
end

-- Blizzard's Cooldown Manager: what it can track, and each buff icon frame (our in-combat bridge).
local function CooldownManager(lines)
	lines[#lines + 1] = "[cooldown manager]"
	local CV = C_CooldownViewer or {}
	Call(lines, "C_CooldownViewer.IsCooldownViewerAvailable", CV.IsCooldownViewerAvailable)
	for cat = 0, 3 do
		local ok, ids = ns.Try(CV.GetCooldownViewerCategorySet, cat, true)
		if ok and type(ids) == "table" then
			local names = {}
			pcall(function()
				for _, id in ipairs(ids) do
					local n = ns.CDM.Names(ns.CDM.Info(id))
					names[#names + 1] = (n[1] or "?") .. "#" .. tostring(id)
				end
			end)
			lines[#lines + 1] = "  category " .. cat .. " (" .. #names .. "): " .. table.concat(names, ", ")
		else
			lines[#lines + 1] = "  category " .. cat .. ": " .. D(ids)
		end
	end
	for _, item in ipairs(ns.CDM.Items()) do
		local f = item.frame
		local okS, shown = pcall(f.IsShown, f)
		local okA, alpha = pcall(f.GetAlpha, f)
		local okV, visible = pcall(f.IsVisible, f)
		local active = ""
		pcall(function()
			active = " isActive=" .. D(f.isActive) .. " auraInstanceID=" .. D(f.auraInstanceID)
		end)
		lines[#lines + 1] = "  " .. item.viewer .. " id=" .. D(item.id) .. " " .. (item.names[1] or "-")
			.. " shown=" .. (okS and D(shown) or "ERR") .. " visible=" .. (okV and D(visible) or "ERR")
			.. " alpha=" .. (okA and D(alpha) or "ERR") .. active
	end
	local okV, valpha = pcall(function()
		return ns.CDM.cache.viewer and ns.CDM.cache.viewer:GetAlpha()
	end)
	lines[#lines + 1] = "  viewer alpha=" .. (okV and D(valpha) or "ERR")
	local flag, key = ns.CDM.ShieldFlag()
	lines[#lines + 1] = "  shield bridge: flag=" .. D(flag) .. " key=" .. D(key)
end

-- What the matchup HUD can read: target identity, health, casts, crowd control, trinket, cooldowns.
local function HudFacts(lines)
	lines[#lines + 1] = "[hud reads]"
	local gcds = {}
	for name, length in pairs(ns.db.gcdLengths or {}) do
		gcds[#gcds + 1] = name .. "=" .. length
	end
	table.sort(gcds)
	lines[#lines + 1] = "  gcd last sweep = " .. tostring(ns.db.gcdLast)
	lines[#lines + 1] = "  gcd lengths learned = " .. (#gcds > 0 and table.concat(gcds, ", ") or "none")
	Call(lines, "UnitIsPlayer(target)", UnitIsPlayer, "target")
	Call(lines, "UnitCanAttack(player,target)", UnitCanAttack, "player", "target")
	Call(lines, "UnitClass(target)", UnitClass, "target")
	Call(lines, "UnitHealth(target)", UnitHealth, "target")
	Call(lines, "UnitHealth(player)", UnitHealth, "player")
	Call(lines, "UnitHealthPercent(target)", _G.UnitHealthPercent, "target", true,
		_G.CurveConstants and _G.CurveConstants.ScaleTo100)
	Call(lines, "UnitPower(player,0)", UnitPower, "player", 0)
	Call(lines, "UnitCastingInfo(target)", _G.UnitCastingInfo, "target")
	Call(lines, "UnitChannelInfo(target)", _G.UnitChannelInfo, "target")
	local LoC = _G.C_LossOfControl
	Call(lines, "LossOfControl count", LoC and LoC.GetActiveLossOfControlDataCount)
	local okL, data = pcall(LoC and LoC.GetActiveLossOfControlData, 1)
	if okL and type(data) == "table" then
		local bits = {}
		for k, v in pairs(data) do
			bits[#bits + 1] = tostring(k) .. "=" .. D(v)
		end
		table.sort(bits)
		lines[#lines + 1] = "  LossOfControl data 1 = {" .. table.concat(bits, " ") .. "}"
	else
		Add(lines, "LossOfControl data 1", Res(okL, data))
	end
	Call(lines, "LossOfControl duration 1", LoC and LoC.GetActiveLossOfControlDuration, 1)
	-- Range: could the HUD tell that you are out of melee and need to close in?
	Call(lines, "IsSpellInRange(Stormstrike)", C_Spell and C_Spell.IsSpellInRange, ns.Loc("Stormstrike"), "target")
	Call(lines, "IsSpellInRange(Earth Shock)", C_Spell and C_Spell.IsSpellInRange, ns.Loc("Earth Shock"), "target")
	-- Maelstrom Weapon at 5: could the HUD light Lightning Bolt? (instant cast, glow, CDM icon)
	local lb = ns.Loc("Lightning Bolt")
	Call(lines, "IsSpellOverlayed(Lightning Bolt)", C_SpellActivationOverlay and C_SpellActivationOverlay.IsSpellOverlayed,
		C_Spell and C_Spell.GetSpellIDForSpellIdentifier and C_Spell.GetSpellIDForSpellIdentifier(lb) or 403)
	if C_Spell and type(C_Spell.GetSpellInfo) == "function" then
		local ok, info = pcall(C_Spell.GetSpellInfo, lb)
		if ok and type(info) == "table" then
			lines[#lines + 1] = "  Lightning Bolt castTime = " .. D(info.castTime) .. " spellID = " .. D(info.spellID)
		end
	end
	for _, item in ipairs(ns.CDM and ns.CDM.Items() or {}) do
		for _, name in ipairs(item.names) do
			if name == "Maelstrom Weapon" then
				local f = item.frame
				local okS, shown = pcall(f.IsShown, f)
				local apps = f.Applications and f.Applications.Applications or f.Applications
				local text = type(apps) == "table" and type(apps.GetText) == "function" and select(2, pcall(apps.GetText, apps))
				lines[#lines + 1] = "  CDM Maelstrom Weapon shown = " .. D(okS and shown) .. " stacks text = " .. D(text)
			end
		end
	end
	-- Totem range: is your own position readable in combat? (else the buff-dot fallback is used)
	Call(lines, "UnitPosition(player)", UnitPosition, "player")
	if ns.TotemRange then
		local x = ns.TotemRange.Here()
		lines[#lines + 1] = "  totem range by position = " .. tostring(x ~= nil)
	end
	-- (CheckInteractDistance is protected in combat on Forever: ADDON_ACTION_BLOCKED. Never call it.)
	-- The target's cast bar frame: could an "interrupt now" cue read it?
	local bar = _G.TargetFrameSpellBar or (_G.TargetFrame and _G.TargetFrame.spellbar)
	if type(bar) == "table" then
		Call(lines, "target cast bar IsShown", bar.IsShown, bar)
		for _, field in ipairs({ "casting", "channeling", "notInterruptible", "barType", "spellID" }) do
			local ok, v = pcall(function()
				return bar[field]
			end)
			Add(lines, "target cast bar ." .. field, Res(ok, v))
		end
	else
		lines[#lines + 1] = "  target cast bar = (no frame)"
	end
	-- Enemy nameplates: could the fight roster count enemies you have not targeted?
	local plates = 0
	for i = 1, 40 do
		local unit = "nameplate" .. i
		local ok, exists = pcall(UnitExists, unit)
		if ok and not ns.IsSecret(exists) and exists then
			plates = plates + 1
			if plates <= 3 then
				Call(lines, "UnitClass(" .. unit .. ")", UnitClass, unit)
				Call(lines, "UnitIsPlayer(" .. unit .. ")", UnitIsPlayer, unit)
				Call(lines, "UnitCanAttack(player," .. unit .. ")", UnitCanAttack, "player", unit)
				Call(lines, "UnitGUID(" .. unit .. ")", UnitGUID, unit)
			end
		end
	end
	lines[#lines + 1] = "  nameplate units seen = " .. plates
	local roster = {}
	for class, n in pairs(ns.Matchup.RosterClasses()) do
		roster[#roster + 1] = class .. "x" .. n
	end
	table.sort(roster)
	lines[#lines + 1] = "  roster = " .. table.concat(roster, " ")
	Call(lines, "UnitChannelDuration(target)", _G.UnitChannelDuration, "target")
	Call(lines, "UnitCastingDuration(target)", _G.UnitCastingDuration, "target")
	for _, element in ipairs({ "earth", "water", "air", "fire" }) do
		local p = ns.Matchup.placed[element]
		if p then
			lines[#lines + 1] = "  placed " .. element .. ": " .. D(ns.Matchup.dropped[element]) .. " age="
				.. math.floor(ns.Now() - p.at) .. " dur=" .. D(p.duration) .. " gone=" .. D(p.gone)
		end
	end
	Call(lines, "trinket 13 cooldown", GetInventoryItemCooldown, "player", 13)
	Call(lines, "trinket 14 cooldown", GetInventoryItemCooldown, "player", 14)
	for _, name in ipairs({ "Earth Shock", "Stormstrike", "Purge", "Grounding Totem" }) do
		local ok, info = pcall(C_Spell.GetSpellCooldown, name)
		if ok and type(info) == "table" then
			lines[#lines + 1] = "  cooldown " .. name .. ": active=" .. D(info.isActive) .. " gcd=" .. D(info.isOnGCD)
				.. " start=" .. D(info.startTime) .. " dur=" .. D(info.duration)
		else
			Add(lines, "cooldown " .. name, Res(ok, info))
		end
	end
	local key = ns.Keybinds and ns.Keybinds.For("Stormstrike")
	lines[#lines + 1] = "  keybind Stormstrike=" .. D(key) .. " Earth Shock=" .. D(ns.Keybinds.For("Earth Shock"))
	local _, k = ns.Matchup.Current()
	local d = ns.Matchup.dropped
	lines[#lines + 1] = "  matchup=" .. D(k) .. " dropped earth=" .. D(d.earth) .. " water=" .. D(d.water) .. " air="
		.. D(d.air) .. " fire=" .. D(d.fire)
	for _, element in ipairs(ns.Matchup.ELEMENT_ORDER) do
		lines[#lines + 1] = "  slot " .. element .. " filled=" .. D(ns.Matchup.SlotFilled(element))
	end
end

-- What PanicProtocol itself decided at this moment.
local function Decisions(lines)
	lines[#lines + 1] = "[panic protocol says]"
	local s = ns.Detect.Shield()
	lines[#lines + 1] = "  shield: " .. tostring(s.state) .. " key=" .. tostring(s.key) .. " source=" .. tostring(s.source)
	local t = ns.Detect.Storm()
	lines[#lines + 1] = "  stormstrike: " .. tostring(t.state) .. " source=" .. tostring(t.source)
		.. " charges=" .. D(t.count)
	lines[#lines + 1] = "  game-drawn stormstrike: " .. D(ns.StormAura and ns.StormAura.Active())
		.. " learned ids: " .. D(ns.db and ns.db.storm.ids and next(ns.db.storm.ids))
	local m = ns.Detect.memory
	lines[#lines + 1] = "  shieldExpires in " .. D(m.shieldExpires and math.floor(m.shieldExpires - ns.Now()))
	lines[#lines + 1] = "  memory: shieldIID=" .. D(m.shieldIID) .. " removed=" .. D(m.shieldRemoved) .. " stormIID="
		.. D(m.stormIID) .. " gone=" .. D(m.stormGone)
end

-- What the gathering popup reads: the minimap's tracking list and the buff (2026-12-16: the
-- Find Herbs popup never showed for a player).
local function TrackingFacts(lines)
	lines[#lines + 1] = "[tracking]"
	local CM = _G.C_Minimap
	Call(lines, "C_Minimap.GetNumTrackingTypes", CM and CM.GetNumTrackingTypes)
	local ok, n = pcall(CM and CM.GetNumTrackingTypes or error)
	for i = 1, (ok and type(n) == "number") and math.min(n, 12) or 0 do
		Call(lines, "GetTrackingInfo(" .. i .. ")", CM.GetTrackingInfo, i)
	end
	local TC = ns.TrackingCue
	if TC then
		for key, e in pairs(TC.Known()) do
			lines[#lines + 1] = "  known " .. key .. ": active=" .. D(e.active) .. " index=" .. D(e.index)
				.. " spellID=" .. D(e.spellID)
		end
		lines[#lines + 1] = "  want = " .. D(TC.want and TC.want.name) .. " IsInInstance = " .. D((IsInInstance()))
	end
end

-- What a healer mode could read: your mana, the group's health, range, death, debuffs, heals.
local function HealerFacts(lines)
	lines[#lines + 1] = "[healer reads]"
	lines[#lines + 1] = "  mode = " .. D(ns.Spec.Mode()) .. " setting = " .. D(ns.Spec.Setting()) .. " enh: "
		.. table.concat(ns.Spec.Found("enh"), ", ") .. " resto: " .. table.concat(ns.Spec.Found("resto"), ", ")
	local known = {}
	for _, name in ipairs({ "Healing Wave", "Lesser Healing Wave", "Chain Heal", "Riptide", "Earth Shield",
		"Nature's Swiftness", "Mana Tide Totem", "Mana Tide", "Cure Poison", "Cure Disease", "Purge",
		"Ancestral Spirit", "Tranquil Air Totem", "Windfury Totem", "Healing Stream Totem", "Stoneskin Totem",
		"Totemic Call", "Call of the Ancestors", "Water Shield", "Lava Burst" }) do
		local info = ns.Spells.Info(name)
		known[#known + 1] = name .. "=" .. (info and D(info.spellID) or "no")
	end
	lines[#lines + 1] = "  spellbook: " .. table.concat(known, ", ")
	Call(lines, "UnitPower(player,0)", UnitPower, "player", 0)
	Call(lines, "UnitPowerPercent(player,0)", _G.UnitPowerPercent, "player", 0)
	Call(lines, "IsSpellUsable(Healing Wave)", C_Spell and C_Spell.IsSpellUsable, ns.Loc("Healing Wave"))
	Call(lines, "GetSpellPowerCost(Healing Wave)", C_Spell and C_Spell.GetSpellPowerCost, ns.Loc("Healing Wave"))
	Call(lines, "GetPowerRegen", _G.GetPowerRegen)
	if ns.db.food and type(ns.db.food.item) == "number" then
		Call(lines, "GetItemSpell(learned food " .. ns.db.food.item .. ")", C_Item and C_Item.GetItemSpell,
			ns.db.food.item)
	end
	Call(lines, "GetItemSpell(249869)", C_Item and C_Item.GetItemSpell, 249869)
	Call(lines, "GetItemInfo(249869)", C_Item and C_Item.GetItemInfo, 249869)
	do -- the cost table's fields (for the mana per second readout, 2026-12-17)
		local get = C_Spell and C_Spell.GetSpellPowerCost
		local ok, list = pcall(get or error, ns.Loc("Healing Wave"))
		local first = ok and type(list) == "table" and not ns.IsSecret(list) and list[1]
		if type(first) == "table" then
			local okT, kind = pcall(function() return first.type end)
			local okC, cost = pcall(function() return first.cost end)
			lines[#lines + 1] = "  Healing Wave cost: type=" .. (okT and D(kind) or "ERR")
				.. " cost=" .. (okC and D(cost) or "ERR")
		else
			lines[#lines + 1] = "  Healing Wave cost: " .. D(ok and list or nil)
		end
	end
	Call(lines, "IsInRaid", _G.IsInRaid)
	Call(lines, "GetNumGroupMembers", _G.GetNumGroupMembers)
	Call(lines, "C_Spell.GetSpellCooldown(Nature's Swiftness)", C_Spell and C_Spell.GetSpellCooldown,
		ns.Loc("Nature's Swiftness"))
	local seen = 0
	for _, unit in ipairs({ "party1", "party2", "raid1", "raid2", "focus", "targettarget" }) do
		if seen < 3 and UnitExists(unit) then
			seen = seen + 1
			Call(lines, "UnitClass(" .. unit .. ")", UnitClass, unit)
			Call(lines, "UnitHealth(" .. unit .. ")", UnitHealth, unit)
			Call(lines, "UnitHealthPercent(" .. unit .. ")", _G.UnitHealthPercent, unit)
			Call(lines, "UnitIsDeadOrGhost(" .. unit .. ")", UnitIsDeadOrGhost, unit)
			Call(lines, "UnitInRange(" .. unit .. ")", _G.UnitInRange, unit)
			Call(lines, "UnitIsConnected(" .. unit .. ")", _G.UnitIsConnected, unit)
			Call(lines, "UnitGetIncomingHeals(" .. unit .. ")", _G.UnitGetIncomingHeals, unit)
			Call(lines, "UnitThreatSituation(" .. unit .. ")", _G.UnitThreatSituation, unit)
			Call(lines, "UnitGroupRolesAssigned(" .. unit .. ")", _G.UnitGroupRolesAssigned, unit)
			Call(lines, "IsSpellInRange(Healing Wave," .. unit .. ")", C_Spell and C_Spell.IsSpellInRange,
				ns.Loc("Healing Wave"), unit)
			Call(lines, "UnitPosition(" .. unit .. ")", UnitPosition, unit)
			local U = C_UnitAuras or {}
			local ok, a = ns.Try(U.GetDebuffDataByIndex, unit, 1)
			AuraFields(lines, "debuff 1 on " .. unit, ok and a or nil)
			if ok and type(a) == "table" then
				Call(lines, "  debuff 1 dispelName", function()
					return a.dispelName
				end)
			end
			-- Poison on the group in a fight (2026-12-17, Cave Creepers): the other ways in.
			Call(lines, "GetAuraDataByIndex(" .. unit .. ",1,HARMFUL)", U.GetAuraDataByIndex, unit, 1, "HARMFUL")
			local okI, ids = ns.Try(U.GetUnitAuraInstanceIDs, unit, "HARMFUL")
			lines[#lines + 1] = "  GetUnitAuraInstanceIDs(" .. unit .. ",HARMFUL) = "
				.. (okI and (type(ids) == "table" and not ns.IsSecret(ids) and ("count " .. #ids) or D(ids))
				or ("ERROR " .. ns.Kit.PlainText(tostring(ids)):sub(1, 100)))
			if okI and type(ids) == "table" and not ns.IsSecret(ids) and ids[1] ~= nil then
				local okA, aura = ns.Try(U.GetAuraDataByAuraInstanceID, unit, ids[1])
				AuraFields(lines, "  first by instance ID", okA and aura or nil)
				if okA and type(aura) == "table" and not ns.IsSecret(aura) then
					Call(lines, "    its dispelName", function()
						return aura.dispelName
					end)
				end
			end
		end
	end
	local ail = ns.Matchup.Ailments and ns.Matchup.Ailments()
	lines[#lines + 1] = "  group ailments seen = " .. (ail and ((ail.poison and "poison " or "")
		.. (ail.disease and "disease" or "")) or "none")
	lines[#lines + 1] = "  group units read = " .. seen
end

-- The Paladin's side (2026-12-28: the recorder used to sleep on a Paladin): what is up, what
-- is ready, what can be cast and reached, and the tile that glows.
local function PaladinFacts(lines)
	lines[#lines + 1] = "[paladin]"
	local P = ns.Paladin
	for _, kind in ipairs({ "seal", "aura", "blessing" }) do
		local b = P.Up(kind)
		lines[#lines + 1] = "  " .. kind .. " = " .. (b and D(b.name) or "none")
			.. (b and b.expires and string.format(" %.0fs left", b.expires - ns.Now()) or "")
	end
	for _, list in ipairs({ P.STRIP, P.RESCUE }) do
		for _, name in ipairs(list) do
			if P.Known(name) then
				local ok, near = pcall(C_Spell and C_Spell.IsSpellInRange or error, ns.Loc(name), "target")
				lines[#lines + 1] = "  " .. name .. ": ready=" .. D(P.Ready(name)) .. " unusable="
					.. D(P.Unusable(name)) .. " inRange=" .. (ok and D(near) or "ERR")
			end
		end
	end
	lines[#lines + 1] = "  glows next = " .. D(P.NextPress())
	Call(lines, "UnitName(target)", UnitName, "target")
	Call(lines, "UnitLevel(target)", _G.UnitLevel, "target")
	Call(lines, "UnitLevel(player)", _G.UnitLevel, "player")
	Call(lines, "IsSpellUsable(Holy Light)", C_Spell and C_Spell.IsSpellUsable, ns.Loc("Holy Light"))
end

-- One full snapshot as text lines.
function Probe.Snapshot(why)
	local lines = {}
	lines[#lines + 1] = "=== " .. (type(date) == "function" and date("%Y-%m-%d %H:%M:%S") or "?") .. "  " .. why
		.. (ns.InCombat() and "  (IN COMBAT)" or "  (out of combat)") .. "  v" .. ns.Kit.Version(ns.ADDON)
	local parts = { Client, SpellFacts, PlayerAuras, TargetAuras, Totems, CooldownManager, HudFacts, HealerFacts,
		TrackingFacts, Decisions }
	if ns.IsPaladin() then
		parts = { Client, PlayerAuras, TargetAuras, HudFacts, PaladinFacts }
	end
	for _, part in ipairs(parts) do
		local ok, err = pcall(part, lines)
		if not ok then
			lines[#lines + 1] = "  (part failed: " .. ns.Kit.PlainText(tostring(err)):sub(1, 160) .. ")"
		end
	end
	return lines
end

local fightTexts -- this fight's reports while it runs
local playerFight -- an enemy player was in this fight

-- Adds a report to a list (newest last), dropping the oldest above max.
local function Push(list, text, max)
	list[#list + 1] = text
	while #list > max do
		table.remove(list, 1)
	end
end

-- Saves a report. In a fight it is also remembered, for KeepPlayerFight.
local function Store(lines)
	local text = table.concat(lines, "\n")
	Push(ns.db.probe.reports, text, MAX_REPORTS)
	if fightTexts then
		fightTexts[#fightTexts + 1] = text
	end
end

-- An enemy player in the fight? Remembered until it ends (the roster forgets them when they die).
local function NotePlayer()
	if fightTexts and not playerFight and ns.Matchup.PlayerInFight() then
		playerFight = true
	end
end

-- The fight is over: with an enemy player in it, its reports move to their own list.
local function KeepPlayerFight()
	if playerFight and fightTexts then
		local probe = ns.db.probe
		probe.playerReports = probe.playerReports or {}
		local moved = {}
		for _, text in ipairs(fightTexts) do
			moved[text] = true
			Push(probe.playerReports, text, MAX_PLAYER_REPORTS)
		end
		for i = #probe.reports, 1, -1 do
			if moved[probe.reports[i]] then
				table.remove(probe.reports, i)
			end
		end
	end
	fightTexts, playerFight = nil, nil
end

-- Takes and stores a snapshot.
function Probe.Take(why)
	if not ns.db then
		return
	end
	Store(Probe.Snapshot(why))
end

-- -------------------------------------------------------------------- event tally

local tally -- current fight's event notes: event -> { count, sample }

-- Describes event arguments (first few) for the tally.
local function Args(...)
	local parts = {}
	for i = 1, math.min(select("#", ...), 6) do
		local v = select(i, ...)
		parts[#parts + 1] = D(v)
	end
	return table.concat(parts, ", ")
end

-- Notes an event in the tally: count plus up to 3 sample argument lists.
local function Note(event, detail)
	if not tally then
		return
	end
	local t = tally[event] or { count = 0, samples = {} }
	tally[event] = t
	t.count = t.count + 1
	if #t.samples < 3 and detail then
		t.samples[#t.samples + 1] = detail
	end
end

-- Describes UNIT_AURA update info: what was added and removed and whether it was readable.
local function AuraInfo(info)
	if type(info) ~= "table" then
		return D(info)
	end
	local parts = {}
	local function Part(label, fn)
		local ok, text = pcall(fn)
		parts[#parts + 1] = label .. "=" .. (ok and tostring(text) or "ERR")
	end
	Part("full", function()
		return D(info.isFullUpdate)
	end)
	Part("added", function()
		local added = info.addedAuras
		if type(added) ~= "table" then
			return D(added)
		end
		local first = added[1]
		local text = D(added) .. " n=" .. #added
		if type(first) == "table" then
			text = text .. " {spellId=" .. D(first.spellId) .. " iid=" .. D(first.auraInstanceID) .. "}"
		end
		return text
	end)
	Part("removed", function()
		local removed = info.removedAuraInstanceIDs
		if type(removed) ~= "table" then
			return D(removed)
		end
		return D(removed) .. " n=" .. #removed .. " first=" .. D(removed[1])
	end)
	Part("updated", function()
		local updated = info.updatedAuraInstanceIDs
		if type(updated) ~= "table" then
			return D(updated)
		end
		return D(updated) .. " n=" .. #updated
	end)
	return table.concat(parts, " ")
end

-- Never COMBAT_LOG_EVENT_UNFILTERED or COMBAT_LOG_MESSAGE: on Forever, registering them from an
-- addon raises ADDON_ACTION_FORBIDDEN (test2, 2026-12-07), and pcall does not stop that popup.
local TALLY_EVENTS = {
	"UNIT_SPELLCAST_SUCCEEDED",
	"UNIT_SPELLCAST_START", -- (for an "interrupt now" cue: does the target's cast reach addons?)
	"UNIT_SPELLCAST_CHANNEL_START",
	"UNIT_SPELLCAST_STOP",
	"UNIT_AURA",
	"PLAYER_TOTEM_UPDATE",
	"SPELL_UPDATE_COOLDOWN",
	"ACTIONBAR_UPDATE_COOLDOWN",
	"PLAYER_TARGET_CHANGED",
	"UNIT_HEALTH",
	"LOSS_OF_CONTROL_ADDED",
	"PLAYER_DEAD",
	"SPELL_ACTIVATION_OVERLAY_GLOW_SHOW",
	"UNIT_COMBAT", -- (immune targets: does "IMMUNE" reach addons? 2026-12-11, Magma Elemental)
	"UNIT_COMBAT immune", -- (not an event: the UNIT_COMBAT lines on the target that said IMMUNE)
	-- test37 unknowns (monster threats, 2026-12-11):
	"UNIT_SPELLCAST_INTERRUPTED", -- does a stopped target cast reach addons? (learning interrupts)
	"UNIT_COMBAT player", -- (pseudo) hits on you: is the school plain?
	"UNIT_COMBAT party", -- (pseudo) hits on party members: do they reach addons, school plain?
	"target cast notInterruptible", -- (pseudo) the cast bar's "can't interrupt" flag readable?
	"player debuff type", -- (pseudo) your debuff's dispel type (Poison/Disease) readable?
	"loss of control type", -- (pseudo) FEAR / STUN ... readable?
	"target creature type", -- (pseudo) e.g. "Totem" for an enemy totem
	-- 2026-12-16 (Hamstrung by a Warrior): can a slow on you be seen in a fight?
	"your run speed", -- (pseudo) GetUnitSpeed(player) run speed changed: readable? lower when slowed?
	"your debuffs", -- (pseudo) HARMFUL aura reads on you in a fight (name, dispel type)
}

-- Your finished casts this fight by spell ID, and the casts that were cut off (by cast GUID).
local casts, cutCasts
local timeline -- the same casts in order: "+3.2s Stormstrike"
local hits -- hits on you, control and your death, in order: "+4.1s WOUND CRITICAL school 1"
local MAX_HITS = 120

-- Adds a line to the hits with the time into the fight.
local function Hit(fightStart, text)
	if hits and #hits < MAX_HITS then
		hits[#hits + 1] = string.format("+%.1fs ", ns.Now() - fightStart) .. text
	end
end

-- Turns the event tally into lines.
local function TallyLines(fightStart)
	local lines = { "=== fight events  (" .. string.format("%.0f", ns.Now() - (fightStart or ns.Now())) .. " s)" }
	-- Every spell you finished casting, with counts (2026-12-17: the samples below keep only 3,
	-- so a debrief could not see Nature's Swiftness or Mana Tide use).
	local list = {}
	for id, n in pairs(casts or {}) do
		list[#list + 1] = { id = id, n = n }
	end
	table.sort(list, function(a, b)
		return a.n > b.n or (a.n == b.n and tostring(a.id) < tostring(b.id))
	end)
	local parts = {}
	for _, c in ipairs(list) do
		local name
		if type(c.id) == "number" and C_Spell and type(C_Spell.GetSpellName) == "function" then
			local ok, v = pcall(C_Spell.GetSpellName, c.id)
			name = ok and v or nil
		end
		parts[#parts + 1] = D(name or "?") .. "(" .. D(c.id) .. ") x" .. c.n
	end
	lines[#lines + 1] = "  your casts: " .. (#parts > 0 and table.concat(parts, ", ") or "none")
	lines[#lines + 1] = "  your casts in order: "
		.. (timeline and #timeline > 0 and table.concat(timeline, ", ") or "none")
	lines[#lines + 1] = "  on you in order: " .. (hits and #hits > 0 and table.concat(hits, ", ") or "none")
	local cut = 0
	for _ in pairs(cutCasts or {}) do
		cut = cut + 1
	end
	lines[#lines + 1] = "  your casts cut off: " .. cut
	for _, event in ipairs(TALLY_EVENTS) do
		local t = tally and tally[event]
		if t then
			lines[#lines + 1] = "  " .. event .. ": " .. t.count
			for _, s in ipairs(t.samples) do
				lines[#lines + 1] = "    " .. s
			end
		else
			lines[#lines + 1] = "  " .. event .. ": 0"
		end
	end
	return lines
end

-- -------------------------------------------------------------------- wiring

local fightStart, fightShots, ticker, speedTicker

ns.OnAwakeReady(function()
	local f = CreateFrame("Frame")
	for _, event in ipairs(TALLY_EVENTS) do
		if not event:find(" ") then
			pcall(f.RegisterEvent, f, event)
		end
	end
	f:SetScript("OnEvent", function(_, event, ...)
		if not tally then
			return
		end
		if event == "UNIT_AURA" then
			local unit, info = ...
			if unit == "player" or unit == "target" then
				Note(event, unit .. ": " .. AuraInfo(info))
			end
			local get = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
			if unit == "player" and type(get) == "function" then
				local ok, a = pcall(get, "player", 1, "HARMFUL")
				if ok and a ~= nil then
					Note("player debuff type", ns.IsSecret(a) and "secret table"
						or (type(a) == "table" and ("dispelName=" .. D(a.dispelName) .. " name=" .. D(a.name))) or D(a))
				end
			end
		elseif event == "LOSS_OF_CONTROL_ADDED" then
			Note(event, Args(...))
			local loc = _G.C_LossOfControl
			if loc and type(loc.GetActiveLossOfControlData) == "function" then
				local ok, d = pcall(loc.GetActiveLossOfControlData, 1)
				local kind = ok and type(d) == "table" and ("locType=" .. D(d.locType)) or D(d)
				Note("loss of control type", kind)
				Hit(fightStart, "CONTROL " .. kind)
			end
		elseif event == "PLAYER_DEAD" then
			Note(event)
			Hit(fightStart, "YOU DIED")
		elseif event == "PLAYER_TARGET_CHANGED" then
			Note(event, Args(...))
			if type(UnitCreatureType) == "function" then
				local ok, kind = pcall(UnitCreatureType, "target")
				local okName, name = pcall(UnitName, "target")
				Note("target creature type", D(ok and kind or nil) .. " (" .. D(okName and name or nil) .. ")")
			end
		elseif event == "UNIT_COMBAT" then
			local unit, action, extra, _, school = ...
			if type(unit) == "string" and not ns.IsSecret(unit) and unit:find("^party%d$") then
				Note("UNIT_COMBAT party", Args(...)) -- (fire / frost hits on the group: school readable?)
			end
			if unit == "target" or unit == "player" then
				Note(event, Args(...))
				if unit == "player" then
					Note("UNIT_COMBAT player", Args(...))
					Hit(fightStart, D(action) .. " " .. D(extra) .. " school " .. D(school))
				end
				if not ns.IsSecret(action) and action == "IMMUNE" then
					Note("UNIT_COMBAT immune", Args(...))
				end
			end
		elseif event:find("^UNIT_SPELLCAST") or event == "UNIT_HEALTH" then
			local unit = ...
			if unit == "player" and casts then
				local _, guid, id = ...
				if event == "UNIT_SPELLCAST_SUCCEEDED" then
					local key = (id == nil or ns.IsSecret(id)) and "secret" or id
					casts[key] = (casts[key] or 0) + 1
					if #timeline < MAX_TIMELINE then
						local okN, name = false, nil
						if key ~= "secret" and C_Spell and type(C_Spell.GetSpellName) == "function" then
							okN, name = pcall(C_Spell.GetSpellName, key)
						end
						timeline[#timeline + 1] = string.format("+%.1fs ", ns.Now() - fightStart)
							.. (okN and type(name) == "string" and not ns.IsSecret(name) and name or tostring(key))
					end
				elseif event == "UNIT_SPELLCAST_INTERRUPTED" then
					cutCasts[(guid == nil or ns.IsSecret(guid)) and tostring(ns.Now()) or guid] = true
				end
			end
			if unit == "player" or unit == "target" then
				Note(event, Args(...))
			end
			if unit == "target" and (event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_CHANNEL_START") then
				local fn = event == "UNIT_SPELLCAST_START" and UnitCastingInfo or UnitChannelInfo
				local at = event == "UNIT_SPELLCAST_START" and 8 or 7
				if type(fn) == "function" then
					local ok, v = pcall(function()
						return (select(at, fn("target")))
					end)
					Note("target cast notInterruptible", ok and D(v) or "error")
				end
			end
		else
			Note(event, Args(...))
		end
	end)
end)

ns.OnAwake("PLAYER_LOGIN", function()
	if C_Timer and ns.db and ns.db.probe.enabled then
		C_Timer.After(3, function()
			Probe.Take("login")
		end)
	end
end)

ns.OnAwake("PLAYER_REGEN_DISABLED", function()
	if not (ns.db and ns.db.probe.enabled) or not C_Timer then
		return
	end
	tally = {}
	casts, cutCasts, timeline, hits = {}, {}, {}, {}
	fightTexts, playerFight = {}, nil
	fightStart = ns.Now()
	fightShots = 0
	-- Your run speed four times a second: a Hamstring should show as a lower run speed, if the
	-- game lets addons read it in a fight (UNVERIFIED). Notes each change.
	if speedTicker then
		speedTicker:Cancel()
	end
	local lastRun
	speedTicker = C_Timer.NewTicker(0.25, function()
		NotePlayer()
		if not ns.InCombat() or type(_G.GetUnitSpeed) ~= "function" then
			return
		end
		local ok, current, run = pcall(_G.GetUnitSpeed, "player")
		if not ok then
			Note("your run speed", "error")
			return
		end
		if ns.IsSecret(run) or ns.IsSecret(current) then
			Note("your run speed", "SECRET")
			return
		end
		local r = type(run) == "number" and math.floor(run * 100 + 0.5) / 100 or run
		if r ~= lastRun then
			lastRun = r
			Note("your run speed", string.format("+%.1fs current=%s run=%s", ns.Now() - fightStart, D(current), D(run)))
		end
		-- One look at your debuffs per second.
		if math.floor((ns.Now() - fightStart) * 4) % 4 == 0 and C_UnitAuras
			and type(C_UnitAuras.GetAuraDataByIndex) == "function" then
			local okA, a = pcall(C_UnitAuras.GetAuraDataByIndex, "player", 1, "HARMFUL")
			if not okA then
				Note("your debuffs", "error " .. tostring(a))
			elseif a ~= nil then
				local okN, name = pcall(function()
					return a.name
				end)
				local okT, kind = pcall(function()
					return a.dispelName
				end)
				Note("your debuffs", "name=" .. (okN and D(name) or "ERR") .. " dispel=" .. (okT and D(kind) or "ERR"))
			end
		end
	end)
	if ticker then
		ticker:Cancel()
	end
	C_Timer.After(1.5, function()
		if ns.InCombat() then
			fightShots = fightShots + 1
			Probe.Take("combat +1.5s")
		end
	end)
	ticker = C_Timer.NewTicker(6, function()
		if ns.InCombat() and fightShots < (playerFight and PER_PLAYER_FIGHT or PER_FIGHT) then
			fightShots = fightShots + 1
			Probe.Take("combat +" .. string.format("%.0f", ns.Now() - fightStart) .. "s")
		end
	end)
end)

ns.OnAwake("PLAYER_REGEN_ENABLED", function()
	if ticker then
		ticker:Cancel()
		ticker = nil
	end
	if speedTicker then
		speedTicker:Cancel()
		speedTicker = nil
	end
	if tally and ns.db then
		Store(TallyLines(fightStart))
		tally = nil
		Probe.Take("combat ended")
		KeepPlayerFight()
	end
end)

-- All stored reports as one text, newest first (fights with players after the rest).
function Probe.Text()
	local reports = {}
	for _, list in ipairs({ ns.db and ns.db.probe.playerReports or {}, ns.db and ns.db.probe.reports or {} }) do
		for _, text in ipairs(list) do
			reports[#reports + 1] = text
		end
	end
	local out = { ns.TITLE .. " probe  (" .. #reports .. " reports, newest first; fights with players last)",
		"Paste this whole text back to Claude.", "" }
	for i = #reports, 1, -1 do
		out[#out + 1] = reports[i]
		out[#out + 1] = ""
	end
	return table.concat(out, "\n")
end
