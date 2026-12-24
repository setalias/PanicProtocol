-- The class probe (test builds only): on any character it writes down what the game says that
-- character knows, so support for a new class starts from the real spell list and not from
-- classic habits (2026-12-24, for the Paladin). It runs 3 seconds after login or /reload, also
-- on characters where the rest of PanicProtocol sleeps, and keeps one report per class in
-- PanicProtocolDB.classProbe. Nothing goes to chat and nothing shows on screen.

local _, ns = ...

if ns.ClassProbe then
	return
end
local ClassProbe = {}
ns.ClassProbe = ClassProbe

local MAX_DESC = 200 -- letters of a spell description kept

-- A value as report text; secrets and tables are named, not read.
local function Show(v)
	if v == nil then
		return "nil"
	end
	if type(issecretvalue) == "function" and issecretvalue(v) then
		return "SECRET"
	end
	if type(v) == "table" then
		return "table"
	end
	return (tostring(v):gsub("[\r\n]+", " "))
end

-- fn(...) guarded: the first result, or nil.
local function Get(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	local ok, a = pcall(fn, ...)
	if ok then
		return a
	end
	return nil
end

-- Field of a table that may be secret or missing.
local function Field(t, key)
	if type(t) ~= "table" then
		return nil
	end
	local ok, v = pcall(function()
		return t[key]
	end)
	return ok and v or nil
end

-- One line about a spell: cost, cooldown, range, and the start of its description.
local function SpellLine(id)
	local S = C_Spell or {}
	local parts = {}
	local costs = Get(S.GetSpellPowerCost, id)
	local first = Field(costs, 1)
	if first then
		parts[#parts + 1] = "cost=" .. Show(Field(first, "cost")) .. " type=" .. Show(Field(first, "type"))
	end
	local cd = Get(_G.GetSpellBaseCooldown, id)
	if cd then
		parts[#parts + 1] = "baseCD=" .. Show(cd)
	end
	local info = Get(S.GetSpellInfo, id)
	if info then
		parts[#parts + 1] = "cast=" .. Show(Field(info, "castTime")) .. " range=" .. Show(Field(info, "maxRange"))
			.. " icon=" .. Show(Field(info, "iconID"))
	end
	local desc = Get(S.GetSpellDescription, id)
	if type(desc) == "string" then
		parts[#parts + 1] = "| " .. Show(desc):sub(1, MAX_DESC)
	end
	return table.concat(parts, " ")
end

-- Every spell in the spellbook, tab by tab.
local function SpellBook(lines)
	lines[#lines + 1] = "[spellbook]"
	local B = _G.C_SpellBook or {}
	local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
	local tabs = Get(B.GetNumSpellBookSkillLines) or 0
	lines[#lines + 1] = "  tabs = " .. Show(tabs)
	for tab = 1, tonumber(tabs) or 0 do
		local line = Get(B.GetSpellBookSkillLineInfo, tab)
		local offset = tonumber(Field(line, "itemIndexOffset")) or 0
		local count = tonumber(Field(line, "numSpellBookItems")) or 0
		lines[#lines + 1] = "  tab " .. tab .. ": " .. Show(Field(line, "name")) .. " (" .. count .. " spells, offSpec="
			.. Show(Field(line, "offSpecID")) .. ")"
		for slot = offset + 1, offset + count do
			local item = Get(B.GetSpellBookItemInfo, slot, bank)
			local id = Field(item, "spellID") or Field(item, "actionID")
			lines[#lines + 1] = "    " .. Show(Field(item, "name")) .. " [" .. Show(Field(item, "subName")) .. "] id="
				.. Show(id) .. " type=" .. Show(Field(item, "itemType")) .. " passive=" .. Show(Field(item, "isPassive"))
				.. " learnedAt=" .. Show(Get(B.GetSpellBookItemLevelLearned, slot, bank)) .. " "
				.. (type(id) == "number" and SpellLine(id) or "")
		end
	end
end

-- Talents, through every door the client might have.
local function Talents(lines)
	lines[#lines + 1] = "[talents]"
	local spec = _G.C_SpecializationInfo or {}
	lines[#lines + 1] = "  GetSpecialization = " .. Show(Get(spec.GetSpecialization))
	lines[#lines + 1] = "  CanPlayerUseTalentUI = " .. Show(Get(spec.CanPlayerUseTalentUI))
	-- the old way (classic clients)
	local tabsFn, infoFn, numFn = _G.GetNumTalentTabs, _G.GetTalentInfo, _G.GetNumTalents
	lines[#lines + 1] = "  old API: GetNumTalentTabs=" .. type(tabsFn) .. " GetTalentInfo=" .. type(infoFn)
	for tab = 1, tonumber(Get(tabsFn)) or 0 do
		local okT, a, b, c, d, e = pcall(_G.GetTalentTabInfo or error, tab)
		lines[#lines + 1] = "  tree " .. tab .. ": " .. (okT and (Show(a) .. ", " .. Show(b) .. ", " .. Show(c) .. ", "
			.. Show(d) .. ", " .. Show(e)) or "ERR")
		for i = 1, tonumber(Get(numFn, tab)) or 0 do
			local ok, name, _, tier, column, rank, maxRank = pcall(infoFn, tab, i)
			if ok and (tonumber(rank) or 0) > 0 then
				lines[#lines + 1] = "    " .. Show(name) .. " " .. Show(rank) .. "/" .. Show(maxRank) .. " (row "
					.. Show(tier) .. " col " .. Show(column) .. ")"
			end
		end
	end
	-- the new way (trait trees)
	local T, CT = _G.C_Traits or {}, _G.C_ClassTalents or {}
	local config = Get(CT.GetActiveConfigID)
	lines[#lines + 1] = "  active config = " .. Show(config)
	local info = config and Get(T.GetConfigInfo, config)
	for _, tree in ipairs(Field(info, "treeIDs") or {}) do
		local nodes = Get(T.GetTreeNodes, tree) or {}
		lines[#lines + 1] = "  trait tree " .. Show(tree) .. ": " .. #nodes .. " nodes"
		for _, node in ipairs(nodes) do
			local n = Get(T.GetNodeInfo, config, node)
			local rank = tonumber(Field(n, "activeRank")) or 0
			local entryID = Field(Field(n, "activeEntry"), "entryID") or Field(Field(n, "entryIDs"), 1)
			local entry = entryID and Get(T.GetEntryInfo, config, entryID)
			local def = entry and Get(T.GetDefinitionInfo, Field(entry, "definitionID"))
			local spellID = Field(def, "spellID")
			local name = spellID and Get(C_Spell and C_Spell.GetSpellName, spellID) or Field(def, "overrideName")
			lines[#lines + 1] = "    " .. (rank > 0 and "TAKEN " or "open  ") .. Show(name) .. " " .. rank .. "/"
				.. Show(Field(n, "maxRanks")) .. " id=" .. Show(spellID) .. " row=" .. Show(Field(n, "posY"))
				.. " col=" .. Show(Field(n, "posX"))
				.. (rank > 0 and type(spellID) == "number" and (" " .. SpellLine(spellID)) or "")
		end
	end
end

-- Buffs on the character now (auras, blessings, Righteous Fury).
local function Buffs(lines)
	lines[#lines + 1] = "[buffs now]"
	local A = C_UnitAuras or {}
	for i = 1, 40 do
		local aura = Get(A.GetAuraDataByIndex, "player", i, "HELPFUL")
		if not aura then
			break
		end
		lines[#lines + 1] = "  " .. Show(Field(aura, "name")) .. " id=" .. Show(Field(aura, "spellId")) .. " dur="
			.. Show(Field(aura, "duration")) .. " mine=" .. Show(Field(aura, "isFromPlayerOrPlayerPet"))
	end
end

-- Who this is, and what a tank helper would want to read.
local function Facts(lines)
	lines[#lines + 1] = "[character]"
	local _, class = UnitClass("player")
	local race = Get(_G.UnitRace, "player")
	lines[#lines + 1] = "  class=" .. Show(class) .. " race=" .. Show(race)
		.. " level=" .. Show(Get(_G.UnitLevel, "player"))
	lines[#lines + 1] = "  mana=" .. Show(Get(UnitPower, "player", 0)) .. "/" .. Show(Get(UnitPowerMax, "player", 0))
		.. " health=" .. Show(Get(UnitHealth, "player")) .. "/" .. Show(Get(UnitHealthMax, "player"))
	lines[#lines + 1] = "  role=" .. Show(Get(_G.UnitGroupRolesAssigned, "player"))
		.. " block=" .. Show(Get(_G.GetBlockChance))
		.. " armor=" .. Show(select(2, pcall(_G.UnitArmor, "player")))
	lines[#lines + 1] = "  threat API: UnitThreatSituation=" .. type(_G.UnitThreatSituation) .. " (player) = "
		.. Show(Get(_G.UnitThreatSituation, "player")) .. " UnitDetailedThreatSituation="
		.. type(_G.UnitDetailedThreatSituation)
	local S = C_Secrets or {}
	lines[#lines + 1] = "  threat secret: state=" .. Show(Get(S.ShouldUnitThreatStateBeSecret, "player")) .. " values="
		.. Show(Get(S.ShouldUnitThreatValuesBeSecret, "player"))
	local offhand = Get(_G.GetInventoryItemLink, "player", 17)
	lines[#lines + 1] = "  off hand = " .. Show(offhand and offhand:match("%[(.-)%]"))
end

-- Takes the report and keeps it under the class name.
function ClassProbe.Take()
	local lines = { "PanicProtocol class probe " .. date("%Y-%m-%d %H:%M:%S") }
	for _, part in ipairs({ Facts, SpellBook, Talents, Buffs }) do
		local ok, err = pcall(part, lines)
		if not ok then
			lines[#lines + 1] = "  ERROR " .. tostring(err)
		end
	end
	if type(PanicProtocolDB) ~= "table" then
		PanicProtocolDB = {}
	end
	PanicProtocolDB.classProbe = type(PanicProtocolDB.classProbe) == "table" and PanicProtocolDB.classProbe or {}
	local _, class = UnitClass("player")
	PanicProtocolDB.classProbe[tostring(class)] = lines
end

-- What a tank helper could read mid-fight: threat on your target, 2 seconds into a fight.
-- The last 8 fights are kept under "<CLASS> fights".
function ClassProbe.Fight()
	local lines = { date("%H:%M:%S") }
	local S = C_Secrets or {}
	local function Line(label, fn, ...)
		if type(fn) ~= "function" then
			lines[#lines + 1] = label .. " = (no such function)"
			return
		end
		local out = { pcall(fn, ...) }
		for i = 2, #out do
			out[i] = Show(out[i])
		end
		lines[#lines + 1] = label .. " = " .. (out[1] and table.concat(out, ", ", 2) or ("ERROR " .. Show(out[2])))
	end
	Line("UnitThreatSituation(player)", _G.UnitThreatSituation, "player")
	Line("UnitThreatSituation(player,target)", _G.UnitThreatSituation, "player", "target")
	Line("UnitDetailedThreatSituation(player,target)", _G.UnitDetailedThreatSituation, "player", "target")
	Line("threat state secret", S.ShouldUnitThreatStateBeSecret, "player")
	Line("threat values secret", S.ShouldUnitThreatValuesBeSecret, "player")
	Line("UnitIsUnit(targettarget,player)", _G.UnitIsUnit, "targettarget", "player")
	Line("UnitExists(targettarget)", _G.UnitExists, "targettarget")
	Line("IsInGroup", _G.IsInGroup)
	if type(PanicProtocolDB) ~= "table" then
		return
	end
	PanicProtocolDB.classProbe = type(PanicProtocolDB.classProbe) == "table" and PanicProtocolDB.classProbe or {}
	local _, class = UnitClass("player")
	local key = tostring(class) .. " fights"
	local list = type(PanicProtocolDB.classProbe[key]) == "table" and PanicProtocolDB.classProbe[key] or {}
	list[#list + 1] = table.concat(lines, " | ")
	while #list > 8 do
		table.remove(list, 1)
	end
	PanicProtocolDB.classProbe[key] = list
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_LOGIN" then
		C_Timer.After(3, ClassProbe.Take)
	else
		C_Timer.After(2, function()
			pcall(ClassProbe.Fight)
		end)
	end
end)
