-- PanicProtocol: focus your tank again (2026-12-19: "tank not sticking after reload"). The game
-- clears your focus on every /reload and addons may not set it themselves, so as Restoration in
-- a group, when your focus is not the tank you last focused, his class icon pops up between
-- fights: one click focuses him again (a secure button, so it is your click that does it).
-- The healer's totems follow that tank's target either way (Matchup.TankUnit); this puts your
-- focus frame back. Right click: dismiss until the group changes. Movable with Unlock ("tank").
local _, ns = ...
local L = ns.L

local TankCue = {}
ns.TankCue = TankCue

local SIZE = 39 -- like the other popups
local DEFAULT_SPOT = { "CENTER", "CENTER", 96, 200 } -- right of the food popup
local FALLBACK_ICON = "Interface\\Icons\\Ability_Warrior_DefensiveStance"
local PARTY = { "party1", "party2", "party3", "party4" }

local icon, click
local mode = "live" -- live, test (preview), unlocked
local dismissed -- the tank's name you dismissed it for

local function Locked()
	return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false
end

local function Plain(fn, ...)
	local ok, a = ns.Try(fn, ...)
	if ok and not ns.IsSecret(a) then
		return a
	end
	return nil
end

-- The party unit of the tank you last focused, when he is in your party and not your focus now.
function TankCue.Missing()
	local name = ns.db and ns.db.hud.tankName
	if not name or ns.db.hud.focusTarget == false then
		return nil
	end
	if Plain(UnitExists, "focus") and Plain(UnitName, "focus") == name then
		return nil
	end
	for _, unit in ipairs(PARTY) do
		if Plain(UnitExists, unit) and Plain(UnitName, unit) == name then
			return unit
		end
	end
	return nil
end

-- True when the popup may show at all.
local function Allowed()
	if not (ns.db.enabled and ns.db.tank.enabled ~= false) or ns.InCombat() or Locked() then
		return false
	end
	if not (ns.Spec and ns.Spec.Resto()) then
		return false
	end
	local okD, dead = ns.Try(UnitIsDeadOrGhost, "player")
	return not (okD and dead == true)
end

-- The tank's class icon.
local function Texture(unit)
	local ok, _, classFile = ns.Try(UnitClass, unit)
	local c = ok and type(classFile) == "string" and not ns.IsSecret(classFile) and _G.CLASS_ICON_TCOORDS
		and _G.CLASS_ICON_TCOORDS[classFile]
	return c and "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES" or FALLBACK_ICON, c
end

-- Builds the popup and its click button once.
function TankCue.Build()
	if icon or not ns.db then
		return
	end
	icon = ns.NewIcon("PanicProtocolTank", SIZE)
	icon.noGCD = true
	click = CreateFrame("Button", "PanicProtocolTankClick", UIParent, "SecureActionButtonTemplate")
	click:RegisterForClicks("AnyUp", "AnyDown")
	click:SetFrameStrata("HIGH")
	click:SetFrameLevel(icon.frame:GetFrameLevel() + 20)
	local hl = click:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 0.9, 0.7, 0.12)
	click:SetAttribute("type1", "focus")
	click:SetAttribute("type2", "panicdismiss") -- (casts nothing)
	click:SetScript("OnEnter", function(self)
		local tip = _G.GameTooltip
		if not (tip and ns.db.tooltips ~= false) then
			return
		end
		tip:SetOwner(self, "ANCHOR_RIGHT")
		tip:SetText((L["Focus %s"]):format(ns.db.hud.tankName or "?"), 1, 0.82, 0)
		tip:AddLine(L["Your focus was cleared. Click to focus your tank again."], 1, 1, 1, true)
		tip:AddLine(L["Right click: dismiss."], 0.7, 0.7, 0.7, true)
		tip:Show()
	end)
	click:SetScript("OnLeave", ns.HideTip)
	click:HookScript("PostClick", function(_, button, down)
		if button == "RightButton" and not down then
			TankCue.Dismiss()
		end
	end)
	click:Hide()
	TankCue.Place()
	local since = 0
	local ticker = CreateFrame("Frame")
	ticker:SetScript("OnUpdate", function(_, dt)
		since = since + (dt or 0)
		if since >= 1 then
			since = 0
			local ok, err = pcall(TankCue.Refresh)
			if not ok then
				ns.Log("Error in tank popup: " .. tostring(err))
			end
		end
	end)
end

-- Puts it at its saved spot and size.
function TankCue.Place()
	if not icon then
		return
	end
	local f = icon.frame
	f:SetScale(ns.Scale and ns.Scale("tank") or 1)
	if not ns.Kit.RestorePoint(ns.db.tank, f, "point") then
		f:ClearAllPoints()
		f:SetPoint(DEFAULT_SPOT[1], UIParent, DEFAULT_SPOT[2], DEFAULT_SPOT[3], DEFAULT_SPOT[4])
	end
	TankCue.Sync()
end

-- Puts the click button over the popup, set to focus the tank (out of combat only).
function TankCue.Sync()
	if not click or Locked() then
		return
	end
	local f = icon.frame
	local x, y = f:GetCenter()
	if mode ~= "live" or not TankCue.unit or not f:IsShown() or not x then
		click:Hide()
		return
	end
	local k = (f:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
	click:ClearAllPoints()
	click:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * k, y * k)
	click:SetSize(SIZE * k, SIZE * k)
	click:SetAttribute("unit", TankCue.unit)
	click:Show()
end

-- Right click: quiet until you focus someone or the group changes.
function TankCue.Dismiss()
	dismissed = ns.db.hud.tankName
	ns.HideTip()
	TankCue.Refresh()
	if icon then
		icon:HideNow()
	end
end

-- Redraws: shows the popup while your tank is not your focus.
function TankCue.Refresh()
	if not icon then
		return
	end
	local unit
	if mode == "live" and Allowed() then
		unit = TankCue.Missing()
		if unit and dismissed == ns.db.hud.tankName then
			unit = nil
		end
	end
	TankCue.unit = unit
	if mode ~= "live" or unit then
		local tex, c = Texture(unit or "player")
		icon:SetIcon(tex)
		if c then
			icon.icon:SetTexCoord(c[1] + 0.012, c[2] - 0.012, c[3] + 0.012, c[4] - 0.012)
		else
			icon.icon:SetTexCoord(ns.ICON_CROP, 1 - ns.ICON_CROP, ns.ICON_CROP, 1 - ns.ICON_CROP)
		end
		icon:SetLabel(mode == "unlocked" and L["tank"] or nil)
		icon:Glow(false)
		icon:Appear()
	elseif icon:IsShown() then
		if ns.InCombat() or Locked() then
			icon:HideNow()
		else
			icon:Vanish()
		end
	end
	TankCue.Sync()
end

-- Unlocked (true): shows it with a label so you can drag it.
function TankCue.SetUnlocked(unlocked)
	TankCue.Build()
	if not icon then
		return
	end
	mode = unlocked and "unlocked" or (mode == "unlocked" and "live" or mode)
	icon:SetMovable(unlocked and true or false, function(f)
		ns.Kit.SavePoint(ns.db.tank, f, "point")
	end)
	TankCue.Refresh()
end

-- A preview (true) or back to live (false/nil). Returns true while the preview is up.
function TankCue.Preview(on)
	TankCue.Build()
	if not icon then
		return false
	end
	if on then
		mode = "test"
	elseif mode == "test" then
		mode = "live"
	end
	TankCue.Refresh()
	return mode == "test"
end

-- Back to the default spot.
function TankCue.Reset()
	ns.db.tank.point = nil
	TankCue.Place()
end

ns.OnReady(function()
	TankCue.Build()
end)

-- A fight starts: down at once.
ns.On("PLAYER_REGEN_DISABLED", function()
	if mode == "test" then
		mode = "live"
	end
	if icon then
		icon:HideNow()
	end
	if click and not Locked() then
		click:Hide()
	end
end)

for _, event in ipairs({ "PLAYER_REGEN_ENABLED", "PLAYER_FOCUS_CHANGED", "GROUP_ROSTER_UPDATE" }) do
	ns.On(event, function()
		if event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_FOCUS_CHANGED" then
			dismissed = nil
		end
		if icon then
			TankCue.Refresh()
		end
	end)
end
