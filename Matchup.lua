-- The matchup engine: who you are fighting, and what to have ready against them.
-- The target's class is readable in combat on Forever (probe test2), so the HUD switches
-- profiles by itself. /panic vs <class> pins a profile by hand (auto clears it).
--
-- Profiles are counterplay notes for an Enhancement Shaman, per opposing class:
--   plan      the short game plan shown under the class name
--   totems    your four totems, most important first (one per element; players can change them)
--   priority  what to press first in a fight, in order: spell names, or "totem1"/"totem2" for
--             your first/second totem. After it, missing totems by rank. Shocks left out are
--             yours to time (Earth Shock as an interrupt, Purge). Players can change the order.
--   offense   the spells on the shock row (your priority spells come first)
--   survival  spells (and "trinket", your on-use trinket)

local _, ns = ...

local Matchup = {}
ns.Matchup = Matchup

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
		totems = { "Earthbind Totem", "Poison Cleansing Totem", "Grace of Air Totem", "Magma Totem" },
		priority = { "Flame Shock", "Stormstrike", "Earth Shock" },
		offense = { "Flame Shock", "Stormstrike", "Earth Shock", "Frost Shock" },
		survival = SURVIVE,
	},
	WARRIOR = {
		plan = "Slow them  |  Heal at range  |  Hit and step out",
		totems = { "Earthbind Totem", "Grace of Air Totem", "Healing Stream Totem", "Searing Totem" },
		priority = { "totem1", "Frost Shock", "Stormstrike", "Earth Shock" },
		offense = { "Frost Shock", "Stormstrike", "Earth Shock" },
		survival = SURVIVE,
	},
	MAGE = {
		plan = "Interrupt  |  Purge  |  Keep pressure",
		totems = { "Grounding Totem", "Earthbind Totem", "Healing Stream Totem", "Searing Totem" },
		priority = { "totem1", "Stormstrike" },
		offense = { "Purge", "Earth Shock", "Frost Shock", "Stormstrike" },
		survival = SURVIVE,
	},
	WARLOCK = {
		plan = "Beat fear  |  Interrupt  |  Sustain",
		totems = { "Tremor Totem", "Grounding Totem", "Healing Stream Totem", "Magma Totem" },
		priority = { "totem1", "Stormstrike", "totem2" },
		offense = { "Earth Shock", "Purge", "Stormstrike" },
		survival = SURVIVE,
	},
	PRIEST = {
		plan = "Interrupt  |  Purge the shield  |  Stay on him",
		totems = { "Grounding Totem", "Tremor Totem", "Disease Cleansing Totem", "Searing Totem" },
		priority = { "totem1", "Stormstrike", "totem2" },
		offense = { "Purge", "Earth Shock", "Stormstrike" },
		survival = SURVIVE,
	},
	HUNTER = {
		plan = "Close in  |  Cleanse stings  |  Break line of sight",
		totems = { "Earthbind Totem", "Poison Cleansing Totem", "Windwall Totem", "Magma Totem" },
		priority = { "Frost Shock", "Stormstrike", "Earth Shock" },
		offense = { "Frost Shock", "Purge", "Stormstrike", "Earth Shock" },
		survival = SURVIVE,
	},
	PALADIN = {
		plan = "Purge  |  Interrupt heals",
		totems = { "Grounding Totem", "Earthbind Totem", "Healing Stream Totem", "Searing Totem" },
		priority = { "Stormstrike", "totem1" },
		offense = { "Purge", "Earth Shock", "Stormstrike" },
		survival = SURVIVE,
	},
	SHAMAN = {
		plan = "Purge  |  Kill their totems",
		totems = { "Grounding Totem", "Earthbind Totem", "Healing Stream Totem", "Searing Totem" },
		priority = { "totem1", "Stormstrike" },
		offense = { "Purge", "Earth Shock", "Stormstrike" },
		survival = SURVIVE,
	},
	DRUID = {
		plan = "Purge HoTs  |  Interrupt heals",
		totems = { "Grounding Totem", "Earthbind Totem", "Healing Stream Totem", "Magma Totem" },
		priority = { "Flame Shock", "Stormstrike" },
		offense = { "Purge", "Earth Shock", "Stormstrike" },
		survival = SURVIVE,
	},
	-- Melee monsters, or a player whose class the game keeps hidden. Most monster fights are
	-- short, so the damage totem goes first; Strength of Earth helps your hits; Mana Spring only
	-- pays off over a long fight; Grace of Air is the weakest drop for one monster.
	FIGHT = {
		plan = "Stormstrike, then shock",
		totems = { "Searing Totem", "Strength of Earth Totem", "Mana Spring Totem", "Grace of Air Totem" },
		priority = { "Stormstrike", "Earth Shock" },
		-- Frost Shock is always on the bar: it is the swap for monsters immune to Nature or Fire,
		-- and the bar cannot change mid-fight while it is clickable.
		offense = { "Stormstrike", "Earth Shock", "Flame Shock", "Frost Shock" },
		survival = SURVIVE,
	},
	-- Caster monsters (the game gives monsters a class: Mage and the like cast). Grounding eats
	-- a spell; Earth Shock is kept for their casts (the interrupt cue).
	CASTER = {
		plan = "Interrupt  |  Ground a spell  |  Stay in melee",
		totems = { "Searing Totem", "Grounding Totem", "Strength of Earth Totem", "Mana Spring Totem" },
		priority = { "Stormstrike", "Flame Shock" },
		offense = { "Stormstrike", "Earth Shock", "Flame Shock", "Frost Shock" },
		survival = SURVIVE,
	},
}

-- The monster matchups (not player classes).
Matchup.MONSTER = { FIGHT = true, CASTER = true }
-- Monster classes that cast (classic monsters are Warrior, Paladin, Rogue or Mage).
local CASTER_CLASS = { MAGE = true, PRIEST = true, WARLOCK = true, SHAMAN = true, DRUID = true }

-- The fire row under offense, in every matchup (sandy 2026-12-08). Fire Nova is a totem on some
-- clients and a plain spell on others: whichever you know.
Matchup.FIRE_ROW = { { "Fire Nova Totem", "Fire Nova" } } -- Searing and Magma taken off (sandy)

-- Class files in the order /panic vs lists them.
Matchup.CLASSES = { "ROGUE", "WARRIOR", "MAGE", "WARLOCK", "PRIEST", "HUNTER", "PALADIN", "SHAMAN", "DRUID" }

-- -------------------------------------------------------------------- your own picks
-- ns.db.matchups[key] = { totems = { [1..4] = name or false (none) }, plan = text }. A missing
-- entry means the built-in pick.

-- Windfury Totem is never a default pick: it does nothing for a weapon that already carries
-- your own Windfury Weapon (sandy caught this 2026-12-08). Grace of Air is the air pick instead.
-- A totem you have not learned yet stands in for one you have (low levels).
local STAND_IN = {
	["Magma Totem"] = { "Searing Totem" }, -- Magma is learned later
	["Windfury Totem"] = { "Grace of Air Totem" },
	["Windwall Totem"] = { "Grace of Air Totem" },
	["Disease Cleansing Totem"] = { "Healing Stream Totem" },
	["Poison Cleansing Totem"] = { "Healing Stream Totem" },
	["Mana Spring Totem"] = { "Healing Stream Totem" },
	["Tremor Totem"] = { "Earthbind Totem", "Stoneskin Totem" },
	["Earthbind Totem"] = { "Stoneskin Totem" },
	["Strength of Earth Totem"] = { "Stoneskin Totem" },
}

-- The totem to show for a pick: the pick when known(name) says yes, else a known stand-in, else nil.
function Matchup.Pick(name, known)
	if known(name) then
		return name
	end
	for _, other in ipairs(STAND_IN[name] or {}) do
		if known(other) then
			return other
		end
	end
	return nil
end

local merged = {} -- key -> profile with the player's picks laid over it

-- The player's saved picks for a key, or nil.
local function Custom(key)
	local all = ns.db and ns.db.matchups
	local c = type(all) == "table" and all[key]
	return type(c) == "table" and c or nil
end

-- The profile for a key (class file or FIGHT) with the player's picks, or nil.
function Matchup.Profile(key)
	local base = Matchup.PROFILES[key]
	if not base then
		return nil
	end
	if merged[key] then
		return merged[key]
	end
	local c = Custom(key) or {}
	local p = setmetatable({}, { __index = base })
	if type(c.plan) == "string" and c.plan ~= "" then
		p.plan = c.plan
	end
	local totems = {}
	for i = 1, 4 do
		local name = base.totems[i]
		if type(c.totems) == "table" and c.totems[i] ~= nil then
			name = c.totems[i]
		end
		if name then
			totems[#totems + 1] = name
		end
	end
	p.totems = totems
	local priority = {}
	for i = 1, Matchup.PRIORITY_SLOTS do
		local step = Matchup.StepAt(key, i)
		if step then
			priority[#priority + 1] = step
		end
	end
	p.priority = priority
	-- The shock row shows your priority spells first, then the rest of the matchup's spells.
	local seen, offense = {}, {}
	for _, source in ipairs({ priority, base.offense }) do
		for _, name in ipairs(source) do
			if type(name) == "string" and not name:find("^totem%d$") and not seen[name] then
				seen[name] = true
				offense[#offense + 1] = name
			end
		end
	end
	p.offense = offense
	merged[key] = p
	return p
end

Matchup.PRIORITY_SLOTS = 5
-- What a priority step may be, for pickers: { value, label }.
Matchup.STEPS = {
	{ "Flame Shock", "Flame Shock" }, { "Stormstrike", "Stormstrike" }, { "Earth Shock", "Earth Shock" },
	{ "Frost Shock", "Frost Shock" }, { "totem1", "Your 1st totem" }, { "totem2", "Your 2nd totem" },
}

-- The priority step at a place (1..PRIORITY_SLOTS) for a key: a name, or false for none.
function Matchup.StepAt(key, i)
	local c = Custom(key)
	if c and type(c.priority) == "table" then
		return c.priority[i] or false
	end
	return Matchup.PROFILES[key].priority[i] or false
end

-- Saves the step at a place for a key (false = none) and redraws.
function Matchup.SetStep(key, i, value)
	ns.db.matchups = type(ns.db.matchups) == "table" and ns.db.matchups or {}
	local c = ns.db.matchups[key] or {}
	ns.db.matchups[key] = c
	if type(c.priority) ~= "table" then
		c.priority = {}
		for n = 1, Matchup.PRIORITY_SLOTS do
			c.priority[n] = Matchup.PROFILES[key].priority[n] or false
		end
	end
	c.priority[i] = value or false
	merged = {}
	if ns.HUD and ns.HUD.Relayout then
		ns.HUD.Relayout()
	end
end

-- The pick at a priority (1-4) for a key: name, or false for none.
function Matchup.TotemAt(key, i)
	local c = Custom(key)
	if c and type(c.totems) == "table" and c.totems[i] ~= nil then
		return c.totems[i]
	end
	return Matchup.PROFILES[key].totems[i] or false
end

-- The game plan line for a key.
function Matchup.PlanOf(key)
	return Matchup.Profile(key).plan
end

-- Saves a change for a key (field "plan", or a priority number for a totem) and redraws.
function Matchup.Set(key, field, value)
	ns.db.matchups = type(ns.db.matchups) == "table" and ns.db.matchups or {}
	local c = ns.db.matchups[key] or {}
	ns.db.matchups[key] = c
	if field == "plan" then
		c.plan = value
	else
		c.totems = c.totems or {}
		c.totems[field] = value
	end
	merged = {}
	if ns.HUD and ns.HUD.Relayout then
		ns.HUD.Relayout()
	end
end

-- Back to the built-in picks for a key.
function Matchup.Reset(key)
	if type(ns.db.matchups) == "table" then
		ns.db.matchups[key] = nil
	end
	merged = {}
	if ns.HUD and ns.HUD.Relayout then
		ns.HUD.Relayout()
	end
end

-- True when you have learned a spell (by name).
function Matchup.Known(name)
	local ok, info = ns.Try(C_Spell and C_Spell.GetSpellInfo, ns.Loc(name))
	return ok and type(info) == "table" or false
end

-- -------------------------------------------------------------------- the fight's roster
-- Totems cover the whole fight, not one target. So the advice blends the picks for every enemy
-- class you have targeted this fight (the only enemies an addon can be sure of in combat).
-- An enemy leaves the roster when you see it dead or have not targeted it for a while; the
-- roster empties when the fight ends.

local ROSTER_KEEP = 30 -- seconds an enemy stays on the roster after you last targeted it
local roster = {} -- guid -> { class, seen }
local lastPlates = 0 -- when nameplates were last looked at
Matchup.roster = roster

-- Notes the current target for the roster. combat: whether you are in combat.
function Matchup.Note(target, combat)
	local now = ns.Now()
	if not combat then
		for guid in pairs(roster) do
			roster[guid] = nil
		end
	else
		for guid, e in pairs(roster) do
			if now - e.seen > ROSTER_KEEP then
				roster[guid] = nil
			end
		end
	end
	-- Enemy players whose nameplates are up count too (readable in combat, probe 2026-12-08),
	-- so the roster knows about the ones you never click on.
	if combat and now - lastPlates > 0.5 then
		lastPlates = now
		for i = 1, 40 do
			local unit = "nameplate" .. i
			if Plain(UnitExists, unit) and Plain(UnitIsPlayer, unit) and Plain(UnitCanAttack, "player", unit) then
				local ok, _, class = pcall(UnitClass, unit)
				local guid = Plain(UnitGUID, unit)
				if ok and type(class) == "string" and not ns.IsSecret(class) and Matchup.PROFILES[class]
					and type(guid) == "string" then
					if Plain(UnitIsDead, unit) then
						roster[guid] = nil
					else
						roster[guid] = { class = class, seen = now }
					end
				end
			end
		end
	end
	if not (target and target.exists and target.player and target.hostile and target.class
		and Matchup.PROFILES[target.class] and type(target.guid) == "string") then
		return
	end
	local dead = Plain(UnitIsDead, "target")
	if dead then
		roster[target.guid] = nil
	else
		roster[target.guid] = { class = target.class, seen = now }
	end
end

-- The enemy classes on the roster: class -> how many.
function Matchup.RosterClasses()
	local out = {}
	for _, e in pairs(roster) do
		out[e.class] = (out[e.class] or 0) + 1
	end
	return out
end

-- Your totems for the fight, most important first (one per element, up to four): the picks of
-- every class on the roster blended by rank; ties go to the totem already standing, then to
-- the class you are on. key: the
-- current matchup. known(name): whether you have a totem (default: learned).
function Matchup.Advice(key, known)
	known = known or Matchup.Known
	local weights = {}
	if not ns.versus then -- a pinned matchup stands alone
		for class, n in pairs(Matchup.RosterClasses()) do
			weights[class] = n
		end
	end
	if next(weights) == nil then
		weights[key] = 1
	elseif not Matchup.MONSTER[key] then
		weights[key] = (weights[key] or 0) + 0.25 -- who you are on right now breaks ties
	end
	local score, first = {}, {}
	local order = 0
	local function Add(class, weight)
		local profile = Matchup.Profile(class)
		for i, pick in ipairs(profile and profile.totems or {}) do
			local name = Matchup.Pick(pick, known)
			if name and TOTEM_ELEMENT[name] then
				score[name] = (score[name] or 0) + (5 - i) * weight
				if not first[name] then
					order = order + 1
					first[name] = order
				end
			end
		end
	end
	if weights[key] then
		Add(key, weights[key]) -- first, so the current matchup's order breaks ties
	end
	for _, class in ipairs(Matchup.CLASSES) do
		if weights[class] and class ~= key then
			Add(class, weights[class])
		end
	end
	-- A totem that is standing keeps its place unless another is clearly better (no flip-flop
	-- every time you change target). The bonus only settles which totem an element gets; the
	-- left-to-right order stays by need.
	local keep = {}
	for element, name in pairs(Matchup.dropped or {}) do
		if score[name] and Matchup.SlotFilled(element) == true then
			keep[name] = 1.5
		end
	end
	local best = {} -- element -> name
	for name, s in pairs(score) do
		local element = TOTEM_ELEMENT[name]
		local b = best[element]
		local mine, theirs = s + (keep[name] or 0), b and (score[b] + (keep[b] or 0))
		if not b or mine > theirs or (mine == theirs and first[name] < first[b]) then
			best[element] = name
		end
	end
	local list = {}
	for _, name in pairs(best) do
		list[#list + 1] = name
	end
	table.sort(list, function(a, b)
		if score[a] ~= score[b] then
			return score[a] > score[b]
		end
		return first[a] < first[b]
	end)
	return list
end

-- Every totem any matchup asks for (your picks included), in a steady order, for the click grid.
function Matchup.TotemKit(known)
	known = known or Matchup.Known
	local seen, list = {}, {}
	local keys = {}
	for _, class in ipairs(Matchup.CLASSES) do
		keys[#keys + 1] = class
	end
	keys[#keys + 1] = "FIGHT"
	keys[#keys + 1] = "CASTER"
	for _, class in ipairs(keys) do
		for _, pick in ipairs(Matchup.Profile(class).totems) do
			local name = Matchup.Pick(pick, known)
			if name and TOTEM_ELEMENT[name] and not seen[name] then
				seen[name] = true
				list[#list + 1] = name
			end
		end
	end
	return list
end

-- Every offense spell any matchup uses, in a steady order.
function Matchup.OffenseKit()
	local seen, list = {}, {}
	local keys = { "FIGHT", "CASTER" }
	for _, class in ipairs(Matchup.CLASSES) do
		keys[#keys + 1] = class
	end
	for _, class in ipairs(keys) do
		for _, name in ipairs(Matchup.PROFILES[class].offense) do
			if type(name) == "string" and not seen[name] then
				seen[name] = true
				list[#list + 1] = name
			end
		end
	end
	return list
end

-- The totem to drop for an element right now: the fight's advice for that element, else the
-- one you dropped last there, else nil.
function Matchup.TotemFor(element)
	local _, key = Matchup.Current()
	for _, name in ipairs(Matchup.Advice(key)) do
		if TOTEM_ELEMENT[name] == element then
			return name
		end
	end
	return Matchup.dropped and Matchup.dropped[element] or nil
end

-- Every totem by element, for pickers: { { element, { names } } } in element order.
function Matchup.AllTotems()
	local by = { earth = {}, fire = {}, water = {}, air = {} }
	for name, element in pairs(TOTEM_ELEMENT) do
		table.insert(by[element], name)
	end
	local out = {}
	for _, element in ipairs({ "earth", "fire", "water", "air" }) do
		table.sort(by[element])
		out[#out + 1] = { element, by[element] }
	end
	return out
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
	t.dead = Plain(UnitIsDead, "target")
	t.critter = type(UnitCreatureType) == "function" and Plain(UnitCreatureType, "target") == "Critter" or nil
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
-- key is a class file, "CASTER" for caster monsters, or "FIGHT" for other monsters and unknown classes.
-- -------------------------------------------------------------------- immune monsters
-- Some monsters shrug off a whole school (Magma Elementals and Nature, sandy 2026-12-11). The HUD
-- then swaps the spell for one that lands: Earth Shock -> Frost Shock, and drops the rest of that
-- school. Known per monster: a starter list by name, what you mark with /panic immune, and what
-- the game reports as IMMUNE on your target (UNIT_COMBAT, if Forever lets it through: UNVERIFIED).
-- Good enough for now, not perfect (sandy).

Matchup.SCHOOL = {
	["Earth Shock"] = "nature", ["Lightning Bolt"] = "nature", ["Chain Lightning"] = "nature",
	["Flame Shock"] = "fire", ["Frost Shock"] = "frost",
}
local SCHOOL_BIT = { [8] = "nature", [4] = "fire", [16] = "frost" }
-- The premade list by creature ID (ImmuneData.lua, classic data): n Nature, f Fire, r Frost.
local DATA_SCHOOL = { n = "nature", f = "fire", r = "frost" }
-- The swap for a spell the target is immune to (nil: just leave it out).
local SWAP = { ["Earth Shock"] = "Frost Shock", ["Flame Shock"] = "Frost Shock" }

-- The key a monster is remembered by: its creature ID from the GUID, else its name.
function Matchup.MonsterKey(t)
	local guid = t and t.guid
	if type(guid) == "string" then
		local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
		if (kind == "Creature" or kind == "Vehicle") and id then
			return "npc:" .. id
		end
	end
	return t and t.name and ("name:" .. t.name) or nil
end

-- Schools the target is immune to: { nature = true, ... } or nil. Players are never marked.
function Matchup.Immune(t)
	if not (t and t.exists and not t.player) then
		return nil
	end
	local out = {}
	local key = Matchup.MonsterKey(t)
	local code = key and ns.IMMUNE_DATA and ns.IMMUNE_DATA[tonumber(key:match("^npc:(%d+)$") or "")]
	for c in (code or ""):gmatch(".") do
		out[DATA_SCHOOL[c]] = true
	end
	-- What you marked or the game reported wins: true adds, false takes a listed school away.
	local saved = ns.db and ns.db.immune or {}
	for _, mine in ipairs({ t.name and saved["name:" .. t.name] or false, key and saved[key] or false }) do
		if mine then
			for school, on in pairs(mine) do
				out[school] = on or nil
			end
		end
	end
	return next(out) and out or nil
end

-- Marks (or clears, school nil) the target as immune to a school. Returns the key used.
function Matchup.MarkImmune(t, school)
	local key = Matchup.MonsterKey(t)
	if not key or not ns.db then
		return nil
	end
	ns.db.immune = ns.db.immune or {}
	if school then
		ns.db.immune[key] = ns.db.immune[key] or {}
		ns.db.immune[key][school] = true
	else
		-- Clear: none of your spells are shrugged off, the premade list included.
		ns.db.immune[key] = { nature = false, fire = false, frost = false }
		if t.name then
			ns.db.immune["name:" .. t.name] = nil
		end
	end
	merged = {}
	return key
end

-- A list with the spells the target is immune to swapped or left out (no duplicates).
local function Without(list, immune)
	local out, seen = {}, {}
	for _, step in ipairs(list or {}) do
		local school = type(step) == "string" and Matchup.SCHOOL[step]
		local name = step
		if school and immune[school] then
			name = SWAP[step]
			if name and immune[Matchup.SCHOOL[name]] then
				name = nil
			end
		end
		if name and not seen[name] then
			seen[name] = true
			out[#out + 1] = name
		end
	end
	return out
end

-- The profile as it applies to this target: immune spells swapped out.
local function ForTarget(profile, t)
	local immune = profile and Matchup.Immune(t)
	if not immune or next(immune) == nil then
		return profile
	end
	local p = setmetatable({}, { __index = profile })
	p.priority = Without(profile.priority or profile.offense, immune)
	p.offense = Without(profile.offense, immune)
	p.immune = immune
	return p
end

-- Last nature/fire/frost spell you cast, for an IMMUNE report whose school is hidden.
local lastSchool, lastSchoolAt = nil, -100
ns.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
	if unit ~= "player" or ns.IsSecret(spellID) or not (C_Spell and type(C_Spell.GetSpellName) == "function") then
		return
	end
	local name = Plain(C_Spell.GetSpellName, spellID)
	local school = type(name) == "string" and Matchup.SCHOOL[ns.Eng(name)]
	if school then
		lastSchool, lastSchoolAt = school, ns.Now()
	end
end)
-- The game says your target was immune: remember it for this monster. Damage of a school
-- landing on it proves the opposite: an "Immune" right next to a hit of the same school is only
-- the spell's side effect (Frost Shock's slow on an elemental, sandy 2026-12-11), and a hit later
-- takes a wrong mark back.
local lastWound = {} -- school -> GetTime of your last hit of it on the target
ns.On("UNIT_COMBAT", function(_, unit, action, _, _, school)
	if unit ~= "target" or ns.IsSecret(action) then
		return
	end
	if action == "WOUND" then
		local s = not ns.IsSecret(school) and SCHOOL_BIT[school]
		if s then
			lastWound[s] = ns.Now()
			local t = Matchup.ReadTarget()
			local known = Matchup.Immune(t)
			local key = Matchup.MonsterKey(t)
			if known and known[s] and key and ns.db then
				ns.db.immune = ns.db.immune or {}
				ns.db.immune[key] = ns.db.immune[key] or {}
				ns.db.immune[key][s] = false -- also overrides the premade list
				ns.Log("Unlearned: " .. tostring(t.name) .. " took " .. s .. " damage")
			end
		end
		return
	end
	if action ~= "IMMUNE" then
		return
	end
	local s = not ns.IsSecret(school) and SCHOOL_BIT[school]
	if not s and ns.Now() - lastSchoolAt < 2 then
		s = lastSchool
	end
	local t = Matchup.ReadTarget()
	if not (s and t.exists and not t.player) then
		return
	end
	local at = ns.Now()
	-- Judged a moment later: the hit of the same spell may be reported right after its "Immune".
	local function Judge()
		if math.abs((lastWound[s] or -100) - at) < 1.5 then
			return -- the damage landed; only a side effect was shrugged off
		end
		Matchup.MarkImmune(t, s)
		ns.Log("Learned: " .. tostring(t.name) .. " is immune to " .. s)
		if ns.HUD and ns.HUD.Relayout then
			ns.HUD.Relayout()
		end
	end
	if C_Timer and type(C_Timer.After) == "function" then
		C_Timer.After(0.6, Judge)
	else
		Judge()
	end
end)

function Matchup.Current()
	local t = Matchup.ReadTarget()
	local pinned = ns.versus -- pinned for this session only
	if pinned and Matchup.PROFILES[pinned] then
		return Matchup.Profile(pinned), pinned, t
	end
	if t.player and t.class and Matchup.PROFILES[t.class] then
		return Matchup.Profile(t.class), t.class, t
	end
	local key = (t.exists and not t.player and CASTER_CLASS[t.class or ""]) and "CASTER" or "FIGHT"
	return ForTarget(Matchup.Profile(key), t), key, t
end

-- Element of a totem by name (or spell ID), or nil when it is not a totem.
function Matchup.TotemElement(nameOrID)
	local name = nameOrID
	if type(nameOrID) == "number" and C_Spell and type(C_Spell.GetSpellName) == "function" then
		name = Plain(C_Spell.GetSpellName, nameOrID)
		name = type(name) == "string" and ns.Eng(name) or name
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
	if Matchup.preview then -- a settings preview stands its totems itself
		return Matchup.preview[element] ~= nil
	end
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

-- Seconds left on the totem you dropped for an element, if it is the named one and still
-- standing by your own timing; nil otherwise.
function Matchup.TimeLeft(element, name)
	if Matchup.preview then
		local e = Matchup.preview[element]
		return e and e.name == name and e.left or nil
	end
	local p = placed[element]
	if not p or p.gone or dropped[element] ~= name then
		return nil
	end
	local filled = Matchup.SlotFilled(element)
	if not ns.IsSecret(filled) and filled == false then
		return nil
	end
	local left = p.at + p.duration - ns.Now()
	return left > 0 and left or nil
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
