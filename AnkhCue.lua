-- PanicProtocol: Ankh popup (2026-12-17, from the competitor study: shaman addons count your Ankhs).
-- Reincarnation brings you back only while you carry an Ankh. When you have none, the Ankh's icon
-- pops up between fights with a 0 on it, so you buy some before the next pull. Either spec.
-- Never in a fight, never while dead or on a flight path. Movable with Unlock (drag "ankh").
--
-- No false alarm: it only asks when Reincarnation is in your spellbook AND the spell's own tooltip
-- names the Ankh as its reagent (Forever may have changed the reagent; then it never shows).
-- UNVERIFIED in game: Reincarnation's reagent text on Forever.
local _, ns = ...
local L = ns.L

local AnkhCue = {}
ns.AnkhCue = AnkhCue

local SIZE = 39 -- like the weapon, totem, tracking and food popups
local DEFAULT_SPOT = { "CENTER", "CENTER", -48, 200 } -- left of the tracking popup
local ANKH = 17030 -- the Ankh (item)
local REINCARNATION = 20608 -- the spell
local FALLBACK_ICON = 133439 -- the Ankh's icon in the classic client

local icon
local mode = "live" -- live, test (preview), unlocked
local graceUntil = 0
local reagentKnown -- nil: not read yet; true/false once the tooltip was read

-- How many Ankhs you carry (nil when the game will not say).
function AnkhCue.Count()
	local ok, n = ns.Try(C_Item and C_Item.GetItemCount, ANKH)
	if not ok or ns.IsSecret(n) or type(n) ~= "number" then
		return nil
	end
	return n
end

-- True when Reincarnation's tooltip names the Ankh as what it uses (read once, out of combat).
function AnkhCue.NeedsAnkh()
	if reagentKnown ~= nil then
		return reagentKnown
	end
	local TI = _G.C_TooltipInfo
	local okN, ankh = ns.Try(C_Item and C_Item.GetItemNameByID, ANKH)
	if ns.InCombat() or not (TI and type(TI.GetSpellByID) == "function") or not okN
		or type(ankh) ~= "string" or ns.IsSecret(ankh) then
		return false -- not now: asked again later
	end
	local ok, data = pcall(TI.GetSpellByID, REINCARNATION)
	if not ok or type(data) ~= "table" or type(data.lines) ~= "table" then
		return false
	end
	reagentKnown = false
	for _, line in ipairs(data.lines) do
		for _, text in ipairs({ line.leftText, line.rightText }) do
			if type(text) == "string" and not ns.IsSecret(text) and text:find(ankh, 1, true) then
				reagentKnown = true
			end
		end
	end
	if not reagentKnown then
		ns.Log("Ankh popup: Reincarnation's tooltip names no Ankh here; the popup stays off")
	end
	return reagentKnown
end

-- True when the popup should ask now: Reincarnation known, it uses Ankhs, and you carry none.
function AnkhCue.Missing()
	if not (ns.Spells and ns.Spells.Info("Reincarnation")) then
		return false
	end
	if AnkhCue.Count() ~= 0 then
		return false
	end
	return AnkhCue.NeedsAnkh() == true
end

-- True when the popup may show at all.
local function Allowed()
	if not (ns.db.enabled and ns.db.ankh.enabled) or ns.InCombat() then
		return false
	end
	if (ns.Now and ns.Now() or GetTime()) < graceUntil then
		return false
	end
	local okD, dead = ns.Try(UnitIsDeadOrGhost, "player")
	local okT, taxi = ns.Try(UnitOnTaxi, "player")
	return not ((okD and dead == true) or (okT and taxi == true))
end

-- The Ankh's icon.
local function Texture()
	local ok, tex = ns.Try(C_Item and C_Item.GetItemIconByID, ANKH)
	if ok and tex and not ns.IsSecret(tex) then
		return tex
	end
	return FALLBACK_ICON
end

-- Builds the popup once.
function AnkhCue.Build()
	if icon or not ns.db then
		return
	end
	icon = ns.NewIcon("PanicProtocolAnkh", SIZE)
	icon.noGCD = true
	icon.frame:SetScript("OnEnter", function(self)
		local tip = _G.GameTooltip
		if not (tip and ns.db.tooltips ~= false) then
			return
		end
		tip:SetOwner(self, "ANCHOR_RIGHT")
		tip:SetText(ns.Loc("Reincarnation"), 1, 0.82, 0)
		tip:AddLine(L["No Ankhs in your bags. Buy some before the next pull."], 1, 1, 1, true)
		tip:AddLine(L["Right click: dismiss."], 0.7, 0.7, 0.7, true)
		tip:Show()
	end)
	icon.frame:SetScript("OnLeave", ns.HideTip)
	-- Right click dismisses it (asked 2026-12-17) until you carry an Ankh again or log in again.
	icon.frame:EnableMouse(true)
	icon.frame:SetScript("OnMouseUp", function(_, button)
		if button == "RightButton" and mode == "live" then
			AnkhCue.Dismiss()
		end
	end)
	AnkhCue.Place()
	local since = 0
	local ticker = CreateFrame("Frame")
	ticker:SetScript("OnUpdate", function(_, dt)
		since = since + (dt or 0)
		if since >= 1 then
			since = 0
			local ok, err = pcall(AnkhCue.Refresh)
			if not ok then
				ns.Log("Error in Ankh popup: " .. tostring(err))
			end
		end
	end)
end

-- Puts it at its saved spot and size.
function AnkhCue.Place()
	if not icon then
		return
	end
	local f = icon.frame
	f:SetScale(ns.Scale and ns.Scale("ankh") or 1)
	if not ns.Kit.RestorePoint(ns.db.ankh, f, "point") then
		f:ClearAllPoints()
		f:SetPoint(DEFAULT_SPOT[1], UIParent, DEFAULT_SPOT[2], DEFAULT_SPOT[3], DEFAULT_SPOT[4])
	end
end

-- Right click: quiet until you carry an Ankh again (or your next login).
function AnkhCue.Dismiss()
	AnkhCue.dismissed = true
	ns.HideTip()
	AnkhCue.Refresh()
	if icon then
		icon:HideNow() -- (at once, no fade: you asked)
	end
end

-- Redraws: shows the popup while you carry no Ankh, hides it otherwise.
function AnkhCue.Refresh()
	if not icon then
		return
	end
	local count = AnkhCue.Count()
	if count and count > 0 then
		AnkhCue.dismissed = nil
	end
	local want = mode ~= "live" or (Allowed() and not AnkhCue.dismissed and AnkhCue.Missing())
	if want then
		icon:SetIcon(Texture())
		icon:SetLabel(mode == "unlocked" and L["ankh"] or nil)
		if icon.SetCount then
			icon:SetCount("0")
		end
		icon:Glow(false)
		icon:Appear()
	elseif icon:IsShown() then
		if ns.InCombat() then
			icon:HideNow()
		else
			icon:Vanish()
		end
	end
end

-- Unlocked (true): shows it with a label so you can drag it.
function AnkhCue.SetUnlocked(unlocked)
	AnkhCue.Build()
	if not icon then
		return
	end
	mode = unlocked and "unlocked" or (mode == "unlocked" and "live" or mode)
	icon:SetMovable(unlocked and true or false, function(f)
		ns.Kit.SavePoint(ns.db.ankh, f, "point")
	end)
	icon.frame:EnableMouse(true) -- (for the right click; SetMovable turned it off)
	AnkhCue.Refresh()
end

-- A preview (true) or back to live (false/nil). Returns true while the preview is up.
function AnkhCue.Preview(on)
	AnkhCue.Build()
	if not icon then
		return false
	end
	if on then
		mode = "test"
	elseif mode == "test" then
		mode = "live"
	end
	AnkhCue.Refresh()
	return mode == "test"
end

-- Back to the default spot.
function AnkhCue.Reset()
	ns.db.ankh.point = nil
	AnkhCue.Place()
end

ns.OnReady(function()
	AnkhCue.Build()
end)

ns.On("PLAYER_ENTERING_WORLD", function()
	graceUntil = (ns.Now and ns.Now() or GetTime()) + 3
	if icon then
		AnkhCue.Refresh()
	end
end)

-- A fight starts: down at once.
ns.On("PLAYER_REGEN_DISABLED", function()
	if mode == "test" then
		mode = "live"
	end
	if icon then
		icon:HideNow()
	end
end)

for _, event in ipairs({ "PLAYER_REGEN_ENABLED", "BAG_UPDATE_DELAYED", "PLAYER_UNGHOST", "PLAYER_ALIVE",
	"SPELLS_CHANGED" }) do
	ns.On(event, function()
		if icon then
			AnkhCue.Refresh()
		end
	end)
end
