-- PanicProtocol on a Paladin (2026-12-24: "let's get panic protocol additions made for this
-- paladin", Retribution first for leveling, the tank pieces after). None of the Shaman's pieces
-- run here; this file has the Paladin's own:
--
--   seal      gone while your seal is up; a glowing click popup when you need one (in a fight,
--             or with an enemy targeted) and none is up
--   aura      no aura on (after a death or login): click to turn yours back on
--   blessing  no blessing of yours on you: click to bless yourself
--   strikes   Judgement, Holy Strike, Hammer of Justice (and Consecration, Exorcism once you
--             know them) in a row of the same tiles the Shaman's HUD has: cooldown sweep,
--             seconds under the tile, keybind in the corner, click to cast. It comes up when
--             you target an enemy and in every fight; the one to press next glows
--   (shared)  the low health and low mana cues, the same ones the Shaman has
--   rescue    Lay on Hands and Divine Protection beside the low health cue when your health is
--             low and they are ready
--
-- What the game lets an addon read in a fight decides how each works. Buffs and cooldown times
-- are secret in a fight, your own casts are not. So everything is read between fights (your
-- buffs, how long they last, how long cooldowns run) and carried through the fight by your
-- casts. Your health is secret too: the rescue icons are painted by the game through a curve,
-- like the low health cue. UNVERIFIED in a real fight on a Paladin as of this build.
local _, ns = ...
local L = ns.L

local Paladin = {}
ns.Paladin = Paladin

local SIZE = 39 -- like the Shaman's popups
local RESCUE_SIZE = 32
local SEAL_WARN = 5 -- seconds before your seal ends that its countdown shows
local SEAL_LASTS = 30 -- seconds, until the game tells us otherwise
local GRACE = 3 -- seconds of quiet after a loading screen

-- Default spots (CENTER of the screen). The low health cue sits at 0,102.
local SPOTS = {
	seal = { "CENTER", "CENTER", 0, 150 },
	aura = { "CENTER", "CENTER", -48, 200 },
	blessing = { "CENTER", "CENTER", 0, 200 },
	strip = { "CENTER", "CENTER", 0, -140 },
	rescue = { "CENTER", "CENTER", 56, 102 },
	purify = { "CENTER", "CENTER", -48, 150 },
	twist = { "CENTER", "CENTER", 48, 150 },
}

-- Our (English) spell names, in the order to offer one you have never cast.
local SEALS = { "Seal of Command", "Seal of Righteousness", "Seal of Fury", "Seal of the Crusader",
	"Seal of Justice", "Seal of Light", "Seal of Wisdom", "Seal of Vengeance", "Seal of Blood",
	"Seal of the Martyr", "Seal of Corruption" }
local SEAL_PREFIX = "^Seal of " -- any other seal this server has counts too, once you cast it
local AURAS = { "Retribution Aura", "Devotion Aura", "Sanctity Aura", "Concentration Aura",
	"Fire Resistance Aura", "Frost Resistance Aura", "Shadow Resistance Aura" }
local BLESSINGS = { "Blessing of Might", "Blessing of Wisdom", "Blessing of Kings", "Blessing of Sanctuary",
	"Blessing of Salvation", "Blessing of Light" }
local GREATER = "Greater " -- a Greater Blessing counts as its plain one
local STRIP = { "Judgement", "Holy Strike", "Hammer of Justice", "Repentance", "Consecration", "Exorcism",
	"Turn Undead", "Blessing of Freedom" }
local SELF_CAST = { ["Blessing of Freedom"] = true } -- tiles whose click casts on yourself
local STRIP_PREVIEW = 3 -- the first ones show in a preview even before you know them
local PRESS = { "Judgement", "Holy Strike", "Exorcism" } -- the ones that glow when ready, in this order
local RESCUE = { "Lay on Hands", "Divine Protection", "Blessing of Protection", "Divine Shield" }
local RESCUE_PREVIEW = { ["Lay on Hands"] = true, ["Divine Protection"] = true }
-- Spells that only work on some kinds of creature (asked 2026-12-29: "light up only on Undead and
-- Demons"). The game gives the kind in the client's language, so each has its four spellings.
local CREATURE = {
	undead = { "Undead", "Untoter", "Mort-vivant", "No-muerto", "No muerto" },
	demon = { "Demon", "Dämon", "Démon", "Demonio" },
	humanoid = { "Humanoid", "Humanoïde", "Humanoide" },
}
local ONLY_ON = { ["Exorcism"] = { "undead", "demon" }, ["Turn Undead"] = { "undead" },
	["Repentance"] = { "humanoid" } }
local STOPS = { "Hammer of Justice", "Repentance" } -- what stops a cast, in this order
local CAST_WINDOW = 3.5 -- seconds a cast of your target counts as going on (its end can be missed)
-- Seals whose Judgement leaves an effect on the enemy, and how long it stays (classic values:
-- UNVERIFIED on Forever, where the tooltips were cut short in the probe).
local JUDGE_LASTS = { ["Seal of the Crusader"] = 10, ["Seal of Light"] = 10, ["Seal of Wisdom"] = 10,
	["Seal of Justice"] = 10 }
local SACRED_ARBITER = 1311087 -- the talent: Holy Strike refreshes your Judgement effects
local SOLO_AURA = "Retribution Aura"
-- Seal swapping with the Unsealed Wrath talent (asked 2026-12-29: "I need a switch reminder since
-- there's so much stack management"). Your hits with a seal up store up to 3 echoes of it for
-- 15 seconds; a hit with the other seal up spends them. With a slow weapon: build 3 with the
-- main seal ("no build up, only at 3 stacks"), swap to the other, and once that hit has spent
-- them swap back (2026-12-29: "after stack drop swap to command symbol": with Righteousness up
-- no seal is missing, so nothing else would say so). The echoes are buffs, hidden from
-- addons in a fight, so the game itself draws them here (an aura container, like the Shaman's
-- Stormstrike cue): each slot shows while its echo is up, with the game's own stack number.
local TWIST = { talent = 1310735, size = 36, gap = 8, lasts = 15, alpha = 0.5,
	{ echo = 1311703, has = "Seal of Command", press = "Seal of Righteousness", at = 3 },
	{ echo = 1311704, has = "Seal of Righteousness", press = "Seal of Command", at = 1 } }
-- Icons for the preview when you do not know the spell yet (the classic client's files).
local FALLBACK_ICON = { seal = 132325, aura = 135893, blessing = 135906, ["Judgement"] = 135959,
	["Holy Strike"] = 626003, ["Hammer of Justice"] = 135963, ["Lay on Hands"] = 135928,
	["Divine Protection"] = 135954 }
Paladin.KINDS = { seal = SEALS, aura = AURAS, blessing = BLESSINGS }
Paladin.STRIP, Paladin.RESCUE = STRIP, RESCUE

local KIND = {} -- spell name -> "seal", "aura" or "blessing"
for kind, list in pairs(Paladin.KINDS) do
	for _, name in ipairs(list) do
		KIND[name] = kind
	end
end

-- The kind of a spell by our name. Every "Seal of ..." is a seal (asked 2026-12-25: "support
-- all the seals"), also one this file does not list: it joins the list when first seen.
local function KindOf(name)
	local kind = KIND[name]
	if not kind and type(name) == "string" and name:find(SEAL_PREFIX) then
		KIND[name], kind = "seal", "seal"
		SEALS[#SEALS + 1] = name
		if ns.db then
			local db = ns.db.paladin.seal
			db.seen = db.seen or {}
			db.seen[name] = true
		end
	end
	return kind
end

local mode = "live" -- live, test (preview), unlocked
local built = false
local graceUntil = 0
local up = {} -- kind -> { name, start, duration, expires } for the buff you have (expires nil: no end)
local readOK = false -- the last look at your buffs worked
local popups = {} -- seal, aura, blessing
local strip = { icons = {}, order = {}, clicks = {}, up = false }
local twist = { holders = {}, containers = {}, clicks = {}, est = {}, swings = 0 }
local castTill = 0 -- your target is casting until then
local judged -- { name, start, duration, expires }: your Judgement effect on the target (an estimate)
local mana = { at = 0 } -- est, max: your mana, read between fights and worked out in them
local rescue = { art = {}, base = {}, clicks = {} }

local function Now()
	return ns.Now and ns.Now() or GetTime()
end

local function Locked()
	return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false
end

local function DB(key)
	return ns.db.paladin[key]
end

-- True when you know the spell.
local function Known(name)
	return ns.Spells.Info(name) ~= nil
end
Paladin.Known = Known

-- The spell's icon, or the question mark.
local function Texture(name, kind)
	local info = name and ns.Spells.Info(name)
	local icon = info and info.iconID
	if icon ~= nil and not ns.IsSecret(icon) then
		return icon
	end
	return FALLBACK_ICON[name or ""] or FALLBACK_ICON[kind or ""] or 134400
end

-- Size for one piece: the overall size times its own.
local function Scale(key)
	return (ns.db.scale or 1) * (DB(key).scale or 1)
end

-- Puts a frame at its saved spot or its default one.
local function PlaceFrame(f, key)
	f:SetScale(Scale(key))
	if not ns.Kit.RestorePoint(DB(key), f, "point") then
		local s = SPOTS[key]
		f:ClearAllPoints()
		f:SetPoint(s[1], UIParent, s[2], s[3], s[4])
	end
end

-- True when the cues may show at all: turned on, alive, not on a flight path, not just loaded in.
local function Allowed()
	if not ns.db.enabled or Now() < graceUntil then
		return false
	end
	local okD, dead = ns.Try(UnitIsDeadOrGhost, "player")
	local okT, taxi = ns.Try(UnitOnTaxi, "player")
	return not ((okD and dead == true) or (okT and taxi == true))
end

-- True with a living enemy targeted.
local function HostileTarget()
	local okE, exists = ns.Try(UnitExists, "target")
	local okA, attack = ns.Try(UnitCanAttack, "player", "target")
	local okD, dead = ns.Try(UnitIsDead, "target")
	local okC, kind = ns.Try(_G.UnitCreatureType, "target")
	return okE and exists == true and okA and attack == true and not (okD and dead == true)
		and not (okC and kind == "Critter")
end

-- True when your target is one of the kinds the spell works on, false when it is not, nil when
-- the spell works on anything or the game does not say.
local function TargetFits(name)
	local kinds = ONLY_ON[name]
	if not kinds then
		return nil
	end
	local okE, exists = ns.Try(UnitExists, "target")
	if not (okE and exists == true) then
		return false
	end
	local okC, kind = ns.Try(_G.UnitCreatureType, "target")
	if not okC or type(kind) ~= "string" or ns.IsSecret(kind) then
		return nil
	end
	for _, k in ipairs(kinds) do
		for _, word in ipairs(CREATURE[k]) do
			if kind == word then
				return true
			end
		end
	end
	return false
end
Paladin.TargetFits = TargetFits

-- True when you are in no group.
local function Solo()
	local ok, grouped = ns.Try(_G.IsInGroup)
	return not (ok and grouped == true)
end

-- A plain number or nil.
local function Num(v)
	return type(v) == "number" and not ns.IsSecret(v) and v or nil
end

-- Your mana: the real number between fights, in a fight the last real one plus what comes back
-- minus what your casts cost. An estimate: it does not see a potion or mana from a Judgement.
local function ManaTick()
	local now = Now()
	local okP, mp = ns.Try(UnitPower, "player", 0)
	local okM, mpMax = ns.Try(UnitPowerMax, "player", 0)
	if okP and okM and Num(mp) and Num(mpMax) and mpMax > 0 then
		mana.est, mana.max, mana.at = mp, mpMax, now
		return
	end
	if mana.est then
		local okR, base, casting = ns.Try(_G.GetPowerRegen)
		local rate = okR and (Num(casting) or Num(base)) or 0
		mana.est = math.max(0, math.min(mana.max, mana.est + rate * (now - mana.at)))
	end
	mana.at = now
end

-- What a spell costs, by our name, or nil.
local function CostOf(name)
	local info = name and ns.Spells.Info(name)
	local id = info and info.spellID
	return id and ns.ManaCue.Cost and ns.ManaCue.Cost(id) or nil
end

-- True when casting the spell would leave too little for your seal and a Judgement (asked
-- 2026-12-29: Consecration "stays quiet when you're low on mana"). False when unknown.
local function LeavesEmpty(name)
	local cost = CostOf(name)
	if not (mana.est and cost) then
		return false
	end
	local keep = (CostOf("Judgement") or 0) + (CostOf(Paladin.Want("seal")) or 0)
	return mana.est - cost < keep
end
Paladin.LeavesEmpty = LeavesEmpty

-- A poison or a disease on you (Purify takes both). Buffs and debuffs are hidden in most fights:
-- then this says nothing and the popup waits for the fight to end.
local function Ailing()
	local A = C_UnitAuras
	if not (A and type(A.GetAuraDataByIndex) == "function") then
		return false
	end
	for i = 1, 16 do
		local ok, aura = pcall(A.GetAuraDataByIndex, "player", i, "HARMFUL")
		if not ok or type(aura) ~= "table" then
			break
		end
		local okK, kind = pcall(function()
			return aura.dispelName
		end)
		if okK and not ns.IsSecret(kind) and (kind == "Poison" or kind == "Disease") then
			return true
		end
	end
	return false
end

-- ------------------------------------------------------------------- what you have up

-- The buff of a kind you have now, or nil (also nil once its time ran out).
local function Up(kind)
	local b = up[kind]
	if b and b.expires and Now() >= b.expires then
		return nil
	end
	return b
end
Paladin.Up = Up

-- Looks at your buffs (between fights only) and notes your seal, aura and blessing.
local function ReadAuras()
	local A, S = C_UnitAuras, C_Secrets
	if not (A and type(A.GetAuraDataByIndex) == "function") then
		return
	end
	local okS, secret = ns.Try(S and S.ShouldAurasBeSecret)
	if okS and secret == true then
		return -- (right after a fight the game still hides them: keep what we know)
	end
	local found = {}
	for i = 1, 40 do
		local ok, aura = pcall(A.GetAuraDataByIndex, "player", i, "HELPFUL")
		if not ok then
			return
		end
		if type(aura) ~= "table" then
			break
		end
		local name, duration, expires = aura.name, aura.duration, aura.expirationTime
		if ns.IsSecret(name) or ns.IsSecret(duration) or ns.IsSecret(expires) then
			return
		end
		if type(name) == "string" then
			name = ns.Eng(name)
			if name:sub(1, #GREATER) == GREATER then
				name = name:sub(#GREATER + 1)
			end
			local kind = KindOf(name)
			-- Your own blessing is the one you keep up; another Paladin's is theirs. (The game's
			-- isFromPlayerOrPlayerPet is true for any player's buff, so the caster decides.)
			local caster = aura.sourceUnit
			if kind == "blessing" and ns.IsSecret(caster) then
				return
			end
			if kind and (kind ~= "blessing" or caster == "player") then
				local lasts = type(duration) == "number" and duration > 0 and duration or nil
				local ends = lasts and type(expires) == "number" and expires > 0 and expires or nil
				found[kind] = { name = name, duration = lasts, expires = ends, start = ends and (ends - lasts) or nil }
				if lasts and kind == "seal" then
					ns.db.paladin.durations[name] = lasts
				elseif kind == "blessing" then
					DB("blessing").own = name -- the one to offer again: seen on you, cast by you
				end
			end
		end
	end
	up, readOK = found, true
end

-- True when you know the spell and it is off cooldown. The Shaman HUD's cooldown keeping
-- (game flags that read in a fight, your casts as the clock, lengths learned between fights).
local function Ready(name)
	return ns.HUD.Ready(name)
end
Paladin.Ready = Ready

-- One of your casts landed: the seal or aura it puts up. (Cooldowns start in HUD.lua.)
-- True when a cast is one you pressed, not a proc that shares the spell's name. Seal of Command's
-- extra hits are a spell named "Seal of Command" too: each one restarted the seal's 30 seconds
-- here, so the tile showed time left on a seal that was gone (2026-12-26). A cast you press
-- is in your spellbook and, for a seal, costs mana; a proc is neither.
local ignored = {} -- spell ID -> true once its skip is in the log
local function Pressed(spellID, kind)
	if kind ~= "seal" then
		return true -- (auras cost nothing by nature; only seals have look-alike procs)
	end
	local okC, costs = ns.Try(C_Spell.GetSpellPowerCost, spellID)
	if okC and type(costs) == "table" and not ns.IsSecret(costs) then
		local readable, paid = true, false
		for _, c in ipairs(costs) do
			local cost = type(c) == "table" and c.cost
			if ns.IsSecret(cost) or type(cost) ~= "number" then
				readable = false
			elseif cost > 0 then
				paid = true
			end
		end
		if paid then
			return true
		elseif readable then
			return false -- every seal costs mana: this one is a proc
		end
	end
	-- The cost is hidden: go by the spellbook, and count it when that does not say either.
	local SB = _G.C_SpellBook
	local okK, known = ns.Try(SB and SB.IsSpellKnown, spellID)
	if okK and type(known) == "boolean" and not ns.IsSecret(known) then
		return known
	end
	return true
end

-- A short record of what the seal and Judgement tiles went by, kept with your settings (the last
-- 80 lines), to check a report against (2026-12-29: Judgement stayed bright with the seal gone).
local function Trace(text)
	local list = ns.db.paladin.trace or {}
	ns.db.paladin.trace = list
	list[#list + 1] = (type(date) == "function" and date("%m-%d %H:%M:%S") or "") .. string.format(" %.1f ", Now()) .. text
	while #list > 80 do
		table.remove(list, 1)
	end
end

-- "12.3" seconds of seal left, or "none".
local function SealLeft()
	local seal = Up("seal")
	return seal and (seal.name .. " " .. (seal.expires and string.format("%.1f", seal.expires - Now()) or "?")) or "none"
end

local function OnCast(spellID)
	if spellID == nil or ns.IsSecret(spellID) or not (C_Spell and C_Spell.GetSpellName) then
		return
	end
	local ok, name = pcall(C_Spell.GetSpellName, spellID)
	if not ok or type(name) ~= "string" or ns.IsSecret(name) then
		return
	end
	name = ns.Eng(name)
	local now = Now()
	local kind = KindOf(name)
	local cost = ns.ManaCue.Cost and ns.ManaCue.Cost(spellID)
	if mana.est and cost and ns.InCombat() then
		mana.est = math.max(0, mana.est - cost)
	end
	if name == "Hammer of Justice" or name == "Repentance" then
		castTill = 0 -- (stopped)
	elseif name == "Judgement" then
		Trace("cast Judgement, seal " .. SealLeft())
		if Up("seal") and Up("seal").name == TWIST[1].has then
			Paladin.Swing() -- (a Judgement with Seal of Command counts as a melee hit)
		end
		-- The effect your seal leaves on the enemy, timed from this cast.
		local seal = Up("seal")
		local lasts = seal and JUDGE_LASTS[seal.name]
		judged = lasts and { name = seal.name, start = now, duration = lasts, expires = now + lasts } or nil
	elseif name == "Holy Strike" and judged and now < judged.expires then
		local SB = _G.C_SpellBook
		local okK, known = ns.Try(SB and SB.IsSpellKnown, SACRED_ARBITER)
		if okK and known == true then
			judged.start, judged.expires = now, now + judged.duration
		end
	end
	if kind == "seal" then
		Trace((Pressed(spellID, kind) and "seal cast " or "seal proc skipped ") .. name .. " " .. tostring(spellID)
			.. (ns.InCombat() and " in a fight" or ""))
	end
	if kind and not Pressed(spellID, kind) then
		if not ignored[spellID] then
			ignored[spellID] = true
			ns.Log("Paladin: " .. name .. " (" .. tostring(spellID) .. ") is a proc, not a cast: not counted")
		end
		return
	end
	if kind then
		if kind ~= "blessing" then
			DB(kind).last = name -- (a blessing may be for someone else: ReadAuras notes yours)
		end
		if kind == "seal" then
			local lasts = ns.db.paladin.durations[name] or SEAL_LASTS
			up.seal = { name = name, start = now, duration = lasts, expires = now + lasts }
		elseif kind == "aura" then
			up.aura = { name = name }
			if Solo() then
				DB("aura").soloPick = name -- the aura you choose when alone
			end
		elseif kind == "blessing" and ns.InCombat() and not Up("blessing") then
			-- In a fight with none on you: taken as cast on yourself (the popup's click does
			-- that). The next look at your buffs after the fight corrects it.
			local lasts = ns.db.paladin.durations[name]
			up.blessing = { name = name, start = now, duration = lasts, expires = lasts and (now + lasts) or nil }
		end
		-- (Between fights a blessing may have gone on someone else: the next look at your buffs tells.)
	end
end

-- True, false, or nil when the game does not say: a talent taken, by its spell.
local talents
local function TalentTaken(spellID)
	if not talents then
		local T, CT = _G.C_Traits, _G.C_ClassTalents
		local okC, config = ns.Try(CT and CT.GetActiveConfigID)
		local okI, info = ns.Try(T and T.GetConfigInfo, okC and config or nil)
		if not (okC and okI and type(info) == "table" and type(info.treeIDs) == "table") then
			return nil
		end
		local found = {}
		for _, tree in ipairs(info.treeIDs) do
			local okN, nodes = ns.Try(T.GetTreeNodes, tree)
			for _, node in ipairs(okN and type(nodes) == "table" and nodes or {}) do
				local okO, n = ns.Try(T.GetNodeInfo, config, node)
				if okO and type(n) == "table" then
					local entryID = (type(n.activeEntry) == "table" and n.activeEntry.entryID)
						or (type(n.entryIDs) == "table" and n.entryIDs[1])
					local okE, entry = ns.Try(T.GetEntryInfo, config, entryID)
					local okD, def = ns.Try(T.GetDefinitionInfo, okE and type(entry) == "table" and entry.definitionID or nil)
					local id = okD and type(def) == "table" and def.spellID
					if type(id) == "number" and not ns.IsSecret(id) then
						found[id] = (tonumber(n.activeRank) or 0) > 0
					end
				end
			end
		end
		if next(found) == nil then
			return nil
		end
		talents = found
	end
	return talents[spellID]
end

-- True when you swap seals: both seals known and the talent taken (or the game does not say).
local function Twisting()
	return DB("twist").enabled ~= false and Known(TWIST[1].has) and Known(TWIST[2].has)
		and TalentTaken(TWIST.talent) ~= false
end
Paladin.Twisting = Twisting

-- The spell of a kind to offer: the one you cast last (for a blessing: the last one you put on
-- yourself, blessing others does not count), else the first you know.
local function Want(kind)
	-- A seal you picked in the settings wins over the one cast last.
	local which = kind == "seal" and DB(kind).which or nil
	if which and which ~= "auto" and KindOf(which) == kind and Known(which) then
		return which
	end
	-- Swapping seals, the last one cast is not the one to start with: the main one is (asked
	-- 2026-12-29: "needs to be the priority seal as well, not just the last one I used").
	if kind == "seal" and Twisting() then
		return TWIST[1].has
	end
	local last = DB(kind)[kind == "blessing" and "own" or "last"]
	if last and KindOf(last) == kind and Known(last) then
		return last
	end
	for _, name in ipairs(Paladin.KINDS[kind]) do
		if Known(name) then
			return name
		end
	end
	return nil
end
Paladin.Want = Want

-- Every seal you know, in the order above (for the settings).
function Paladin.Seals()
	for name in pairs(ns.db.paladin.seal.seen or {}) do
		KindOf(name) -- (seals met in an earlier session)
	end
	local out = {}
	for _, name in ipairs(SEALS) do
		if Known(name) then
			out[#out + 1] = name
		end
	end
	return out
end

-- ------------------------------------------------------------------- a click popup

local Popup = {}
Popup.__index = Popup

-- A popup icon with a click button over it. unit: who the click casts on (nil: the game decides).
local function NewPopup(key, label, unit)
	local p = setmetatable({ key = key, label = label, unit = unit }, Popup)
	p.icon = ns.NewIcon("PanicProtocolPaladin_" .. key, SIZE)
	p.icon.noGCD = true
	p.icon:SetTip(function()
		return p.spell
	end)
	local click = CreateFrame("Button", "PanicProtocolPaladin_" .. key .. "Click", UIParent,
		"SecureActionButtonTemplate")
	click:RegisterForClicks("AnyUp", "AnyDown")
	click:SetFrameStrata("HIGH")
	click:SetFrameLevel(p.icon.frame:GetFrameLevel() + 20)
	local hl = click:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 0.9, 0.7, 0.12)
	click:SetScript("OnEnter", function(self)
		ns.ShowTip(self, p.armed or p.spell)
	end)
	click:SetScript("OnLeave", ns.HideTip)
	click:Hide()
	p.click = click
	popups[key] = p
	return p
end

function Popup:Place()
	PlaceFrame(self.icon.frame, self.key)
	self:Sync()
end

-- Puts the click button over the popup, set to cast what it shows. Between fights only: in a
-- fight the button holds what it was given when the fight began. arm: the spell to hold ready
-- for a fight that is starting, even while the popup is hidden.
function Popup:Sync(arm)
	if Locked() then
		return
	end
	local f = self.icon.frame
	local spell = arm or (f:IsShown() and self.spell) or nil
	local x, y = f:GetCenter()
	if mode == "unlocked" or not spell or not x then
		self.armed = nil
		self.click:Hide()
		return
	end
	local k = (f:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
	local sig = table.concat({ spell, x * k, y * k, k }, " ")
	if self.sig ~= sig then
		self.sig = sig
		self.click:ClearAllPoints()
		self.click:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * k, y * k)
		self.click:SetSize(SIZE * k, SIZE * k)
		self.click:SetAttribute("type", "spell")
		self.click:SetAttribute("spell", ns.Loc(spell))
		self.click:SetAttribute("unit", self.unit)
	end
	self.armed = spell
	self.click:Show()
end

-- Shows the popup for a spell. start, duration: a sweep for the time left (nil: none).
function Popup:Show(spell, glow, start, duration, count)
	local icon = self.icon
	self.spell = spell
	icon:SetIcon(Texture(spell, self.key))
	icon:SetLabel(mode == "unlocked" and self.label or nil)
	local timer = start and (start .. ":" .. duration) or nil
	if self.timer ~= timer then
		self.timer = timer
		icon:SetTimer(start, duration)
	end
	icon:SetCount(count)
	-- One number only: with the small count showing, the sweep's own big number is off.
	pcall(icon.cooldown.SetHideCountdownNumbers, icon.cooldown, count ~= nil)
	icon:Glow(glow and true or false)
	icon:Appear()
end

function Popup:Hide()
	local icon = self.icon
	self.spell = nil
	if icon:IsShown() then
		if ns.InCombat() or Locked() then
			icon:HideNow()
		else
			icon:Vanish()
		end
	end
end

function Popup:SetUnlocked(unlocked)
	self.icon:SetMovable(unlocked and true or false, function(f)
		ns.Kit.SavePoint(DB(self.key), f, "point")
		self:Sync()
	end)
end

-- ------------------------------------------------------------------- seal, aura, blessing

-- The seal: its time left while it is up in a fight, a glowing click popup when none is.
local function RefreshSeal(combat)
	local p, db = popups.seal, DB("seal")
	local want = Want("seal")
	if mode ~= "live" then
		p:Show(want or SEALS[2], mode == "test")
		return
	end
	if not (Allowed() and db.enabled and want) then
		p:Hide()
		return
	end
	local seal = Up("seal")
	Paladin.sealMissing = false
	-- The last seconds of your seal: its icon with a countdown, so you recast in time
	-- (asked 2026-12-24: "a 5 second countdown to when my seal will wear off").
	local warn = db.warn == nil and SEAL_WARN or db.warn
	local left = seal and seal.expires and (seal.expires - Now()) or nil
	if left and warn > 0 and left <= warn and (combat or HostileTarget()) then
		p:Show(seal.name, false, seal.start, seal.duration, math.max(1, math.ceil(left)))
		return
	end
	if combat then
		if not seal then
			Paladin.sealMissing = true
			p:Show(p.armed or want, true) -- (in a fight the click casts what it was armed with)
		elseif db.timer and seal.start then
			p:Show(seal.name, false, seal.start, seal.duration)
		else
			p:Hide()
		end
	elseif not seal and readOK and HostileTarget() then
		p:Show(want, true) -- an enemy targeted and no seal: needed for the pull
	else
		p:Hide()
	end
end

-- The aura to offer when you are alone with another one up (asked 2026-12-29: you logged in
-- with Concentration Aura on while solo): the one you last chose alone, else Retribution Aura.
function Paladin.SoloAura()
	local db, have = DB("aura"), Up("aura")
	if mode ~= "live" or not (Allowed() and db.enabled and db.solo ~= false and readOK and have and Solo()) then
		return nil
	end
	local pick = db.soloPick
	local want = pick and KindOf(pick) == "aura" and Known(pick) and pick or SOLO_AURA
	return Known(want) and have.name ~= want and want or nil
end

-- Aura or blessing: a click popup between fights when you have none.
local function RefreshUpkeep(kind, combat)
	local p, db = popups[kind], DB(kind)
	local want = Want(kind)
	if mode ~= "live" then
		p:Show(want or Paladin.KINDS[kind][kind == "aura" and 2 or 1], mode == "test")
		return
	end
	local missing = Allowed() and db.enabled and want and readOK and not Up(kind)
	if missing and not combat then
		p:Show(want, true)
	elseif missing and db.inFight ~= false and p.armed then
		-- In a fight too (asked 2026-12-24): buffs are hidden there, so this goes by what was on
		-- you when the fight began, your casts and a death. No glow: the seal and strikes own it.
		p:Show(p.armed, false)
	elseif kind == "aura" and not combat and Paladin.SoloAura() then
		p:Show(Paladin.SoloAura(), false) -- (a nudge: no glow)
	else
		p:Hide()
	end
end

-- Purify: a click popup while a poison or a disease is on you (asked 2026-12-29).
local function RefreshPurify(combat)
	local p, db = popups.purify, DB("purify")
	if mode ~= "live" then
		p:Show("Purify", mode == "test")
		return
	end
	local ailing = Allowed() and db.enabled and Known("Purify") and Ailing()
	if ailing and not combat then
		p:Show("Purify", true)
	elseif ailing and p.armed then
		p:Show(p.armed, false)
	else
		p:Hide()
	end
end

-- ------------------------------------------------------------------- the strikes row

-- Where a key sorts in the row (asked 2026-12-24: "reorg based on 1 to the left and higher
-- numbers to the right"): the number row in keyboard order (1 to 9, then 0, - and =), other keys
-- after it; plain keys first, then Shift, Ctrl and Alt ones. Tiles with no key go last.
local KEY_ROW = "1234567890-="
local function KeyRank(key)
	if type(key) ~= "string" or key == "" then
		return math.huge
	end
	local mods, base = key:match("^([SCA]*)(.+)$")
	if not base then
		mods, base = "", key
	end
	local m = 0
	for c in mods:gmatch(".") do
		m = m + ({ S = 1, C = 2, A = 4 })[c]
	end
	local at = #base == 1 and KEY_ROW:find(base, 1, true)
	local b = at or (#KEY_ROW + 1 + (base:byte(1) or 0) + (#base - 1) * 256)
	return m * 100000 + b
end
Paladin.KeyRank = KeyRank

-- The row's order is yours and fixed (asked 2026-12-29: "in the menu we can set what goes where
-- and that's where it stays"). Until then it followed the keys on your bars, and the seal tile
-- moved with whichever seal was up when the row was last laid out. The first order is the key
-- order at that moment, kept from then on.
local ROW_IDS = { "seal" }
for _, name in ipairs(STRIP) do
	ROW_IDS[#ROW_IDS + 1] = name
end
for _, id in ipairs({ "racial", "trinket13", "trinket14" }) do
	ROW_IDS[#ROW_IDS + 1] = id
end
Paladin.ROW_IDS = ROW_IDS
local orderReadyAt = math.huge -- (keys on your bars are read a moment after login)

-- Every tile of the row in its place: your saved order, then any tile it does not name yet.
function Paladin.RowOrder()
	local valid, seen, out = {}, {}, {}
	for _, id in ipairs(ROW_IDS) do
		valid[id] = true
	end
	for _, id in ipairs(DB("strip").order or {}) do
		if valid[id] and not seen[id] then
			seen[id] = true
			out[#out + 1] = id
		end
	end
	for _, id in ipairs(ROW_IDS) do
		if not seen[id] then
			out[#out + 1] = id
		end
	end
	return out
end

local function RowHidden(id)
	local hide = DB("strip").hide
	return hide and hide[id] == true or false
end

-- A tile's place in the row (1 is the left end), or "off" when you hid it.
function Paladin.RowPlace(id)
	if RowHidden(id) then
		return "off"
	end
	local n = 0
	for _, other in ipairs(Paladin.RowOrder()) do
		if not RowHidden(other) then
			n = n + 1
		end
		if other == id then
			return n
		end
	end
	return nil
end

-- Puts a tile at a place (a number, counted over the tiles not hidden) or hides it ("off").
function Paladin.SetRowPlace(id, place)
	local db = DB("strip")
	db.hide = db.hide or {}
	if place == "off" then
		db.hide[id] = true
		return
	end
	db.hide[id] = nil
	local order, kept = Paladin.RowOrder(), {}
	for _, other in ipairs(order) do
		if other ~= id then
			kept[#kept + 1] = other
		end
	end
	-- Count places over the shown tiles only, so "3" is the third tile you see.
	local at, n = #kept + 1, 0
	for i, other in ipairs(kept) do
		if not RowHidden(other) then
			n = n + 1
			if n == place then
				at = i
				break
			end
		end
	end
	table.insert(kept, at, id)
	db.order = kept
end

-- Moves a tile next to another one: before it, or after it (after = true). Shows it if hidden.
function Paladin.MoveRowTile(id, anchor, after)
	local db = DB("strip")
	if db.hide then
		db.hide[id] = nil
	end
	local kept = {}
	for _, other in ipairs(Paladin.RowOrder()) do
		if other ~= id then
			kept[#kept + 1] = other
		end
	end
	local at = #kept + 1
	for i, other in ipairs(kept) do
		if other == anchor then
			at = after and i + 1 or i
			break
		end
	end
	table.insert(kept, at, id)
	db.order = kept
end

-- The tiles you have, in the row's order and then the hidden ones, for the settings:
-- { id, name, texture, hidden }.
function Paladin.RowTiles()
	local shown, hidden = {}, {}
	local racial = ns.HUD.Racial()
	local trinkets = {}
	for _, t in ipairs(ns.HUD.Trinkets()) do
		trinkets["trinket" .. t.slot] = t
	end
	for _, id in ipairs(Paladin.RowOrder()) do
		local tile
		if id == "seal" then
			local seal = Want("seal")
			tile = seal and { name = seal, texture = Texture(seal, "seal") }
		elseif id == "racial" then
			tile = racial and { name = racial, texture = Texture(racial) }
		elseif trinkets[id] then
			tile = { name = trinkets[id].name, texture = trinkets[id].tex, item = true }
		elseif not id:find("^trinket") and Known(id) then
			tile = { name = id, texture = Texture(id) }
		end
		if tile then
			tile.id, tile.hidden = id, RowHidden(id)
			local list = tile.hidden and hidden or shown
			list[#list + 1] = tile
		end
	end
	for _, tile in ipairs(hidden) do
		shown[#shown + 1] = tile
	end
	return shown
end

-- The key shown on a tile of the row, or "".
local function TileKey(icon, key)
	if icon.trinketSlot then
		return ns.Keybinds.ForSlot and ns.Keybinds.ForSlot(icon.trinketSlot) or ""
	end
	local spell = icon.sealTile and ((Up("seal") and Up("seal").name) or Want("seal")) or icon.spell or key
	return spell and ns.Keybinds.For(spell) or ""
end

-- Lays out one tile per strip spell you know (between fights).
local function LayoutStrip()
	if not strip.anchor or Locked() then
		return
	end
	local size = DB("strip").size or 36
	local gap = 7
	strip.order = {}
	-- Your seal, with the time it has left (asked 2026-12-24: "add my seal with the
	-- cooldown to this bar as well so I have a second overall look at it that's not in my face
	-- but has the details"). No glow: the seal popup owns the missing-seal glow.
	if DB("strip").seal ~= false and not RowHidden("seal") and (Want("seal") or mode ~= "live") then
		local icon = strip.icons.seal
		if not icon then
			icon = ns.HUD.MakeTile("PanicProtocolPaladinStrip_Seal", size, strip.anchor)
			icon.frame:SetFrameStrata("MEDIUM")
			icon.frame:SetClampedToScreen(false)
			icon.cooldown:SetHideCountdownNumbers(true)
			icon.sealTile = true
			icon:SetTip(function()
				return icon.spell
			end)
			strip.icons.seal = icon
		end
		strip.order[#strip.order + 1] = "seal"
		icon.frame:Show()
	elseif strip.icons.seal then
		strip.icons.seal.frame:Hide()
		strip.icons.seal.strip:Hide()
	end
	for i, name in ipairs(STRIP) do
		local icon = strip.icons[name]
		if (Known(name) or (mode ~= "live" and i <= STRIP_PREVIEW)) and not RowHidden(name) then
			if not icon then
				icon = ns.HUD.MakeTile("PanicProtocolPaladinStrip_" .. name:gsub("%s", ""), size, strip.anchor)
				icon.frame:SetFrameStrata("MEDIUM")
				icon.frame:SetClampedToScreen(false)
				icon.cooldown:SetReverse(false)
				icon.cooldown:SetHideCountdownNumbers(true) -- the strip under the tile has the number
				icon.spell = name
				icon:SetTip(function() -- (hover only: also there with click to cast off)
					return name
				end)
				icon.frame:Show() -- (the anchor shows and hides the whole row)
				strip.icons[name] = icon
			end
			strip.order[#strip.order + 1] = name
			icon.frame:Show()
		elseif icon then
			icon.frame:Hide()
			icon.strip:Hide()
		end
	end
	-- Then your racial and your on-use trinkets, like the Shaman's HUD.
	local extras, wanted = {}, {}
	-- (In Test and Unlock too, so the row you see there is the row you get: 2026-12-29 "move
	-- unlock and actual location are different".)
	local racial = DB("strip").racial ~= false and not RowHidden("racial") and ns.HUD.Racial() or nil
	if racial then
		extras[#extras + 1] = { key = racial }
	end
	if DB("strip").trinket ~= false then
		for _, t in ipairs(ns.HUD.Trinkets()) do
			if not RowHidden("trinket" .. t.slot) then
				extras[#extras + 1] = { key = "trinket" .. t.slot, trinket = t }
			end
		end
	end
	for _, e in ipairs(extras) do
		local icon = strip.icons[e.key]
		if not icon then
			icon = ns.HUD.MakeTile("PanicProtocolPaladinStrip_" .. e.key:gsub("%s", ""), size, strip.anchor)
			icon.frame:SetFrameStrata("MEDIUM")
			icon.frame:SetClampedToScreen(false)
			icon.cooldown:SetReverse(false)
			icon.cooldown:SetHideCountdownNumbers(true)
			strip.icons[e.key] = icon
		end
		if e.trinket then
			icon.trinketSlot, icon.trinketTex = e.trinket.slot, e.trinket.tex
			icon.breaksCC = ns.HUD.BreaksCC(e.trinket.name, e.trinket.id)
		else
			icon.spell = e.key
		end
		if not icon.tip then
			icon:SetTip(function()
				return (not icon.trinketSlot) and icon.spell or nil, icon.trinketSlot
			end)
		end
		icon.extra = true
		icon.frame:Show()
		wanted[e.key] = true
		strip.order[#strip.order + 1] = e.key
	end
	for key, icon in pairs(strip.icons) do
		if icon.extra and not wanted[key] then
			icon.frame:Hide()
			icon.strip:Hide()
		end
	end
	local place = {}
	for i, key in ipairs(strip.order) do
		place[key] = i
	end
	local function ID(key)
		return key == racial and "racial" or key
	end
	local db = DB("strip")
	if not db.order then
		-- No order of yours yet: by their keys, ties kept in the order above...
		table.sort(strip.order, function(a, b)
			local ra, rb = KeyRank(TileKey(strip.icons[a], a)), KeyRank(TileKey(strip.icons[b], b))
			if ra ~= rb then
				return ra < rb
			end
			return place[a] < place[b]
		end)
		-- ...and that becomes your order, once the keys on your bars can be trusted.
		if mode == "live" and Now() >= orderReadyAt then
			local order = {}
			for _, key in ipairs(strip.order) do
				order[#order + 1] = ID(key)
			end
			db.order = order
			db.order = Paladin.RowOrder()
		end
	else
		local rank = {}
		for i, id in ipairs(Paladin.RowOrder()) do
			rank[id] = i
		end
		table.sort(strip.order, function(a, b)
			local ra, rb = rank[ID(a)] or math.huge, rank[ID(b)] or math.huge
			if ra ~= rb then
				return ra < rb
			end
			return place[a] < place[b]
		end)
	end
	-- Last, and only seen while it runs: your Judgement effect on the target.
	if DB("strip").judged ~= false then
		local icon = strip.icons.judged
		if not icon then
			icon = ns.HUD.MakeTile("PanicProtocolPaladinStrip_Judged", size, strip.anchor)
			icon.frame:SetFrameStrata("MEDIUM")
			icon.frame:SetClampedToScreen(false)
			icon.cooldown:SetHideCountdownNumbers(true)
			icon.judgedTile = true
			icon.spell = "Judgement"
			icon:SetTip(function()
				return "Judgement"
			end)
			strip.icons.judged = icon
		end
		strip.order[#strip.order + 1] = "judged"
		icon.frame:Show()
	elseif strip.icons.judged then
		strip.icons.judged.frame:Hide()
		strip.icons.judged.strip:Hide()
	end
	local n = math.max(1, #strip.order - (strip.icons.judged and DB("strip").judged ~= false and 1 or 0))
	strip.anchor:SetSize(n * size + (n - 1) * gap, size)
	for i, name in ipairs(strip.order) do
		local f = strip.icons[name].frame
		f:ClearAllPoints()
		f:SetPoint("LEFT", strip.anchor, "LEFT", (i - 1) * (size + gap), 0)
	end
end

-- The secure button over a tile, made on first use.
local function StripClick(name)
	local b = strip.clicks[name]
	if b then
		return b
	end
	local icon = strip.icons[name]
	b = CreateFrame("Button", icon.name .. "Click", UIParent, "SecureActionButtonTemplate")
	b:RegisterForClicks("AnyUp", "AnyDown")
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(icon.frame:GetFrameLevel() + 20)
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 0.9, 0.7, 0.12)
	b:SetScript("OnEnter", function(self)
		local slot = icon.trinketSlot
		local tip = _G.GameTooltip
		if slot and tip and ns.TipsOn() then
			tip:SetOwner(self, "ANCHOR_RIGHT")
			tip:SetInventoryItem("player", slot)
			tip:Show()
		elseif not slot then
			ns.ShowTip(self, (icon.sealTile or icon.judgedTile) and icon.spell or name)
		end
	end)
	b:SetScript("OnLeave", ns.HideTip)
	b:Hide()
	strip.clicks[name] = b
	return b
end

-- Puts a click button over every tile while the row is up, takes them away while it is not.
-- Between fights only: for a fight they are set when it starts and hold until it ends.
local function SyncStripClicks()
	if Locked() then
		return
	end
	local on = strip.up and mode ~= "unlocked" and DB("strip").clickable ~= false
	local uiScale = UIParent:GetEffectiveScale() or 1
	local shown = {}
	for _, name in ipairs(strip.order) do
		shown[name] = true
	end
	for name, icon in pairs(strip.icons) do
		local f = icon.frame
		local x, y = f:GetCenter()
		-- The seal tile casts the seal you have up, else the one you would cast.
		local spell = icon.sealTile and ((Up("seal") and Up("seal").name) or Want("seal"))
			or (icon.judgedTile and "Judgement") or name
		if on and shown[name] and x and y and spell then
			local b = StripClick(name)
			local k = (f:GetEffectiveScale() or 1) / uiScale
			local sig = table.concat({ x * k, y * k, k, spell }, " ")
			if icon.clickSig ~= sig then
				icon.clickSig = sig
				b:ClearAllPoints()
				b:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * k, y * k)
				b:SetSize((f:GetWidth() or 36) * k, (f:GetHeight() or 36) * k)
				if icon.trinketSlot then
					b:SetAttribute("type", "item")
					b:SetAttribute("item", tostring(icon.trinketSlot))
				else
					b:SetAttribute("type", "spell")
					b:SetAttribute("spell", ns.Loc(spell))
					b:SetAttribute("unit", SELF_CAST[name] and "player" or nil)
				end
			end
			b:Show()
		elseif strip.clicks[name] then
			strip.clicks[name]:Hide()
		end
	end
end

-- The spell to press next: Consecration on a pack, else the first of PRESS that is ready
-- (Judgement needs a seal up).
-- True when you cannot cast the spell right now for a reason other than its cooldown: not
-- enough mana (the game says so, also in a fight), or Judgement with no seal up
-- (asked 2026-12-26: "gray out my judgement when I'm out of mana or the seal isn't active").
-- Why you cannot cast it: "target" (it does not work on this kind of creature), "mana", or
-- "other" (Judgement with no seal up, anything else the game refuses). nil: you can.
local function WhyNot(name)
	if TargetFits(name) == false then
		return "target" -- (Exorcism on a beast, Repentance on a dragon)
	end
	if name == "Judgement" and not Up("seal") then
		return "other"
	end
	local ok, usable, noMana = ns.Try(C_Spell and C_Spell.IsSpellUsable, ns.Loc(name))
	if not ok or ns.IsSecret(usable) or ns.IsSecret(noMana) then
		return nil -- (the game does not say: leave the tile alone)
	end
	return (noMana == true and "mana") or (usable == false and "other") or nil
end
Paladin.WhyNot = WhyNot

local function Unusable(name)
	return WhyNot(name) ~= nil
end
Paladin.Unusable = Unusable

-- Greys and dims a spell tile you cannot cast now; a tile only on cooldown keeps its own grey.
-- Looks that cannot be mixed up (set 2026-12-29: "on cooldown: normal with number; ready:
-- normal; not enough mana: blue tint; wrong target: nearly invisible; judgement with no seal
-- up: 25% opacity"). No grey anywhere: a cooldown is its number and its sweep.
local OFF_ALPHA = { target = 0.15, mana = 1, other = 0.25 }
local function Dim(icon, name)
	local off = WhyNot(name)
	if name == "Judgement" then
		local sig = tostring(off) .. tostring(icon.busy)
		if sig ~= icon.traced then
			icon.traced = sig
			local ok, usable, noMana = ns.Try(C_Spell and C_Spell.IsSpellUsable, ns.Loc(name))
			Trace("Judgement tile " .. (off or "usable") .. (icon.busy and ", cooling" or ", ready") .. ", seal "
				.. SealLeft() .. ", game says usable=" .. (ok and (ns.IsSecret(usable) and "hidden" or tostring(usable)) or "?")
				.. " noMana=" .. (ok and (ns.IsSecret(noMana) and "hidden" or tostring(noMana)) or "?"))
		end
	end
	icon.off = off
	-- (set every time: a cooldown redraw puts the tile back to fully visible)
	icon.frame:SetAlpha(off and OFF_ALPHA[off] or 1)
	if off == "mana" then
		icon.icon:SetVertexColor(0.5, 0.5, 1)
	else
		icon.icon:SetVertexColor(1, 1, 1)
	end
	icon.icon:SetDesaturated(false)
end

local function NextPress()
	-- A pack of 3 or more in the fight: Consecration first, like the Shaman's Magma Totem
	-- (2026-12-25). It hits them all for its 8 seconds, so it only asks when it is ready.
	if DB("strip").pack ~= false and ns.Matchup and ns.Matchup.PackCount
		and ns.Matchup.PackCount() >= (ns.Matchup.PACK or 3) and Ready("Consecration")
		and not Unusable("Consecration") and not LeavesEmpty("Consecration") then
		return "Consecration"
	end
	for _, name in ipairs(PRESS) do
		-- (a spell for some kinds of creature only glows when the game says the target is one)
		if Ready(name) and not Unusable(name) and (not ONLY_ON[name] or TargetFits(name) == true) then
			return name
		end
	end
	return nil
end
Paladin.NextPress = NextPress

-- Your target is casting: the spell to stop it with, or nil (asked 2026-12-29). Hammer of
-- Justice first, Repentance on a humanoid when the hammer is not ready.
local function StopPress()
	if DB("strip").stop == false or Now() >= castTill or not HostileTarget() then
		return nil
	end
	for _, name in ipairs(STOPS) do
		if Ready(name) and not Unusable(name) and (not ONLY_ON[name] or TargetFits(name) == true) then
			return name
		end
	end
	return nil
end
Paladin.StopPress = StopPress

-- Should the row be up? In every fight, and when you target a living enemy (the default for
-- every button row, 2026-12-24: "buttons come up when I target enemy").
local function StripWanted(combat)
	local db = DB("strip")
	if mode ~= "live" then
		return true
	end
	if not (Allowed() and db.enabled) then
		return false
	end
	return combat or (db.onTarget ~= false and HostileTarget())
end

local function StripFade(show)
	local anchor = strip.anchor
	if show then
		anchor.fadeOut:Stop()
		if not anchor:IsShown() then
			anchor:SetAlpha(0)
			anchor:Show()
			anchor.fadeIn:Play()
		elseif not anchor.fadeIn:IsPlaying() then
			anchor:SetAlpha(1)
		end
	elseif anchor:IsShown() and not anchor.fadeOut:IsPlaying() then
		if ns.InCombat() or Locked() then
			anchor:Hide() -- (never mid-fight; kept for safety)
		else
			anchor.fadeIn:Stop()
			anchor.fadeOut:Play()
		end
	end
end

-- Cooldown sweep and grey on one tile, from the game (on cooldown events and when it changes).
local function StripCooldowns()
	if mode ~= "live" then
		-- A preview shows every tile plainly, whatever look the last fight left on it.
		for _, name in ipairs(strip.order) do
			local icon = strip.icons[name]
			icon.frame:SetAlpha(1)
			icon.icon:SetVertexColor(1, 1, 1)
		end
		return
	end
	for _, name in ipairs(strip.order) do
		local icon = strip.icons[name]
		if not (icon.sealTile or icon.judgedTile) then
			ns.HUD.RefreshTile(icon)
			if icon.trinketSlot then
				icon.icon:SetDesaturated(false)
			else
				Dim(icon, name)
			end
		end
	end
end

local function RefreshStrip(combat)
	local anchor, db = strip.anchor, DB("strip")
	local live = mode == "live"
	local show = StripWanted(combat)
	anchor.label:SetText(mode == "unlocked" and L["strikes"] or "")
	if show ~= strip.up then
		strip.up = show
		StripFade(show)
		if show then
			StripCooldowns()
		end
	end
	if not show then
		strip.next = nil
		return
	end
	local now = Now()
	local nextUp
	if live then
		-- One glow at a time: a missing seal comes first.
		-- A cast to stop comes before everything.
		nextUp = StopPress() or (db.glow ~= false and not Paladin.sealMissing and NextPress()) or nil
	elseif mode == "test" then
		nextUp = STRIP[1]
	end
	strip.next = nextUp
	local times = ns.db.hud.times ~= false
	local held -- the trinket tile to glow instead: you are stunned or feared and it frees you
	for i, name in ipairs(strip.order) do
		local icon = strip.icons[name]
		local slot = icon.trinketSlot
		local left
		if icon.sealTile then
			-- Your seal and the seconds it has left; dimmed while none is up.
			local seal = live and Up("seal") or nil
			icon.spell = (seal and seal.name) or Want("seal") or SEALS[2]
			icon:SetIcon(Texture(icon.spell, "seal"))
			if seal and seal.expires then
				left = seal.expires - now
			elseif mode == "test" then
				left = 22
			end
			-- The sweep runs down the seal's time, like a cooldown (asked 2026-12-24).
			local sweep = (seal and seal.start and seal.duration and (seal.start .. " " .. seal.duration))
				or (mode == "test" and "test") or nil
			if sweep ~= icon.sweep then
				icon.sweep = sweep
				if seal and seal.start and seal.duration then
					icon.cooldown:SetCooldown(seal.start, seal.duration)
				elseif sweep == "test" then
					icon.cooldown:SetCooldown(now - 8, 30)
				else
					icon.cooldown:Clear()
				end
			end
			-- Full colour with none up too: you can cast it (2026-12-29: "the seal of command can
			-- be used though, it's the judgement that needs to be 25%").
			icon.icon:SetDesaturated(false)
			icon.frame:SetAlpha(1)
		elseif icon.judgedTile then
			-- Your Judgement effect on the target and the seconds it has left; gone otherwise.
			local j = live and judged and now < judged.expires and judged or nil
			if mode == "test" and JUDGE_LASTS[Want("seal") or ""] then
				j = { name = Want("seal") or SEALS[2], start = now - 4, duration = 10, expires = now + 6 }
			end
			icon:SetIcon(Texture(j and j.name or "Judgement", "seal"))
			left = j and (j.expires - now) or nil
			local sweep = j and (j.start .. " " .. j.duration) or nil
			if sweep ~= icon.sweep then
				icon.sweep = sweep
				if j then
					icon.cooldown:SetCooldown(j.start, j.duration)
				else
					icon.cooldown:Clear()
				end
			end
			icon.frame:SetAlpha(j and 1 or 0)
		else
			icon:SetIcon(slot and (icon.trinketTex or "Interface\\Icons\\INV_Jewelry_TrinketPVP_02") or Texture(name))
		end
		if slot then
			-- A trinket: its cooldown reads in a fight. It glows only while you are held and it
			-- frees you, and then it is the one glow.
			ns.HUD.RefreshTile(icon)
			icon.icon:SetDesaturated(false)
			local okC, start, duration = ns.Try(GetInventoryItemCooldown, "player", slot)
			if okC and type(start) == "number" and type(duration) == "number" and not ns.IsSecret(start)
				and not ns.IsSecret(duration) and duration > 1.5 then
				left = start + duration - now
			end
			if icon.breaksCC and not left and combat and ns.HUD.CrowdControlled() then
				held = name
			end
		elseif icon.sealTile or icon.judgedTile then
			-- (its time was set above)
			icon.busy = nil
		elseif live then
			local busy = ns.HUD.Busy(name)
			if busy ~= icon.busy then
				ns.HUD.RefreshTile(icon)
			end
			left = busy and ns.HUD.CooldownLeft(name) or nil
			Dim(icon, name)
		else -- a preview: the second one mid cooldown, to show how that looks
			local fake = i == 2
			if fake and not strip.fake then
				strip.fake = { start = now - 3, duration = 10 }
				icon.cooldown:SetCooldown(strip.fake.start, strip.fake.duration)
			elseif not fake then
				icon.cooldown:Clear()
			end
			left = fake and (strip.fake.start + strip.fake.duration - now) or nil
			if left and left <= 0 then
				left = nil
			end
			icon.busy = nil
			if icon.off then
				icon.off = nil
				icon.icon:SetVertexColor(1, 1, 1)
				icon.frame:SetAlpha(1)
			end
			icon.icon:SetDesaturated(false)
		end
		if times and left and left > 0 then
			local text = ns.HUD.Clock(left)
			if icon.timeShown ~= text then
				icon.timeShown = text
				icon.timeText:SetText(text)
			end
			icon.strip:Show()
		else
			icon.timeShown = nil
			icon.strip:Hide()
		end
		local key = (slot and ns.Keybinds.ForSlot and ns.Keybinds.ForSlot(slot))
			or (not slot and not icon.judgedTile and ns.Keybinds.For(icon.sealTile and icon.spell or name)) or ""
		if icon.keyShown ~= key then
			icon.keyShown = key
			icon.key:SetText(key)
		end
		icon:Glow(not icon.sealTile and not icon.judgedTile and name == nextUp)
	end
	if held then
		for _, name in ipairs(strip.order) do
			strip.icons[name]:Glow(name == held)
		end
		strip.next = held
	end
end

-- ------------------------------------------------------------------- rescue

local function RescueThreshold()
	return math.max(0.05, math.min(0.95, (DB("rescue").threshold or 35) / 100))
end

-- Lay on Hands and Divine Protection beside the low health cue: there while your health is
-- under the line in a fight and the spell is ready. The game paints them from your health.
local function RefreshRescue(combat)
	local f, db = rescue.frame, DB("rescue")
	f.label:SetText(mode == "unlocked" and L["rescue"] or "")
	local slot = 0
	local live = mode == "live"
	local show = not live or (Allowed() and db.enabled and combat)
	local th = RescueThreshold()
	if rescue.builtFor ~= th then
		rescue.curve, rescue.builtFor = ns.HealthCue.Edge(th, 1, 1, 1), th
	end
	-- Your health as a plain number when the game allows it, else through the curve.
	local okH, hp = ns.Try(UnitHealth, "player")
	local okM, hpMax = ns.Try(UnitHealthMax, "player")
	local plain
	if okH and okM and type(hp) == "number" and type(hpMax) == "number" and not ns.IsSecret(hp)
		and not ns.IsSecret(hpMax) and hpMax > 0 then
		plain = hp / hpMax
	end
	rescue.shown = {}
	-- Invisible until your health is low (2026-12-24: "only need to show when I need it, not
	-- grayed out all the time"). The click buttons are there all fight all the same.
	local faded = false
	for _, name in ipairs(RESCUE) do
		local tex, base = rescue.art[name], rescue.base[name]
		local known = Known(name) or (not live and RESCUE_PREVIEW[name])
		-- Each spell keeps its place for the whole fight: its click button cannot move there.
		local x = slot * (RESCUE_SIZE + 4)
		if show and known then
			slot = slot + 1
		end
		if show and known and (not live or Ready(name)) then
			tex:ClearAllPoints()
			tex:SetPoint("LEFT", f, "LEFT", x, 0)
			tex:SetTexture(Texture(name))
			base:ClearAllPoints()
			base:SetPoint("LEFT", f, "LEFT", x, 0)
			base:SetTexture(Texture(name))
			base:SetShown(faded and true or false)
			if not live then
				tex:SetVertexColor(1, 1, 1, 1)
			elseif plain then
				tex:SetVertexColor(1, 1, 1, plain < th and 1 or 0)
			elseif rescue.curve then
				ns.HealthCue.Paint(tex, ns.HealthCue.Eval(rescue.curve))
			else
				tex:SetVertexColor(1, 1, 1, 0) -- no curves on this client: nothing safe to show
			end
			tex:Show()
			rescue.shown[#rescue.shown + 1] = name
		else
			tex:Hide()
			base:Hide()
		end
	end
	f:SetAlpha((slot > 0 or mode == "unlocked") and 1 or 0)
end

-- The secure button over a rescue icon, made on first use. It casts on yourself.
local function RescueClick(name)
	local b = rescue.clicks[name]
	if b then
		return b
	end
	b = CreateFrame("Button", "PanicProtocolRescue_" .. name:gsub("%s", "") .. "Click", UIParent,
		"SecureActionButtonTemplate")
	b:RegisterForClicks("AnyUp", "AnyDown")
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(rescue.frame:GetFrameLevel() + 20)
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 0.9, 0.7, 0.12)
	b:SetScript("OnEnter", function(self)
		ns.ShowTip(self, name)
	end)
	b:SetScript("OnLeave", ns.HideTip)
	b:SetAttribute("type", "spell")
	b:SetAttribute("unit", "player")
	b:Hide()
	rescue.clicks[name] = b
	return b
end

-- Click buttons over the rescue icons: put in place when a fight starts (arm), for every rescue
-- spell you know, and taken away when it ends. They cannot be moved or hidden in between.
local function SyncRescueClicks(arm)
	if Locked() then
		return
	end
	local f, db = rescue.frame, DB("rescue")
	local on = arm and mode == "live" and Allowed() and db.enabled and db.clickable ~= false
	local x, y = f:GetLeft(), select(2, f:GetCenter())
	local k = (f:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
	local slot = 0
	for _, name in ipairs(RESCUE) do
		if on and x and y and Known(name) then
			local b = RescueClick(name)
			b:ClearAllPoints()
			b:SetPoint("LEFT", UIParent, "BOTTOMLEFT", (x + slot * (RESCUE_SIZE + 4)) * k, y * k)
			b:SetSize(RESCUE_SIZE * k, RESCUE_SIZE * k)
			b:SetAttribute("spell", ns.Loc(name))
			b:Show()
			slot = slot + 1
		elseif rescue.clicks[name] then
			rescue.clicks[name]:Hide()
		end
	end
end

-- ------------------------------------------------------------------- seal swapping

-- One of your melee hits: the echo count we keep ourselves, for the glow only (the number on
-- the slot is the game's). UNVERIFIED that the swing event only fires for hits that land.
function Paladin.Swing()
	local seal, now = Up("seal"), Now()
	twist.swings = twist.swings + 1
	for i, t in ipairs(TWIST) do
		local e = twist.est[i]
		if e and now >= e.till then
			e = nil
		end
		if seal and seal.name == t.has then
			e = { n = math.min(3, (e and e.n or 0) + 1), till = now + TWIST.lasts }
		elseif seal then
			e = nil -- (a hit with another seal up spends them)
		end
		twist.est[i] = e
	end
end

-- True while slot i's echoes are at their count, by our count: before the swap and after it,
-- until a hit spends them.
local function Ripe(i)
	local e = twist.est[i]
	return (e and Now() < e.till and e.n >= TWIST[i].at) and true or false
end
Paladin.Ripe = Ripe

-- True when it is time to press slot i's seal: enough echoes by our count, their seal still up.
local function SwapNow(i)
	local t, e, seal = TWIST[i], twist.est[i], Up("seal")
	return (e and Now() < e.till and e.n >= t.at and seal and seal.name == t.has) and true or false
end
Paladin.SwapNow = SwapNow

-- The swap icon's art: the Unsealed Wrath talent's own (asked 2026-12-29: "use the unsealed wrath
-- icon"), so it is not taken for the seal reminder.
local function SwapArt()
	local ok, tex = ns.Try(C_Spell and C_Spell.GetSpellTexture, TWIST.talent)
	if ok and tex ~= nil and not ns.IsSecret(tex) then
		return tex
	end
	return Texture(TWIST[1].press, "seal")
end

-- Dresses a game-drawn slot: the seal to press, the echo's stack number, its 15 seconds.
-- A bar the game fills by an aura's stacks, empty under 3 and whole at 3, with the given
-- texture as its fill. True when the game took it.
local function StackBar(button, texture, r, g, b, a)
	local bar = CreateFrame("StatusBar", nil, button)
	bar:SetAllPoints(button)
	bar:SetStatusBarTexture(texture)
	if r then
		bar:SetStatusBarColor(r, g, b, a)
	end
	bar:SetMinMaxValues(2, 3)
	bar:SetValue(2)
	local ok = type(button.SetApplicationBar) == "function"
		and pcall(button.SetApplicationBar, button, bar, { minApplications = 2, maxApplications = 3 })
	if not ok then
		bar:Hide()
	end
	return ok and true or false
end

-- The glow of the swap out: a slot of its own for the same echo, so the game shows it at the
-- third stack too and we only fade it away once you have swapped.
local function DressGlow(button)
	local holder = twist.holders[1]
	button:ClearAllPoints()
	button:SetAllPoints(holder.glowGame)
	pcall(button.SetMouseClickEnabled, button, false)
	pcall(button.EnableMouseMotion, button, false)
	local theirs = button:CreateTexture(nil, "BACKGROUND")
	theirs:SetSize(1, 1)
	theirs:SetPoint("CENTER")
	theirs:SetAlpha(0)
	pcall(button.SetIcon, button, theirs)
	StackBar(button, "Interface\\AddOns\\" .. ns.ADDON .. "\\media\\glow.tga", 1, 0.82, 0.43, 0.5)
end

local function DressEcho(i)
	return function(button)
		local holder, size = twist.holders[i], TWIST.size
		button:ClearAllPoints()
		button:SetAllPoints(holder)
		pcall(button.SetMouseClickEnabled, button, false)
		pcall(button.EnableMouseMotion, button, false)
		local crop = ns.ICON_CROP or 4 / 64
		local icon = button:CreateTexture(nil, "ARTWORK")
		icon:SetAllPoints(button)
		icon:SetTexCoord(crop, 1 - crop, crop, 1 - crop)
		-- Our art: the talent's icon on the swap, the main seal on the way back. The game paints
		-- the echo's own icon into the texture it is given (seen 2026-12-29: the way back showed
		-- Seal of Righteousness, the echo's icon), so it gets a hidden one and ours stays.
		icon:SetTexture(i == 1 and SwapArt() or Texture(TWIST[i].press, "seal"))
		-- The swap out is shown by your real stacks (asked 2026-12-30: "can't you read the buff
		-- stack on me instead"). We may not read them in a fight, but the game fills a bar by
		-- them: a bar from 2 to 3 stacks whose fill is the icon is empty until the third stack
		-- and whole at it. Our swing count, which also counted misses, is only the fallback.
		local real = false
		if i == 1 then
			real = StackBar(button, SwapArt())
			twist.real = real
			if real then
				icon:Hide()
			end
		end
		local theirs = button:CreateTexture(nil, "BACKGROUND")
		theirs:SetSize(1, 1)
		theirs:SetPoint("CENTER")
		theirs:SetAlpha(0)
		pcall(button.SetIcon, button, theirs)
		local cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
		cd:SetAllPoints(icon)
		cd:SetDrawEdge(false)
		cd:SetDrawBling(false)
		cd:SetReverse(true)
		cd:SetSwipeColor(0, 0, 0, 0.45)
		pcall(cd.SetHideCountdownNumbers, cd, true) -- one number: the stacks
		if real then
			cd:Hide() -- (a sweep over an icon that is not there yet would show as a dark square)
		else
			pcall(button.SetDurationCooldown, button, cd)
		end
		local texts = CreateFrame("Frame", nil, button)
		texts:SetAllPoints(button)
		texts:SetFrameLevel(cd:GetFrameLevel() + 2)
		local count = texts:CreateFontString(nil, "OVERLAY")
		count:SetFont("Fonts\\FRIZQT__.TTF", math.floor(size * 0.4), "THICKOUTLINE")
		count:SetPoint("CENTER", button, "BOTTOMRIGHT", -size * 0.08, size * 0.12)
		count:SetTextColor(1, 0.86, 0.35)
		count:SetAlpha(0) -- (asked 2026-12-29: "no need for a number"; the game still gets its text)
		pcall(button.SetApplicationCount, button, count)
		if i == 1 and not real then
			-- The swap's glow sits on the game-drawn button itself, so it can never be there
			-- before the icon is (reported 2026-12-30: "often the halo glow will show up before
			-- the swap aura button does"). RefreshTwist turns it on at 3 and off on the swap.
			local glow = button:CreateTexture(nil, "BACKGROUND")
			glow:SetTexture("Interface\\AddOns\\" .. ns.ADDON .. "\\media\\glow.tga")
			glow:SetVertexColor(1, 0.82, 0.43)
			glow:SetPoint("CENTER")
			glow:SetSize(size * 1.7, size * 1.7)
			glow:SetAlpha(0.5)
			glow:Hide()
			holder.glows[#holder.glows + 1] = glow
		elseif i == 2 then
			-- The swap back always glows while its seal is not up yet: one echo is enough.
			local bloom = button:CreateTexture(nil, "BACKGROUND")
			bloom:SetTexture("Interface\\AddOns\\" .. ns.ADDON .. "\\media\\glow.tga")
			bloom:SetVertexColor(1, 0.82, 0.43)
			bloom:SetPoint("CENTER")
			bloom:SetSize(size * 1.7, size * 1.7)
			bloom:SetAlpha(0.5)
		end
	end
end

-- Builds the two game-drawn slots (between fights only; again when the icons would change).
local function BuildEchoes()
	if Locked() or not twist.frame then
		return
	end
	local want = Twisting()
	local sig = want and ("4" .. tostring(SwapArt()) .. tostring(Texture(TWIST[2].press, "seal"))) or "off"
	if twist.sig == sig then
		return
	end
	twist.sig = sig
	twist.real = false
	if twist.glowContainer then
		twist.glowContainer:Hide()
		twist.glowContainer = nil
	end
	for i, holder in ipairs(twist.holders) do
		if twist.containers[i] then
			twist.containers[i]:Hide()
			twist.containers[i] = nil
		end
		local A = C_AddOns
		if want and type(A) == "table" then
			if not A.IsAddOnLoaded("Blizzard_AuraContainer") then
				pcall(A.LoadAddOn, "Blizzard_AuraContainer")
			end
			local ok, c = pcall(CreateFrame, "AuraContainer", nil, holder.game, "CustomAuraContainerTemplate")
			if ok and type(c) == "table" and type(c.AddAuraSlot) == "function" then
				c:SetPoint("TOPLEFT", holder, "TOPLEFT")
				c:SetFrameLevel(holder:GetFrameLevel() + 2)
				c:SetUnit("player")
				local okS, err = pcall(c.AddAuraSlot, c, "echo" .. i, "HELPFUL|PLAYER", {
					candidateFilters = { includeSpellIDs = { [TWIST[i].echo] = true } },
					initializeFrame = DressEcho(i),
				})
				if okS then
					twist.containers[i] = c
					if i == 1 and twist.real then
						local okG, g = pcall(CreateFrame, "AuraContainer", nil, holder.glowGame, "CustomAuraContainerTemplate")
						if okG and type(g) == "table" and type(g.AddAuraSlot) == "function" then
							g:SetPoint("TOPLEFT", holder.glowGame, "TOPLEFT")
							g:SetUnit("player")
							if pcall(g.AddAuraSlot, g, "echoGlow", "HELPFUL|PLAYER", {
								candidateFilters = { includeSpellIDs = { [TWIST[1].echo] = true } },
								initializeFrame = DressGlow,
							}) then
								twist.glowContainer = g
							end
						end
					end
					if i == 1 then
						Trace("seal swap shown by " .. (twist.real and "your real stacks" or "a count of your swings"))
					end
				else
					ns.Log("Seal swap slot failed: " .. tostring(err))
				end
			else
				ns.Log("Seal swap: the game's aura container is not available")
			end
		end
	end
end

-- The swap piece: the slots are the game's; ours are the preview art, the fade and the glow.
local function RefreshTwist()
	local f = twist.frame
	local live = mode == "live"
	f.label:SetText(mode == "unlocked" and L["seal swap"] or "")
	BuildEchoes()
	local on = live and Allowed() and Twisting()
	for i, holder in ipairs(twist.holders) do
		if not Locked() then
			holder.game:SetShown(on)
			holder.glowGame:SetShown(on and i == 1)
		end
		holder.preview:SetShown(not live and i == 1)
		holder.preview:SetTexture(SwapArt())
		local now = on and SwapNow(i)
		-- The swap icon is not there while you build: it comes up at 3 with its glow and goes
		-- when you swap (2026-12-29: "I don't want to slowly fade the logo in, let's just show
		-- it at 3 with the glow").
		-- The same on the way back ("no build up, only at 3 stacks"). Then (2026-12-29): "once I
		-- swap remove glow, leave button; once stacks drop remove button".
		-- The way back needs no count: the game shows its slot while an echo of the other seal
		-- is up, and it is wanted exactly while your main seal is not. Once you cast the main
		-- seal it goes (2026-12-29: "the command seal isn't disappearing after I swap to it").
		local seal = Up("seal")
		local show = Ripe(i)
		if i == 2 then
			show = not (seal and seal.name == TWIST[2].press)
		elseif twist.real then
			show = true -- (the game shows the icon at the third stack and takes it away when spent)
		end
		if i == 1 then
			-- The glow goes once you have swapped; the button stays till the stacks are spent.
			holder.glowGame:SetAlpha((seal and seal.name == TWIST[1].press) and 0 or 1)
		end
		-- Half see-through, glow and all (asked 2026-12-30: "make the swap seal icons 50%
		-- opacity"); plain while you move it.
		local alpha = mode == "unlocked" and 1 or TWIST.alpha
		holder:SetAlpha((not on or show) and alpha or 0)
		-- (The ring of our own is only for the preview: in a fight the glow rides on the game's
		-- button, see DressEcho.)
		holder.ring:SetShown(i == 1 and mode == "test")
		for _, glow in ipairs(holder.glows) do
			glow:SetShown(now and true or false)
		end
	end
end

-- The click button over the swap piece: in place for a whole fight, like the rescue ones. Both
-- symbols share the piece's one spot (asked 2026-12-29: "have it where the swap button was...
-- want the flexibility and modularity"), and a button cannot change its spell mid-fight, so
-- left click is the seal to swap to and right click the main one, like the Shaman's shield popup.
local function SyncTwistClicks(arm)
	if Locked() or not twist.frame then
		return
	end
	local on = arm and mode == "live" and Allowed() and Twisting() and DB("twist").clickable ~= false
	local f = twist.frame
	local x, y = f:GetCenter()
	local b = twist.clicks[1]
	if on and x and y then
		if not b then
			b = CreateFrame("Button", "PanicProtocolPaladinTwistClick", UIParent, "SecureActionButtonTemplate")
			b:RegisterForClicks("AnyUp", "AnyDown")
			b:SetFrameStrata("HIGH")
			b:SetScript("OnEnter", function(self)
				ns.ShowTip(self, Ripe(2) and TWIST[2].press or TWIST[1].press)
			end)
			b:SetScript("OnLeave", ns.HideTip)
			b:SetAttribute("type1", "spell")
			b:SetAttribute("type2", "spell")
			twist.clicks[1] = b
		end
		local k = (f:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
		b:ClearAllPoints()
		b:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * k, y * k)
		b:SetSize(TWIST.size * k, TWIST.size * k)
		b:SetAttribute("spell1", ns.Loc(TWIST[1].press))
		b:SetAttribute("spell2", ns.Loc(TWIST[2].press))
		b:Show()
	elseif b then
		b:Hide()
	end
end

-- ------------------------------------------------------------------- build, refresh

-- Builds every piece once (between fights: there are click buttons).
function Paladin.Build()
	if built or not ns.db or Locked() then
		return
	end
	built = true
	graceUntil = Now() + GRACE
	NewPopup("seal", L["seal"])
	NewPopup("aura", L["aura"])
	NewPopup("blessing", L["blessing"], "player")
	NewPopup("purify", L["purify"], "player")

	local anchor = CreateFrame("Frame", "PanicProtocolPaladinStrip", UIParent)
	anchor:SetFrameStrata("MEDIUM")
	anchor:SetClampedToScreen(true)
	anchor:SetMovable(true)
	anchor.label = anchor:CreateFontString(nil, "OVERLAY")
	anchor.label:SetFont("Fonts\\FRIZQT__.TTF", 10, "OUTLINE")
	anchor.label:SetPoint("BOTTOM", anchor, "TOP", 0, 4)
	anchor.label:SetTextColor(1, 0.82, 0)
	anchor:SetScript("OnDragStart", anchor.StartMoving)
	anchor:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		ns.Snap(self)
		ns.Kit.SavePoint(DB("strip"), self, "point")
	end)
	anchor:Hide()
	local fadeIn = anchor:CreateAnimationGroup()
	local a = fadeIn:CreateAnimation("Alpha")
	a:SetFromAlpha(0)
	a:SetToAlpha(1)
	a:SetDuration(0.2)
	fadeIn:SetScript("OnFinished", function()
		anchor:SetAlpha(1)
	end)
	local fadeOut = anchor:CreateAnimationGroup()
	local o = fadeOut:CreateAnimation("Alpha")
	o:SetFromAlpha(1)
	o:SetToAlpha(0)
	o:SetDuration(0.4)
	fadeOut:SetScript("OnFinished", function()
		anchor:Hide()
		anchor:SetAlpha(1)
	end)
	anchor.fadeIn, anchor.fadeOut = fadeIn, fadeOut
	strip.anchor = anchor

	local f = CreateFrame("Frame", "PanicProtocolRescue", UIParent)
	f:SetSize(RESCUE_SIZE * 2 + 4, RESCUE_SIZE)
	f:SetFrameStrata("MEDIUM")
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f.label = f:CreateFontString(nil, "OVERLAY")
	f.label:SetFont("Fonts\\FRIZQT__.TTF", 10, "OUTLINE")
	f.label:SetPoint("BOTTOM", f, "TOP", 0, 4)
	f.label:SetTextColor(1, 0.82, 0)
	local crop = ns.ICON_CROP or 4 / 64
	for _, name in ipairs(RESCUE) do
		local tex = f:CreateTexture(nil, "ARTWORK")
		tex:SetSize(RESCUE_SIZE, RESCUE_SIZE)
		tex:SetTexCoord(crop, 1 - crop, crop, 1 - crop)
		tex:Hide()
		rescue.art[name] = tex
		local base = f:CreateTexture(nil, "BACKGROUND")
		base:SetSize(RESCUE_SIZE, RESCUE_SIZE)
		base:SetTexCoord(crop, 1 - crop, crop, 1 - crop)
		base:SetDesaturated(true)
		base:SetAlpha(0.35)
		base:Hide()
		rescue.base[name] = base
	end
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		ns.Snap(self)
		ns.Kit.SavePoint(DB("rescue"), self, "point")
	end)
	rescue.frame = f

	local tw = CreateFrame("Frame", "PanicProtocolPaladinTwist", UIParent)
	tw:SetSize(TWIST.size, TWIST.size)
	tw:SetFrameStrata("MEDIUM")
	tw:SetClampedToScreen(true)
	tw:SetMovable(true)
	tw.label = tw:CreateFontString(nil, "OVERLAY")
	tw.label:SetFont("Fonts\\FRIZQT__.TTF", 10, "OUTLINE")
	tw.label:SetPoint("BOTTOM", tw, "TOP", 0, 4)
	tw.label:SetTextColor(1, 0.82, 0)
	for i = 1, 2 do
		-- Both on the piece's one spot: only one of them shows at a time.
		local holder = CreateFrame("Frame", nil, tw)
		holder:SetSize(TWIST.size, TWIST.size)
		holder:SetPoint("CENTER", tw, "CENTER")
		holder.game = CreateFrame("Frame", nil, holder)
		holder.game:SetAllPoints(holder)
		holder.preview = holder:CreateTexture(nil, "ARTWORK")
		holder.preview:SetAllPoints(holder)
		holder.preview:SetTexCoord(crop, 1 - crop, crop, 1 - crop)
		holder.preview:Hide()
		holder.ring = holder:CreateTexture(nil, "BACKGROUND")
		holder.ring:SetTexture("Interface\\AddOns\\" .. ns.ADDON .. "\\media\\glow.tga")
		holder.ring:SetVertexColor(1, 0.82, 0.43)
		holder.ring:SetPoint("CENTER")
		holder.ring:SetSize(TWIST.size * 1.7, TWIST.size * 1.7)
		holder.ring:SetAlpha(0.5)
		holder.ring:Hide()
		holder.glows = {}
		holder.glowGame = CreateFrame("Frame", nil, holder)
		holder.glowGame:SetPoint("CENTER")
		holder.glowGame:SetSize(TWIST.size * 1.7, TWIST.size * 1.7)
		twist.holders[i] = holder
	end
	tw:SetScript("OnDragStart", tw.StartMoving)
	tw:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		ns.Snap(self)
		ns.Kit.SavePoint(DB("twist"), self, "point")
	end)
	twist.frame = tw

	LayoutStrip()
	Paladin.Place()
	local since = 0
	local ticker = CreateFrame("Frame")
	ticker:SetScript("OnUpdate", function(_, dt)
		since = since + (dt or 0)
		if since >= 0.2 then
			since = 0
			local ok, err = pcall(Paladin.Refresh)
			if not ok then
				ns.Log("Error in the Paladin cues: " .. tostring(err))
			end
		end
	end)
end

-- Puts every piece at its saved spot and size.
function Paladin.Place()
	if not built then
		return
	end
	for _, p in pairs(popups) do
		p:Place()
	end
	PlaceFrame(strip.anchor, "strip")
	PlaceFrame(rescue.frame, "rescue")
	PlaceFrame(twist.frame, "twist")
	ns.HealthCue.Place()
	ns.ManaCue.Place()
	ns.FoodCue.Place()
	ns.SleepCue.Place()
	ns.FightAlerts.Place()
end
Paladin.ApplyScales = Paladin.Place

-- Redraws every piece from what is known now.
function Paladin.Refresh()
	if not built then
		return
	end
	local combat = ns.InCombat()
	if not combat then
		ReadAuras()
	end
	ManaTick()
	if not DB("strip").order and mode == "live" and Now() >= orderReadyAt and not Locked() then
		LayoutStrip() -- (keeps the order from here on)
	end
	RefreshSeal(combat)
	RefreshUpkeep("aura", combat)
	RefreshUpkeep("blessing", combat)
	RefreshPurify(combat)
	RefreshStrip(combat)
	RefreshRescue(combat)
	RefreshTwist()
	for _, p in pairs(popups) do
		p:Sync()
	end
	SyncStripClicks()
	SyncRescueClicks(false) -- (between fights: none)
	SyncTwistClicks(false)
end

-- The keys on your bars changed: the tiles show them on the next redraw.
function Paladin.KeybindsChanged()
	LayoutStrip() -- (the row is ordered by keys; between fights only)
	Paladin.Refresh()
end

-- A setting changed: sizes, spots, the strip's icons.
function Paladin.Apply()
	if not built then
		Paladin.Build()
		return
	end
	rescue.builtFor = nil
	LayoutStrip()
	Paladin.Place()
	Paladin.Refresh()
end

-- ------------------------------------------------------------------- preview, unlock, reset

local function SetMode(new)
	mode = new
	strip.fake = nil
	if not Locked() then
		LayoutStrip()
	end
	ns.HealthCue.SetUnlocked(new == "unlocked")
	ns.HealthCue.Preview(new == "test" and 0.32 or nil)
	ns.ManaCue.SetUnlocked(new == "unlocked")
	ns.ManaCue.Preview(new == "test" and 0.22 or nil)
	ns.FoodCue.SetUnlocked(new == "unlocked")
	ns.SleepCue.SetUnlocked(new == "unlocked")
	ns.FightAlerts.SetUnlocked(new == "unlocked")
	ns.FoodCue.Preview(new == "test" or nil)
	ns.SleepCue.Preview(new == "test" or nil)
	local unlocked = new == "unlocked"
	for _, p in pairs(popups) do
		p:SetUnlocked(unlocked)
	end
	for _, f in ipairs({ strip.anchor, rescue.frame, twist.frame }) do
		f:EnableMouse(unlocked)
		if unlocked then
			f:RegisterForDrag("LeftButton")
		end
	end
	Paladin.Refresh()
end

-- Shows every piece as it looks when it asks for you, until run again. Returns true while up.
function Paladin.Test()
	Paladin.Build()
	if not built or Locked() then
		return false
	end
	SetMode(mode == "test" and "live" or "test")
	ns.db.locked = true
	return mode == "test"
end
Paladin.Show = Paladin.Test

-- True while the preview is up.
function Paladin.Testing()
	return mode == "test"
end

-- Unlocked (true): every piece shows with its name so you can drag it. Locked (false): live.
function Paladin.SetUnlocked(unlocked)
	Paladin.Build()
	if not built or Locked() then
		return
	end
	ns.db.locked = not unlocked
	SetMode(unlocked and "unlocked" or "live")
end

-- Every piece back to its default spot.
function Paladin.ResetSpots()
	for key in pairs(SPOTS) do
		DB(key).point = nil
	end
	ns.db.health.point = nil
	ns.db.mana.point = nil
	ns.db.food.point = nil
	ns.db.sleep.point = nil
	ns.db.breakFree.point = nil
	ns.db.newEnemy.point = nil
	Paladin.Place()
end

-- The overall size.
function Paladin.SetScale(scale)
	ns.db.scale = scale
	Paladin.Place()
end

-- For tests: what is showing.
function Paladin.State()
	return { mode = mode, up = up, popups = popups, strip = strip, rescue = rescue, readOK = readOK,
		mana = mana, judged = judged, twist = twist }
end

-- ------------------------------------------------------------------- events

ns.OnPaladinReady(function()
	if ns.db.locked == false then
		ns.db.locked = true -- (a reload while unlocked: start locked)
	end
	Paladin.Build()
end)

ns.OnPaladin("PLAYER_LOGIN", function()
	Paladin.Build()
	Paladin.Apply() -- (the spellbook is ready now)
end)

ns.OnPaladin("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
	if unit == "player" then
		OnCast(spellID)
		Paladin.Refresh()
	end
end)

-- A fight starts: the preview ends, the between-fights popups go, and the seal's click button
-- is put in place for the whole fight (the last moment an addon may do that).
ns.OnPaladin("PLAYER_REGEN_DISABLED", function()
	if not built then
		return
	end
	if mode ~= "live" then
		SetMode("live")
		ns.db.locked = true
	end
	-- Aura and blessing: their click buttons are set for the whole fight too, so a popup that
	-- comes up mid-fight (a death, a blessing running out) can be clicked.
	for _, kind in ipairs({ "aura", "blessing" }) do
		local db = DB(kind)
		local arm = ns.db.enabled and db.enabled and db.inFight ~= false and Want(kind) or nil
		if not (arm and readOK and not Up(kind)) then
			popups[kind].icon:HideNow()
			popups[kind].spell = nil
		end
		popups[kind]:Sync(arm)
	end
	local want = ns.db.enabled and DB("seal").enabled and Want("seal")
	popups.seal:Sync(want or nil)
	-- Purify: ready to click for the whole fight, shown only when the game lets a poison be seen.
	if not Ailing() then
		popups.purify.icon:HideNow()
		popups.purify.spell = nil
	end
	popups.purify:Sync(ns.db.enabled and DB("purify").enabled and Known("Purify") and "Purify" or nil)
	-- The strikes row is up for the whole fight: show it now so its click buttons can be placed.
	RefreshStrip(true)
	strip.anchor.fadeIn:Stop()
	strip.anchor:SetAlpha(1)
	SyncStripClicks()
	SyncRescueClicks(true)
	RefreshTwist()
	SyncTwistClicks(true)
end)

-- One of your swings (the echo count for the swap glow). What the event carries is not known
-- yet: the first few go to the record.
ns.OnPaladin("PLAYER_SWING", function(_, ...)
	if twist.swings < 6 then
		local parts = {}
		for i = 1, select("#", ...) do
			local v = select(i, ...)
			parts[#parts + 1] = ns.IsSecret(v) and "hidden" or tostring(v)
		end
		Trace("swing event: " .. table.concat(parts, ", "))
	end
	Paladin.Swing()
end)

ns.OnPaladin("TRAIT_CONFIG_UPDATED", function()
	talents = nil
end)

ns.OnPaladin("PLAYER_REGEN_ENABLED", function()
	LayoutStrip() -- (a change to the row made mid-fight lands now)
	Paladin.Refresh()
end)

ns.OnPaladin("PLAYER_ENTERING_WORLD", function()
	if orderReadyAt == math.huge then
		orderReadyAt = Now() + 5
	end
	graceUntil = Now() + GRACE
	Paladin.Refresh()
end)

-- Dying takes your seal, aura and blessing.
ns.OnPaladin("PLAYER_DEAD", function()
	up = {}
	Paladin.Refresh()
end)

ns.OnPaladin("PLAYER_TARGET_CHANGED", function()
	castTill, judged = 0, nil
	Paladin.Refresh()
end)

-- Your target starts or ends a cast: the window for the stop cue. (Which spell it is stays
-- hidden in a fight; that it is casting does not.)
local function TargetCast(open)
	return function(_, unit)
		if unit == "target" and not ns.IsSecret(unit) then
			castTill = open and (Now() + CAST_WINDOW) or 0
			Paladin.Refresh()
		end
	end
end
ns.OnPaladin("UNIT_SPELLCAST_START", TargetCast(true))
ns.OnPaladin("UNIT_SPELLCAST_CHANNEL_START", TargetCast(true))
ns.OnPaladin("UNIT_SPELLCAST_STOP", TargetCast(false))
ns.OnPaladin("UNIT_SPELLCAST_CHANNEL_STOP", TargetCast(false))
ns.OnPaladin("UNIT_SPELLCAST_INTERRUPTED", TargetCast(false))

-- A trinket swapped: its tile follows (between fights).
ns.OnPaladin("PLAYER_EQUIPMENT_CHANGED", function()
	if built and not Locked() then
		LayoutStrip()
		Paladin.Refresh()
	end
end)

ns.OnPaladin("SPELLS_CHANGED", function()
	talents = nil
	if built and not Locked() then
		LayoutStrip()
		Paladin.Refresh()
	end
end)

ns.OnPaladin("SPELL_UPDATE_COOLDOWN", function()
	if built and strip.up then
		StripCooldowns()
	end
end)
