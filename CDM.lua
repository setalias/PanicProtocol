-- Bridge to Blizzard's Cooldown Manager (/cdm). In combat, WoW: Forever hides your buffs from
-- addons, but Blizzard's own buff tracker still shows and hides its icons. When you track your
-- shield there, we watch that icon: shown means the shield is up, hidden means it is gone.
--
--   CDM.ShieldFlag()  -> true/false (readable), a secret boolean, or nil (shield not tracked)

local _, ns = ...

local CDM = {}
ns.CDM = CDM

local BUFF_VIEWERS = { "BuffIconCooldownViewer", "BuffBarCooldownViewer" }
-- Hidden with the buff icons: Blizzard's cooldown bars too. As Restoration Blizzard fills the
-- Essential bar by itself (a stray Riptide icon, 2026-12-16). PanicProtocol's HUD shows
-- the cooldowns that matter.
local HIDE_VIEWERS = { "BuffIconCooldownViewer", "BuffBarCooldownViewer", "EssentialCooldownViewer",
	"UtilityCooldownViewer" }
local SHIELD_NAMES = { ["Water Shield"] = "water", ["Lightning Shield"] = "lightning" }

local cache = { frames = nil, lost = nil, viewer = nil, at = -100 }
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
-- { water = { { frame, id }, ... }, lightning = { ... } }, or nil when neither is tracked. A shield
-- can sit in both the icon and the bar viewer, so each keeps every frame that shows it.
local function FindShieldFrames()
	local found
	for _, item in ipairs(CDM.Items()) do
		for _, name in ipairs(item.names) do
			local key = SHIELD_NAMES[name]
			if key then
				found = found or {}
				found[key] = found[key] or {}
				table.insert(found[key], { frame = item.frame, id = item.id })
				cache.viewer = _G[item.viewer]
				Hook(item.frame)
				break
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
-- PanicProtocol's popup. The icons keep working underneath (we read IsShown, not alpha).
--
-- Blizzard sets the viewer's alpha itself (its opacity and "show in combat / when active"
-- settings, Edit Mode, layout refreshes), and its icons can flash with their own alpha, so a
-- one-time SetAlpha did not stick: the icon came back now and then (2026-12-10). So every
-- buff viewer and every icon in it gets a post-hook on SetAlpha that puts 0 back, in combat too.
-- These frames are not protected; a frame that ever reports IsProtected is left alone in combat.
local alphaHooked = setmetatable({}, { __mode = "k" })
local forcing = false

-- True when hiding is on.
local function Hiding()
	return ns.db and ns.db.shield.hideCDM and true or false
end

-- Puts a frame's alpha to 0 (hiding) or 1 (shown), unless the game would block it.
local function Force(frame)
	if forcing or type(frame.SetAlpha) ~= "function" then
		return
	end
	if ns.InCombat() and type(frame.IsProtected) == "function" then
		local ok, protected = pcall(frame.IsProtected, frame)
		if not ok or ns.IsSecret(protected) or protected then
			return
		end
	end
	forcing = true
	pcall(frame.SetAlpha, frame, Hiding() and 0 or 1)
	forcing = false
end

-- Hooks a frame's SetAlpha once: whenever Blizzard changes it while hiding is on, back to 0.
local function KeepHidden(frame)
	if alphaHooked[frame] or type(frame.SetAlpha) ~= "function" then
		return
	end
	alphaHooked[frame] = true
	pcall(hooksecurefunc, frame, "SetAlpha", function(f, a)
		if not forcing and Hiding() and a ~= 0 then
			Force(f)
		end
	end)
	-- An icon that shows up again (your shield cast) goes to 0 the moment it shows.
	pcall(frame.HookScript, frame, "OnShow", function(f)
		if not forcing and Hiding() then
			Force(f)
		end
	end)
	-- The game also raises an icon's alpha from its aura state (EllesmereUI's notes name
	-- SetAlphaFromBoolean and alpha animations, which a SetAlpha hook never sees).
	if type(frame.SetAlphaFromBoolean) == "function" then
		pcall(hooksecurefunc, frame, "SetAlphaFromBoolean", function(f)
			if not forcing and Hiding() then
				Force(f)
			end
		end)
	end
	-- An icon that flashes its alert may draw over its parent's alpha.
	if type(frame.SetIgnoreParentAlpha) == "function" then
		pcall(hooksecurefunc, frame, "SetIgnoreParentAlpha", function(f, ignore)
			if not forcing and Hiding() and ignore then
				Force(f)
			end
		end)
	end
end

-- Applies the hide to every viewer and its icons (new icons are picked up on each pass).
local lastHiding = nil
function CDM.ApplyHide()
	local changed = lastHiding ~= Hiding()
	lastHiding = Hiding()
	if not lastHiding and not changed then
		return -- shown: leave Blizzard's own alpha alone
	end
	for _, viewerName in ipairs(HIDE_VIEWERS) do
		local viewer = _G[viewerName]
		if type(viewer) == "table" then
			KeepHidden(viewer)
			Force(viewer)
			if type(viewer.GetChildren) == "function" then
				for _, child in ipairs({ viewer:GetChildren() }) do
					local had = alphaHooked[child]
					KeepHidden(child)
					-- While hiding, every icon goes back to 0 on every pass: one that came back
					-- through a path no hook sees stayed up until /panic cdm was toggled twice
					-- (2026-12-16, Water Shield "9m 3" in healer mode).
					if not had or changed or lastHiding then
						Force(child)
					end
				end
			end
		end
	end
end

-- Looks again every 2 seconds out of combat; in combat keeps the frame found before the fight.
local lastHide = 0
local function Update()
	if ns.InCombat() then
		-- Keep the hide on through the fight too (catches alpha set by animations, not SetAlpha).
		if ns.Now() - lastHide >= 0.5 then
			lastHide = ns.Now()
			CDM.ApplyHide()
		end
		return
	end
	local now = ns.Now()
	if now - cache.at < 2 then
		return
	end
	cache.at = now
	cache.lost = nil
	cache.frames = FindShieldFrames()
	CDM.ApplyHide()
end

-- Keeps the hide on from the display's ticker (every 0.15 s; acts every 0.5 s). The shield
-- check only asks the Cooldown Manager when it can't read your buffs itself, so with your shield
-- up out of combat nothing else re-applied the hide and its icon showed (2026-12-16).
local lastTick = -100
function CDM.Tick()
	if not Hiding() or ns.Now() - lastTick < 0.5 then
		return
	end
	lastTick = ns.Now()
	if ns.InCombat() then
		Update()
	else
		CDM.ApplyHide()
	end
end

-- True when a remembered frame no longer shows the shield it was found for. Blizzard hands its
-- icon frames out again whenever it rebuilds the viewer, also mid-fight: the old frame is then
-- hidden or shows another buff, which read as "shield gone" with the shield up.
local function Reused(entry)
	local f = entry.frame
	if type(f.GetCooldownID) == "function" then
		local ok, id = pcall(f.GetCooldownID, f)
		if ok and ns.IsSecret(id) then
			return false -- can't tell
		end
	end
	return CDM.ItemID(f) ~= entry.id
end

-- Any shield shown in the Cooldown Manager: true/false (readable), a secret boolean, or nil
-- when it can't tell (the shield you use is not tracked). Second value: the shield that is up
-- ("water"/"lightning"), if any.
function CDM.ShieldFlag()
	Update()
	for key, entries in pairs(cache.frames or {}) do
		for _, entry in ipairs(entries) do
			if Reused(entry) then
				cache.lost = cache.lost or key
			end
		end
	end
	if cache.lost then
		-- Look again, and keep looking until the viewer has handed the shield a frame.
		cache.frames = FindShieldFrames()
		if cache.frames and cache.frames[cache.lost] then
			cache.lost = nil
		end
	end
	if not cache.frames then
		return nil
	end
	local secret = nil
	for key, entries in pairs(cache.frames) do
		for _, entry in ipairs(entries) do
			local ok, shown = pcall(entry.frame.IsShown, entry.frame)
			if ok then
				if ns.IsSecret(shown) then
					if secret == nil then
						secret = shown
					end
				elseif shown then
					return true, key
				end
			end
		end
	end
	-- Only one shield tracked and the other one is yours: its icon being hidden says nothing.
	local mine = ns.Detect and ns.Detect.memory.shieldKey
	if mine and not cache.frames[mine] then
		return nil
	end
	if secret ~= nil then
		return secret
	end
	return false
end

ns.On("PLAYER_REGEN_DISABLED", function()
	local frames = FindShieldFrames()
	if frames then
		cache.frames = frames
	end
	CDM.ApplyHide()
end)
ns.On("PLAYER_REGEN_ENABLED", function()
	CDM.ApplyHide()
end)
