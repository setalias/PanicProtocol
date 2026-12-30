-- PanicProtocol core: saved settings, the event hub, the log and secret-value helpers.
-- Nothing here prints to chat; chat only answers typed /panic commands (Commands.lua).

local ADDON, ns = ...
local Kit = LibStub("ForeverKit-1")
ns.Kit = Kit
ns.ADDON = ADDON
ns.TITLE = "PanicProtocol"
-- Translations: L[english] gives the client's language, or the English text itself.
-- Locales/*.lua fill it, one file per language.
ns.L, ns.AddLocale = Kit.NewLocale()

-- Settings and their first values. Missing keys are filled from here on every login.
ns.DEFAULTS = {
	enabled = true,
	paladin = { -- the Paladin's pieces (Paladin.lua, 2026-12-24); each has scale and point too
		seal = { enabled = true, timer = false, warn = 5, last = nil }, -- timer: also while up; warn: countdown seconds
		aura = { enabled = true, last = nil },
		blessing = { enabled = true, own = nil }, -- own: the last one you put on yourself
		strip = { enabled = true, glow = true, onTarget = true, clickable = true, seal = true, size = 36 },
		rescue = { enabled = true, threshold = 35, clickable = true }, -- Lay on Hands, Divine Protection below this percent
		twist = { enabled = true, clickable = true }, -- seal swapping (Unsealed Wrath): the two echo slots
		purify = { enabled = true }, -- a click popup while a poison or a disease is on you
		tooltips = true, -- the Paladin's own tooltip switch
		food = { groupOnly = false, item = nil }, -- the food cue's Paladin side (shows alone too)
		-- (strip.seal: your seal and its time first in the row, 2026-12-24)
		durations = {}, -- spell name -> seconds a buff lasts, learned the same way
	},
	spec = "auto", -- auto (follows your talents), enh, resto (2026-12-12: Resto is the raid spec)
	scale = 1,
	minimapHide = false,
	tooltips = true, -- the game's spell tooltip when you hover an icon
	reminderScale = 1, -- weapon and totem popups, on top of scale
	locked = true,
	shield = {
		enabled = true,
		which = "auto", -- auto (last one you cast), water, lightning
		clickable = true, -- click the popup: left Water Shield, right Lightning Shield
		outOfCombat = false, -- also remind when out of combat
		dock = false, -- sit in the HUD's upkeep slot (off: its own spot above your character, 2026-12-09)
		hideCDM = true, -- hide Blizzard's buff icons once your shield is tracked there
		scale = 1, -- on top of the overall scale
		size = 42, -- 75% of the old 56
		point = nil, -- saved spot { point, relativePoint, x, y }
	},
	bolt = {
		enabled = true, -- 5 Maelstrom Weapon stacks: Lightning Bolt pops up above the shield popup
		scale = 1,
		size = 42,
		point = nil,
	},
	totemGroup = {
		enabled = true, -- the totems to drop in a group of their own (2026-12-11)
		angle = 0, -- degrees: 0 left to right, 90 bottom to top, -90 top to bottom
		spacing = 28, -- pixels between the tiles along the line
		scale = 1,
		point = nil, -- default: just under your character
	},
	spareGroup = {
		everyFight = true, -- every fight lays out all your totems, the spares clickable (2026-12-11)
		enabled = true, -- spares in a group of their own, apart from your four (2026-12-11)
		angle = 0,
		spacing = 4,
		scale = 1,
		point = nil, -- default: under the totem group
	},
	rangeCue = {
		enabled = true, -- in a fight: the totem you walked out of pops up right of the shield popup
		scale = 1,
		size = 42, -- same as the shield popup
		point = nil,
	},
	health = {
		enabled = true, -- your health percent pops up below the threshold (2026-12-11)
		threshold = 50, -- percent
		outOfCombat = false, -- also between fights (it should go away after the fight)
		size = 40,
		scale = 1,
		point = nil, -- default: just under the shield popup
	},
	mana = {
		enabled = true, -- healer mode: your mana percent pops up below the threshold (2026-12-12)
		threshold = 99, -- percent (asked 2026-12-19 "up to 99%"; was 75, before that 35)
		outOfCombat = true, -- also between fights (asked 2026-12-16: to know when to drink)
		rate = true, -- mana per second to the right of it (2026-12-17)
		pvp = true, -- as Enhancement: shows in a fight with an enemy player (2026-12-23)
		pvpThreshold = 30, -- percent, for that
		drinkAt = 35, -- percent: between fights below this, a soft gold glow says drink (2026-12-20); 0 = off
		size = 40,
		scale = 1,
		point = nil, -- default: left of the low health cue
	},
	breakFree = {
		enabled = true, -- held, and a trinket that frees you is ready: big icon (2026-12-16)
		size = 52,
		scale = 1,
		point = nil, -- default: under the shield popup
	},
	newEnemy = {
		enabled = true, -- an enemy player joins your fight: class icon and +1 (2026-12-16)
		sound = false,
		size = 40,
		scale = 1,
		point = nil, -- default: above the shield popup
	},
	food = {
		enabled = true, -- healer: Well Fed gone, a popup between fights, click eats your food (2026-12-16)
		groupOnly = true, -- only in a party or raid (asked 2026-12-16)
		resting = false, -- also in cities and inns
		item = nil, -- the food you ate last (learned)
		scale = 1,
		point = nil, -- default: right of the tracking popup
	},
	sleep = {
		enabled = true, -- Paladin: the sleeping bag's buff has 5 minutes left, or is gone (2026-12-29)
		resting = false, -- also in cities and inns
		scale = 1,
		point = nil, -- default: right of the food popup
	},
	tank = {
		enabled = true, -- Restoration in a group: your focus is gone, one click focuses your tank (2026-12-19)
		scale = 1,
		point = nil, -- default: right of the food popup
	},
	ankh = {
		enabled = true, -- no Ankh for Reincarnation: a popup between fights (2026-12-17)
		scale = 1,
		point = nil, -- default: left of the tracking popup
	},
	tracking = {
		enabled = true, -- Find Herbs / Find Minerals off: a popup between fights, click to turn on (2026-12-13)
		herbs = true,
		minerals = true,
		instances = false, -- also in dungeons and raids
		herbRing = false, -- a ring on the minimap as far out as Find Herbs shows herbs (2026-12-23)
		herbRange = 178, -- its radius (measured in game 2026-12-23)
		scale = 1,
		point = nil, -- default: above the shield popup's spot
	},
	picker = {
		enabled = true, -- totem picker bar (2026-12-11, replaces TotemTimers)
		elements = true, -- one button per element with a flyout; off leaves only the pins
		pins = { "Stoneclaw Totem", "Earthbind Totem" }, -- one press, no flyout
		openOn = "hover", -- or "click" (right click)
		keepOpen = false, -- the lock beside the bar keeps every flyout open (2026-12-17)
		direction = "up", -- where flyouts open: up, down, left, right
		delay = 0.4, -- seconds a flyout stays after the mouse leaves
		size = 30,
		flySize = 26,
		spacing = 4,
		times = true, -- time left under each button
		sweep = true, -- cooldown sweep
		range = true, -- time turns red when you walked out of that totem
		remember = true, -- out of combat the face follows the totem you dropped last
		idleAlpha = 100, -- percent between fights
		scale = 1,
		face = {}, -- element -> last pick
		tooltips = true, -- tooltips on the picker's totems, apart from the HUD's (2026-12-12)
		sequence = true, -- the four totems button: /castsequence of the HUD's four (2026-12-12)
		seqSize = 36,
		seqPoint = nil,
		point = nil,
	},
	hideGameTotemBar = true, -- park the game's own totem bar while PanicProtocol is on (2026-12-12)
	euiUnlock = true, -- EllesmereUI's unlock mode unlocks PanicProtocol too (2026-12-12)
	snap = true, -- dropped pieces snap to an invisible grid (2026-12-11)
	gridSize = 8, -- pixels
	alert = {
		move = true, -- put the game's big "Stunned"/"Feared" alert where you dragged it (2026-12-11)
		hide = false, -- hide that alert entirely
		scale = 1,
		point = nil, -- default: where the game puts it
	},
	storm = {
		enabled = true,
		gameDrawn = true, -- let the game draw the cue from your real debuff (aura container)
		ids = {}, -- Stormstrike debuff IDs learned on this client
		estimate = true, -- fall back to your own casts when the aura container is not available
		label = "Shock now",
		scale = 1,
		size = 38, -- 80% of the old 48
		point = nil,
	},
	weapon = {
		enabled = true, -- popup when a weapon imbue is gone in combat
		outOfCombat = true, -- also when out of combat (expected there, 2026-12-08)
		clickable = true, -- click the popup to cast the imbue
		early = true, -- out of combat, also pop up when the imbue is about to run out
		earlyMinutes = 5, -- how many minutes ahead (1 to 30)
	},
	totems = {
		enabled = true, -- popup per element while that totem slot is empty in combat
		clickable = true, -- click a popup to drop that element's totem for the matchup
		fire = true,
		earth = true,
		water = true,
		air = true,
	},
	hud = {
		enabled = true, -- the matchup panel below your character
		hideOff = true, -- tiles the fight doesn't ask for are invisible (still in place, still clickable)
		racial = true, -- your racial lights up when you target an enemy player and it is ready (2026-12-11)
		recall = true, -- Totemic Call and its cooldown at the HUD's bottom right
		showOnTarget = true, -- also out of combat while you target any enemy
		showOnPull = true, -- also when you start an attack spell on any enemy out of combat
		showOnTargeted = true, -- also when an enemy player targets you: totems for their class (2026-12-23)
		keybinds = true, -- your key on every icon
		scale = 1,
		times = true, -- time strip under the tiles: cooldown or totem time left
		range = true, -- red/green dot: are you in range of your standing totem's buff
		yards = true, -- yards to each totem you dropped, under its strip (open world only, 2026-12-21)
		partyRange = true, -- class-colored dots above a totem tile: which party members stand in it
		gcd = true, -- faint global cooldown sweep on the tiles
		interrupt = true, -- Earth Shock glows first while your target is casting
		mobData = true, -- what each monster does (MobData.lua + what your fights teach) shapes totems and shocks
		focusTarget = true, -- as Restoration with no enemy targeted: totems for your focus's target
		threats = true, -- out of combat: small icons in the header for what the monster does
		dock = true, -- shield and weapon buff popups sit in the HUD's upkeep slots
		trinket = true, -- your on-use trinket as a HUD slot (glows while you are controlled)
		bars = true, -- your health and mana and the target's health under the header
		clickable = true, -- click an icon to cast it (layout holds for the whole fight)
		size = 36,
		point = nil,
	},
	totemDurations = {}, -- totem name -> seconds, learned out of combat
	totemBuffs = {}, -- totem name -> the buff ID it puts on you, learned out of combat
	totemRadius = {}, -- totem name -> yards it reaches, read from its tooltip
	traits = {}, -- "npc:<id>" -> { letter = true/false }: what your fights taught (wins over MobData)
	matchups = {}, -- your own totem picks and plan per class (Matchups page)
	cooldowns = {}, -- spell name -> cooldown seconds, learned out of combat
	probe = {
		enabled = true, -- records what the game lets addons read, in and out of combat
		reports = {}, -- newest last
		playerReports = {}, -- fights with an enemy player, kept apart so monster fights never push them out
	},
	fights = {
		enabled = true, -- the fight recorder (Recorder.lua): your last fights as short timelines
		players = {}, -- with an enemy player in them, newest last
		others = {},
	},
	log = {},
}

-- Copies missing default keys into t (nested tables too). Existing values stay.
local function FillDefaults(t, defaults)
	for k, v in pairs(defaults) do
		if type(v) == "table" then
			if type(t[k]) ~= "table" then
				t[k] = {}
			end
			FillDefaults(t[k], v)
		elseif t[k] == nil then
			t[k] = v
		end
	end
end

-- -------------------------------------------------------------------- secret values

-- True when the game handed over a secret value (unreadable in combat).
function ns.IsSecret(v)
	return Kit.IsSecret(v)
end

-- Plain text describing a value for the probe: "SECRET number", "nil", "true", "42", "Water Shield".
function ns.Describe(v)
	local t = type(v)
	if ns.IsSecret(v) then
		return "SECRET " .. t
	end
	if t == "table" then
		if type(issecrettable) == "function" and issecrettable(v) then
			return "SECRET table"
		end
		return "table"
	end
	if t == "string" then
		return '"' .. Kit.PlainText(v) .. '"'
	end
	return tostring(v)
end

-- Calls fn(...) safely. Returns ok plus all results; on error, false and the message.
function ns.Try(fn, ...)
	if type(fn) ~= "function" then
		return false, "missing"
	end
	return pcall(fn, ...)
end

-- A value only when it is a readable (not secret) number.
function ns.Num(v)
	return Kit.Number(v)
end

-- -------------------------------------------------------------------- log

-- Adds a line to the addon log (/panic log), never to chat.
function ns.Log(message)
	if ns.db then
		Kit.Log(ns.db, message)
	end
end

-- -------------------------------------------------------------------- events

-- PanicProtocol began as a Shaman addon, and everything registered with ns.On and ns.OnReady
-- is the Shaman's: on any other character those stay asleep, with no events and nothing on
-- screen (2026-12-17: the mana cue showed 0% on a Rogue). A Paladin has pieces of its own
-- (Paladin.lua, 2026-12-24), registered with ns.OnPaladin and ns.OnPaladinReady. Pieces both
-- classes use register with ns.OnAwake and ns.OnAwakeReady. Decided once when the addon loads.
local asleep = false
local class -- the character's class file name ("SHAMAN"), or nil when the game does not say

-- Checks the character's class. Returns true for a Shaman (or when the game does not say).
function ns.CheckClass()
	local ok, _, file = pcall(UnitClass, "player")
	class = ok and type(file) == "string" and file or nil
	asleep = class ~= nil and class ~= "SHAMAN"
	return not asleep
end

-- True on a character that is not a Shaman: the Shaman's pieces sleep.
function ns.Asleep()
	return asleep
end

-- True on a Paladin.
function ns.IsPaladin()
	return class == "PALADIN"
end

-- True on a character PanicProtocol does nothing for (not a Shaman, not a Paladin).
function ns.Dormant()
	return asleep and class ~= "PALADIN"
end

local register = Kit.NewEvents(function(message)
	ns.Log("Error: " .. message)
end)

-- Like Kit's event register, but every handler sleeps on a character that is not a Shaman.
function ns.On(event, handler)
	register(event, function(...)
		if asleep then
			return
		end
		return handler(...)
	end)
end

-- An event handler that runs only on a Paladin.
function ns.OnPaladin(event, handler)
	register(event, function(...)
		if class ~= "PALADIN" then
			return
		end
		return handler(...)
	end)
end

-- An event handler for pieces every supported class shares (the settings window, low health).
function ns.OnAwake(event, handler)
	register(event, function(...)
		if ns.Dormant() then
			return
		end
		return handler(...)
	end)
end

-- A fight is starting while the pieces are unlocked for moving: lock them first, like
-- EllesmereUI does, so the bars are clickable for the fight (2026-12-15). Registered here,
-- before every other file's PLAYER_REGEN_DISABLED handler, so the HUD and cues set up their
-- click buttons already locked. Combat lockdown starts after this event, so it is the last
-- moment secure frames can still change.
ns.OnAwake("PLAYER_REGEN_DISABLED", function()
	if ns.db and ns.db.locked == false and ns.Options and ns.Options.LockForFight then
		ns.Options.LockForFight()
	end
end)

-- Handlers that run once the saved settings are ready: the Shaman's, the Paladin's, and the
-- ones both share.
local readyHandlers, paladinReady, awakeReady = {}, {}, {}

-- Runs fn() once settings are loaded, on a Shaman (or now, when they already are).
function ns.OnReady(fn)
	if ns.db then
		if not asleep then
			fn()
		end
	else
		readyHandlers[#readyHandlers + 1] = fn
	end
end

-- Runs fn() once settings are loaded, on a Paladin.
function ns.OnPaladinReady(fn)
	if ns.db then
		if class == "PALADIN" then
			fn()
		end
	else
		paladinReady[#paladinReady + 1] = fn
	end
end

-- Runs fn() once settings are loaded, on every supported class.
function ns.OnAwakeReady(fn)
	if ns.db then
		fn()
	else
		awakeReady[#awakeReady + 1] = fn
	end
end

register("ADDON_LOADED", function(_, name)
	if name ~= ADDON or ns.db then
		return
	end
	ns.CheckClass()
	if ns.Dormant() then
		return
	end
	PanicProtocolDB = type(PanicProtocolDB) == "table" and PanicProtocolDB or {}
	FillDefaults(PanicProtocolDB, ns.DEFAULTS)
	ns.db = PanicProtocolDB
	-- Old test builds saved bigger icon sizes as defaults: move them to the sharper sizes once.
	if not ns.db.sizesV3 then
		ns.db.sizesV3 = true
		if ns.db.shield.size == 56 then
			ns.db.shield.size = 42
		end
	end
	if not ns.db.sizesV4 then
		ns.db.sizesV4 = true
		if ns.db.storm.size == 48 then
			ns.db.storm.size = 38
		end
	end
	-- The Stormstrike cue now sits beside the shock row (2026-12-09): forget a dragged spot once.
	if not ns.db.stormPinV1 then
		ns.db.stormPinV1 = true
		ns.db.storm.point = nil
	end
	-- The Stormstrike cue moved beside the shield popup, above your character (2026-12-09),
	-- then to its left when the totem range popup took the right.
	if not ns.db.stormFaceV2 then
		ns.db.stormFaceV2 = true
		ns.db.storm.point = nil
	end
	-- The mana cue shows between fights too now (asked 2026-12-16): on for everyone once.
	if not ns.db.manaOutV1 then
		ns.db.manaOutV1 = true
		ns.db.mana.outOfCombat = true
	end
	-- The mana cue shows below 75% now (asked 2026-12-16): move the old default once.
	if not ns.db.manaLineV1 then
		ns.db.manaLineV1 = true
		if ns.db.mana.threshold == 35 then
			ns.db.mana.threshold = 75
		end
	end
	-- Mana shows below 99% (asked 2026-12-19), for everyone once.
	if not ns.db.manaLineV2 then
		ns.db.manaLineV2 = true
		ns.db.mana.threshold = 99
	end
	-- Showing on target now covers every enemy, on for everyone once (2026-12-11).
	if not ns.db.targetAnyV1 then
		ns.db.targetAnyV1 = true
		ns.db.hud.showOnTarget = true
	end
	-- Frost marks learned before side effects were told apart (Frost Shock's slow): forget once.
	if not ns.db.immuneFixV1 then
		ns.db.immuneFixV1 = true
		for _, schools in pairs(ns.db.immune or {}) do
			schools.frost = nil
		end
	end
	-- The shield popup left the HUD for a spot in front of you (2026-12-09): forget an old drag once.
	if not ns.db.shieldFaceV1 then
		ns.db.shieldFaceV1 = true
		ns.db.shield.point = nil
	end
	-- The seal cue is gone while your seal is up, like the Shaman's shield popup (asked
	-- 2026-12-24): the time left icon is off for everyone once.
	if not ns.db.sealQuietV1 then
		ns.db.sealQuietV1 = true
		ns.db.paladin.seal.timer = false
	end
	-- A pinned matchup (/panic vs) lasts only until logout or /reload, so it can't be forgotten.
	ns.db.hud.versus = nil
	ns.versus = nil
	if not ns.db.sizesV2 then
		ns.db.sizesV2 = true
		if ns.db.shield.size == 72 then
			ns.db.shield.size = 42
		end
		if ns.db.storm.size == 60 then
			ns.db.storm.size = 38
		end
	end
	local lists = { awakeReady, asleep and {} or readyHandlers, class == "PALADIN" and paladinReady or {} }
	for _, list in ipairs(lists) do
		for _, fn in ipairs(list) do
			local ok, err = pcall(fn)
			if not ok then
				ns.Log("Error at load: " .. tostring(err))
			end
		end
	end
	readyHandlers, paladinReady, awakeReady = {}, {}, {}
end)

-- True while the player is in combat.
function ns.InCombat()
	if type(UnitAffectingCombat) == "function" then
		local v = UnitAffectingCombat("player")
		if not ns.IsSecret(v) and v then
			return true
		end
	end
	return Kit.InCombat()
end

ns.Now = Kit.Now

-- -------------------------------------------------------------------- spell names by language
-- The addon knows its spells by their English names. On other game languages the spellbook uses
-- translated names, so ns.Loc turns an English name into the game's (through a rank 1 spell
-- ID) and ns.Eng turns a name from the game back. On English clients both change nothing.
-- IDs are the classic rank 1 spells (unverified on Forever beyond the ones the probe has seen).
local SPELL_ID = {
	["Earthbind Totem"] = 2484, ["Stoneskin Totem"] = 8071, ["Stoneclaw Totem"] = 5730,
	["Strength of Earth Totem"] = 8075, ["Tremor Totem"] = 8143, ["Poison Cleansing Totem"] = 8166,
	["Disease Cleansing Totem"] = 8170, ["Healing Stream Totem"] = 5394, ["Mana Spring Totem"] = 5675,
	["Fire Resistance Totem"] = 8184, ["Mana Tide Totem"] = 16190, ["Grounding Totem"] = 8177,
	["Windfury Totem"] = 8512, ["Grace of Air Totem"] = 8835, ["Nature Resistance Totem"] = 10595,
	["Windwall Totem"] = 15107, ["Tranquil Air Totem"] = 25908, ["Sentry Totem"] = 6495,
	["Searing Totem"] = 3599, ["Fire Nova Totem"] = 1535, ["Magma Totem"] = 8190,
	["Frost Resistance Totem"] = 8181, ["Flametongue Totem"] = 8227,
	["Stormstrike"] = 17364, ["Earth Shock"] = 8042, ["Flame Shock"] = 8050, ["Frost Shock"] = 8056,
	["Purge"] = 370, ["Lightning Bolt"] = 403, ["Chain Lightning"] = 421, ["Lightning Shield"] = 324,
	["Water Shield"] = 408510, ["Earth Shield"] = 974, ["Lesser Healing Wave"] = 8004,
	["Windfury Weapon"] = 8232, ["Flametongue Weapon"] = 8024, ["Frostbrand Weapon"] = 8033,
	["Rockbiter Weapon"] = 8017,
	["Find Herbs"] = 2383, ["Find Minerals"] = 2580,
	-- Racials (2026-12-11: a reminder when you target an enemy player).
	["Blood Fury"] = 20572, ["Berserking"] = 26297, ["War Stomp"] = 20549, ["Will of the Forsaken"] = 7744,
	["Stoneform"] = 20594, ["Escape Artist"] = 20589, ["Shadowmeld"] = 20580, ["Cannibalize"] = 20577,
	["Perception"] = 20600,
	-- Paladin (2026-12-24). Seal of Fury and Holy Strike are Forever's own.
	["Seal of Righteousness"] = 21084, ["Seal of the Crusader"] = 21082, ["Seal of Fury"] = 1311649,
	["Seal of Command"] = 20375, ["Seal of Justice"] = 20164, ["Seal of Light"] = 20165,
	["Seal of Wisdom"] = 20166, ["Judgement"] = 20271, ["Holy Strike"] = 679, ["Hammer of Justice"] = 853,
	["Repentance"] = 20066, ["Turn Undead"] = 2878, ["Blessing of Freedom"] = 1044,
	["Blessing of Protection"] = 1022, ["Purify"] = 1152,
	["Righteous Fury"] = 25780, ["Lay on Hands"] = 633, ["Divine Protection"] = 498, ["Divine Shield"] = 642,
	["Devotion Aura"] = 465, ["Retribution Aura"] = 7294, ["Concentration Aura"] = 19746,
	["Shadow Resistance Aura"] = 19876, ["Frost Resistance Aura"] = 19888, ["Fire Resistance Aura"] = 19891,
	["Sanctity Aura"] = 20218,
	["Blessing of Might"] = 19740, ["Blessing of Wisdom"] = 19742, ["Blessing of Kings"] = 20217,
	["Blessing of Salvation"] = 1038, ["Blessing of Sanctuary"] = 20911, ["Blessing of Light"] = 19977,
	["Greater Blessing of Might"] = 25782, ["Greater Blessing of Wisdom"] = 25894,
	["Greater Blessing of Kings"] = 25898, ["Greater Blessing of Salvation"] = 25895,
	["Greater Blessing of Sanctuary"] = 25899, ["Greater Blessing of Light"] = 25890,
}
local toLocal, toEnglish -- built on first use, only on non-English clients

local function BuildNames()
	toLocal, toEnglish = {}, {}
	local locale = type(_G.GetLocale) == "function" and _G.GetLocale() or "enUS"
	if locale == "enUS" or locale == "enGB" or not (C_Spell and type(C_Spell.GetSpellName) == "function") then
		return
	end
	for english, id in pairs(SPELL_ID) do
		local ok, name = pcall(C_Spell.GetSpellName, id)
		if ok and type(name) == "string" and not ns.IsSecret(name) and name ~= "" then
			toLocal[english] = name
			toEnglish[name] = english
		end
	end
end

-- The game's name for one of our (English) spell names.
function ns.Loc(name)
	if not toLocal then
		BuildNames()
	end
	return toLocal[name] or name
end

-- Our (English) name for a spell name the game gave us.
function ns.Eng(name)
	if not toEnglish then
		BuildNames()
	end
	return toEnglish[name] or name
end

-- -------------------------------------------------------------------- snap to grid

-- Snaps a frame you just dropped to an invisible grid (db.gridSize pixels, measured from the
-- middle of the screen) and anchors it at the screen's center, so things line up.
function ns.Snap(f)
	if not (ns.db and ns.db.snap ~= false and f and f.GetCenter) then
		return
	end
	local cx, cy = f:GetCenter()
	local ux, uy = UIParent:GetCenter()
	if not (cx and cy and ux and uy) then
		return
	end
	local s = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
	local g = math.max(2, ns.db.gridSize or 8)
	local dx = math.floor((cx * s - ux) / g + 0.5) * g
	local dy = math.floor((cy * s - uy) / g + 0.5) * g
	f:ClearAllPoints()
	f:SetPoint("CENTER", UIParent, "CENTER", dx / s, dy / s)
end

-- -------------------------------------------------------------------- tooltips

-- Shows the game's own tooltip at owner for one of our (English) spell names, or for an
-- equipped item slot. Nothing when tooltips are off.
-- allowed: true or false overrides the tooltip setting (the spare totems have their own).
-- True when icon tooltips are on for this class. The Paladin has its own switch (2026-12-24:
-- tooltips asked for there while they were off on the Shaman; the settings are account-wide).
function ns.TipsOn()
	if not ns.db then
		return false
	end
	if ns.IsPaladin() then
		return ns.db.paladin.tooltips ~= false
	end
	return ns.db.tooltips ~= false
end

function ns.ShowTip(owner, spell, slot, allowed)
	local tip = _G.GameTooltip
	if allowed == nil then
		allowed = ns.TipsOn()
	end
	if not (ns.db and allowed and tip and (spell or slot)) then
		return
	end
	tip:SetOwner(owner, "ANCHOR_RIGHT")
	local ok = false
	if slot then
		ok = pcall(tip.SetInventoryItem, tip, "player", slot)
	else
		local okInfo, info = ns.Try(C_Spell and C_Spell.GetSpellInfo, ns.Loc(spell))
		local id = okInfo and type(info) == "table" and info.spellID
		if type(id) == "number" and not ns.IsSecret(id) then
			ok = pcall(tip.SetSpellByID, tip, id)
		end
		if not ok then
			ok = pcall(tip.SetText, tip, ns.Loc(spell)) -- a spell you have not learned: its name
		end
	end
	if ok then
		tip:Show()
	else
		tip:Hide()
	end
end

-- Hides the tooltip if owner is showing it.
function ns.HideTip(owner)
	local tip = _G.GameTooltip
	if tip and tip:GetOwner() == owner then
		tip:Hide()
	end
end

-- Should a missing shield or weapon buff pulse right now? In a fight the HUD glows only the one
-- thing to press, so upkeep waits (shown, but quiet) until nothing else is up.
function ns.UpkeepGlow()
	local up = ns.HUD and ns.HUD.NextUp and ns.HUD.NextUp()
	return up == nil or up == false
end

-- Scale for one piece ("hud", "shield", "storm" or "reminders"): the overall size times its own.
function ns.Scale(key)
	local db = ns.db
	if not db then
		return 1
	end
	local own = key == "reminders" and db.reminderScale or (db[key] and db[key].scale)
	return (db.scale or 1) * (own or 1)
end
