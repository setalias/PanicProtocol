-- Works out two things, as surely as the game allows:
--   Detect.Shield()  is Water Shield or Lightning Shield on you?
--   Detect.Storm()   is your Stormstrike debuff on your target?
--
-- WoW: Forever may hide aura data from addons in combat ("secret values"). So each answer comes
-- from the best source that works right now, and says which one:
--   "aura"     the game told us directly (an aura table came back, or a trusted "not there")
--   "instance" we know the aura's handle (auraInstanceID) and saw it added, still there or removed
--   "cast"     estimated from your own successful casts and the spell's normal duration
-- When nothing can tell, the state is "unknown" and nothing is shown (no false alarms).

local _, ns = ...
local Spells = ns.Spells

local Detect = {}
ns.Detect = Detect

local SHIELDS = { "water", "lightning" }
local LEARN_WINDOW = 0.6 -- seconds after a cast in which a newly added aura is taken as its result

-- What we remember between events.
local memory = {
	shieldIID = nil, -- auraInstanceID of the shield on you
	shieldKey = nil, -- "water" or "lightning": the last shield seen or cast
	shieldRemoved = false, -- the game said the shield's handle was removed
	shieldCastAt = nil, -- GetTime of your last shield cast
	shieldCastKey = nil,
	shieldMissing = false, -- the last trusted look (out of combat) found no shield
	shieldExpires = nil, -- GetTime when the shield runs out (read out of combat, or cast + duration)
	stormIID = nil, -- auraInstanceID of your Stormstrike debuff on the target
	stormGone = false, -- the game said that handle was removed
	stormCastAt = nil, -- GetTime of your last Stormstrike
	stormGUID = nil, -- target GUID at that Stormstrike, when readable
	stormCharges = nil, -- estimated charges left
}
Detect.memory = memory

-- -------------------------------------------------------------------- reading helpers

-- C_UnitAuras function by name, or nil.
local function UA(fnName)
	local U = C_UnitAuras
	return type(U) == "table" and U[fnName] or nil
end

-- C_Secrets answer for whether this spell's aura is hidden: true, false, or nil (no answer).
function Detect.AuraSecret(spellID)
	local S = C_Secrets
	if not spellID or type(S) ~= "table" then
		return nil
	end
	local ok, v = ns.Try(S.ShouldSpellAuraBeSecret, spellID)
	if ok and type(v) == "boolean" and not ns.IsSecret(v) then
		return v
	end
	return nil
end

-- True when "no aura came back" can be believed for this spell right now.
-- The game can hide buffs outside your own fight too (dungeons), so its own answer comes first.
local function AbsenceTrusted(spellID)
	local secret = Detect.AuraSecret(spellID)
	if secret ~= nil then
		return not secret
	end
	return not ns.InCombat()
end

-- A readable auraInstanceID from an aura table, or nil.
local function ReadIID(aura)
	if type(aura) ~= "table" then
		return nil
	end
	local ok, iid = pcall(function()
		return aura.auraInstanceID
	end)
	return ok and ns.Num(iid) or nil
end

-- A readable field of an aura table, or nil.
local function ReadField(aura, field)
	if type(aura) ~= "table" then
		return nil
	end
	local ok, v = pcall(function()
		return aura[field]
	end)
	if ok and not ns.IsSecret(v) then
		return v
	end
	return nil
end

-- Looks for an aura by spell key on unit. Returns the aura table (maybe with secret fields) or nil.
local function FindAura(unit, key, filter)
	local id = Spells.ID(key)
	local name = Spells.Name(key)
	if unit == "player" and id then
		local ok, aura = ns.Try(UA("GetPlayerAuraBySpellID"), id)
		if ok and type(aura) == "table" then
			return aura
		end
	end
	if id then
		local ok, aura = ns.Try(UA("GetUnitAuraBySpellID"), unit, id, filter)
		if ok and type(aura) == "table" then
			return aura
		end
	end
	local ok, aura = ns.Try(UA("GetAuraDataBySpellName"), unit, name, filter)
	if ok and type(aura) == "table" then
		return aura
	end
	return nil
end

-- True when the aura handle is still on the unit (an aura table comes back for it).
local function HandleAlive(unit, iid)
	if not iid then
		return nil
	end
	local ok, aura = ns.Try(UA("GetAuraDataByAuraInstanceID"), unit, iid)
	if not ok then
		return nil
	end
	return type(aura) == "table"
end

-- A duration object for an aura handle (drives a cooldown sweep even when numbers are secret).
local function DurationFor(unit, iid)
	if not iid then
		return nil
	end
	local ok, d = ns.Try(UA("GetAuraDuration"), unit, iid)
	if ok and d ~= nil then
		return d
	end
	return nil
end

-- The game's own stack text for an aura handle ("2", or "" for none); works with secret counts.
local function CountText(unit, iid)
	if not iid then
		return nil
	end
	local ok, text = ns.Try(UA("GetAuraApplicationDisplayCount"), unit, iid, 1)
	if ok and text ~= nil then
		return text
	end
	return nil
end

-- The target's GUID when readable, else nil.
local function TargetGUID()
	if type(UnitGUID) ~= "function" then
		return nil
	end
	local g = UnitGUID("target")
	if g == nil or ns.IsSecret(g) then
		return nil
	end
	return g
end

-- -------------------------------------------------------------------- shield

-- The spec you play now ("enh" or "resto").
local function SpecNow()
	return ns.Spec and ns.Spec.Mode and ns.Spec.Mode() or "enh"
end

-- Remembers the shield you had up, for the spec you are in (saved, so it lasts past a reload).
local function Remember(key)
	memory.shieldKey = key
	if ns.db and (key == "water" or key == "lightning") then
		ns.db.shieldBySpec = ns.db.shieldBySpec or {}
		ns.db.shieldBySpec[SpecNow()] = key
	end
end
Detect.RememberShield = Remember

-- The shield to show: the setting, else the last one you had up in this spec
-- (2026-12-16: Lightning Shield as Enhancement, Water Shield as Restoration, each remembered on
-- its own), else that spec's usual one, else whichever you know.
function Detect.ShieldKey()
	local which = ns.db and ns.db.shield.which or "auto"
	if which == "water" or which == "lightning" then
		return which
	end
	local mode = SpecNow()
	local mine = ns.db and ns.db.shieldBySpec and ns.db.shieldBySpec[mode]
	if mine and Spells.Known(mine) then
		return mine
	end
	local usual = mode == "resto" and "water" or "lightning"
	if Spells.Known(usual) then
		return usual
	end
	if memory.shieldKey and Spells.Known(memory.shieldKey) then
		return memory.shieldKey
	end
	if Spells.Known("water") then
		return "water"
	end
	if Spells.Known("lightning") then
		return "lightning"
	end
	return nil
end

-- Shield state: { state = "present"|"missing"|"unknown"|"none"|"flag", key, source, count, duration, flag }.
-- "none": you know neither shield. "flag": only a secret yes/no from the Cooldown Manager is
-- available (state.flag), which the popup turns into its own visibility.
function Detect.Shield()
	local key = Detect.ShieldKey()
	if not key then
		return { state = "none" }
	end

	-- 1. Ask the game directly (works out of combat; in combat Forever answers nil).
	for _, k in ipairs(SHIELDS) do
		local aura = FindAura("player", k, "HELPFUL")
		if aura then
			local iid = ReadIID(aura)
			if iid then
				memory.shieldIID = iid
				memory.shieldRemoved = false
			end
			local expires = ns.Num(ReadField(aura, "expirationTime"))
			memory.shieldExpires = (expires and expires > 0) and expires or nil
			Remember(k)
			memory.shieldMissing = false
			return {
				state = "present",
				key = k,
				source = "aura",
				count = ReadField(aura, "applications"),
				duration = DurationFor("player", iid or memory.shieldIID),
			}
		end
	end
	local trusted = true
	for _, k in ipairs(SHIELDS) do
		local id = Spells.ID(k)
		if id and not AbsenceTrusted(id) then
			trusted = false
		end
	end
	if trusted then
		memory.shieldIID = nil
		memory.shieldExpires = nil
		memory.shieldMissing = true
		return { state = "missing", key = key, source = "aura" }
	end

	-- 2. Blizzard's Cooldown Manager, when you track your shield there (sees charges run out).
	if ns.CDM then
		local flag, cdmKey = ns.CDM.ShieldFlag()
		if flag ~= nil then
			if ns.IsSecret(flag) then
				return { state = "flag", flag = flag, key = cdmKey or key, source = "cdm" }
			end
			if flag then
				if cdmKey then
					Remember(cdmKey)
				end
				return { state = "present", key = cdmKey or key, source = "cdm" }
			end
			return { state = "missing", key = key, source = "cdm" }
		end
	end

	-- 3. The handle we know was removed (only when Forever lets us read aura events).
	if memory.shieldRemoved then
		return { state = "missing", key = key, source = "instance" }
	end

	-- 4. No shield when the fight started, and you have not cast one since.
	if memory.shieldMissing then
		return { state = "missing", key = key, source = "before fight" }
	end

	-- 5. The clock: the shield's real end time (read before the fight) or your last cast + 10 min.
	if memory.shieldExpires then
		if ns.Now() < memory.shieldExpires then
			return { state = "present", key = memory.shieldKey or key, source = "timer" }
		end
		return { state = "missing", key = memory.shieldKey or key, source = "timer" }
	end
	return { state = "unknown", key = key }
end

-- -------------------------------------------------------------------- stormstrike

-- Stormstrike state: { state = "on"|"off"|"unknown", source, count, duration, start, length }.
function Detect.Storm()
	local id = Spells.ID("stormstrike")
	if not id then
		return { state = "off", source = "unknown spell" }
	end
	if type(UnitExists) ~= "function" or not UnitExists("target") then
		return { state = "off", source = "no target" }
	end

	-- 1. Ask the game directly.
	local aura = FindAura("target", "stormstrike", "HARMFUL|PLAYER")
	if aura then
		local iid = ReadIID(aura)
		if iid then
			memory.stormIID = iid
			memory.stormGone = false
		end
		local expires = ns.Num(ReadField(aura, "expirationTime"))
		local length = ns.Num(ReadField(aura, "duration"))
		return {
			state = "on",
			source = "aura",
			count = CountText("target", iid) or ReadField(aura, "applications"),
			duration = DurationFor("target", iid or memory.stormIID),
			start = (expires and length) and (expires - length) or nil,
			length = length,
		}
	end
	if AbsenceTrusted(id) then
		return { state = "off", source = "aura" }
	end

	-- 2. The handle we know.
	if memory.stormIID then
		if memory.stormGone then
			return { state = "off", source = "instance" }
		end
		if HandleAlive("target", memory.stormIID) then
			return {
				state = "on",
				source = "instance",
				duration = DurationFor("target", memory.stormIID),
				count = CountText("target", memory.stormIID) or memory.stormCharges,
			}
		end
	end

	-- 3. Estimate from your own casts.
	if ns.db and ns.db.storm.estimate and memory.stormCastAt then
		local entry = Spells.LIST.stormstrike
		local age = ns.Now() - memory.stormCastAt
		local sameTarget = memory.stormGUID == nil or memory.stormGUID == TargetGUID()
		local dead = type(UnitIsDead) == "function" and UnitIsDead("target")
		if dead ~= nil and ns.IsSecret(dead) then
			dead = false
		end
		if age < entry.duration and sameTarget and not dead and (memory.stormCharges or 1) > 0 then
			return {
				state = "on",
				source = "cast",
				count = memory.stormCharges,
				start = memory.stormCastAt,
				length = entry.duration,
			}
		end
	end
	return { state = "unknown" }
end

-- -------------------------------------------------------------------- events

-- Your own successful casts: shields and Stormstrike start estimates, Nature spells use a charge.
ns.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
	if unit ~= "player" then
		return
	end
	local key = Spells.KeyForCast(spellID)
	if not key then
		return
	end
	local now = ns.Now()
	if key == "water" or key == "lightning" then
		memory.shieldCastAt = now
		memory.shieldCastKey = key
		Remember(key)
		memory.shieldExpires = now + (Spells.LIST[key].duration or 600)
		memory.shieldMissing = false
		memory.shieldRemoved = false
		memory.shieldIID = nil
	elseif key == "stormstrike" then
		memory.stormCastAt = now
		memory.stormGUID = TargetGUID()
		memory.stormCharges = Spells.LIST.stormstrike.charges
		memory.stormIID = nil
		memory.stormGone = false
	elseif Spells.NATURE[key] and memory.stormCharges and memory.stormCharges > 0 then
		memory.stormCharges = memory.stormCharges - 1
	end
	if ns.Refresh then
		ns.Refresh()
	end
end)

-- Readable auraInstanceIDs from a list in UNIT_AURA's update info.
local function IDs(list)
	local out = {}
	if type(list) ~= "table" then
		return out
	end
	pcall(function()
		for _, v in ipairs(list) do
			local n = ns.Num(type(v) == "table" and v.auraInstanceID or v)
			if n then
				out[#out + 1] = n
			end
		end
	end)
	return out
end

-- True when value is in the list.
local function Contains(list, value)
	for _, v in ipairs(list) do
		if v == value then
			return true
		end
	end
	return false
end

-- Aura changes on you and your target: learn new handles right after a cast, notice removals.
ns.On("UNIT_AURA", function(_, unit, info)
	if unit ~= "player" and unit ~= "target" then
		return
	end
	if type(info) ~= "table" then
		return
	end
	local now = ns.Now()
	local added, removed = {}, {}
	pcall(function()
		added = IDs(info.addedAuras)
		removed = IDs(info.removedAuraInstanceIDs)
	end)
	if unit == "player" then
		if memory.shieldIID and Contains(removed, memory.shieldIID) then
			memory.shieldRemoved = true
		end
		if memory.shieldCastAt and now - memory.shieldCastAt < LEARN_WINDOW and #added == 1 then
			memory.shieldIID = added[1]
			memory.shieldRemoved = false
		end
	else
		if memory.stormIID and Contains(removed, memory.stormIID) then
			memory.stormGone = true
		end
		if memory.stormCastAt and now - memory.stormCastAt < LEARN_WINDOW and #added == 1 and not memory.stormIID then
			memory.stormIID = added[1]
			memory.stormGone = false
		end
	end
	if ns.Refresh then
		ns.Refresh()
	end
end)

-- A new target: an estimate for the old one no longer applies unless it is the same unit.
ns.On("PLAYER_TARGET_CHANGED", function()
	memory.stormIID = nil
	memory.stormGone = false
	if memory.stormGUID == nil or memory.stormGUID ~= TargetGUID() then
		memory.stormCastAt = nil
	end
	if ns.Refresh then
		ns.Refresh()
	end
end)

-- ---------------------------------------------------------------- Maelstrom Weapon
-- At 5 stacks of Maelstrom Weapon your next Lightning Bolt is instant (2026-12-11: the HUD
-- forgot it). Buffs are hidden in combat, so this asks every way the game might still tell:
--   1. out of combat the buff itself (stack count readable)
--   2. the game's own proc glow on Lightning Bolt (IsSpellOverlayed, or the glow events)
--   3. Lightning Bolt's cast time dropping to 0
-- Which of these work in a Forever fight is UNVERIFIED (the probe reports all three).
-- Detect.Maelstrom() -> true (5 stacks), false, or nil when it cannot be told.

local MAELSTROM_BUFF = 408505
local overlayOn = false -- the game's glow on Lightning Bolt is up (from the glow events)

-- Your Lightning Bolt's spell ID (highest rank you know), or nil.
local function BoltID()
	local info = ns.Spells and ns.Spells.Info and ns.Spells.Info("Lightning Bolt")
	local id = info and ns.Num(info.spellID)
	return id
end
Detect.BoltID = BoltID

-- Lightning Bolt's cast time with no stacks, learned out of combat (each stack takes a share off
-- it, so the cast time in a fight tells the count: UNVERIFIED, the 3/4/5 cue 2026-12-11).
local baseCast = nil

-- Maelstrom Weapon stacks: 0 to 5, or nil when it cannot be told.
function Detect.MaelstromStacks()
	local info = ns.Spells and ns.Spells.Info and ns.Spells.Info("Lightning Bolt")
	local cast = info and ns.Num(info.castTime)
	-- 1. The buff, where readable (out of combat). Also learns the plain cast time.
	if not ns.InCombat() then
		local U = C_UnitAuras
		if type(U) == "table" and type(U.GetPlayerAuraBySpellID) == "function" then
			local ok, aura = pcall(U.GetPlayerAuraBySpellID, MAELSTROM_BUFF)
			if ok and aura == nil then
				if cast and cast > 0 then
					baseCast = cast
				end
				return 0
			end
			local n = ok and type(aura) == "table" and ns.Num(aura.applications)
			if n then
				return math.min(5, n)
			end
		end
	end
	-- 2. The game's proc glow: the bolt is instant.
	if overlayOn then
		return 5
	end
	local id = BoltID()
	local O = C_SpellActivationOverlay
	if id and type(O) == "table" and type(O.IsSpellOverlayed) == "function" then
		local ok, on = pcall(O.IsSpellOverlayed, id)
		if ok and type(on) == "boolean" and not ns.IsSecret(on) and on then
			return 5
		end
	end
	-- 3. The bolt's cast time: instant = 5, else its share off the plain cast time.
	if cast then
		if cast == 0 then
			return 5
		end
		if baseCast and baseCast > 0 then
			local n = math.floor((1 - cast / baseCast) * 5 + 0.5)
			return math.max(0, math.min(4, n))
		end
	end
	return nil
end

-- 5 stacks (instant Lightning Bolt): true, false, or nil when it cannot be told.
function Detect.Maelstrom()
	local n = Detect.MaelstromStacks()
	if n == nil then
		return nil
	end
	return n >= 5
end

-- Is this spell ID one of your Lightning Bolt ranks? (by name, where the ID is readable)
local function IsBolt(spellID)
	if spellID == nil or ns.IsSecret(spellID) then
		return false
	end
	if spellID == BoltID() then
		return true
	end
	local S = C_Spell
	if type(S) == "table" and type(S.GetSpellName) == "function" then
		local ok, name = pcall(S.GetSpellName, spellID)
		return ok and not ns.IsSecret(name) and name == ns.Loc("Lightning Bolt") or false
	end
	return false
end

ns.On("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", function(_, spellID)
	if IsBolt(spellID) then
		overlayOn = true
		if ns.Refresh then
			ns.Refresh()
		end
	end
end)
ns.On("SPELL_ACTIVATION_OVERLAY_GLOW_HIDE", function(_, spellID)
	if IsBolt(spellID) then
		overlayOn = false
		if ns.Refresh then
			ns.Refresh()
		end
	end
end)
-- Casting the instant bolt (or Chain Lightning, or a heal) spends the stacks.
ns.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
	if unit == "player" and IsBolt(spellID) then
		overlayOn = false
	end
end)
