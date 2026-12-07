-- The matchup engine: who you are fighting, and what to have ready against them.
-- The target's class is readable in combat on Forever (probe test2), so the HUD switches
-- profiles by itself. /panic vs <class> pins a profile by hand (auto clears it).
--
-- Profiles are counterplay notes for an Enhancement Shaman, per opposing class:
--   plan      the short game plan shown under the class name
--   totems    element -> totem names; any one of them counts (Earthbind OR Stoneskin)
--   offense   spells, in a fixed order
--   survival  spells (and "trinket", your on-use trinket)

local _, ns = ...

local Matchup = {}
ns.Matchup = Matchup

-- Which totem slot each totem uses (slot numbers are the game's GetTotemInfo order).
Matchup.ELEMENT_SLOT = { fire = 1, earth = 2, water = 3, air = 4 }
Matchup.ELEMENT_ORDER = { "earth", "water", "air", "fire" }

local TOTEM_ELEMENT = {}
local function Totems(element, list)
	for _, name in ipairs(list) do
		TOTEM_ELEMENT[name] = element
	end
end
Totems("earth", {
	"Earthbind Totem", "Stoneskin Totem", "Stoneclaw Totem", "Strength of Earth Totem", "Tremor Totem",
})
Totems("water", {
	"Poison Cleansing Totem", "Disease Cleansing Totem", "Healing Stream Totem", "Mana Spring Totem",
	"Fire Resistance Totem", "Mana Tide Totem",
})
Totems("air", {
	"Grounding Totem", "Windfury Totem", "Grace of Air Totem", "Nature Resistance Totem", "Windwall Totem",
	"Tranquil Air Totem", "Sentry Totem",
})
Totems("fire", {
	"Searing Totem", "Fire Nova Totem", "Magma Totem", "Frost Resistance Totem", "Flametongue Totem",
})
Matchup.TOTEM_ELEMENT = TOTEM_ELEMENT

local SURVIVE = { "Lesser Healing Wave", "trinket" }

Matchup.PROFILES = {
	ROGUE = {
		plan = "Control melee  |  Stop resets  |  Heal",
		totems = { water = { "Poison Cleansing Totem" }, earth = { "Earthbind Totem", "Stoneskin Totem" } },
		offense = { "Flame Shock", "Stormstrike", "Earth Shock", "Frost Shock" },
		survival = SURVIVE,
	},
	WARRIOR = {
		plan = "Make distance  |  Dodge the burst",
		totems = { earth = { "Earthbind Totem", "Stoneskin Totem" } },
		offense = { "Frost Shock", "Stormstrike", "Earth Shock" },
		survival = SURVIVE,
	},
	MAGE = {
		plan = "Interrupt  |  Purge  |  Keep pressure",
		totems = { air = { "Grounding Totem" }, earth = { "Earthbind Totem" } },
		offense = { "Purge", "Earth Shock", "Frost Shock", "Stormstrike" },
		survival = SURVIVE,
	},
	WARLOCK = {
		plan = "Beat fear  |  Interrupt  |  Sustain",
		totems = { earth = { "Tremor Totem" }, air = { "Grounding Totem" } },
		offense = { "Earth Shock", "Purge", "Stormstrike" },
		survival = SURVIVE,
	},
	PRIEST = {
		plan = "Beat fear  |  Purge shields  |  Interrupt",
		totems = { earth = { "Tremor Totem" }, air = { "Grounding Totem" } },
		offense = { "Purge", "Earth Shock", "Stormstrike" },
		survival = SURVIVE,
	},
	HUNTER = {
		plan = "Close in  |  Shrug off slows",
		totems = { water = { "Poison Cleansing Totem" }, earth = { "Earthbind Totem" } },
		offense = { "Frost Shock", "Purge", "Stormstrike", "Earth Shock" },
		survival = SURVIVE,
	},
	PALADIN = {
		plan = "Purge  |  Interrupt heals",
		totems = { air = { "Grounding Totem" }, earth = { "Earthbind Totem" } },
		offense = { "Purge", "Earth Shock", "Stormstrike" },
		survival = SURVIVE,
	},
	SHAMAN = {
		plan = "Purge  |  Kill their totems",
		totems = { air = { "Grounding Totem" }, earth = { "Tremor Totem" } },
		offense = { "Purge", "Earth Shock", "Stormstrike" },
		survival = SURVIVE,
	},
	DRUID = {
		plan = "Purge HoTs  |  Interrupt heals",
		totems = { air = { "Grounding Totem" }, earth = { "Earthbind Totem" } },
		offense = { "Purge", "Earth Shock", "Stormstrike" },
		survival = SURVIVE,
	},
	-- Monsters, or a player whose class the game keeps hidden.
	FIGHT = {
		plan = "Stormstrike, then Earth Shock",
		totems = {},
		offense = { "Stormstrike", "Earth Shock", "Flame Shock" },
		survival = SURVIVE,
	},
}

-- Class files in the order /panic vs lists them.
Matchup.CLASSES = { "ROGUE", "WARRIOR", "MAGE", "WARLOCK", "PRIEST", "HUNTER", "PALADIN", "SHAMAN", "DRUID" }

-- Calls fn safely and returns its first result only when it is a plain (not secret) value.
local function Plain(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	local ok, v = pcall(fn, ...)
	if ok and not ns.IsSecret(v) then
		return v
	end
	return nil
end

-- Reads the target: { exists, player, hostile, class, className, name, guid }. Unknown parts stay nil.
function Matchup.ReadTarget()
	local t = { exists = Plain(UnitExists, "target") and true or false }
	if not t.exists then
		return t
	end
	t.guid = Plain(UnitGUID, "target")
	t.name = Plain(UnitName, "target")
	t.player = Plain(UnitIsPlayer, "target")
	t.hostile = Plain(UnitCanAttack, "player", "target")
	if type(UnitClass) == "function" then
		local ok, className, classFile = pcall(UnitClass, "target")
		if ok and not ns.IsSecret(classFile) and type(classFile) == "string" then
			t.class, t.className = classFile, (not ns.IsSecret(className)) and className or nil
		end
	end
	if t.player == nil and type(t.guid) == "string" then
		t.player = t.guid:match("^Player%-") ~= nil
	end
	return t
end

-- The profile for the current engagement: profile, key, target.
-- key is a class file, or "FIGHT" for monsters and unknown classes.
function Matchup.Current()
	local t = Matchup.ReadTarget()
	local pinned = ns.db and ns.db.hud and ns.db.hud.versus
	if pinned and Matchup.PROFILES[pinned] then
		return Matchup.PROFILES[pinned], pinned, t
	end
	if t.player and t.class and Matchup.PROFILES[t.class] then
		return Matchup.PROFILES[t.class], t.class, t
	end
	return Matchup.PROFILES.FIGHT, "FIGHT", t
end

-- Element of a totem by name (or spell ID), or nil when it is not a totem.
function Matchup.TotemElement(nameOrID)
	local name = nameOrID
	if type(nameOrID) == "number" and C_Spell and type(C_Spell.GetSpellName) == "function" then
		name = Plain(C_Spell.GetSpellName, nameOrID)
	end
	return type(name) == "string" and TOTEM_ELEMENT[name] or nil, name
end

-- -------------------------------------------------------------------- your totems
-- Which totem you dropped last per element, from your own casts (readable in combat). Whether it is
-- still standing is the game's secret yes/no from GetTotemInfo, handed straight to the HUD.

local dropped = {} -- element -> totem name
Matchup.dropped = dropped

-- Fills dropped from the game while totem data is readable (out of combat).
function Matchup.LearnTotems()
	if type(GetTotemInfo) ~= "function" then
		return
	end
	for element, slot in pairs(Matchup.ELEMENT_SLOT) do
		local ok, have, name = pcall(GetTotemInfo, slot)
		if ok and not ns.IsSecret(have) and not ns.IsSecret(name) then
			if have and type(name) == "string" and name ~= "" then
				dropped[element] = name:gsub("%s+[IVX]+$", "")
			elseif have == false then
				dropped[element] = nil
			end
		end
	end
end

-- Is the totem slot for element filled? true/false, a secret yes/no, or nil when unknown.
function Matchup.SlotFilled(element)
	if type(GetTotemInfo) ~= "function" then
		return nil
	end
	local ok, have = pcall(GetTotemInfo, Matchup.ELEMENT_SLOT[element])
	if not ok then
		return nil
	end
	return have
end

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
	if unit ~= "player" or ns.IsSecret(spellID) then
		return
	end
	local element, name = Matchup.TotemElement(spellID)
	if element then
		dropped[element] = name
	end
end)

ns.On("PLAYER_TOTEM_UPDATE", function()
	if not ns.InCombat() then
		Matchup.LearnTotems()
	end
end)
ns.On("PLAYER_ENTERING_WORLD", Matchup.LearnTotems)
ns.On("PLAYER_REGEN_ENABLED", Matchup.LearnTotems)
