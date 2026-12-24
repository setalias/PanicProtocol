-- PanicProtocol: low health cue (2026-12-11). A small health symbol (a plus, asked 2026-12-20:
-- "something that looks like a health symbol"; was Lesser Healing Wave) with your
-- health percent that comes up when you drop below the threshold (default 50%): yellow at the
-- threshold, red below 25%. No glow or flashing (2026-12-11: "doesn't need to flash").
-- Movable on its own (Unlock, drag "health").
--
-- Your health is a secret value in combat on Forever, so nothing here compares it in Lua: the
-- game evaluates curves (UnitHealthPercent with a curve) and the results go straight into colors
-- and text. Above the threshold every piece's color has alpha 0, so it is invisible.
local _, ns = ...
local L = ns.L

local HealthCue = {}
ns.HealthCue = HealthCue

local FONT = "Fonts\\FRIZQT__.TTF"
local DEFAULT_SPOT = { "CENTER", "CENTER", 0, 102 } -- just under the shield popup
local HEALTH_ICON = 135769 -- Interface\\Icons\\Spell_ChargePositive: a plus sign (look UNVERIFIED in game)
local URGENT = 0.25 -- the second, faster beat below this

local f, icon, text, redText
local curves -- { show, textColor, redText, pct } built for the current threshold
local builtFor
local mode = "live" -- live, test (preview), unlocked
local previewPct = 0.32

local function C(r, g, b, a)
	return _G.CreateColor and _G.CreateColor(r, g, b, a) or { r = r, g = g, b = b, a = a }
end

-- A color curve over your health: the color with alpha 1 below x (0..1), alpha 0 at or above
-- it. Sharp linear edges, not a Step curve: a Step curve left the red beat up after healing
-- (2026-12-11). nil on a client without curves.
local function Edge(x, r, g, b)
	local CU = _G.C_CurveUtil
	if not (CU and type(CU.CreateColorCurve) == "function") then
		return nil
	end
	local c = CU.CreateColorCurve()
	c:AddPoint(0, C(r, g, b, 1))
	c:AddPoint(math.max(0.001, x - 0.001), C(r, g, b, 1))
	c:AddPoint(x, C(r, g, b, 0))
	c:AddPoint(1, C(r, g, b, 0))
	return c
end
HealthCue.Edge = Edge -- (the Paladin's rescue icons use the same edge)

-- Builds the game curves for the threshold (fraction 0..1).
local function Curves(threshold)
	local CU = _G.C_CurveUtil
	if not (CU and type(CU.CreateColorCurve) == "function" and type(CU.CreateCurve) == "function") then
		return nil
	end
	local out = {}
	-- White below the threshold, invisible at or above it (icon art).
	out.show = Edge(threshold, 1, 1, 1)
	-- Fixed colors, each with a sharp edge (a many-point color curve misbehaved in game).
	-- Gold text only between URGENT and the threshold (the red one takes over below).
	local lo = math.min(URGENT, threshold - 0.002)
	out.textColor = CU.CreateColorCurve()
	out.textColor:AddPoint(0, C(1, 0.85, 0.2, 0))
	out.textColor:AddPoint(math.max(0.0005, lo - 0.001), C(1, 0.85, 0.2, 0))
	out.textColor:AddPoint(lo, C(1, 0.85, 0.2, 1))
	out.textColor:AddPoint(threshold - 0.001, C(1, 0.85, 0.2, 1))
	out.textColor:AddPoint(threshold, C(1, 0.85, 0.2, 0))
	out.textColor:AddPoint(1, C(1, 0.85, 0.2, 0))
	out.redText = Edge(math.min(URGENT, threshold), 1, 0.2, 0.12)
	-- Percent for the text, 0..100.
	out.pct = CU.CreateCurve()
	out.pct:AddPoint(0, 0)
	out.pct:AddPoint(1, 100)
	return out
end

local function Threshold()
	return math.max(0.05, math.min(0.95, (ns.db.health.threshold or 50) / 100))
end

-- Reads a curve at your health (a secret in combat; only handed on to the game).
local function Eval(curve)
	if not curve or type(UnitHealthPercent) ~= "function" then
		return nil
	end
	local ok, v = pcall(UnitHealthPercent, "player", true, curve)
	return ok and v or nil
end
HealthCue.Eval = Eval

-- Applies a color (from a curve, or plain numbers for previews) to a texture or font string.
local function Paint(region, color, r, g, b, a)
	if color then
		local ok, cr, cg, cb, ca = pcall(color.GetRGBA, color)
		if ok then
			r, g, b, a = cr, cg, cb, ca
		end
	end
	if r == nil then
		return
	end
	local set = region.SetTextColor or region.SetVertexColor
	local ok, err = pcall(set, region, r, g, b, a)
	if not ok and not HealthCue.warned then
		HealthCue.warned = true
		ns.Log("Health cue: color refused: " .. tostring(err))
	end
	return a
end
HealthCue.Paint = Paint

-- Builds the frame once.
function HealthCue.Build()
	if f or not ns.db then
		return
	end
	local size = ns.db.health.size or 40
	f = CreateFrame("Frame", "PanicProtocolHealth", UIParent)
	f:SetSize(size, size)
	f:SetFrameStrata("MEDIUM")
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	icon = f:CreateTexture(nil, "ARTWORK")
	icon:SetAllPoints()
	local crop = ns.ICON_CROP or 4 / 64
	icon:SetTexCoord(crop, 1 - crop, crop, 1 - crop)
	text = f:CreateFontString(nil, "OVERLAY")
	text:SetFont(FONT, math.max(11, math.floor(size * 0.36)), "OUTLINE")
	text:SetPoint("TOP", f, "BOTTOM", 0, -2)
	text:SetShadowColor(0, 0, 0, 1)
	text:SetShadowOffset(1, -1)
	text:SetTextColor(1, 0.85, 0.2, 0)
	redText = f:CreateFontString(nil, "OVERLAY") -- the same number in red, in its place below 25%
	redText:SetFont(FONT, math.max(11, math.floor(size * 0.36)), "OUTLINE")
	redText:SetPoint("TOP", f, "BOTTOM", 0, -2)
	redText:SetTextColor(1, 0.2, 0.12, 0)
	f.label = f:CreateFontString(nil, "OVERLAY")
	f.label:SetFont(FONT, 10, "OUTLINE")
	f.label:SetPoint("BOTTOM", f, "TOP", 0, 4)
	f.label:SetTextColor(1, 0.82, 0)
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		ns.Snap(self)
		ns.Kit.SavePoint(ns.db.health, self, "point")
	end)
	local since = 0
	f:SetScript("OnUpdate", function(_, dt)
		since = since + (dt or 0)
		if since >= 0.1 then
			since = 0
			HealthCue.Refresh()
		end
	end)
	HealthCue.Place()
end

-- Puts it at its saved spot and size.
function HealthCue.Place()
	if not f then
		return
	end
	if not ns.Kit.RestorePoint(ns.db.health, f, "point") then
		f:ClearAllPoints()
		f:SetPoint(DEFAULT_SPOT[1], UIParent, DEFAULT_SPOT[2], DEFAULT_SPOT[3], DEFAULT_SPOT[4])
	end
	f:SetScale(ns.Scale and ns.Scale("health") or 1)
end

local function Art()
	return HEALTH_ICON
end

-- Plain colors for a preview at pct (0..1).
local function PreviewColors(pct)
	local th = Threshold()
	if pct >= th then
		return nil
	end
	if pct <= 0.2 then
		return 1, 0.12, 0.08
	end
	local mid = th * 0.6
	if pct <= mid then
		local k = (pct - 0.2) / math.max(0.01, mid - 0.2)
		return 1, 0.12 + k * 0.38, 0.08 + k * 0.02
	end
	local k = (pct - mid) / math.max(0.01, th - mid)
	return 1, 0.5 + k * 0.35, 0.1 + k * 0.1
end

-- Redraws from your health. Called ten times a second while shown.
function HealthCue.Refresh()
	if not f then
		return
	end
	local db = ns.db.health
	icon:SetTexture(Art())
	if mode ~= "live" then
		f:SetAlpha(1) -- a live reading may have hidden it
		local r, g, b = PreviewColors(previewPct)
		r, g, b = r or 1, g or 0.85, b or 0.2
		icon:SetVertexColor(1, 1, 1, 1)
		text:SetText(math.floor(previewPct * 100 + 0.5) .. "%")
		text:SetTextColor(r, g, b, 1)
		redText:SetText("")
		f:Show()
		return
	end
	local ok, dead = ns.Try(UnitIsDeadOrGhost, "player")
	if not (ns.db.enabled and db.enabled) or (ok and dead == true) then
		f:SetAlpha(0)
		return
	end
	local th = Threshold()
	-- Your health as a plain number when the game allows it (out of combat): then it is simple,
	-- and the cue is gone the moment you are back above the threshold.
	local okH, hp = ns.Try(UnitHealth, "player")
	local okM, hpMax = ns.Try(UnitHealthMax, "player")
	if okH and okM and type(hp) == "number" and type(hpMax) == "number" and not ns.IsSecret(hp)
		and not ns.IsSecret(hpMax) and hpMax > 0 then
		local pct = hp / hpMax
		HealthCue.plain = pct
		if pct >= th or not (ns.InCombat() or db.outOfCombat) then
			f:SetAlpha(0)
			HealthCue.iconAlpha = 0
			return
		end
		local r, g, b = PreviewColors(pct)
		f:SetAlpha(1)
		icon:SetVertexColor(1, 1, 1, 1)
		text:SetText(math.floor(pct * 100 + 0.5) .. "%")
		text:SetTextColor(r, g, b, 1)
		redText:SetText("")
		HealthCue.iconAlpha = 1
		return
	end
	HealthCue.plain = nil
	if not ns.InCombat() and not db.outOfCombat then
		f:SetAlpha(0)
		return
	end
	f:SetAlpha(1)
	if builtFor ~= th then
		curves, builtFor = Curves(th), th
	end
	if not curves then
		f:SetAlpha(0) -- this client has no curves: nothing safe to show
		return
	end
	HealthCue.iconAlpha = Paint(icon, Eval(curves.show)) -- (tests look; a secret in combat)
	Paint(text, Eval(curves.textColor))
	Paint(redText, Eval(curves.redText))
	local pct = Eval(curves.pct)
	for _, fs in ipairs({ text, redText }) do
		if pct == nil or not pcall(fs.SetFormattedText, fs, "%.0f%%", pct) then
			fs:SetText("")
		end
	end
end

-- Unlocked (true): shows it at full strength with a "health" label so you can drag it.
function HealthCue.SetUnlocked(unlocked)
	HealthCue.Build()
	if not f then
		return
	end
	mode = unlocked and "unlocked" or "live"
	f:EnableMouse(unlocked)
	if unlocked then
		f:RegisterForDrag("LeftButton")
	end
	f.label:SetText(unlocked and L["health"] or "")
	previewPct = 0.32
	HealthCue.Refresh()
end

-- A preview at pct (0..1), or back to live (nil).
function HealthCue.Preview(pct)
	HealthCue.Build()
	if not f then
		return
	end
	if pct then
		mode, previewPct = "test", pct
	elseif mode == "test" then
		mode = "live"
	end
	HealthCue.Refresh()
end

-- True while the cue is on screen for a preview or for dragging (tests).
function HealthCue.Previewing()
	return mode ~= "live"
end

-- New threshold or size: rebuild curves, resize.
function HealthCue.Apply()
	builtFor = nil
	if f then
		local size = ns.db.health.size or 40
		f:SetSize(size, size)
		text:SetFont(FONT, math.max(11, math.floor(size * 0.36)), "OUTLINE")
		redText:SetFont(FONT, math.max(11, math.floor(size * 0.36)), "OUTLINE")
		HealthCue.Place()
		HealthCue.Refresh()
	end
end

-- Back to the default spot.
function HealthCue.Reset()
	ns.db.health.point = nil
	HealthCue.Place()
end

-- Every supported class has it (the Paladin since 2026-12-24).
ns.OnAwakeReady(function()
	HealthCue.Build()
end)
