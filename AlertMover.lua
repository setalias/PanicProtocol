-- PanicProtocol: moves the game's own loss of control alert (the big "Stunned" / "Feared" bar the
-- game draws over the middle of your fight, LossOfControlFrame). Drag it with /panic unlock or the
-- Unlock button; size and hide on the General page. The game's frame is only moved and scaled,
-- never changed otherwise, and only out of combat.
local _, ns = ...
local L = ns.L

local AlertMover = {}
ns.AlertMover = AlertMover

local mover
local hooked = false
local home -- the game's own spot for the alert, read before the first move
local hiding = false -- true while our own SetAlpha(0) runs inside the hook
local hid, scaled = false, false -- we made it invisible / gave it a size of ours

local function Frame()
	return _G.LossOfControlFrame
end

local function Locked()
	return type(InCombatLockdown) == "function" and InCombatLockdown()
end

-- Keeps the alert invisible while "hide" is on (the game sets its alpha when it plays).
local function Hook(f)
	if hooked or type(hooksecurefunc) ~= "function" then
		return
	end
	hooked = true
	hooksecurefunc(f, "SetAlpha", function(self, a)
		-- The flag lives here, not on the game's frame: nothing of ours is written onto it.
		if ns.db and ns.db.alert.hide and a ~= 0 and not hiding then
			hiding = true
			self:SetAlpha(0)
			hiding = false
		end
	end)
	if f.HookScript then
		f:HookScript("OnShow", function(self)
			if ns.db and ns.db.alert.hide then
				self:SetAlpha(0)
			end
		end)
	end
end

-- Puts the alert in your spot at your size (out of combat only; it waits for the fight to end).
function AlertMover.Apply()
	local f = Frame()
	if not (f and ns.db) or Locked() then
		return
	end
	local a = ns.db.alert
	if a.hide then
		Hook(f)
	end
	if not home then
		local point, rel, relPoint, x, y = f:GetPoint(1)
		home = point and { point, rel or UIParent, relPoint or point, x or 0, y or 0 }
			or { "CENTER", UIParent, "CENTER", 0, 0 }
	end
	if a.move and type(a.point) == "table" and a.point[1] then
		f:ClearAllPoints()
		f:SetPoint(a.point[1], UIParent, a.point[2], a.point[3], a.point[4])
	elseif AlertMover.moved then
		f:ClearAllPoints()
		f:SetPoint(home[1], home[2], home[3], home[4], home[5])
	end
	AlertMover.moved = a.move and a.point ~= nil
	-- Size and visibility are only touched when a setting asks for it, or to undo what we did:
	-- left alone, the game's own fade keeps running as it would without the addon.
	local scale = a.scale or 1
	if scale ~= 1 or scaled then
		f:SetScale(scale)
		scaled = scale ~= 1
	end
	if a.hide then
		f:SetAlpha(0)
		hid = true
	elseif hid then
		f:SetAlpha(1)
		hid = false
	end
end

-- The dark box you drag while unlocked, the alert's size.
local function Mover()
	if mover then
		return mover
	end
	mover = CreateFrame("Frame", "PanicProtocolAlertMover", UIParent)
	mover:SetFrameStrata("DIALOG")
	mover:SetSize(256, 58)
	mover:SetMovable(true)
	mover:EnableMouse(true)
	mover:RegisterForDrag("LeftButton")
	mover:SetClampedToScreen(true)
	local bg = mover:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.02, 0.01, 0.05, 0.75)
	local text = mover:CreateFontString(nil, "OVERLAY")
	text:SetFont("Fonts\\FRIZQT__.TTF", 12, "OUTLINE")
	text:SetPoint("CENTER")
	text:SetText(L["stun alert"])
	text:SetTextColor(1, 0.82, 0)
	mover:SetScript("OnDragStart", function(self)
		self:StartMoving()
	end)
	mover:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		ns.Snap(self)
		ns.Kit.SavePoint(ns.db.alert, self, "point")
		ns.db.alert.move = true
		AlertMover.Apply()
	end)
	mover:Hide()
	return mover
end

-- Shows (true) the drag box where the alert sits, or hides it (false).
function AlertMover.SetUnlocked(unlocked)
	if not ns.db then
		return
	end
	local m = Mover()
	if not unlocked then
		m:Hide()
		return
	end
	m:ClearAllPoints()
	local p = ns.db.alert.point
	if type(p) == "table" and p[1] then
		m:SetPoint(p[1], UIParent, p[2], p[3], p[4])
	else
		local f = Frame()
		if f and f.GetCenter and f:GetCenter() then
			m:SetPoint("CENTER", f, "CENTER", 0, 0)
		else
			m:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
		end
	end
	m:SetScale(ns.db.alert.scale or 1)
	m:Show()
end

-- Back to the game's own spot and size.
function AlertMover.Reset()
	if not ns.db then
		return
	end
	ns.db.alert.point = nil
	ns.db.alert.scale = 1
	AlertMover.Apply()
	if mover and mover:IsShown() then
		AlertMover.SetUnlocked(true)
	end
end

ns.On("PLAYER_ENTERING_WORLD", AlertMover.Apply)
ns.On("PLAYER_REGEN_ENABLED", AlertMover.Apply)
ns.On("ADDON_LOADED", function(_, name)
	if name == "Blizzard_FrameXML" or name == ns.ADDON then
		AlertMover.Apply()
	end
end)
