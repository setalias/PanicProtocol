-- PanicProtocol core: saved settings, the event hub, the log and secret-value helpers.
-- Nothing here prints to chat; chat only answers typed /panic commands (Commands.lua).

local ADDON, ns = ...
local Kit = LibStub("ForeverKit-1")
ns.Kit = Kit
ns.ADDON = ADDON
ns.TITLE = "PanicProtocol"

-- Settings and their first values. Missing keys are filled from here on every login.
ns.DEFAULTS = {
	enabled = true,
	scale = 1,
	minimapHide = false,
	reminderScale = 1, -- weapon and totem popups, on top of scale
	locked = true,
	shield = {
		enabled = true,
		which = "auto", -- auto (last one you cast), water, lightning
		clickable = true, -- click the popup: left Water Shield, right Lightning Shield
		outOfCombat = false, -- also remind when out of combat
		hideCDM = true, -- hide Blizzard's buff icons once your shield is tracked there
		scale = 1, -- on top of the overall scale
		size = 42, -- sandy's pick: 75% of the old 56
		point = nil, -- saved spot { point, relativePoint, x, y }
	},
	storm = {
		enabled = true,
		gameDrawn = true, -- let the game draw the cue from your real debuff (aura container)
		ids = {}, -- Stormstrike debuff IDs learned on this client
		estimate = true, -- fall back to your own casts when the aura container is not available
		label = "Shock now",
		scale = 1,
		size = 38, -- sandy's pick: 80% of the old 48
		point = nil,
	},
	weapon = {
		enabled = true, -- popup when a weapon imbue is gone in combat
		outOfCombat = true, -- also when out of combat (sandy expected it there, 2026-12-08)
		clickable = true, -- click the popup to cast the imbue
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
		showOnTarget = true, -- also out of combat while you target an enemy player
		keybinds = true, -- your key on every icon
		scale = 1,
		clickable = true, -- click an icon to cast it (layout holds for the whole fight)
		size = 36,
		point = nil,
	},
	totemDurations = {}, -- totem name -> seconds, learned out of combat
	matchups = {}, -- your own totem picks and plan per class (Matchups page)
	cooldowns = {}, -- spell name -> cooldown seconds, learned out of combat
	probe = {
		enabled = true, -- records what the game lets addons read, in and out of combat
		reports = {}, -- newest last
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

ns.On = Kit.NewEvents(function(message)
	ns.Log("Error: " .. message)
end)

-- Handlers that run once the saved settings are ready.
local readyHandlers = {}

-- Runs fn() once settings are loaded (or now, when they already are).
function ns.OnReady(fn)
	if ns.db then
		fn()
	else
		readyHandlers[#readyHandlers + 1] = fn
	end
end

ns.On("ADDON_LOADED", function(_, name)
	if name ~= ADDON or ns.db then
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
	for _, fn in ipairs(readyHandlers) do
		local ok, err = pcall(fn)
		if not ok then
			ns.Log("Error at load: " .. tostring(err))
		end
	end
	readyHandlers = {}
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

-- Scale for one piece ("hud", "shield", "storm" or "reminders"): the overall size times its own.
function ns.Scale(key)
	local db = ns.db
	if not db then
		return 1
	end
	local own = key == "reminders" and db.reminderScale or (db[key] and db[key].scale)
	return (db.scale or 1) * (own or 1)
end
