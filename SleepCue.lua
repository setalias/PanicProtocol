-- PanicProtocol: sleeping bag popup on a Paladin (asked 2026-12-29: "add a warning to pally for
-- when my sleeping bag buff is about to expire. 5 minute out of combat and expired").
-- The Cozy Sleeping Bag gives Well-Rested: up to 3% more experience for 2 hours. The bag's icon
-- pops up between fights twice: with a countdown for the last 5 minutes, and glowing once the
-- buff is gone. Click it to use the bag. Right click dismisses the warning that is up: the
-- "gone" one still comes after a dismissed countdown.
--
-- Only while you carry the bag and still level (the buff is experience only). Quiet in cities
-- and inns unless asked, and while you lie on the bag. Movable with Unlock (drag "sleeping bag").
-- Item, buff and its length are from a player's own client (class probe 2026-12-28).
local _, ns = ...
local L = ns.L

local SleepCue = {}
ns.SleepCue = SleepCue

local SIZE = 39 -- like the aura, blessing and food popups
local DEFAULT_SPOT = { "CENTER", "CENTER", 96, 200 } -- right of the food popup
local BAG = 211527 -- Cozy Sleeping Bag (item)
local FALLBACK_ICON = 133662 -- its icon
local WELL_RESTED = 429959
local ON_THE_BAG = 1331671 -- "Resting": on you while you are at a sleeping bag
local WARN_LEFT = 5 * 60 -- seconds of the buff left when the countdown comes up
local MAX_LEVEL = 60 -- no more experience to gain

local icon, click
local mode = "live" -- live, test (preview), unlocked
local graceUntil = 0
local dismissed = nil -- the warning you sent away: "ending" or "gone"

local function Locked()
	return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false
end

-- Your buff with this spell ID: true and its end (GetTime, nil when it does not say), false when
-- it is readably not on you, nil when the game hides your buffs.
local function Buff(id)
	local UA = _G.C_UnitAuras
	if ns.InCombat() or not (UA and type(UA.GetAuraDataByIndex) == "function") then
		return nil
	end
	for i = 1, 40 do
		local ok, aura = pcall(UA.GetAuraDataByIndex, "player", i, "HELPFUL")
		if not ok or ns.IsSecret(aura) then
			return nil
		end
		if type(aura) ~= "table" then
			return false
		end
		local spell = aura.spellId
		if ns.IsSecret(spell) then
			return nil
		end
		if spell == id then
			local ends = ns.Num(aura.expirationTime)
			return true, ends and ends > 0 and ends or nil
		end
	end
	return false
end

-- True while you carry the bag.
local function HaveBag()
	local ok, n = ns.Try(C_Item and C_Item.GetItemCount, BAG)
	n = ok and ns.Num(n) or 0
	return n > 0
end

-- True when the popup may show at all (not counting the buff).
local function Allowed()
	local db = ns.db.sleep
	if not (ns.db.enabled and db.enabled and ns.IsPaladin()) or ns.InCombat() or Locked()
		or ns.Now() < graceUntil then
		return false
	end
	local okD, dead = ns.Try(UnitIsDeadOrGhost, "player")
	local okT, taxi = ns.Try(UnitOnTaxi, "player")
	if (okD and dead == true) or (okT and taxi == true) then
		return false
	end
	local okL, level = ns.Try(_G.UnitLevel, "player")
	level = okL and ns.Num(level)
	if level and level >= MAX_LEVEL then
		return false
	end
	if not db.resting then
		local okR, resting = ns.Try(_G.IsResting)
		if okR and resting == true then
			return false
		end
	end
	return HaveBag()
end

-- What to warn about now: "ending" and when the buff runs out, "gone", or nil.
function SleepCue.State()
	local up, ends = Buff(WELL_RESTED)
	if up == nil then
		return nil
	end
	if up == false then
		return "gone"
	end
	if ends and ends - ns.Now() <= WARN_LEFT then
		return "ending", ends
	end
	return "fine"
end

-- Builds the popup and its click button once (a Paladin only).
function SleepCue.Build()
	if icon or not ns.db or not ns.IsPaladin() then
		return
	end
	icon = ns.NewIcon("PanicProtocolSleep", SIZE)
	icon.noGCD = true
	click = CreateFrame("Button", "PanicProtocolSleepClick", UIParent, "SecureActionButtonTemplate")
	click:RegisterForClicks("AnyUp", "AnyDown")
	click:SetFrameStrata("HIGH")
	click:SetFrameLevel(icon.frame:GetFrameLevel() + 20)
	click:SetAttribute("type", "item")
	click:SetAttribute("item", "item:" .. BAG)
	click:SetAttribute("type2", "panicdismiss") -- (unknown type: a right click uses nothing)
	local hl = click:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 0.9, 0.7, 0.12)
	click:SetScript("OnEnter", function(self)
		local tip = _G.GameTooltip
		if not (tip and ns.TipsOn()) then
			return
		end
		tip:SetOwner(self, "ANCHOR_RIGHT")
		tip:SetText(SleepCue.want == "ending" and L["Sleeping bag buff is running out"]
			or L["Sleeping bag buff is gone"], 1, 0.82, 0)
		tip:AddLine(L["Click to use your sleeping bag."], 1, 1, 1, true)
		tip:AddLine(L["Right click: dismiss."], 0.7, 0.7, 0.7, true)
		tip:Show()
	end)
	click:SetScript("OnLeave", ns.HideTip)
	click:HookScript("PostClick", function(_, button, down)
		if button == "RightButton" and not down then
			SleepCue.Dismiss()
		end
	end)
	click:Hide()
	SleepCue.Place()
	local since = 0
	local ticker = CreateFrame("Frame")
	ticker:SetScript("OnUpdate", function(_, dt)
		since = since + (dt or 0)
		if since >= 0.5 then
			since = 0
			local ok, err = pcall(SleepCue.Refresh)
			if not ok then
				ns.Log("Error in sleeping bag popup: " .. tostring(err))
			end
		end
	end)
end

-- Puts it at its saved spot and size.
function SleepCue.Place()
	if not icon then
		return
	end
	local f = icon.frame
	f:SetScale(ns.Scale("sleep"))
	if not ns.Kit.RestorePoint(ns.db.sleep, f, "point") then
		f:ClearAllPoints()
		f:SetPoint(DEFAULT_SPOT[1], UIParent, DEFAULT_SPOT[2], DEFAULT_SPOT[3], DEFAULT_SPOT[4])
	end
	SleepCue.Sync()
end

-- Puts the click button over the popup (out of combat only).
function SleepCue.Sync()
	if not click or Locked() then
		return
	end
	local f = icon.frame
	local x, y = f:GetCenter()
	if mode ~= "live" or not SleepCue.want or not f:IsShown() or not x then
		click:Hide()
		return
	end
	local k = (f:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
	click:ClearAllPoints()
	click:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * k, y * k)
	click:SetSize(SIZE * k, SIZE * k)
	click:Show()
end

-- Right click: this warning stays away until the buff is renewed (or your next login).
function SleepCue.Dismiss()
	dismissed = SleepCue.want
	ns.HideTip()
	SleepCue.Refresh()
	if icon then
		icon:HideNow() -- (at once, no fade: you asked)
	end
end

-- Redraws: shows the popup when the buff is running out or gone, hides it otherwise.
function SleepCue.Refresh()
	if not icon then
		return
	end
	local want, ends
	if mode ~= "live" then
		want = "gone"
	elseif Allowed() then
		want, ends = SleepCue.State()
		if want == "fine" then
			want, dismissed = nil, nil
		elseif want and (want == dismissed or Buff(ON_THE_BAG)) then
			want = nil
		end
	end
	SleepCue.want = want
	if want then
		local ok, tex = ns.Try(C_Item and C_Item.GetItemIconByID, BAG)
		icon:SetIcon(ok and tex and not ns.IsSecret(tex) and tex or FALLBACK_ICON)
		icon:SetLabel(mode == "unlocked" and L["sleeping bag"] or nil)
		if want == "ending" then
			icon:SetTimer(ends - WARN_LEFT, WARN_LEFT)
		else
			icon:ClearTimer()
		end
		icon:Glow(want == "gone" and mode ~= "unlocked")
		icon:Appear()
	elseif icon:IsShown() then
		if ns.InCombat() or Locked() then
			icon:HideNow()
		else
			icon:Vanish()
		end
	end
	SleepCue.Sync()
end

-- Unlocked (true): shows it with a label so you can drag it.
function SleepCue.SetUnlocked(unlocked)
	SleepCue.Build()
	if not icon then
		return
	end
	mode = unlocked and "unlocked" or (mode == "unlocked" and "live" or mode)
	icon:SetMovable(unlocked and true or false, function(f)
		ns.Kit.SavePoint(ns.db.sleep, f, "point")
		SleepCue.Sync()
	end)
	SleepCue.Refresh()
end

-- A preview (true) or back to live (false/nil). Returns true while the preview is up.
function SleepCue.Preview(on)
	SleepCue.Build()
	if not icon then
		return false
	end
	if on then
		mode = "test"
	elseif mode == "test" then
		mode = "live"
	end
	SleepCue.Refresh()
	return mode == "test"
end

-- Back to the default spot.
function SleepCue.Reset()
	ns.db.sleep.point = nil
	SleepCue.Place()
end

ns.OnPaladinReady(SleepCue.Build)

ns.OnAwake("PLAYER_ENTERING_WORLD", function()
	graceUntil = ns.Now() + 3
	SleepCue.Refresh()
end)

-- A fight starts: down at once, before the game locks the click button.
ns.OnAwake("PLAYER_REGEN_DISABLED", function()
	if mode == "test" then
		mode = "live"
	end
	SleepCue.want = nil
	if icon then
		icon:HideNow()
		click:Hide()
	end
end)

for _, event in ipairs({ "PLAYER_REGEN_ENABLED", "PLAYER_UNGHOST", "PLAYER_ALIVE", "PLAYER_UPDATE_RESTING" }) do
	ns.OnAwake(event, SleepCue.Refresh)
end
