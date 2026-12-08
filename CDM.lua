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

local cache = { frames = nil, viewer = nil, at = -100 }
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
		return ns.Eng(name)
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

-- Hooks a Blizzard shield icon once, so its show/hide and aura alerts update the popup the same
-- moment Blizzard's icon changes, instead of waiting for our ticker. Post-hooks only (taint safe).
local hooked = setmetatable({}, { __mode = "k" })
local function OnChange()
	if ns.Refresh then
		ns.Refresh()
	end
end
local function Hook(frame)
	if hooked[frame] then
		return
	end
	hooked[frame] = true
	pcall(frame.HookScript, frame, "OnShow", OnChange)
	pcall(frame.HookScript, frame, "OnHide", OnChange)
	for _, method in ipairs({ "TriggerAuraAppliedAlert", "TriggerAuraRemovedAlert", "TriggerAvailableAlert" }) do
		if type(frame[method]) == "function" then
			pcall(hooksecurefunc, frame, method, OnChange)
		end
	end
end

-- Finds the item frames tracking your shields (out of combat, when IDs are readable):
-- { water = frame, lightning = frame }, or nil when neither is tracked.
local function FindShieldFrames()
	local found
	for _, item in ipairs(CDM.Items()) do
		for _, name in ipairs(item.names) do
			local key = SHIELD_NAMES[name]
			if key then
				found = found or {}
				found[key] = item.frame
				cache.viewer = _G[item.viewer]
				Hook(item.frame)
			end
		end
	end
	return found
end

-- Which shields the Cooldown Manager tracks right now: { water = true, lightning = true } (either
-- may be missing). Out of combat this looks afresh; in combat it reports the last look.
function CDM.Tracked()
	if not ns.InCombat() then
		cache.frames = FindShieldFrames()
		cache.at = ns.Now()
	end
	local out = {}
	for key in pairs(cache.frames or {}) do
		out[key] = true
	end
	return out
end

-- Hides Blizzard's own buff icons (alpha 0) when db.shield.hideCDM is on, so you only ever see
-- PanicProtocol's popup. The icons keep working underneath; only out of combat.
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
	cache.frames = FindShieldFrames()
	CDM.ApplyHide()
end

-- Any shield shown in the Cooldown Manager: true/false (readable), a secret boolean, or nil
-- when no shield is tracked. Second value: the shield that is up ("water"/"lightning"), if any.
function CDM.ShieldFlag()
	Update()
	if not cache.frames then
		return nil
	end
	local answer, secret = false, nil
	for key, f in pairs(cache.frames) do
		local ok, shown = pcall(f.IsShown, f)
		if ok then
			if ns.IsSecret(shown) then
				secret = secret or shown
			elseif shown then
				return true, key
			end
		end
	end
	if secret ~= nil then
		return secret
	end
	return answer
end

ns.On("PLAYER_REGEN_DISABLED", function()
	local frames = FindShieldFrames()
	if frames then
		cache.frames = frames
	end
end)
