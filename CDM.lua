-- Bridge to Blizzard's Cooldown Manager (/cdm). In combat, WoW: Forever hides your buffs from
-- addons, but Blizzard's own buff tracker still shows and hides its icons. When you track your
-- shield there, we watch that icon: shown means the shield is up, hidden means it is gone.
--
--   CDM.ShieldFlag()  -> true/false (readable), a secret boolean, or nil (shield not tracked)

local _, ns = ...

local CDM = {}
ns.CDM = CDM

local BUFF_VIEWERS = { "BuffIconCooldownViewer", "BuffBarCooldownViewer" }
local SHIELD_NAMES = { ["Water Shield"] = "water", ["Lightning Shield"] = "lightning" }

local cache = { frame = nil, key = nil, at = -100 }
CDM.cache = cache

-- A readable value from frame:method() or frame[field], else nil.
local function Read(frame, method, field)
	if method and type(frame[method]) == "function" then
		local ok, v = pcall(frame[method], frame)
		if ok and v ~= nil and not ns.IsSecret(v) then
			return v
		end
	end
	if field then
		local ok, v = pcall(function()
			return frame[field]
		end)
		if ok and v ~= nil and not ns.IsSecret(v) then
			return v
		end
	end
	return nil
end

-- The Cooldown Manager's info table for a cooldown ID, or nil.
function CDM.Info(cooldownID)
	local CV = C_CooldownViewer
	if not cooldownID or type(CV) ~= "table" then
		return nil
	end
	local ok, info = ns.Try(CV.GetCooldownViewerCooldownInfo, cooldownID)
	if ok and type(info) == "table" then
		return info
	end
	return nil
end

-- Readable spell name for an ID, or nil.
local function SpellName(id)
	if type(id) ~= "number" or ns.IsSecret(id) then
		return nil
	end
	local ok, name = ns.Try(C_Spell and C_Spell.GetSpellName, id)
	if ok and type(name) == "string" and not ns.IsSecret(name) then
		return name
	end
	return nil
end

-- All spell names a Cooldown Manager entry stands for (base, override, linked).
function CDM.Names(info)
	local names = {}
	if type(info) ~= "table" then
		return names
	end
	pcall(function()
		for _, id in ipairs({ info.spellID, info.overrideSpellID, info.overrideTooltipSpellID }) do
			local n = SpellName(id)
			if n then
				names[#names + 1] = n
			end
		end
		if type(info.linkedSpellIDs) == "table" then
			for _, id in ipairs(info.linkedSpellIDs) do
				local n = SpellName(id)
				if n then
					names[#names + 1] = n
				end
			end
		end
	end)
	return names
end

-- The cooldown ID an item frame shows, when readable.
function CDM.ItemID(frame)
	return ns.Num(Read(frame, "GetCooldownID", "cooldownID"))
end

-- Every item frame of the buff viewers: { frame, viewer, id, names }.
function CDM.Items()
	local out = {}
	for _, viewerName in ipairs(BUFF_VIEWERS) do
		local viewer = _G[viewerName]
		if type(viewer) == "table" and type(viewer.GetChildren) == "function" then
			for _, child in ipairs({ viewer:GetChildren() }) do
				local id = CDM.ItemID(child)
				out[#out + 1] = { frame = child, viewer = viewerName, id = id, names = CDM.Names(CDM.Info(id)) }
			end
		end
	end
	return out
end

-- Finds the item frame tracking your shield (out of combat, when IDs are readable).
local function FindShieldFrame()
	for _, item in ipairs(CDM.Items()) do
		for _, name in ipairs(item.names) do
			if SHIELD_NAMES[name] then
				cache.viewer = _G[item.viewer]
				return item.frame, SHIELD_NAMES[name]
			end
		end
	end
	return nil
end

-- Hides Blizzard's own buff icons (alpha 0) when db.shield.hideCDM is on, so you only ever see
-- Panic Protocol's popup. The icons keep working underneath; only out of combat.
function CDM.ApplyHide()
	local viewer = cache.viewer
	if not viewer or ns.InCombat() or type(viewer.SetAlpha) ~= "function" then
		return
	end
	local want = (ns.db and ns.db.shield.hideCDM) and 0 or 1
	pcall(viewer.SetAlpha, viewer, want)
end

-- Looks again every 2 seconds out of combat; in combat keeps the frame found before the fight.
local function Update()
	if ns.InCombat() then
		return
	end
	local now = ns.Now()
	if now - cache.at < 2 then
		return
	end
	cache.at = now
	cache.frame, cache.key = FindShieldFrame()
	CDM.ApplyHide()
end

-- Shield shown in the Cooldown Manager: true/false, a secret boolean, or nil when not tracked.
-- Second value: which shield ("water"/"lightning").
function CDM.ShieldFlag()
	Update()
	local f = cache.frame
	if not f then
		return nil
	end
	local ok, shown = pcall(f.IsShown, f)
	if not ok then
		return nil
	end
	return shown, cache.key
end

ns.On("PLAYER_REGEN_DISABLED", function()
	local f, key = FindShieldFrame()
	if f then
		cache.frame, cache.key = f, key
	end
end)
