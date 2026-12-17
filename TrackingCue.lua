-- PanicProtocol: gathering tracking popup (2026-12-13). When Find Herbs (or Find Minerals)
-- is off on the minimap, its icon pops up between fights; click it to turn tracking back on.
-- Never in a fight, never while dead, on a flight path or in a dungeon or raid (unless asked).
-- With both trackings known it only asks when neither is on (the classic client runs one at a
-- time), herbs first. Movable with Unlock (drag "find herbs").
--
-- The click casts the tracking spell through a secure button (casting is protected). If tracking
-- is still off a moment later, C_Minimap.SetTracking turns it on instead (the minimap menu's own
-- call). Which of the two Forever honors is UNVERIFIED in game.
local _, ns = ...
local L = ns.L

local TrackingCue = {}
ns.TrackingCue = TrackingCue

local SIZE = 39 -- like the weapon and totem popups
local DEFAULT_SPOT = { "CENTER", "CENTER", 0, 200 } -- above the shield popup's spot
-- What we watch, in the order we ask for it. spell: the tracking spell's ID (classic).
TrackingCue.KINDS = {
	{ key = "herbs", spell = 2383, name = "Find Herbs", icon = 133939 },
	{ key = "minerals", spell = 2580, name = "Find Minerals", icon = 136025 },
}

local icon, click
local mode = "live" -- live, test (preview), unlocked
local graceUntil = 0 -- right after login or a zone change tracking can read off for a moment

local function Locked()
	return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false
end

-- One minimap tracking entry as a table {name, texture, active, type, spellID}, or nil. Newer
-- clients hand back a table, older ones separate values.
local function Entry(i)
	local CM = _G.C_Minimap
	local ok, a, b, c, d, _, f = ns.Try(CM and CM.GetTrackingInfo, i)
	if not ok or a == nil then
		return nil
	end
	if type(a) == "table" then
		return { name = a.name, texture = a.texture or a.textureFileID, active = a.active, type = a.type,
			spellID = a.spellID, index = i }
	end
	return { name = a, texture = b, active = c, type = d, spellID = f, index = i }
end

-- True when the tracking's buff is on you, false when it is readably off, nil when unknown.
-- On Forever an active tracking is also a buff on you (Find Herbs, spell 2383, probe 2026-12-16).
local function AuraOn(kind)
	local UA = _G.C_UnitAuras
	if ns.InCombat() or not (UA and type(UA.GetPlayerAuraBySpellID) == "function") then
		return nil
	end
	local ok, aura = pcall(UA.GetPlayerAuraBySpellID, kind.spell)
	if not ok or ns.IsSecret(aura) then
		return nil
	end
	return aura ~= nil
end

-- The tracking entries for what we watch that this character has: kind key -> entry.
-- The minimap's list first; a tracking spell in your spellbook that the list did not give
-- counts too, and the buff on you decides whether it is on (asked 2026-12-16: the popup never
-- showed, so the minimap list alone is not trusted).
function TrackingCue.Known()
	local out = TrackingCue.FromMinimap()
	for _, kind in ipairs(TrackingCue.KINDS) do
		local e = out[kind.key]
		if not e and ns.Spells and ns.Spells.Info(kind.name) then
			e = { name = ns.Loc(kind.name), texture = kind.icon, type = "spell", spellID = kind.spell, kind = kind }
			out[kind.key] = e
		end
		if e then
			local on = AuraOn(kind)
			if on == true then
				e.active = true
			elseif on == false and e.active ~= true then
				e.active = false
			end
		end
	end
	return out
end

-- The minimap's tracking entries for what we watch: kind key -> entry.
function TrackingCue.FromMinimap()
	local CM = _G.C_Minimap
	local ok, n = ns.Try(CM and CM.GetNumTrackingTypes)
	local out = {}
	if not ok or type(n) ~= "number" then
		return out
	end
	for i = 1, n do
		local e = Entry(i)
		if e and not ns.IsSecret(e.name) then
			for _, kind in ipairs(TrackingCue.KINDS) do
				if e.spellID == kind.spell or e.name == kind.name or e.name == ns.Loc(kind.name) then
					e.kind = kind
					out[kind.key] = e
				end
			end
		end
	end
	return out
end

-- The entry to ask for now (watched, known, and nothing watched is on), or nil.
function TrackingCue.Missing()
	local db = ns.db.tracking
	local known = TrackingCue.Known()
	local first
	for _, kind in ipairs(TrackingCue.KINDS) do
		local e = known[kind.key]
		if e and db[kind.key] ~= false then
			if e.active == true then
				return nil -- one of them is on: that's enough
			end
			first = first or e
		end
	end
	return first
end

-- True when the popup may show at all (not counting whether tracking is off).
local function Allowed()
	local db = ns.db.tracking
	if not (ns.db.enabled and db.enabled) or ns.InCombat() or Locked() then
		return false
	end
	if (ns.Now and ns.Now() or GetTime()) < graceUntil then
		return false
	end
	local okD, dead = ns.Try(UnitIsDeadOrGhost, "player")
	local okT, taxi = ns.Try(UnitOnTaxi, "player")
	if (okD and dead == true) or (okT and taxi == true) then
		return false
	end
	if not db.instances then
		local okI, inside = ns.Try(IsInInstance)
		if okI and inside == true then
			return false
		end
	end
	return true
end

-- Turns tracking on through the minimap's own call, if it is still off.
local function Fallback(key)
	if ns.InCombat() or Locked() then
		return
	end
	local e = TrackingCue.Known()[key]
	if e and e.active ~= true and e.index then
		local CM = _G.C_Minimap
		local ok, err = ns.Try(CM and CM.SetTracking, e.index, true)
		if not ok then
			ns.Log("Tracking popup: SetTracking refused: " .. tostring(err))
		end
	end
	TrackingCue.Refresh()
end

-- Builds the popup and its click button once.
function TrackingCue.Build()
	if icon or not ns.db then
		return
	end
	icon = ns.NewIcon("PanicProtocolTracking", SIZE)
	icon.noGCD = true
	click = CreateFrame("Button", "PanicProtocolTrackingClick", UIParent, "SecureActionButtonTemplate")
	click:RegisterForClicks("AnyUp", "AnyDown")
	click:SetFrameStrata("HIGH")
	click:SetFrameLevel(icon.frame:GetFrameLevel() + 20)
	local hl = click:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 0.9, 0.7, 0.12)
	click:SetScript("OnEnter", function(self)
		local tip = _G.GameTooltip
		if not (tip and ns.db.tooltips ~= false and TrackingCue.want) then
			return
		end
		tip:SetOwner(self, "ANCHOR_RIGHT")
		tip:SetText(TrackingCue.want.name or "", 1, 0.82, 0)
		tip:AddLine(L["Off on your minimap. Click to turn it on."], 1, 1, 1, true)
		tip:Show()
	end)
	click:SetScript("OnLeave", ns.HideTip)
	click:SetScript("PostClick", function()
		local want = TrackingCue.want
		local key = want and want.kind and want.kind.key
		if key and C_Timer and C_Timer.After then
			C_Timer.After(1, function()
				Fallback(key)
			end)
		end
	end)
	click:Hide()
	TrackingCue.Place()
	local since = 0
	local ticker = CreateFrame("Frame")
	ticker:SetScript("OnUpdate", function(_, dt)
		since = since + (dt or 0)
		if since >= 0.5 then
			since = 0
			local ok, err = pcall(TrackingCue.Refresh)
			if not ok then
				ns.Log("Error in tracking popup: " .. tostring(err))
			end
		end
	end)
end

-- Puts it at its saved spot and size.
function TrackingCue.Place()
	if not icon then
		return
	end
	local f = icon.frame
	f:SetScale(ns.Scale and ns.Scale("tracking") or 1)
	if not ns.Kit.RestorePoint(ns.db.tracking, f, "point") then
		f:ClearAllPoints()
		f:SetPoint(DEFAULT_SPOT[1], UIParent, DEFAULT_SPOT[2], DEFAULT_SPOT[3], DEFAULT_SPOT[4])
	end
	TrackingCue.Sync()
end

-- Puts the click button over the popup (out of combat only), set to cast what it shows.
function TrackingCue.Sync()
	if not click or Locked() then
		return
	end
	local want = TrackingCue.want
	local f = icon.frame
	local x, y = f:GetCenter()
	if mode == "unlocked" or not want or not f:IsShown() or not x then
		click:Hide()
		return
	end
	local k = (f:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
	click:ClearAllPoints()
	click:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * k, y * k)
	click:SetSize(SIZE * k, SIZE * k)
	local spell = want.spellID or (want.type == "spell" and want.name) or nil
	click:SetAttribute("type", spell and "spell" or nil)
	click:SetAttribute("spell", spell)
	click:Show()
end

-- Redraws: shows the popup when watched tracking is off, hides it otherwise.
function TrackingCue.Refresh()
	if not icon then
		return
	end
	local want
	if mode ~= "live" then
		local kind = TrackingCue.KINDS[1]
		want = TrackingCue.Known().herbs or { name = ns.Loc(kind.name), texture = kind.icon, kind = kind }
	elseif Allowed() then
		want = TrackingCue.Missing()
	end
	TrackingCue.want = want
	if want then
		icon:SetIcon(want.texture or want.kind.icon)
		icon:SetLabel(mode == "unlocked" and L["find herbs"] or nil)
		icon:Glow(mode ~= "unlocked")
		icon:Appear()
	elseif icon:IsShown() then
		if ns.InCombat() or Locked() then
			icon:HideNow()
		else
			icon:Vanish()
		end
	end
	TrackingCue.Sync()
end

-- Unlocked (true): shows it with a label so you can drag it.
function TrackingCue.SetUnlocked(unlocked)
	TrackingCue.Build()
	if not icon then
		return
	end
	mode = unlocked and "unlocked" or (mode == "unlocked" and "live" or mode)
	icon:SetMovable(unlocked and true or false, function(f)
		ns.Kit.SavePoint(ns.db.tracking, f, "point")
		TrackingCue.Sync()
	end)
	TrackingCue.Refresh()
end

-- A preview (true) or back to live (false/nil). Returns true while the preview is up.
function TrackingCue.Preview(on)
	TrackingCue.Build()
	if not icon then
		return false
	end
	if on then
		mode = "test"
	elseif mode == "test" then
		mode = "live"
	end
	TrackingCue.Refresh()
	return mode == "test"
end

-- Back to the default spot.
function TrackingCue.Reset()
	ns.db.tracking.point = nil
	TrackingCue.Place()
end

ns.OnReady(function()
	TrackingCue.Build()
end)

ns.On("PLAYER_ENTERING_WORLD", function()
	graceUntil = (ns.Now and ns.Now() or GetTime()) + 3
	if icon then
		TrackingCue.Refresh()
	end
end)

-- A fight starts: down at once, before the game locks the click button.
ns.On("PLAYER_REGEN_DISABLED", function()
	if mode == "test" then
		mode = "live"
	end
	TrackingCue.want = nil
	if icon then
		icon:HideNow()
	end
	if click then
		click:Hide()
	end
end)

for _, event in ipairs({ "PLAYER_REGEN_ENABLED", "MINIMAP_UPDATE_TRACKING", "PLAYER_UNGHOST", "PLAYER_ALIVE" }) do
	ns.On(event, function()
		if icon then
			TrackingCue.Refresh()
		end
	end)
end
