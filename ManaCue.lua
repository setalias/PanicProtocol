-- PanicProtocol: low mana cue for healer mode (2026-12-12). A small Mana Tide Totem icon
-- with your mana percent that comes up in a fight when you drop below the threshold (default
-- 75% since 2026-12-16, was 35%). No glow or flashing, like the low health cue it sits beside.
-- Movable on its own (Unlock, drag "mana").
--
-- As Enhancement (asked 2026-12-23, after a Warrior fight ended with too little mana to heal) it
-- shows only in a fight with an enemy player, below its own line (default 30%).
--
-- Your mana is a secret value in combat on Forever, so nothing here compares it in Lua: the game
-- evaluates curves (UnitPowerPercent with a curve) and the results go straight into colors and
-- text. Above the threshold every piece's color has alpha 0, so it is invisible.
-- UNVERIFIED in game: that UnitPowerPercent takes a curve the way UnitHealthPercent does. If it
-- refuses, the cue stays hidden in fights and the log says so once.
--
-- Drink reminder (asked 2026-12-20: "when my mana is below 35% out of combat highlight my mana to
-- remind me to drink"): between fights, below the drink line (default 35%), a soft gold glow
-- breathes behind the cue. It shows even with "Also between fights" off, and goes quiet while you
-- eat or drink. Out of combat only, where your mana is a plain number.
local _, ns = ...
local L = ns.L

local ManaCue = {}
ns.ManaCue = ManaCue

local FONT = "Fonts\\FRIZQT__.TTF"
local DEFAULT_SPOT = { "CENTER", "CENTER", -48, 102 } -- left of the low health cue
local FALLBACK_ICON = "Interface\\Icons\\Spell_Frost_SummonWaterElemental" -- Mana Tide Totem
local MANA = 0 -- the power type
local BLUE = { 0.45, 0.78, 1 }
local GREEN = { 0.45, 1, 0.45 }
local RED = { 1, 0.45, 0.4 }

-- ------------------------------------------------------------- mana per second
-- Next to the cue: how fast your mana goes up or down (asked 2026-12-17: "so I can see how I'm
-- managing"). When your mana is readable it is measured over the last few seconds. When the game
-- hides it (fights, often dungeons) it is worked out: your regen (GetPowerRegen) minus the cost
-- of the spells you finished in the last 4 s. UNVERIFIED in game: that GetPowerRegen and the
-- spell cost tables read plainly in a fight. Mana Spring and Water Shield returns are not in the
-- worked-out number.
local MEASURE = 4 -- seconds of readings for the measured rate (asked 2026-12-17: "4 second window")
local SPEND = 4 -- seconds of casts for the worked-out rate (same window)
local FIVE_SECOND_RULE = 5
local readings = {} -- { t, mana } while readable
local spent = {} -- { t, cost } of your finished casts
local costs = {} -- spell ID -> mana cost, learned while readable
local lastSpend = -100

local function Plain(v)
	return type(v) == "number" and not ns.IsSecret(v) and v or nil
end

-- A spell's mana cost, or nil.
local function Cost(id)
	local get = C_Spell and C_Spell.GetSpellPowerCost
	if type(get) == "function" and Plain(id) then
		local ok, list = pcall(get, id)
		if ok and type(list) == "table" and not ns.IsSecret(list) then
			for _, c in ipairs(list) do
				local okT, kind = pcall(function()
					return c.type
				end)
				local okC, cost = pcall(function()
					return c.cost
				end)
				if okT and okC and Plain(kind) == MANA and Plain(cost) then
					costs[id] = cost
					return cost
				end
			end
		end
	end
	return costs[id]
end

ManaCue.Cost = Cost

-- You finished a cast: count its cost.
function ManaCue.Spent(id)
	local cost = Cost(id)
	if cost and cost > 0 then
		spent[#spent + 1] = { t = ns.Now(), cost = cost }
		lastSpend = ns.Now()
	end
end

-- Keeps a plain mana reading (or forgets the readings once mana turns secret).
local function Remember(mana)
	local now = ns.Now()
	if not mana then
		readings = {}
		return
	end
	readings[#readings + 1] = { t = now, mana = mana }
	while #readings > 1 and now - readings[1].t > MEASURE do
		table.remove(readings, 1)
	end
end

-- Mana per second: measured when it can be, else worked out. Returns the rate or nil.
function ManaCue.Rate()
	local now = ns.Now()
	while #spent > 0 and now - spent[1].t > SPEND do
		table.remove(spent, 1)
	end
	local first, last = readings[1], readings[#readings]
	if first and last and last.t - first.t >= 2 then
		return (last.mana - first.mana) / (last.t - first.t)
	end
	local regen
	local get = _G.GetPowerRegen
	if type(get) == "function" then
		local ok, base, casting = pcall(get)
		if ok then
			regen = (now - lastSpend < FIVE_SECOND_RULE) and Plain(casting) or Plain(base)
		end
	end
	local cost = 0
	for _, s in ipairs(spent) do
		cost = cost + s.cost
	end
	if not regen and cost == 0 then
		return nil
	end
	return (regen or 0) - cost / SPEND
end

-- "+12/s" or "-85/s".
local function RateLabel(rate)
	local n = math.floor(math.abs(rate) + 0.5)
	return (rate < -0.5 and "-" or "+") .. n .. "/s"
end

local f, icon, text, rateText, glow, glowLoop
local curves, builtFor
local mode = "live" -- live, test (preview), unlocked
local previewPct = 0.22

local function C(r, g, b, a)
	return _G.CreateColor and _G.CreateColor(r, g, b, a) or { r = r, g = g, b = b, a = a }
end

-- Builds the game curves for the threshold (fraction 0..1): sharp linear edges, like the low
-- health cue (Step curves misbehaved there).
local function Curves(threshold)
	local CU = _G.C_CurveUtil
	if not (CU and type(CU.CreateColorCurve) == "function" and type(CU.CreateCurve) == "function") then
		return nil
	end
	local function Edge(r, g, b)
		local c = CU.CreateColorCurve()
		c:AddPoint(0, C(r, g, b, 1))
		c:AddPoint(math.max(0.001, threshold - 0.001), C(r, g, b, 1))
		c:AddPoint(threshold, C(r, g, b, 0))
		c:AddPoint(1, C(r, g, b, 0))
		return c
	end
	local out = { show = Edge(1, 1, 1), textColor = Edge(BLUE[1], BLUE[2], BLUE[3]),
		up = Edge(GREEN[1], GREEN[2], GREEN[3]), down = Edge(RED[1], RED[2], RED[3]) }
	out.pct = CU.CreateCurve()
	out.pct:AddPoint(0, 0)
	out.pct:AddPoint(1, 100)
	return out
end

-- The full cue (always there, with the drink reminder): Restoration, and a Paladin (asked
-- 2026-12-24: "a mana warning like we have").
local function Full()
	return ns.IsPaladin() or ns.Spec.Resto()
end

local function Threshold()
	local at = Full() and (ns.db.mana.threshold or 99) or (ns.db.mana.pvpThreshold or 30)
	return math.max(0.05, math.min(0.99, at / 100))
end

-- Does the cue apply right now? Always as Restoration; as Enhancement only while an enemy player
-- is in your fight.
local function Wanted()
	if Full() then
		return true
	end
	return ns.db.mana.pvp ~= false and ns.InCombat() and ns.Matchup.PlayerInFight()
end

-- Reads a curve at your mana (a secret in combat; only handed on to the game).
local function Eval(curve)
	local fn = _G.UnitPowerPercent
	if not curve or type(fn) ~= "function" then
		return nil
	end
	local ok, v = pcall(fn, "player", MANA, true, curve)
	if not ok and not ManaCue.warned then
		ManaCue.warned = true
		ns.Log("Mana cue: the game refused the mana curve: " .. tostring(v))
	end
	return ok and v or nil
end

-- Applies a curve's color to a texture or font string. Returns the alpha (a secret in combat).
local function Paint(region, color)
	if not color then
		return nil
	end
	local ok, r, g, b, a = pcall(color.GetRGBA, color)
	if not ok then
		return nil
	end
	local set = region.SetTextColor or region.SetVertexColor
	local done, err = pcall(set, region, r, g, b, a)
	if not done and not ManaCue.warned then
		ManaCue.warned = true
		ns.Log("Mana cue: color refused: " .. tostring(err))
	end
	return a
end

-- Builds the frame once.
function ManaCue.Build()
	if f or not ns.db then
		return
	end
	local size = ns.db.mana.size or 40
	f = CreateFrame("Frame", "PanicProtocolMana", UIParent)
	f:SetSize(size, size)
	f:SetFrameStrata("MEDIUM")
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:SetAlpha(0)
	-- The drink glow: the same warm gold halo as the HUD's, behind the icon, slow breathing.
	glow = f:CreateTexture(nil, "BACKGROUND")
	glow:SetTexture("Interface\\AddOns\\PanicProtocol\\media\\glow.tga")
	glow:SetPoint("CENTER")
	glow:SetSize(size * 1.7, size * 1.7)
	glow:SetVertexColor(1, 0.82, 0.43)
	glow:SetBlendMode("BLEND")
	glow:SetAlpha(0)
	glowLoop = f:CreateAnimationGroup()
	glowLoop:SetLooping("BOUNCE")
	local breathe = glowLoop:CreateAnimation("Alpha")
	breathe:SetTarget(glow)
	breathe:SetFromAlpha(0.3)
	breathe:SetToAlpha(0.6)
	breathe:SetDuration(1.3)
	breathe:SetSmoothing("IN_OUT")
	icon = f:CreateTexture(nil, "ARTWORK")
	icon:SetAllPoints()
	local crop = ns.ICON_CROP or 4 / 64
	icon:SetTexCoord(crop, 1 - crop, crop, 1 - crop)
	text = f:CreateFontString(nil, "OVERLAY")
	text:SetFont(FONT, math.max(11, math.floor(size * 0.36)), "OUTLINE")
	text:SetPoint("TOP", f, "BOTTOM", 0, -2)
	text:SetShadowColor(0, 0, 0, 1)
	text:SetShadowOffset(1, -1)
	text:SetTextColor(BLUE[1], BLUE[2], BLUE[3], 0)
	rateText = f:CreateFontString(nil, "OVERLAY")
	rateText:SetFont(FONT, math.max(11, math.floor(size * 0.36)), "OUTLINE")
	rateText:SetPoint("LEFT", f, "RIGHT", 4, 0)
	rateText:SetShadowColor(0, 0, 0, 1)
	rateText:SetShadowOffset(1, -1)
	rateText:SetTextColor(GREEN[1], GREEN[2], GREEN[3], 0)
	f.label = f:CreateFontString(nil, "OVERLAY")
	f.label:SetFont(FONT, 10, "OUTLINE")
	f.label:SetPoint("BOTTOM", f, "TOP", 0, 4)
	f.label:SetTextColor(1, 0.82, 0)
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		ns.Snap(self)
		ns.Kit.SavePoint(ns.db.mana, self, "point")
	end)
	local since = 0
	f:SetScript("OnUpdate", function(_, dt)
		since = since + (dt or 0)
		if since >= 0.1 then
			since = 0
			ManaCue.Refresh()
		end
	end)
	ManaCue.Place()
end

-- Puts it at its saved spot and size.
function ManaCue.Place()
	if not f then
		return
	end
	if not ns.Kit.RestorePoint(ns.db.mana, f, "point") then
		f:ClearAllPoints()
		f:SetPoint(DEFAULT_SPOT[1], UIParent, DEFAULT_SPOT[2], DEFAULT_SPOT[3], DEFAULT_SPOT[4])
	end
	f:SetScale(ns.Scale and ns.Scale("mana") or 1)
end

-- Mana Tide Totem's own art when you have it, else its classic icon.
local function Art()
	local ok, tex = ns.Try(C_Spell and C_Spell.GetSpellTexture, ns.Loc("Mana Tide Totem"))
	return ok and (type(tex) == "number" or type(tex) == "string") and not ns.IsSecret(tex) and tex or FALLBACK_ICON
end

-- The rate text: shown (with alpha a, a secret in combat) or hidden.
local function ShowRate(rate, color)
	if not rate or ns.db.mana.rate == false then
		rateText:SetText("")
		ManaCue.rateLabel = nil
		return
	end
	rateText:SetText(RateLabel(rate))
	ManaCue.rateLabel = RateLabel(rate) -- (tests look)
	if color then
		Paint(rateText, color)
	else
		local c = rate < -0.5 and RED or GREEN
		rateText:SetTextColor(c[1], c[2], c[3], 1)
	end
end

-- Shows the cue with a plain percent (previews, and out of combat where mana is readable).
local function ShowPlain(pct, rate)
	f:SetAlpha(1)
	icon:SetVertexColor(1, 1, 1, 1)
	text:SetText(math.floor(pct * 100 + 0.5) .. "%")
	text:SetTextColor(BLUE[1], BLUE[2], BLUE[3], 1)
	ShowRate(rate)
	ManaCue.shown = true -- (tests look)
end

-- The drink glow on or off.
local function Glow(on)
	on = on and true or false
	if ManaCue.drinkGlow == on then
		return
	end
	ManaCue.drinkGlow = on -- (tests look)
	if on then
		glow:SetAlpha(0.45)
		glowLoop:Play()
	else
		glowLoop:Stop()
		glow:SetAlpha(0)
	end
end

local function HidePlain()
	f:SetAlpha(0)
	ManaCue.shown = false
	Glow(false)
end

-- Below the drink line between fights, and not already eating or drinking?
local function Thirsty(pct)
	local at = ns.db.mana.drinkAt or 35
	if at <= 0 or ns.InCombat() or pct >= at / 100 then
		return false
	end
	local eating = ns.FoodCue and ns.FoodCue.Eating and ns.FoodCue.Eating()
	return not (type(eating) == "table" and #eating > 0)
end

-- Redraws from your mana. Called ten times a second.
function ManaCue.Refresh()
	if not f then
		return
	end
	local db = ns.db.mana
	icon:SetTexture(Art())
	if mode ~= "live" then
		ShowPlain(previewPct, -24)
		Glow(mode == "test" and previewPct < (ns.db.mana.drinkAt or 35) / 100)
		return
	end
	local ok, dead = ns.Try(UnitIsDeadOrGhost, "player")
	if not (ns.db.enabled and db.enabled and Wanted()) or (ok and dead == true) then
		HidePlain()
		return
	end
	local th = Threshold()
	-- Your mana as a plain number when the game allows it (out of combat).
	local okP, mp = ns.Try(UnitPower, "player", MANA)
	local okM, mpMax = ns.Try(UnitPowerMax, "player", MANA)
	if okP and okM and type(mp) == "number" and type(mpMax) == "number" and not ns.IsSecret(mp)
		and not ns.IsSecret(mpMax) and mpMax > 0 then
		Remember(mp)
		local pct = mp / mpMax
		local thirsty = Thirsty(pct)
		if (pct >= th and not thirsty) or (not ns.InCombat() and not db.outOfCombat and not thirsty) then
			HidePlain()
		else
			ShowPlain(pct, ManaCue.Rate())
			Glow(thirsty)
		end
		return
	end
	Glow(false)
	if not ns.InCombat() and not db.outOfCombat then
		HidePlain()
		return
	end
	Remember(nil)
	if builtFor ~= th then
		curves, builtFor = Curves(th), th
	end
	local show = curves and Eval(curves.show)
	if not show then
		HidePlain() -- no curves on this client, or the game refused: nothing safe to show
		return
	end
	f:SetAlpha(1)
	ManaCue.shown = nil -- only the game knows
	Paint(icon, show)
	Paint(text, Eval(curves.textColor))
	local pct = Eval(curves.pct)
	if pct == nil or not pcall(text.SetFormattedText, text, "%.0f%%", pct) then
		text:SetText("")
	end
	local rate = ManaCue.Rate()
	ShowRate(rate, rate and Eval(rate < -0.5 and curves.down or curves.up))
end

-- Unlocked (true): shows it at full strength with a "mana" label so you can drag it. As
-- Enhancement only while its PvP warning is on.
function ManaCue.SetUnlocked(unlocked)
	ManaCue.Build()
	if not f then
		return
	end
	unlocked = unlocked and (Full() or ns.db.mana.pvp ~= false) and true or false
	mode = unlocked and "unlocked" or "live"
	f:EnableMouse(unlocked)
	if unlocked then
		f:RegisterForDrag("LeftButton")
	end
	f.label:SetText(unlocked and L["mana"] or "")
	previewPct = 0.22
	ManaCue.Refresh()
end

-- A preview at pct (0..1), or back to live (nil).
function ManaCue.Preview(pct)
	ManaCue.Build()
	if not f then
		return
	end
	if pct then
		mode, previewPct = "test", pct
	elseif mode == "test" then
		mode = "live"
	end
	ManaCue.Refresh()
end

-- New threshold or size: rebuild curves, resize.
function ManaCue.Apply()
	builtFor = nil
	if f then
		local size = ns.db.mana.size or 40
		f:SetSize(size, size)
		glow:SetSize(size * 1.7, size * 1.7)
		text:SetFont(FONT, math.max(11, math.floor(size * 0.36)), "OUTLINE")
		rateText:SetFont(FONT, math.max(11, math.floor(size * 0.36)), "OUTLINE")
		ManaCue.Place()
		ManaCue.Refresh()
	end
end

-- Back to the default spot.
function ManaCue.Reset()
	ns.db.mana.point = nil
	ManaCue.Place()
end

ns.OnAwakeReady(function()
	ManaCue.Build()
end)

ns.OnAwake("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, id)
	if unit == "player" then
		ManaCue.Spent(id)
	end
end)
