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
local L = ns.L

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
		plan = L["Control melee  |  Stop resets  |  Heal"],
		totems = { "Earthbind Totem", "Poison Cleansing Totem", "Grace of Air Totem", "Magma Totem" },
		priority = { "Flame Shock", "Stormstrike", "Earth Shock" },
		offense = { "Flame Shock", "Stormstrike", "Earth Shock", "Frost Shock" },
		survival = SURVIVE,
	},
	WARRIOR = {
		plan = L["Earthbind first  |  Frost Shock them  |  Heal in melee"],
		totems = { "Earthbind Totem", "Grace of Air Totem", "Healing Stream Totem", "Searing Totem" },
		priority = { "totem1", "Frost Shock", "Stormstrike", "Earth Shock" },
		offense = { "Frost Shock", "Stormstrike", "Earth Shock" },
		survival = SURVIVE,
	},
	MAGE = {
		plan = L["Interrupt  |  Purge  |  Keep pressure"],
		totems = { "Grounding Totem", "Earthbind Totem", "Healing Stream Totem", "Searing Totem" },
		priority = { "totem1", "Stormstrike" },
		offense = { "Purge", "Earth Shock", "Frost Shock", "Stormstrike" },
		survival = SURVIVE,
	},
	WARLOCK = {
		plan = L["Beat fear  |  Interrupt  |  Sustain"],
		totems = { "Tremor Totem", "Grounding Totem", "Healing Stream Totem", "Magma Totem" },
		priority = { "totem1", "Stormstrike", "totem2" },
		offense = { "Earth Shock", "Purge", "Stormstrike" },
		survival = SURVIVE,
	},
	PRIEST = {
		plan = L["Interrupt  |  Purge the shield  |  Stay on him"],
		-- Tremor first (2026-12-23): Psychic Scream takes you out of the fight.
		totems = { "Tremor Totem", "Grounding Totem", "Disease Cleansing Totem", "Searing Totem" },
		priority = { "totem1", "Stormstrike", "totem2" },
		offense = { "Purge", "Earth Shock", "Stormstrike" },
		survival = SURVIVE,
	},
	HUNTER = {
		plan = L["Close in  |  Cleanse stings  |  Break line of sight"],
		totems = { "Earthbind Totem", "Poison Cleansing Totem", "Windwall Totem", "Magma Totem" },
		priority = { "Frost Shock", "Stormstrike", "Earth Shock" },
		offense = { "Frost Shock", "Purge", "Stormstrike", "Earth Shock" },
		survival = SURVIVE,
	},
	PALADIN = {
		plan = L["Purge  |  Interrupt heals"],
		totems = { "Grounding Totem", "Earthbind Totem", "Healing Stream Totem", "Searing Totem" },
		priority = { "Stormstrike", "totem1" },
		offense = { "Purge", "Earth Shock", "Stormstrike" },
		survival = SURVIVE,
	},
	SHAMAN = {
		plan = L["Purge  |  Kill their totems"],
		totems = { "Grounding Totem", "Earthbind Totem", "Healing Stream Totem", "Searing Totem" },
		priority = { "totem1", "Stormstrike" },
		offense = { "Purge", "Earth Shock", "Stormstrike" },
		survival = SURVIVE,
	},
	DRUID = {
		plan = L["Purge HoTs  |  Interrupt heals"],
		totems = { "Grounding Totem", "Earthbind Totem", "Healing Stream Totem", "Magma Totem" },
		priority = { "Flame Shock", "Stormstrike" },
		offense = { "Purge", "Earth Shock", "Stormstrike" },
		survival = SURVIVE,
	},
	-- Melee monsters, or a player whose class the game keeps hidden. Most monster fights are
	-- short, so the damage totem goes first; Strength of Earth helps your hits; Mana Spring only
	-- pays off over a long fight; Grace of Air is the weakest drop for one monster.
	FIGHT = {
		plan = L["Stormstrike, then shock"],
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
		plan = L["Interrupt  |  Ground a spell  |  Stay in melee"],
		totems = { "Searing Totem", "Grounding Totem", "Strength of Earth Totem", "Mana Spring Totem" },
		priority = { "Stormstrike", "Flame Shock" },
		offense = { "Stormstrike", "Earth Shock", "Flame Shock", "Frost Shock" },
		survival = SURVIVE,
	},
	-- Battlegrounds, as Enhancement (asked 2026-12-23: Healing Stream for water, not Mana Spring).
	-- These four stand whoever is around you; an enemy player you target swaps one of them
	-- (BATTLEGROUND_ANSWER). Windfury is here for the players around you.
	BATTLEGROUND = {
		plan = L["Stormstrike, then shock"],
		totems = { "Healing Stream Totem", "Strength of Earth Totem", "Windfury Totem", "Searing Totem" },
		priority = { "Stormstrike", "Earth Shock" },
		offense = { "Stormstrike", "Earth Shock", "Flame Shock", "Frost Shock" },
		survival = SURVIVE,
	},
	-- Healer mode (Restoration, 2026-12-12): the totems are for your own party of five, and
	-- the spell row is what a healer times, not shocks. Which of the two applies follows who is
	-- in your party (Matchup.HealKey). No fire totem by default: it would cost mana every minute.
	-- Totem picks are classic habits, UNVERIFIED on Forever; both are yours to change on the
	-- Matchups page. Riptide leads the spell row with its time left, then Earth Shock's cooldown
	-- (asked 2026-12-16).
	HEALMELEE = {
		plan = L["Totems down  |  Mana Tide when low"],
		totems = { "Windfury Totem", "Strength of Earth Totem", "Mana Spring Totem", "Searing Totem" },
		priority = {},
		offense = { "Riptide", "Earth Shock", "Nature's Swiftness", "Mana Tide Totem" },
		survival = SURVIVE,
		fireRow = {},
		heal = true,
	},
	HEALCASTER = {
		plan = L["Totems down  |  Mana Tide when low"],
		-- One per element every time (asked 2026-12-17: "only one totem showing is not ok", "not
		-- having 4 recommended seems to leave money on the table"). Searing for fire: cheap damage;
		-- what you drop is yours to decide.
		totems = { "Mana Spring Totem", "Strength of Earth Totem", "Tranquil Air Totem", "Searing Totem" },
		priority = {},
		offense = { "Riptide", "Earth Shock", "Nature's Swiftness", "Mana Tide Totem" },
		survival = SURVIVE,
		fireRow = {},
		heal = true,
	},
}

-- The healer matchups (your party, not an enemy).
Matchup.HEAL = { HEALMELEE = true, HEALCASTER = true }
-- Party classes that swing weapons: one of them makes it a melee group.
local MELEE_CLASS = { WARRIOR = true, ROGUE = true }

-- The healer matchup for your party right now: melee group when a Warrior or Rogue is in it.
function Matchup.HealKey()
	for i = 1, 4 do
		local ok, _, class = pcall(UnitClass, "party" .. i)
		if ok and type(class) == "string" and not ns.IsSecret(class) and MELEE_CLASS[class] then
			return "HEALMELEE"
		end
	end
	return "HEALCASTER"
end

-- The matchups that are not a player class: monsters, and a battleground with no enemy player targeted.
Matchup.MONSTER = { FIGHT = true, CASTER = true, BATTLEGROUND = true }
-- Monster classes that cast (classic monsters are Warrior, Paladin, Rogue or Mage).
local CASTER_CLASS = { MAGE = true, PRIEST = true, WARLOCK = true, SHAMAN = true, DRUID = true }

-- The fire row under offense, in every matchup (2026-12-08). Fire Nova is a totem on some
-- clients and a plain spell on others: whichever you know.
Matchup.FIRE_ROW = { { "Fire Nova Totem", "Fire Nova" } } -- Searing and Magma taken off

-- Class files in the order /panic vs lists them.
Matchup.CLASSES = { "ROGUE", "WARRIOR", "MAGE", "WARLOCK", "PRIEST", "HUNTER", "PALADIN", "SHAMAN", "DRUID" }

-- -------------------------------------------------------------------- your own picks
-- ns.db.matchups[key] = { totems = { [1..4] = name or false (none) }, plan = text }. A missing
-- entry means the built-in pick.

-- Windfury Totem is never a default pick: it does nothing for a weapon that already carries
-- your own Windfury Weapon (caught 2026-12-08). Grace of Air is the air pick instead.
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
	-- Tranquil Air is not on every Forever Shaman (a player's spellbook, 2026-12-16): the caster
	-- group then gets Grace of Air, so the air slot is never empty.
	["Tranquil Air Totem"] = { "Grace of Air Totem", "Windfury Totem" },
}

-- The totem to show for a pick: the pick when known(name) says yes, else a known stand-in, else nil.
-- Totems someone else in your party keeps up (asked 2026-12-17: another Shaman "will always do
-- Grace of Air"): left out of every suggestion until the party changes. Shift + right click a
-- totem tile on the HUD, or /panic skip. Not saved: a new group starts clean.
local covered, coveredBy = {}, {}
Matchup.covered = covered

local function PartyGUIDs()
	local out = {}
	for i = 1, 4 do
		local guid = Plain(UnitGUID, "party" .. i)
		if type(guid) == "string" then
			out[guid] = true
		end
	end
	return out
end

-- Marks a totem as covered by your party (on = true), or takes the mark off (false / nil = flip).
-- Returns the new state.
function Matchup.SetCovered(name, on)
	if type(name) ~= "string" or not TOTEM_ELEMENT[name] then
		return nil
	end
	if on == nil then
		on = not covered[name]
	end
	covered[name] = on or nil
	if on and not next(coveredBy) then
		coveredBy = PartyGUIDs()
	end
	if not next(covered) then
		coveredBy = {}
	end
	return on
end

-- True when the party keeps this totem up (marked by you).
function Matchup.IsCovered(name)
	return name ~= nil and covered[name] == true
end

-- Forgets every mark.
function Matchup.ClearCovered()
	for k in pairs(covered) do
		covered[k] = nil
	end
	coveredBy = {}
end

-- The party changed: the marks go once someone who was there when you marked is gone, or you
-- left the group.
function Matchup.CheckCovered()
	if not next(covered) then
		return false
	end
	local inGroup = type(_G.IsInGroup) == "function" and _G.IsInGroup()
	local now = PartyGUIDs()
	local gone = not inGroup
	for guid in pairs(coveredBy) do
		gone = gone or not now[guid]
	end
	if gone then
		Matchup.ClearCovered()
		return true
	end
	return false
end

function Matchup.Pick(name, known)
	if known(name) and not covered[name] then
		return name
	end
	for _, other in ipairs(STAND_IN[name] or {}) do
		if known(other) and not covered[other] then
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
	{ "Frost Shock", "Frost Shock" }, { "totem1", L["Your 1st totem"] }, { "totem2", L["Your 2nd totem"] },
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

-- Enemies around you by their nameplates (any you can attack, alive), looked at twice a second.
-- For the big pull glow (asked 2026-12-17, the Mana Remnant overpull: 13 at once).
Matchup.BIG_PULL = 6
local plateCount, platesAt = 0, -100
function Matchup.EnemyCount()
	local now = ns.Now()
	if now - platesAt < 0.5 then
		return plateCount
	end
	platesAt = now
	local n = 0
	for i = 1, 40 do
		local unit = "nameplate" .. i
		if Plain(UnitExists, unit) and Plain(UnitCanAttack, "player", unit) and not Plain(UnitIsDead, unit) then
			n = n + 1
		end
	end
	plateCount = n
	return n
end

-- A pack for Magma Totem (Enhancement only, asked 2026-12-20: "why do we never put down magma?
-- it's aoe"; not for a healer: its mana and its threat on the whole pack). Enemies with a
-- nameplate that are in the fight (UnitAffectingCombat; when the game hides that in a fight,
-- every live enemy plate counts). UNVERIFIED in game whether that read is plain on Forever.
Matchup.PACK = 3
local packCount, packAt = 0, -100
function Matchup.PackCount()
	local now = ns.Now()
	if now - packAt < 0.5 then
		return packCount
	end
	packAt = now
	local n = 0
	for i = 1, 40 do
		local unit = "nameplate" .. i
		if Plain(UnitExists, unit) and Plain(UnitCanAttack, "player", unit) and not Plain(UnitIsDead, unit) then
			local ok, fighting = pcall(UnitAffectingCombat, unit)
			if ok and (fighting == true or ns.IsSecret(fighting)) then
				n = n + 1
			end
		end
	end
	packCount = n
	return n
end

-- The profile with Magma Totem in Searing's place when count enemies make a pack (a fire
-- answer such as Frost Resistance keeps its slot). Magma not learned yet: Searing stays.
function Matchup.WithPack(p, count, known)
	if not (p and (count or 0) >= Matchup.PACK) then
		return p
	end
	known = known or Matchup.Known
	if not known("Magma Totem") then
		return p
	end
	local totems, swapped = {}, false
	for i, name in ipairs(p.totems or {}) do
		if name == "Searing Totem" then
			name, swapped = "Magma Totem", true
		end
		totems[i] = name
	end
	if not swapped then
		return p
	end
	local out = setmetatable({}, { __index = p })
	out.totems = totems
	return out
end

-- Enemy players who have you targeted before the fight (asked 2026-12-23: "an enemy must
-- generally target me first ... get the totems up and in the correct order for the incoming
-- fight"). The four totems button locks when the fight starts, so their class has to be known by
-- then. Read from nameplates, your focus and what is under your mouse, out of combat only: an
-- enemy without a nameplate (too far, stealthed, nameplates off) can't be seen.
local INCOMING_KEEP = 15 -- seconds one counts after they last had you targeted
local INCOMING_LOOK = 0.2
local INCOMING_UNITS = { "focus", "mouseover" }
for i = 1, 40 do
	INCOMING_UNITS[#INCOMING_UNITS + 1] = "nameplate" .. i
end
local incoming = {} -- guid -> { class, seen }
local incomingLook, incomingLogged = -100, nil

local function LookForIncoming(now)
	for _, unit in ipairs(INCOMING_UNITS) do
		if Plain(UnitExists, unit) and Plain(UnitIsPlayer, unit) and Plain(UnitCanAttack, "player", unit) then
			local guid = Plain(UnitGUID, unit)
			if type(guid) == "string" then
				if Plain(UnitIsDead, unit) then
					incoming[guid] = nil
				elseif Plain(_G.UnitIsUnit, unit .. "target", "player") then
					local ok, _, class = pcall(UnitClass, unit)
					if ok and not ns.IsSecret(class) and type(class) == "string" and Matchup.PROFILES[class] then
						incoming[guid] = { class = class, seen = now }
					end
				end
			end
		end
	end
end

-- The class of the enemy player coming for you (the class most of them are, the latest on a
-- tie), or nil. In a fight: whoever was coming when it started, for as long as the roster keeps
-- an enemy.
function Matchup.Incoming()
	if not ns.db or ns.db.hud.showOnTargeted == false then
		return nil
	end
	local now, combat = ns.Now(), ns.InCombat()
	if not combat and now - incomingLook >= INCOMING_LOOK then
		incomingLook = now
		LookForIncoming(now)
	end
	local count, latest, best = {}, {}, nil
	for guid, e in pairs(incoming) do
		if now - e.seen > (combat and ROSTER_KEEP or INCOMING_KEEP) then
			incoming[guid] = nil
		else
			count[e.class] = (count[e.class] or 0) + 1
			latest[e.class] = math.max(latest[e.class] or 0, e.seen)
		end
	end
	for class, n in pairs(count) do
		if not best or n > count[best] or (n == count[best] and latest[class] > latest[best]) then
			best = class
		end
	end
	if best ~= incomingLogged then
		incomingLogged = best
		if best then
			ns.Log("Targeted by an enemy " .. best:lower() .. ": totems for that class")
		end
	end
	return best
end
-- Whoever came for the last fight is not coming for the next one until they target you again.
ns.On("PLAYER_REGEN_ENABLED", function()
	for guid in pairs(incoming) do
		incoming[guid] = nil
	end
end)

-- The class whose totems to show in place of the target's: someone is coming for you and the
-- target says nothing about it (no live enemy, a monster before the fight, or an enemy player
-- whose class the game hides).
local function IncomingFor(t)
	local class = Matchup.Incoming()
	if not class then
		return nil
	end
	if not (t.exists and t.hostile) or t.dead or t.critter then
		return class
	end
	if t.player then
		return not t.class and class or nil
	end
	return not ns.InCombat() and class or nil
end

-- Notes the current target for the roster. combat: whether you are in combat.
function Matchup.Note(target, combat)
	local now = ns.Now()
	if not combat then
		for guid in pairs(roster) do
			roster[guid] = nil
		end
		-- Those who have you targeted are in the fight from its first second.
		if Matchup.Incoming() then
			for guid, e in pairs(incoming) do
				roster[guid] = { class = e.class, seen = e.seen }
			end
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
function Matchup.Advice(key, known, current)
	known = known or Matchup.Known
	local weights = {}
	-- A pinned matchup stands alone; so do your party's and a battleground's totems.
	if not ns.versus and not Matchup.HEAL[key] and not (current and current.battleground) then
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
		-- The current matchup as it applies to this target (monster threats first), when given.
		local profile = (class == key and current) or Matchup.Profile(class)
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
	if Matchup.InBattleground() then
		keys[#keys + 1] = "BATTLEGROUND"
	end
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
	local profile, key = Matchup.Current()
	for _, name in ipairs(Matchup.Advice(key, nil, profile)) do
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
-- unit: another unit to read the same way ("focustarget"); default your target.
function Matchup.ReadTarget(unit)
	unit = unit or "target"
	local t = { exists = Plain(UnitExists, unit) and true or false, unit = unit }
	if not t.exists then
		return t
	end
	t.guid = Plain(UnitGUID, unit)
	t.name = Plain(UnitName, unit)
	t.player = Plain(UnitIsPlayer, unit)
	t.hostile = Plain(UnitCanAttack, "player", unit)
	t.dead = Plain(UnitIsDead, unit)
	t.critter = type(UnitCreatureType) == "function" and Plain(UnitCreatureType, unit) == "Critter" or nil
	if type(UnitClass) == "function" then
		local ok, className, classFile = pcall(UnitClass, unit)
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
-- Some monsters shrug off a whole school (Magma Elementals and Nature, 2026-12-11). The HUD
-- then swaps the spell for one that lands: Earth Shock -> Frost Shock, and drops the rest of that
-- school. Known per monster: a starter list by name, what you mark with /panic immune, and what
-- the game reports as IMMUNE on your target (UNIT_COMBAT, if Forever lets it through: UNVERIFIED).
-- Good enough for now, not perfect.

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

-- A monster's name for the log: its name, or "monster <ID>" when the game hides the name in a
-- fight (the log said "Learned: nil ..." in Dire Maul, 2026-12-16).
function Matchup.Who(t)
	if t and type(t.name) == "string" then
		return t.name
	end
	local id = Matchup.NpcID(t)
	return id and ("monster " .. id) or "a monster"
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
	-- High resistance (100+ in the list): the shock of that school swaps too, but Lightning Bolt
	-- still shows (it may land).
	local traits = profile and profile.traits
	local avoid = {}
	for school in pairs(immune or {}) do
		avoid[school] = true
	end
	local key = Matchup.MonsterKey(t)
	local cleared = key and ns.db and ns.db.immune and ns.db.immune[key] or {}
	for _, school in ipairs({ "fire", "nature", "frost" }) do
		local resist = traits and traits["resist" .. school:sub(1, 1):upper() .. school:sub(2)]
		if resist and cleared[school] ~= false then -- /panic immune clear: your shocks land
			avoid[school] = true
		end
	end
	if next(avoid) == nil then
		return profile
	end
	local p = setmetatable({}, { __index = profile })
	p.priority = Without(profile.priority or profile.offense, avoid)
	p.offense = Without(profile.offense, avoid)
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
-- the spell's side effect (Frost Shock's slow on an elemental, 2026-12-11), and a hit later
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
		ns.Log("Learned: " .. Matchup.Who(t) .. " is immune to " .. s)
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

-- -------------------------------------------------------------------- what monsters do
-- MobData.lua lists what classic monsters do (fear, poison, heals, can't be interrupted ...), by
-- creature ID; DUNGEON_DATA what a dungeon's monsters often do. Your own fights teach more
-- (ns.db.traits, wins over the list). Forever may differ from classic: all of it is a guess
-- until a fight shows it.
local TRAIT = {
	T = "fear", P = "poison", D = "disease", H = "heals", B = "buff", C = "caster", I = "noInterrupt",
	R = "runner", S = "noSlow", E = "elite", f = "fire", n = "nature", r = "frost",
	["1"] = "resistFire", ["2"] = "resistNature", ["3"] = "resistFrost",
}
Matchup.TRAIT = TRAIT
local LETTER = {}
for letter, name in pairs(TRAIT) do
	LETTER[name] = letter
end
Matchup.TRAIT_LETTER = LETTER
-- The totem that answers a threat, first answer first.
local ANSWER = {
	{ "fear", "Tremor Totem" }, { "poison", "Poison Cleansing Totem" }, { "disease", "Disease Cleansing Totem" },
}
-- Resistance totems: only for elites and dungeons (one caster in the open dies first).
local RESIST_TOTEM = {
	{ "fire", "Fire Resistance Totem" }, { "frost", "Frost Resistance Totem" }, { "nature", "Nature Resistance Totem" },
}

-- The creature ID of a monster target, or nil.
function Matchup.NpcID(t)
	local key = Matchup.MonsterKey(t)
	return tonumber(key and key:match("^npc:(%d+)$") or "")
end

-- The map ID while you are inside a dungeon or raid, else nil.
function Matchup.Dungeon()
	if type(GetInstanceInfo) ~= "function" then
		return nil
	end
	local ok, _, kind, _, _, _, _, _, mapID = pcall(GetInstanceInfo)
	if ok and (kind == "party" or kind == "raid") and type(mapID) == "number" and not ns.IsSecret(mapID) then
		return mapID
	end
	return nil
end

-- What the monster does: { fear = true, ... } plus area = { ... } for the dungeon you are in,
-- or nil. Players never get traits.
function Matchup.Traits(t)
	if not (t and t.exists and not t.player) or (ns.db and ns.db.hud.mobData == false) then
		return nil
	end
	local out = {}
	local id = Matchup.NpcID(t)
	for c in ((id and ns.MOB_DATA and ns.MOB_DATA[id]) or ""):gmatch(".") do
		if TRAIT[c] then
			out[TRAIT[c]] = true
		end
	end
	local key = Matchup.MonsterKey(t)
	local learned = key and ns.db and ns.db.traits and ns.db.traits[key]
	for c, on in pairs(learned or {}) do
		if TRAIT[c] then
			out[TRAIT[c]] = on or nil
		end
	end
	local map = Matchup.Dungeon()
	local area = map and ns.DUNGEON_DATA and ns.DUNGEON_DATA[map]
	if area then
		out.area = {}
		for c in area:gmatch(".") do
			out.area[#out.area + 1] = TRAIT[c]
		end
	end
	return next(out) and out or nil
end

-- Remembers (on true / false) or forgets (nil) one trait for a monster. Returns the key.
function Matchup.Learn(t, trait, on)
	local key = Matchup.MonsterKey(t)
	local letter = LETTER[trait]
	if not (key and letter and ns.db) then
		return nil
	end
	ns.db.traits = ns.db.traits or {}
	ns.db.traits[key] = ns.db.traits[key] or {}
	ns.db.traits[key][letter] = on
	if next(ns.db.traits[key]) == nil then
		ns.db.traits[key] = nil
	end
	return key
end

-- Forgets everything your fights taught about a monster (back to the list).
function Matchup.ForgetTraits(t)
	local key = Matchup.MonsterKey(t)
	if key and ns.db and ns.db.traits then
		ns.db.traits[key] = nil
	end
	return key
end

local function Has(list, value)
	for _, v in ipairs(list or {}) do
		if v == value then
			return true
		end
	end
	return false
end

-- The four totems for this monster: answers to what it does first (one per element), then the
-- matchup's own picks for the elements left.
local function ThreatTotems(base, traits)
	local out, used = {}, {}
	local function Take(name)
		local element = TOTEM_ELEMENT[name]
		if #out < 4 and element and not used[element] and Matchup.Known(name) then
			used[element] = true
			out[#out + 1] = name
		end
	end
	for _, a in ipairs(ANSWER) do
		if traits[a[1]] then
			Take(a[2])
		end
	end
	if traits.elite then
		for _, r in ipairs(RESIST_TOTEM) do
			if traits[r[1]] then
				Take(r[2])
			end
		end
	end
	-- The dungeon's common threats, after the monster's own.
	for _, threat in ipairs(traits.area or {}) do
		for _, list in ipairs({ ANSWER, RESIST_TOTEM }) do
			for _, a in ipairs(list) do
				if a[1] == threat then
					Take(a[2])
				end
			end
		end
	end
	for _, pick in ipairs(base or {}) do
		local name = pick and Matchup.Pick(pick, Matchup.Known)
		if name then
			Take(name)
		end
	end
	return out
end

-- The monster profile as it applies to what this monster does.
local function ForTraits(profile, t, given)
	local traits = profile and (given or Matchup.Traits(t))
	if not traits then
		return profile
	end
	local p = setmetatable({}, { __index = profile })
	p.traits = traits
	p.totems = ThreatTotems(profile.totems, traits)
	local priority = {}
	for i, step in ipairs(profile.priority or profile.offense or {}) do
		priority[i] = step
	end
	-- Fear, poison, disease: their answer goes down before the fight starts (you can't drop Tremor
	-- while feared), so the first totem leads the order.
	if (traits.fear or traits.poison or traits.disease) and not Has(priority, "totem1") then
		table.insert(priority, 1, "totem1")
	end
	-- Healers: Earth Shock is saved for their heal (it glows when they cast).
	if traits.heals then
		for i = #priority, 1, -1 do
			if priority[i] == "Earth Shock" then
				table.remove(priority, i)
			end
		end
	end
	p.priority = priority
	-- Buffs itself: Purge on the bar (their buffs are hidden in a fight, so it never glows).
	if traits.buff and not Has(profile.offense, "Purge") then
		local offense = {}
		for i, name in ipairs(profile.offense or {}) do
			offense[i] = name
		end
		offense[#offense + 1] = "Purge"
		p.offense = offense
	end
	p.noInterrupt = traits.noInterrupt
	local plan = profile.plan
	if traits.runner and not traits.noSlow then
		plan = L["Runs when low: Frost Shock it  |  "] .. plan
	end
	if traits.noInterrupt then
		plan = L["Can't be interrupted  |  "] .. plan
	end
	p.plan = plan
	return p
end
Matchup.ForTraits = ForTraits

-- What a fight teaches about the monster you are on. Hits of one magic school on you (3 in a
-- fight) mark it as casting that school; a fear, charm or sleep on you marks it as a fear caster.
-- Not perfect: another monster may be the one hitting you ("doesn't need to be perfect").
local hitsOnYou = {} -- school -> count this fight
local function Taught(trait, what)
	local t = Matchup.ReadTarget()
	if not (t.exists and not t.player and t.hostile ~= false) then
		return
	end
	local traits = Matchup.Traits(t) or {}
	if traits[trait] then
		return
	end
	Matchup.Learn(t, trait, true)
	ns.Log("Learned: " .. Matchup.Who(t) .. " " .. what)
	if ns.HUD and ns.HUD.Relayout then
		ns.HUD.Relayout()
	end
end
ns.On("UNIT_COMBAT", function(_, unit, action, _, _, school)
	if ns.IsSecret(unit) or ns.IsSecret(action) or action ~= "WOUND" or ns.IsSecret(school) then
		return
	end
	if SCHOOL_BIT[school] then
		Matchup.GroupHit(unit, SCHOOL_BIT[school])
	end
	if unit ~= "player" then
		return
	end
	local s = SCHOOL_BIT[school]
	if s then
		hitsOnYou[s] = (hitsOnYou[s] or 0) + 1
		if hitsOnYou[s] == 3 then
			Taught(s, "hits with " .. s)
		end
	end
end)
ns.On("PLAYER_REGEN_ENABLED", function()
	hitsOnYou = {}
end)
local FEARS = { FEAR = true, FEAR_MECHANIC = true, CHARM = true, SLEEP = true, POSSESS = true }
ns.On("LOSS_OF_CONTROL_ADDED", function()
	local loc = _G.C_LossOfControl
	if not (loc and type(loc.GetActiveLossOfControlData) == "function") then
		return
	end
	for i = 1, 4 do
		local ok, data = pcall(loc.GetActiveLossOfControlData, i)
		if not ok or type(data) ~= "table" then
			break
		end
		local kind = data.locType
		if not ns.IsSecret(kind) and FEARS[kind] then
			Taught("fear", "fears")
			return
		end
	end
end)

-- Poison or disease on you or your party, read from the debuffs themselves (2026-12-17: Cave
-- Creepers poisoned the whole group and nothing asked for Poison Cleansing; as a healer you
-- target friends, so the monster's own data never came into play). Out of combat the debuffs read
-- plainly. In a fight the game hides most of them: UNVERIFIED what still reads there (the probe
-- logs it). A sighting is kept for 10 s so the totem does not flicker. Returns { poison, disease }.
local AILMENT_KEEP = 10
local ailSeen = { poison = -100, disease = -100, fire = -100, frost = -100, nature = -100 }
-- Fire, frost or nature damage landing on you or your party (asked 2026-12-17: "also watch for
-- things like frost dmg or fire dmg"): 3 hits of one school within 8 s count, kept like the
-- debuffs. UNIT_COMBAT's school reads plainly on you in a fight (probe); on party members UNVERIFIED.
local SCHOOL_HITS, SCHOOL_SPAN = 3, 8
local groupHits = { fire = {}, frost = {}, nature = {} }
-- A damage school stays wanted 30 s after its last hits (2026-12-19: 10 s flickered in
-- Scholomance; keeping it the whole dungeon cost Mana Spring and Windfury on melee pulls).
local SCHOOL_KEEP = 30
local SCHOOL_KIND = { fire = true, frost = true, nature = true }
local GROUP_UNIT = { player = true, party1 = true, party2 = true, party3 = true, party4 = true }
local ailAt = -100
local AILMENT_UNITS = { "player", "party1", "party2", "party3", "party4" }

-- The dispel type of one debuff table ("Poison", "Disease" ...), or nil.
local function DispelOf(aura)
	if type(aura) ~= "table" or ns.IsSecret(aura) then
		return nil
	end
	local ok, kind = pcall(function()
		return aura.dispelName
	end)
	return ok and type(kind) == "string" and not ns.IsSecret(kind) and kind or nil
end

local function Look(unit)
	local UA = _G.C_UnitAuras
	if not UA then
		return
	end
	local function Note(kind)
		if kind == "Poison" then
			ailSeen.poison = ns.Now()
		elseif kind == "Disease" then
			ailSeen.disease = ns.Now()
		end
	end
	local found = false
	if type(UA.GetAuraDataByIndex) == "function" then
		for i = 1, 16 do
			local ok, aura = pcall(UA.GetAuraDataByIndex, unit, i, "HARMFUL")
			if not ok or aura == nil then
				break
			end
			found = true
			Note(DispelOf(aura))
		end
	end
	-- Hidden by index: try the instance IDs (UNVERIFIED that they read in a fight).
	if not found and type(UA.GetUnitAuraInstanceIDs) == "function"
		and type(UA.GetAuraDataByAuraInstanceID) == "function" then
		local ok, ids = pcall(UA.GetUnitAuraInstanceIDs, unit, "HARMFUL")
		if ok and type(ids) == "table" and not ns.IsSecret(ids) then
			for _, id in ipairs(ids) do
				if not ns.IsSecret(id) then
					local okA, aura = pcall(UA.GetAuraDataByAuraInstanceID, unit, id)
					Note(okA and DispelOf(aura) or nil)
				end
			end
		end
	end
end

function Matchup.Ailments()
	local now = ns.Now()
	if now - ailAt >= 0.5 then
		ailAt = now
		for _, unit in ipairs(AILMENT_UNITS) do
			if Plain(UnitExists, unit) then
				Look(unit)
			end
		end
	end
	local out = {}
	for kind, at in pairs(ailSeen) do
		out[kind] = now - at < (SCHOOL_KIND[kind] and SCHOOL_KEEP or AILMENT_KEEP) or nil
	end
	return next(out) and out or nil
end

-- Damage of a school on you or your party (from UNIT_COMBAT).
function Matchup.GroupHit(unit, school)
	local list = GROUP_UNIT[unit] and groupHits[school]
	if not list then
		return
	end
	local now = ns.Now()
	list[#list + 1] = now
	while #list > 0 and now - list[1] > SCHOOL_SPAN do
		table.remove(list, 1)
	end
	if #list >= SCHOOL_HITS then
		if now - (ailSeen[school] or -100) >= SCHOOL_KEEP then
			ns.Log("Group hit by " .. school .. " damage: its resistance totem goes first")
		end
		ailSeen[school] = now
	end
end

-- Forgets the sightings (tests).
function Matchup.ResetAilments()
	for kind in pairs(ailSeen) do
		ailSeen[kind] = -100
	end
	for _, list in pairs(groupHits) do
		for i = #list, 1, -1 do
			list[i] = nil
		end
	end
	ailAt = -100
end

-- -------------------------------------------------------------------- Forever's own dungeons
-- Forever's own dungeons are not in the classic list. Names, creature IDs and ranks were checked
-- against the Forever creature data, what they do comes from written dungeon guides (2026-12-29),
-- UNVERIFIED in a fight. Same letters as MobData.lua.
local BLACKMAW, SHAPERS = 2974, 3001
for id, letters in pairs({
	[247195] = "TE", -- Withermaw: Intimidating Roar, 8 s group fear
	[247206] = "CE", -- Impaan the Imprisoner
	[247198] = "E", -- Bonesnout the Unbroken: stuns, no fear
	[247231] = "CEf", -- Unbound Spirit: Fire Nova, Fireball
	[247996] = "CEn", -- Clawbert: Lightning Bolt
	[247207] = "E", -- Blackmaw Behemoth: stuns, no fear
	[247209] = "CEn", -- Elder Shaman Bloodmane: Chain Lightning
	[247234] = "TCE", -- Varrox Bleakhoof: Fear, Shadow Bolt Volley
	[250027] = "PE", -- Blackmaw Headhunter: Poisoned Shot
	[247237] = "E", -- Blackmaw Berserker
	[255394] = "TE", -- Blackmaw Champion: Terrifying Roar
	[247248] = "TCE", -- Legashi Summoner: Fear
	[268864] = "DCE", -- Legashi Plaguebringer: its swarmers carry Dark Plague
	[268865] = "D", -- Festering Swarmer
	[258329] = "DE", -- Bloated Grizzly: Corpse Explosion
	[269104] = "CE", -- Moontouched Wanderer
	[250034] = "PE", -- Tunnelweb Matriarch
	[247412] = "CE", -- Mopes
	[269111] = "CEn", -- Gortek the Apprentice: Lightning Bolt
	-- The Shaper's Terrace
	[253201] = "TE", -- Titanosaur: Terrifying Roar
	[262297] = "Er", -- Snowtalon: Frost Nova, Howling Blast
	[261974] = "Ef", -- Cinder: Radiating Heat
	[261813] = "PEn", -- Venomridge: Poison Bolt Volley
	[262081] = "En", -- Bolt: Chain Lightning
	[261812] = "En", -- Thunderhoof: Shock, Chain Lightning, Lightning Cloud
	[272561] = "PEn", -- Vitrix: Poison Shock, Leech Poison
	[253218] = "Er", -- Izha'Rel: Frost Shock
	[261811] = "Ef", -- Tor'Rel: Fiery Talons
	[262127] = "E", -- Direhorn Matriarch
	[261809] = "E", -- Nanaya: fire, frost or nature, by the crystals she takes
	[261749] = "TE", [261752] = "TE", -- Devilsaur: Terrifying Roar
	[261750] = "TE", -- Tyranosaur: Terrifying Roar
	[261779] = "HCEf", -- Tar Walker: Burning Tar, Renew
	[261773] = "DE", -- Tar Lurker: Black Sludge
}) do
	if ns.MOB_DATA then
		ns.MOB_DATA[id] = ns.MOB_DATA[id] or letters
	end
end
if ns.DUNGEON_DATA then
	ns.DUNGEON_DATA[BLACKMAW] = ns.DUNGEON_DATA[BLACKMAW] or "T"
	ns.DUNGEON_DATA[SHAPERS] = ns.DUNGEON_DATA[SHAPERS] or "T"
end

-- A healer's totems for a dungeon, by map ID. The game hides which monster you fight in there, so
-- the monster list alone never answers a fear; and Tremor has to stand before the fear lands.
-- always: from the door on, trash included. boss: in place of always while that boss fight runs
-- (encounter ID). An empty list: your party's own four.
local HEALER_DUNGEON = {
	[BLACKMAW] = {
		always = { "Tremor Totem" }, -- Champions and Summoners fear, and so do two bosses
		boss = {
			[3315] = { "Tremor Totem" }, -- Withermaw
			[3316] = { "Tremor Totem" }, -- Impaan the Imprisoner (one guide lists a group fear)
			[3322] = {}, -- Bonesnout the Unbroken
			[3323] = {}, -- Blackmaw Behemoth and Clawbert
			[3327] = {}, -- Elder Shaman Bloodmane
			[3334] = { "Tremor Totem" }, -- Varrox Bleakhoof
			[3336] = { "Fire Resistance Totem" }, -- Unbound Spirit: Fire Nova on the whole group
		},
	},
	-- Frost Resistance takes the fire slot, Fire Resistance the water slot, Nature the air slot.
	[SHAPERS] = {
		always = { "Tremor Totem" }, -- Devilsaurs and Tyranosaurs fear
		boss = {
			[3498] = { "Tremor Totem" }, -- Titanosaur
			[3499] = { "Fire Resistance Totem", "Frost Resistance Totem" }, -- Izha'Rel and Tor'Rel
			[3500] = { "Nature Resistance Totem" }, -- Thunderhoof
			[3501] = { "Poison Cleansing Totem", "Nature Resistance Totem" }, -- Venomridge
			[3502] = {}, -- Nanaya: her school changes, the hits on your group decide
			[3503] = { "Fire Resistance Totem" }, -- Cinder
			[3505] = { "Nature Resistance Totem" }, -- Bolt
			[3507] = {}, -- Direhorn Matriarch
			[3597] = { "Frost Resistance Totem" }, -- Snowtalon
			[3600] = { "Poison Cleansing Totem", "Nature Resistance Totem" }, -- Vitrix
		},
	},
}
local encounter -- the boss fight running now (encounter ID), or nil

-- The healer strip p with this dungeon's totems first, each in place of the one of its element.
function Matchup.WithDungeon(p, known)
	local map = Matchup.Dungeon()
	local plan = map and HEALER_DUNGEON[map]
	if not (p and plan) or (ns.db and ns.db.hud.mobData == false) then
		return p
	end
	known = known or Matchup.Known
	local totems, taken = {}, {}
	for _, name in ipairs(encounter and plan.boss[encounter] or plan.always) do
		-- No stand-ins: a totem you lack, or someone else keeps up, leaves your party's in place.
		if known(name) and not Matchup.IsCovered(name) then
			taken[TOTEM_ELEMENT[name]] = true
			totems[#totems + 1] = name
		end
	end
	if #totems == 0 then
		return p
	end
	for _, pick in ipairs(p.totems or {}) do
		local name = pick and Matchup.Pick(pick, known)
		local element = name and TOTEM_ELEMENT[name]
		if element and not taken[element] then
			taken[element] = true
			totems[#totems + 1] = name
		end
	end
	local out = setmetatable({}, { __index = p })
	out.totems = totems
	return out
end

local function SetEncounter(id)
	if id == encounter then
		return
	end
	encounter = id
	if ns.HUD and ns.HUD.Relayout then
		ns.HUD.Relayout() -- (clickable tiles hold their spots in a fight; the glow still follows)
	end
end
ns.On("ENCOUNTER_START", function(_, id)
	if type(id) == "number" and not ns.IsSecret(id) then
		ns.Log("Boss fight " .. id .. " started")
		SetEncounter(id)
	end
end)
ns.On("ENCOUNTER_END", function()
	SetEncounter(nil)
end)
ns.On("PLAYER_ENTERING_WORLD", function()
	SetEncounter(nil)
end)

-- A healer's strip with the cleansing totems for what is on your group put first.
function Matchup.WithCleansing(p, ail, known)
	if not (p and ail) then
		return p
	end
	known = known or Matchup.Known
	local first = {}
	if ail.poison then
		first[#first + 1] = "Poison Cleansing Totem"
	end
	if ail.disease then
		first[#first + 1] = "Disease Cleansing Totem"
	end
	for _, r in ipairs(RESIST_TOTEM) do
		if ail[r[1]] then
			first[#first + 1] = r[2]
		end
	end
	local totems, taken = {}, {}
	for i, source in ipairs({ first, p.totems or {} }) do
		for _, pick in ipairs(source) do
			local name = pick and (i == 1 and Matchup.Pick(pick, known) or pick)
			local element = name and TOTEM_ELEMENT[name]
			if element and not taken[element] and #totems < 4 then
				taken[element] = true
				totems[#totems + 1] = name
			end
		end
	end
	local out = setmetatable({}, { __index = p })
	out.totems = totems
	local traits = {}
	for k, v in pairs(p.traits or {}) do
		traits[k] = v
	end
	traits.poison = traits.poison or ail.poison
	traits.disease = traits.disease or ail.disease
	for _, r in ipairs(RESIST_TOTEM) do
		traits[r[1]] = traits[r[1]] or ail[r[1]] -- (threat icons: "hits with fire" ...)
	end
	out.traits = traits
	out.ailments = ail
	return out
end

ns.On("GROUP_ROSTER_UPDATE", function()
	if Matchup.CheckCovered() then
		ns.Log("Party changed: every totem is suggested again")
		if ns.HUD and ns.HUD.Relayout and not (type(InCombatLockdown) == "function" and InCombatLockdown()) then
			ns.HUD.Relayout()
		end
	end
end)

-- True inside a battleground (not an arena, not a fight between players in the open world).
function Matchup.InBattleground()
	local ok, _, kind = pcall(_G.IsInInstance)
	return ok and not ns.IsSecret(kind) and kind == "pvp"
end

-- The one totem an enemy class swaps in while you target it in a battleground.
local BATTLEGROUND_ANSWER = {
	ROGUE = "Poison Cleansing Totem", HUNTER = "Poison Cleansing Totem", MAGE = "Grounding Totem",
	PRIEST = "Tremor Totem", WARLOCK = "Tremor Totem", WARRIOR = "Earthbind Totem",
}

-- A battleground's matchup: profile, key. Your battleground totems, with the target class's
-- answer first in place of the one of its element; plan and shocks are that class's. Only the
-- target counts: with ten enemies in view, blending every class would never leave your own four.
function Matchup.ForBattleground(t)
	local base = Matchup.Profile("BATTLEGROUND")
	local class = t.player and t.hostile and t.class
	if not (class and Matchup.PROFILES[class]) then
		local p = setmetatable({}, { __index = ForTarget(base, t) })
		p.battleground = true
		return p, "BATTLEGROUND"
	end
	local answer = BATTLEGROUND_ANSWER[class]
	if answer and not Matchup.Known(answer) then
		answer = nil -- not learned yet: your own totem stays
	end
	local totems = { answer }
	for _, name in ipairs(base.totems) do
		if not answer or TOTEM_ELEMENT[name] ~= TOTEM_ELEMENT[answer] then
			totems[#totems + 1] = name
		end
	end
	local p = setmetatable({}, { __index = Matchup.Profile(class) })
	p.totems = totems
	p.battleground = true
	return p, class
end

function Matchup.Current()
	local t = Matchup.ReadTarget()
	local pinned = ns.versus -- pinned for this session only
	if pinned and Matchup.PROFILES[pinned] then
		return Matchup.Profile(pinned), pinned, t
	end
	if ns.Spec.Resto() then -- healer mode: your party's strip, with totems for the enemy you target
		local key = Matchup.HealKey()
		local heal = Matchup.Profile(key)
		local foe = Matchup.HealerEnemy(t)
		local player = IncomingFor(foe or t)
		if player then
			foe = nil
		else
			player = not foe and Matchup.FightPlayer()
		end
		if foe then
			local enemy, enemyKey = Matchup.ForEnemy(foe, true)
			heal = Matchup.HealerTotems(heal, enemy, enemyKey)
		elseif player then
			heal = Matchup.HealerTotems(heal, Matchup.Profile(player), player)
		end
		if not player then
			heal = Matchup.WithDungeon(heal)
		end
		Matchup.LogHealerSource(foe, heal, player)
		heal = Matchup.WithCleansing(heal, Matchup.Ailments())
		return heal, key, t
	end
	local coming = IncomingFor(t)
	if Matchup.InBattleground() then
		local who = coming and { player = true, hostile = true, class = coming } or t
		local p, key = Matchup.ForBattleground(who)
		return p, key, t
	end
	if coming then
		return Matchup.Profile(coming), coming, t
	end
	local p, key, target = Matchup.ForEnemy(t)
	if Matchup.MONSTER[key] then -- packs of monsters, not enemy players
		local count = Matchup.PackCount()
		local packed = Matchup.WithPack(p, count)
		if packed ~= p and not Matchup.packLogged then
			Matchup.packLogged = true
			ns.Log("Pack of " .. count .. ": Magma Totem in place of Searing")
		elseif packed == p then
			Matchup.packLogged = nil
		end
		p = packed
	end
	return p, key, target
end

-- The enemy player class in this fight, when you are in a fight with no live enemy targeted
-- (2026-12-20: a Rogue jumped you as Resto; you targeted your own totem and the totems went back
-- to your group's for the rest of the fight). The class seen most, the latest one on a tie. nil
-- out of combat or when no enemy player is in the fight.
function Matchup.FightPlayer()
	if not ns.InCombat() then
		return nil
	end
	local count, latest = {}, {}
	for _, e in pairs(roster) do
		count[e.class] = (count[e.class] or 0) + 1
		latest[e.class] = math.max(latest[e.class] or 0, e.seen or 0)
	end
	local best
	for class, n in pairs(count) do
		if not best or n > count[best] or (n == count[best] and latest[class] > latest[best]) then
			best = class
		end
	end
	return best
end

-- Is an enemy player in your fight? In battlegrounds the game hides enemy classes and GUIDs in a
-- fight (probe 2026-12-23, Warsong Gulch), so the roster stays empty there. Whether a unit is an
-- enemy player still reads, so your target and the nameplates answer instead.
local PLAYER_KEEP = 10 -- seconds an enemy player counts after you last saw one
local playerSeen, playerLook = -100, -100
function Matchup.PlayerInFight()
	if not ns.InCombat() then
		playerSeen, playerLook = -100, -100
		return false
	end
	if Matchup.FightPlayer() then
		return true
	end
	local now = ns.Now()
	if now - playerLook >= 0.5 then
		playerLook = now
		local function Enemy(unit)
			return Plain(UnitExists, unit) and Plain(UnitIsPlayer, unit) and Plain(UnitCanAttack, "player", unit)
				and not Plain(UnitIsDead, unit)
		end
		local found = Enemy("target")
		for i = 1, 40 do
			if found then
				break
			end
			found = Enemy("nameplate" .. i)
		end
		if found then
			playerSeen = now
		end
	end
	return now - playerSeen <= PLAYER_KEEP
end

-- The enemy a healer's totems answer: your own hostile target, else (setting, on by default)
-- your focus's target (asked 2026-12-19: "in groups I'm often not the one targeting"), so with
-- the tank as focus the totems follow what the tank is on. nil when neither is a live enemy.
local function LiveEnemy(t)
	return t and t.exists and t.hostile and not t.dead and not t.critter and t or nil
end
function Matchup.HealerEnemy(t)
	local own = LiveEnemy(t)
	if own or not (ns.db and ns.db.hud.focusTarget ~= false) then
		return own
	end
	if type(_G.IsInGroup) == "function" and not _G.IsInGroup() then
		return nil -- only in a group (asked 2026-12-19: "by default when in a group as resto")
	end
	local tank = Matchup.TankUnit()
	return tank and LiveEnemy(Matchup.ReadTarget(tank .. "target")) or nil
end

-- Who you heal for: your focus; else (the focus is gone after every /reload, 2026-12-19) the
-- party member you last had as focus, by name; else the party's tank by role. A unit, or nil.
local PARTY = { "party1", "party2", "party3", "party4" }
function Matchup.TankUnit()
	if Plain(UnitExists, "focus") then
		return "focus"
	end
	local remembered = ns.db and ns.db.hud.tankName
	for _, unit in ipairs(PARTY) do
		if remembered and Plain(UnitExists, unit) and Plain(UnitName, unit) == remembered then
			return unit
		end
	end
	if type(_G.UnitGroupRolesAssigned) == "function" then
		for _, unit in ipairs(PARTY) do
			if Plain(UnitExists, unit) and Plain(_G.UnitGroupRolesAssigned, unit) == "TANK" then
				return unit
			end
		end
	end
	return nil
end

-- Remembers your focus's name when it is in your party, so it is still followed after a /reload.
function Matchup.RememberTank()
	if not (ns.db and Plain(UnitExists, "focus")) then
		return
	end
	local name = Plain(UnitName, "focus")
	if type(name) ~= "string" then
		return
	end
	for _, unit in ipairs(PARTY) do
		if Plain(UnitName, unit) == name then
			if ns.db.hud.tankName ~= name then
				ns.db.hud.tankName = name
				ns.Log("Healer totems: following " .. name .. "'s target (your focus), also after a reload")
			end
			return
		end
	end
end

-- Writes to the log (/panic log) whenever what the healer's totems answer changes: your
-- target, your focus's target, or nobody (party totems), with the totems picked. So a /reload
-- and a look at the log shows the focus's target is being followed.
local lastSource
function Matchup.LogHealerSource(foe, profile, player)
	local whose = foe and (foe.unit == "focustarget" and "your focus's target "
		or foe.unit ~= "target" and ("the tank's target (" .. foe.unit .. ") ") or "your target ")
	local from = foe and (whose .. Matchup.Who(foe))
		or player and ("the enemy " .. player:lower() .. " in this fight")
		or "party totems only"
	local sig = from .. ": " .. table.concat((profile and profile.totems) or {}, ", ")
	if sig ~= lastSource then
		lastSource = sig
		ns.Log("Healer totems from " .. sig)
	end
end

-- The fighting matchup for an enemy target: profile, key, target (what Enhancement uses).
-- healer: leave out the dungeon-wide lean (2026-12-19, Scholomance: in a fight the game hides
-- which monster it is, so "many monsters here bring disease and nature" put Disease Cleansing
-- and Nature Resistance over Mana Spring and Windfury on every pull). A healer gets cleansing
-- and resistance totems from what really lands on the group (Ailments, GroupHit) instead.
function Matchup.ForEnemy(t, healer)
	if t.player and t.class and Matchup.PROFILES[t.class] then
		return Matchup.Profile(t.class), t.class, t
	end
	local traits = Matchup.Traits(t)
	if healer and traits then
		traits.area = nil
	end
	local caster = CASTER_CLASS[t.class or ""] or (traits and (traits.heals or traits.caster))
	local key = (t.exists and not t.player and caster) and "CASTER" or "FIGHT"
	return ForTarget(ForTraits(Matchup.Profile(key), t, healer and (traits or {}) or nil), t), key, t
end

-- A healer's totems while an enemy is targeted (2026-12-16: "the totems should still show
-- up based on what type of enemy I have targeted so I can best assist the group"): the enemy
-- matchup's totems first (Tremor against fears, Grounding against casters and so on), then your
-- party's for the elements still open, one per element, four at most. The enemy's totems come
-- from the same advice Enhancement gets (every enemy class seen this fight blended, monster
-- threats first, a standing totem kept), and its threat icons show too. Everything else (the
-- healer row, header, no shocks) stays the healer's. enemyKey: the enemy's matchup key.
--
-- Only the enemy's ANSWER totems come over (Dire Maul pressure test, 2026-12-16): the
-- enemy matchup also carries a soloing Enhancement's damage picks (Searing, Grace of Air, Healing
-- Stream), and those pushed your party's Windfury and Mana Spring off on every monster.
local HEALER_ANSWERS = {
	["Tremor Totem"] = true, ["Poison Cleansing Totem"] = true, ["Disease Cleansing Totem"] = true,
	["Grounding Totem"] = true, ["Earthbind Totem"] = true, ["Windwall Totem"] = true,
	["Fire Resistance Totem"] = true, ["Frost Resistance Totem"] = true, ["Nature Resistance Totem"] = true,
}
Matchup.HEALER_ANSWERS = HEALER_ANSWERS
function Matchup.HealerTotems(heal, enemy, enemyKey, known)
	if not (heal and enemy) then
		return heal
	end
	known = known or Matchup.Known
	local fromEnemy = enemyKey and Matchup.Advice(enemyKey, known, enemy) or enemy.totems or {}
	local totems, taken = {}, {}
	for i, source in ipairs({ fromEnemy, heal.totems or {} }) do
		for _, pick in ipairs(source) do
			local name = pick and Matchup.Pick(pick, known)
			local element = name and TOTEM_ELEMENT[name]
			if element and not taken[element] and #totems < 4 and (i == 2 or HEALER_ANSWERS[name]) then
				taken[element] = true
				totems[#totems + 1] = name
			end
		end
	end
	local p = setmetatable({}, { __index = heal })
	p.totems = totems
	p.traits = enemy.traits -- (threat icons)
	return p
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
