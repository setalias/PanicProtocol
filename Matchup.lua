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

-- The fire row under offense, in every matchup (sandy 2026-12-08). Fire Nova is a totem on some
-- clients and a plain spell on others: whichever you know.
Matchup.FIRE_ROW = { "Searing Totem", "Magma Totem", { "Fire Nova Totem", "Fire Nova" } }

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
	local pinned = ns.versus -- pinned for this session only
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
-- On Forever GetTotemInfo says haveTotem=true even for an EMPTY slot (name "" and duration 0), and
-- in combat every value is secret. So a slot counts as filled from your own casts (readable in
-- combat): the totem you dropped, when, and how long that totem lasts. PLAYER_TOTEM_UPDATE for a
-- slot that does not come with a fresh cast means the totem died (killed, Grounding used, you died).
-- Out of combat the slot is read directly and each totem's real duration is learned.

local DEFAULT_DURATION = {
	["Earthbind Totem"] = 45, ["Stoneclaw Totem"] = 15, ["Grounding Totem"] = 45, ["Fire Nova Totem"] = 5,
	["Magma Totem"] = 20, ["Searing Totem"] = 45, ["Healing Stream Totem"] = 60, ["Mana Spring Totem"] = 60,
	["Mana Tide Totem"] = 12, ["Sentry Totem"] = 300,
}
local CAST_GRACE = 0.6 -- a slot update this soon after your cast belongs to that cast

local dropped = {} -- element -> totem name you dropped last
local placed = {} -- element -> { at = GetTime, duration, gone = bool }
Matchup.dropped = dropped
Matchup.placed = placed

-- Plain (not secret) value or nil.
local function Readable(v)
	if v == nil or ns.IsSecret(v) then
		return nil
	end
	return v
end

-- Totem name without a rank suffix.
local function BaseName(name)
	return (name:gsub("%s+[IVX]+$", ""))
end

-- How long a totem lasts: learned on this client, else a known default, else 5 minutes (Forever's
-- buff totems such as Mana Spring and Grace of Air last 300 s).
local function Duration(name)
	local learned = ns.db and ns.db.totemDurations and ns.db.totemDurations[name]
	return learned or DEFAULT_DURATION[name] or 300
end

-- Reads one slot directly. Returns filled (true/false), name, start, duration; nil when hidden.
local function ReadSlot(slot)
	if type(GetTotemInfo) ~= "function" then
		return nil
	end
	local ok, _, name, start, duration = pcall(GetTotemInfo, slot)
	if not ok then
		return nil
	end
	name, start, duration = Readable(name), Readable(start), Readable(duration)
	if type(name) ~= "string" or type(duration) ~= "number" then
		return nil
	end
	if name == "" or duration <= 0 then
		return false
	end
	return true, BaseName(name), start, duration
end

-- Refreshes every slot from the game while totem data is readable (out of combat).
function Matchup.LearnTotems()
	for element, slot in pairs(Matchup.ELEMENT_SLOT) do
		local filled, name, start, duration = ReadSlot(slot)
		if filled then
			dropped[element] = name
			placed[element] = { at = start or ns.Now(), duration = duration, gone = false }
			if ns.db then
				ns.db.totemDurations = ns.db.totemDurations or {}
				ns.db.totemDurations[name] = math.floor(duration + 0.5)
			end
		elseif filled == false then
			placed[element] = nil
		end
	end
end

-- Is the totem slot for element filled? true or false, from the game when readable, else from
-- your casts. nil only when nothing is known.
function Matchup.SlotFilled(element)
	local filled = ReadSlot(Matchup.ELEMENT_SLOT[element])
	if filled ~= nil then
		return filled
	end
	local p = placed[element]
	if not p then
		return false
	end
	return not p.gone and ns.Now() < p.at + p.duration
end

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
	if unit ~= "player" or ns.IsSecret(spellID) then
		return
	end
	local element, name = Matchup.TotemElement(spellID)
	if element then
		dropped[element] = name
		placed[element] = { at = ns.Now(), duration = Duration(name), gone = false }
	end
end)

local SLOT_ELEMENT = {}
for element, slot in pairs(Matchup.ELEMENT_SLOT) do
	SLOT_ELEMENT[slot] = element
end

ns.On("PLAYER_TOTEM_UPDATE", function(_, slot)
	if not ns.InCombat() then
		Matchup.LearnTotems()
		return
	end
	local element = Readable(slot) and SLOT_ELEMENT[slot]
	local p = element and placed[element]
	if p and ns.Now() > p.at + CAST_GRACE then
		p.gone = true -- the slot changed without a new cast: the totem is down
	end
end)
ns.On("PLAYER_ENTERING_WORLD", Matchup.LearnTotems)
ns.On("PLAYER_REGEN_ENABLED", Matchup.LearnTotems)
ns.On("PLAYER_DEAD", function()
	for _, p in pairs(placed) do
		p.gone = true
	end
end)
