-- PanicProtocol on a Paladin (2026-12-24: "let's get panic protocol additions made for this
-- paladin", Retribution first for leveling, the tank pieces after). None of the Shaman's pieces
-- run here; this file has the Paladin's own:
--
--   seal      gone while your seal is up; a glowing click popup when you need one (in a fight,
--             or with an enemy targeted) and none is up
--   aura      no aura on (after a death or login): click to turn yours back on
--   blessing  no blessing of yours on you: click to bless yourself
--   strikes   Judgement, Holy Strike and Hammer of Justice in a row with their cooldowns; the
--             one to press next glows
--   (shared)  the low health and low mana cues, the same ones the Shaman has
--   rescue    Lay on Hands and Divine Protection beside the low health cue when your health is
--             low and they are ready
--
-- What the game lets an addon read in a fight decides how each works. Buffs and cooldown times
-- are secret in a fight, your own casts are not. So everything is read between fights (your
-- buffs, how long they last, how long cooldowns run) and carried through the fight by your
-- casts. Your health is secret too: the rescue icons are painted by the game through a curve,
-- like the low health cue. UNVERIFIED in a real fight on a Paladin as of this build.
local _, ns = ...
local L = ns.L

local Paladin = {}
ns.Paladin = Paladin

local SIZE = 39 -- like the Shaman's popups
local RESCUE_SIZE = 32
local SEAL_LASTS = 30 -- seconds, until the game tells us otherwise
local GRACE = 3 -- seconds of quiet after a loading screen

-- Default spots (CENTER of the screen). The low health cue sits at 0,102.
local SPOTS = {
	seal = { "CENTER", "CENTER", 0, 150 },
	aura = { "CENTER", "CENTER", -48, 200 },
	blessing = { "CENTER", "CENTER", 0, 200 },
	strip = { "CENTER", "CENTER", 0, -140 },
	rescue = { "CENTER", "CENTER", 56, 102 },
}

-- Our (English) spell names, in the order to offer one you have never cast.
local SEALS = { "Seal of Command", "Seal of Righteousness", "Seal of Fury", "Seal of the Crusader",
	"Seal of Justice", "Seal of Light", "Seal of Wisdom" }
local AURAS = { "Retribution Aura", "Devotion Aura", "Sanctity Aura", "Concentration Aura",
	"Fire Resistance Aura", "Frost Resistance Aura", "Shadow Resistance Aura" }
local BLESSINGS = { "Blessing of Might", "Blessing of Wisdom", "Blessing of Kings", "Blessing of Sanctuary",
	"Blessing of Salvation", "Blessing of Light" }
local GREATER = "Greater " -- a Greater Blessing counts as its plain one
local STRIP = { "Judgement", "Holy Strike", "Hammer of Justice" }
local PRESS = { "Judgement", "Holy Strike" } -- the ones that glow when ready, in this order
local RESCUE = { "Lay on Hands", "Divine Protection", "Divine Shield" }
-- Cooldowns in seconds until the game shows the real ones (talents shorten some).
local COOLDOWN = { ["Judgement"] = 10, ["Holy Strike"] = 10, ["Hammer of Justice"] = 60, ["Lay on Hands"] = 1200,
	["Divine Protection"] = 300, ["Divine Shield"] = 300 }
-- Icons for the preview when you do not know the spell yet (the classic client's files).
local FALLBACK_ICON = { seal = 132325, aura = 135893, blessing = 135906, ["Judgement"] = 135959,
	["Holy Strike"] = 626003, ["Hammer of Justice"] = 135963, ["Lay on Hands"] = 135928,
	["Divine Protection"] = 135954 }
Paladin.KINDS = { seal = SEALS, aura = AURAS, blessing = BLESSINGS }
Paladin.STRIP, Paladin.RESCUE = STRIP, RESCUE

local KIND = {} -- spell name -> "seal", "aura" or "blessing"
for kind, list in pairs(Paladin.KINDS) do
	for _, name in ipairs(list) do
		KIND[name] = kind
	end
end

local mode = "live" -- live, test (preview), unlocked
local built = false
local graceUntil = 0
local up = {} -- kind -> { name, start, duration, expires } for the buff you have (expires nil: no end)
local readOK = false -- the last look at your buffs worked
local cd = {} -- spell name -> { start, duration } while it cools down
local popups = {} -- seal, aura, blessing
local strip = { icons = {}, order = {} }
local rescue = { art = {} }

local function Now()
	return ns.Now and ns.Now() or GetTime()
end

local function Locked()
	return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false
end

local function DB(key)
	return ns.db.paladin[key]
end

-- True when you know the spell.
local function Known(name)
	return ns.Spells.Info(name) ~= nil
end
Paladin.Known = Known

-- The spell's icon, or the question mark.
local function Texture(name, kind)
	local info = name and ns.Spells.Info(name)
	local icon = info and info.iconID
	if icon ~= nil and not ns.IsSecret(icon) then
		return icon
	end
	return FALLBACK_ICON[name or ""] or FALLBACK_ICON[kind or ""] or 134400
end

-- Size for one piece: the overall size times its own.
local function Scale(key)
	return (ns.db.scale or 1) * (DB(key).scale or 1)
end

-- Puts a frame at its saved spot or its default one.
local function PlaceFrame(f, key)
	f:SetScale(Scale(key))
	if not ns.Kit.RestorePoint(DB(key), f, "point") then
		local s = SPOTS[key]
		f:ClearAllPoints()
		f:SetPoint(s[1], UIParent, s[2], s[3], s[4])
	end
end

-- True when the cues may show at all: turned on, alive, not on a flight path, not just loaded in.
local function Allowed()
	if not ns.db.enabled or Now() < graceUntil then
		return false
	end
	local okD, dead = ns.Try(UnitIsDeadOrGhost, "player")
	local okT, taxi = ns.Try(UnitOnTaxi, "player")
	return not ((okD and dead == true) or (okT and taxi == true))
end

-- True with a living enemy targeted.
local function HostileTarget()
	local okE, exists = ns.Try(UnitExists, "target")
	local okA, attack = ns.Try(UnitCanAttack, "player", "target")
	local okD, dead = ns.Try(UnitIsDead, "target")
	return okE and exists == true and okA and attack == true and not (okD and dead == true)
end

-- ------------------------------------------------------------------- what you have up

-- The buff of a kind you have now, or nil (also nil once its time ran out).
local function Up(kind)
	local b = up[kind]
	if b and b.expires and Now() >= b.expires then
		return nil
	end
	return b
end
Paladin.Up = Up

-- Looks at your buffs (between fights only) and notes your seal, aura and blessing.
local function ReadAuras()
	local A, S = C_UnitAuras, C_Secrets
	if not (A and type(A.GetAuraDataByIndex) == "function") then
		return
	end
	local okS, secret = ns.Try(S and S.ShouldAurasBeSecret)
	if okS and secret == true then
		return -- (right after a fight the game still hides them: keep what we know)
	end
	local found = {}
	for i = 1, 40 do
		local ok, aura = pcall(A.GetAuraDataByIndex, "player", i, "HELPFUL")
		if not ok then
			return
		end
		if type(aura) ~= "table" then
			break
		end
		local name, duration, expires, mine = aura.name, aura.duration, aura.expirationTime,
			aura.isFromPlayerOrPlayerPet
		if ns.IsSecret(name) or ns.IsSecret(duration) or ns.IsSecret(expires) or ns.IsSecret(mine) then
			return
		end
		if type(name) == "string" then
			name = ns.Eng(name)
			if name:sub(1, #GREATER) == GREATER then
				name = name:sub(#GREATER + 1)
			end
			local kind = KIND[name]
			-- Your own blessing is the one you keep up; another Paladin's is theirs.
			if kind and (kind ~= "blessing" or mine == true) then
				local lasts = type(duration) == "number" and duration > 0 and duration or nil
				local ends = lasts and type(expires) == "number" and expires > 0 and expires or nil
				found[kind] = { name = name, duration = lasts, expires = ends, start = ends and (ends - lasts) or nil }
				if lasts and kind == "seal" then
					ns.db.paladin.durations[name] = lasts
				end
			end
		end
	end
	up, readOK = found, true
end

-- Reads the cooldowns of the strip and rescue spells (between fights only): the truth replaces
-- what your casts started, and each spell's real length is learned for the next fight.
local function ReadCooldowns()
	local get = C_Spell and C_Spell.GetSpellCooldown
	if type(get) ~= "function" then
		return
	end
	for name in pairs(COOLDOWN) do
		local info = ns.Spells.Info(name)
		local id = info and ns.Num(info.spellID)
		local ok, c = ns.Try(get, id)
		if id and ok and type(c) == "table" then
			local start, duration = c.startTime, c.duration
			if type(start) == "number" and type(duration) == "number" and not ns.IsSecret(start)
				and not ns.IsSecret(duration) then
				if duration > 2 then -- (shorter is the global cooldown)
					cd[name] = { start = start, duration = duration }
					ns.db.paladin.cooldowns[name] = duration
				elseif duration == 0 then
					cd[name] = nil
				end
			end
		end
	end
end

-- True when the spell is off cooldown as far as we know.
local function Ready(name)
	local c = cd[name]
	return not c or Now() >= c.start + c.duration
end
Paladin.Ready = Ready

-- One of your casts landed: the seal, aura, blessing or cooldown it starts.
local function OnCast(spellID)
	if spellID == nil or ns.IsSecret(spellID) or not (C_Spell and C_Spell.GetSpellName) then
		return
	end
	local ok, name = pcall(C_Spell.GetSpellName, spellID)
	if not ok or type(name) ~= "string" or ns.IsSecret(name) then
		return
	end
	name = ns.Eng(name)
	local now = Now()
	local kind = KIND[name]
	if kind then
		DB(kind).last = name
		if kind == "seal" then
			local lasts = ns.db.paladin.durations[name] or SEAL_LASTS
			up.seal = { name = name, start = now, duration = lasts, expires = now + lasts }
		elseif kind == "aura" then
			up.aura = { name = name }
		end
		-- (A blessing may have gone on someone else: the next look at your buffs tells.)
	end
	if COOLDOWN[name] then
		cd[name] = { start = now, duration = ns.db.paladin.cooldowns[name] or COOLDOWN[name] }
	end
end

-- The spell of a kind to offer: the one you cast last, else the first you know.
local function Want(kind)
	local last = DB(kind).last
	if last and KIND[last] == kind and Known(last) then
		return last
	end
	for _, name in ipairs(Paladin.KINDS[kind]) do
		if Known(name) then
			return name
		end
	end
	return nil
end
Paladin.Want = Want

-- ------------------------------------------------------------------- a click popup

local Popup = {}
Popup.__index = Popup

-- A popup icon with a click button over it. unit: who the click casts on (nil: the game decides).
local function NewPopup(key, label, unit)
	local p = setmetatable({ key = key, label = label, unit = unit }, Popup)
	p.icon = ns.NewIcon("PanicProtocolPaladin_" .. key, SIZE)
	p.icon:SetTip(function()
		return p.spell
	end)
	local click = CreateFrame("Button", "PanicProtocolPaladin_" .. key .. "Click", UIParent,
		"SecureActionButtonTemplate")
	click:RegisterForClicks("AnyUp", "AnyDown")
	click:SetFrameStrata("HIGH")
	click:SetFrameLevel(p.icon.frame:GetFrameLevel() + 20)
	local hl = click:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 0.9, 0.7, 0.12)
	click:SetScript("OnEnter", function(self)
		ns.ShowTip(self, p.armed or p.spell)
	end)
	click:SetScript("OnLeave", ns.HideTip)
	click:Hide()
	p.click = click
	popups[key] = p
	return p
end

function Popup:Place()
	PlaceFrame(self.icon.frame, self.key)
	self:Sync()
end

-- Puts the click button over the popup, set to cast what it shows. Between fights only: in a
-- fight the button holds what it was given when the fight began. arm: the spell to hold ready
-- for a fight that is starting, even while the popup is hidden.
function Popup:Sync(arm)
	if Locked() then
		return
	end
	local f = self.icon.frame
	local spell = arm or (f:IsShown() and self.spell) or nil
	local x, y = f:GetCenter()
	if mode == "unlocked" or not spell or not x then
		self.armed = nil
		self.click:Hide()
		return
	end
	local k = (f:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
	local sig = table.concat({ spell, x * k, y * k, k }, " ")
	if self.sig ~= sig then
		self.sig = sig
		self.click:ClearAllPoints()
		self.click:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * k, y * k)
		self.click:SetSize(SIZE * k, SIZE * k)
		self.click:SetAttribute("type", "spell")
		self.click:SetAttribute("spell", ns.Loc(spell))
		self.click:SetAttribute("unit", self.unit)
	end
	self.armed = spell
	self.click:Show()
end

-- Shows the popup for a spell. start, duration: a sweep for the time left (nil: none).
function Popup:Show(spell, glow, start, duration)
	local icon = self.icon
	self.spell = spell
	icon:SetIcon(Texture(spell, self.key))
	icon:SetLabel(mode == "unlocked" and self.label or nil)
	local timer = start and (start .. ":" .. duration) or nil
	if self.timer ~= timer then
		self.timer = timer
		icon:SetTimer(start, duration)
	end
	icon:Glow(glow and true or false)
	icon:Appear()
end

function Popup:Hide()
	local icon = self.icon
	self.spell = nil
	if icon:IsShown() then
		if ns.InCombat() or Locked() then
			icon:HideNow()
		else
			icon:Vanish()
		end
	end
end

function Popup:SetUnlocked(unlocked)
	self.icon:SetMovable(unlocked and true or false, function(f)
		ns.Kit.SavePoint(DB(self.key), f, "point")
		self:Sync()
	end)
end

-- ------------------------------------------------------------------- seal, aura, blessing

-- The seal: its time left while it is up in a fight, a glowing click popup when none is.
local function RefreshSeal(combat)
	local p, db = popups.seal, DB("seal")
	local want = Want("seal")
	if mode ~= "live" then
		p:Show(want or SEALS[2], mode == "test")
		return
	end
	if not (Allowed() and db.enabled and want) then
		p:Hide()
		return
	end
	local seal = Up("seal")
	Paladin.sealMissing = false
	if combat then
		if not seal then
			Paladin.sealMissing = true
			p:Show(p.armed or want, true) -- (in a fight the click casts what it was armed with)
		elseif db.timer and seal.start then
			p:Show(seal.name, false, seal.start, seal.duration)
		else
			p:Hide()
		end
	elseif not seal and readOK and HostileTarget() then
		p:Show(want, true) -- an enemy targeted and no seal: needed for the pull
	else
		p:Hide()
	end
end

-- Aura or blessing: a click popup between fights when you have none.
local function RefreshUpkeep(kind, combat)
	local p, db = popups[kind], DB(kind)
	local want = Want(kind)
	if mode ~= "live" then
		p:Show(want or Paladin.KINDS[kind][kind == "aura" and 2 or 1], mode == "test")
		return
	end
	if Allowed() and db.enabled and want and not combat and readOK and not Up(kind) then
		p:Show(want, true)
	else
		p:Hide()
	end
end

-- ------------------------------------------------------------------- the strikes row

-- Lays out one icon per strip spell you know (between fights).
local function LayoutStrip()
	if not strip.anchor or Locked() then
		return
	end
	local size = DB("strip").size or 36
	local gap = 4
	strip.order = {}
	for _, name in ipairs(STRIP) do
		local icon = strip.icons[name]
		if Known(name) or mode ~= "live" then
			if not icon then
				icon = ns.NewIcon("PanicProtocolPaladinStrip_" .. name:gsub("%s", ""), size)
				icon.frame:SetParent(strip.anchor)
				icon.frame:SetClampedToScreen(false)
				icon:SetTip(function()
					return name
				end)
				strip.icons[name] = icon
			end
			strip.order[#strip.order + 1] = name
		elseif icon then
			icon:HideNow()
		end
	end
	local n = math.max(1, #strip.order)
	strip.anchor:SetSize(n * size + (n - 1) * gap, size)
	for i, name in ipairs(strip.order) do
		local f = strip.icons[name].frame
		f:ClearAllPoints()
		f:SetPoint("LEFT", strip.anchor, "LEFT", (i - 1) * (size + gap), 0)
	end
end

-- The spell to press next: the first of PRESS that is ready (Judgement needs a seal up).
local function NextPress()
	for _, name in ipairs(PRESS) do
		if Known(name) and Ready(name) and (name ~= "Judgement" or Up("seal")) then
			return name
		end
	end
	return nil
end
Paladin.NextPress = NextPress

local function RefreshStrip(combat)
	local anchor, db = strip.anchor, DB("strip")
	local show = mode ~= "live" or (Allowed() and db.enabled and combat)
	anchor.label:SetText(mode == "unlocked" and L["strikes"] or "")
	if not show then
		for _, icon in pairs(strip.icons) do
			if icon:IsShown() then
				icon:HideNow()
			end
		end
		strip.next = nil
		return
	end
	local now = Now()
	local nextUp
	if mode == "live" then
		-- One glow at a time: a missing seal comes first.
		nextUp = db.glow and not Paladin.sealMissing and NextPress() or nil
	elseif mode == "test" then
		nextUp = STRIP[1]
	end
	strip.next = nextUp
	for i, name in ipairs(strip.order) do
		local icon = strip.icons[name]
		local c = cd[name]
		if mode ~= "live" then -- the second one mid cooldown, to show how that looks
			if i == 2 then
				strip.fake = strip.fake or { start = now - 3, duration = 10 }
			end
			c = i == 2 and strip.fake or nil
		end
		local cooling = c and now < c.start + c.duration
		icon:SetIcon(Texture(name))
		local timer = cooling and (c.start .. ":" .. c.duration) or nil
		if icon.paladinTimer ~= timer then
			icon.paladinTimer = timer
			icon:SetTimer(cooling and c.start or nil, cooling and c.duration or nil)
		end
		icon.icon:SetDesaturated(cooling and true or false)
		icon:Glow(name == nextUp)
		icon:Appear()
	end
end

-- ------------------------------------------------------------------- rescue

local function RescueThreshold()
	return math.max(0.05, math.min(0.95, (DB("rescue").threshold or 35) / 100))
end

-- Lay on Hands and Divine Protection beside the low health cue: there while your health is
-- under the line in a fight and the spell is ready. The game paints them from your health.
local function RefreshRescue(combat)
	local f, db = rescue.frame, DB("rescue")
	f.label:SetText(mode == "unlocked" and L["rescue"] or "")
	local slot = 0
	local live = mode == "live"
	local show = not live or (Allowed() and db.enabled and combat)
	local th = RescueThreshold()
	if rescue.builtFor ~= th then
		rescue.curve, rescue.builtFor = ns.HealthCue.Edge(th, 1, 1, 1), th
	end
	-- Your health as a plain number when the game allows it, else through the curve.
	local okH, hp = ns.Try(UnitHealth, "player")
	local okM, hpMax = ns.Try(UnitHealthMax, "player")
	local plain
	if okH and okM and type(hp) == "number" and type(hpMax) == "number" and not ns.IsSecret(hp)
		and not ns.IsSecret(hpMax) and hpMax > 0 then
		plain = hp / hpMax
	end
	rescue.shown = {}
	for _, name in ipairs(RESCUE) do
		local tex = rescue.art[name]
		local known = Known(name) or (not live and name ~= "Divine Shield")
		if show and known and (not live or Ready(name)) then
			tex:ClearAllPoints()
			tex:SetPoint("LEFT", f, "LEFT", slot * (RESCUE_SIZE + 4), 0)
			slot = slot + 1
			tex:SetTexture(Texture(name))
			if not live then
				tex:SetVertexColor(1, 1, 1, 1)
			elseif plain then
				tex:SetVertexColor(1, 1, 1, plain < th and 1 or 0)
			elseif rescue.curve then
				ns.HealthCue.Paint(tex, ns.HealthCue.Eval(rescue.curve))
			else
				tex:SetVertexColor(1, 1, 1, 0) -- no curves on this client: nothing safe to show
			end
			tex:Show()
			rescue.shown[#rescue.shown + 1] = name
		else
			tex:Hide()
		end
	end
	f:SetAlpha((slot > 0 or mode == "unlocked") and 1 or 0)
end

-- ------------------------------------------------------------------- build, refresh

-- Builds every piece once (between fights: there are click buttons).
function Paladin.Build()
	if built or not ns.db or Locked() then
		return
	end
	built = true
	graceUntil = Now() + GRACE
	NewPopup("seal", L["seal"])
	NewPopup("aura", L["aura"])
	NewPopup("blessing", L["blessing"], "player")

	local anchor = CreateFrame("Frame", "PanicProtocolPaladinStrip", UIParent)
	anchor:SetFrameStrata("MEDIUM")
	anchor:SetClampedToScreen(true)
	anchor:SetMovable(true)
	anchor.label = anchor:CreateFontString(nil, "OVERLAY")
	anchor.label:SetFont("Fonts\\FRIZQT__.TTF", 10, "OUTLINE")
	anchor.label:SetPoint("BOTTOM", anchor, "TOP", 0, 4)
	anchor.label:SetTextColor(1, 0.82, 0)
	anchor:SetScript("OnDragStart", anchor.StartMoving)
	anchor:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		ns.Snap(self)
		ns.Kit.SavePoint(DB("strip"), self, "point")
	end)
	strip.anchor = anchor

	local f = CreateFrame("Frame", "PanicProtocolRescue", UIParent)
	f:SetSize(RESCUE_SIZE * 2 + 4, RESCUE_SIZE)
	f:SetFrameStrata("MEDIUM")
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f.label = f:CreateFontString(nil, "OVERLAY")
	f.label:SetFont("Fonts\\FRIZQT__.TTF", 10, "OUTLINE")
	f.label:SetPoint("BOTTOM", f, "TOP", 0, 4)
	f.label:SetTextColor(1, 0.82, 0)
	local crop = ns.ICON_CROP or 4 / 64
	for _, name in ipairs(RESCUE) do
		local tex = f:CreateTexture(nil, "ARTWORK")
		tex:SetSize(RESCUE_SIZE, RESCUE_SIZE)
		tex:SetTexCoord(crop, 1 - crop, crop, 1 - crop)
		tex:Hide()
		rescue.art[name] = tex
	end
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		ns.Snap(self)
		ns.Kit.SavePoint(DB("rescue"), self, "point")
	end)
	rescue.frame = f

	LayoutStrip()
	Paladin.Place()
	local since = 0
	local ticker = CreateFrame("Frame")
	ticker:SetScript("OnUpdate", function(_, dt)
		since = since + (dt or 0)
		if since >= 0.2 then
			since = 0
			local ok, err = pcall(Paladin.Refresh)
			if not ok then
				ns.Log("Error in the Paladin cues: " .. tostring(err))
			end
		end
	end)
end

-- Puts every piece at its saved spot and size.
function Paladin.Place()
	if not built then
		return
	end
	for _, p in pairs(popups) do
		p:Place()
	end
	PlaceFrame(strip.anchor, "strip")
	PlaceFrame(rescue.frame, "rescue")
	ns.HealthCue.Place()
	ns.ManaCue.Place()
end
Paladin.ApplyScales = Paladin.Place

-- Redraws every piece from what is known now.
function Paladin.Refresh()
	if not built then
		return
	end
	local combat = ns.InCombat()
	if not combat then
		ReadAuras()
		ReadCooldowns()
	end
	RefreshSeal(combat)
	RefreshUpkeep("aura", combat)
	RefreshUpkeep("blessing", combat)
	RefreshStrip(combat)
	RefreshRescue(combat)
	for _, p in pairs(popups) do
		p:Sync()
	end
end

-- A setting changed: sizes, spots, the strip's icons.
function Paladin.Apply()
	if not built then
		Paladin.Build()
		return
	end
	rescue.builtFor = nil
	LayoutStrip()
	Paladin.Place()
	Paladin.Refresh()
end

-- ------------------------------------------------------------------- preview, unlock, reset

local function SetMode(new)
	mode = new
	strip.fake = nil
	if not Locked() then
		LayoutStrip()
	end
	ns.HealthCue.SetUnlocked(new == "unlocked")
	ns.HealthCue.Preview(new == "test" and 0.32 or nil)
	ns.ManaCue.SetUnlocked(new == "unlocked")
	ns.ManaCue.Preview(new == "test" and 0.22 or nil)
	local unlocked = new == "unlocked"
	for _, p in pairs(popups) do
		p:SetUnlocked(unlocked)
	end
	for _, f in ipairs({ strip.anchor, rescue.frame }) do
		f:EnableMouse(unlocked)
		if unlocked then
			f:RegisterForDrag("LeftButton")
		end
	end
	Paladin.Refresh()
end

-- Shows every piece as it looks when it asks for you, until run again. Returns true while up.
function Paladin.Test()
	Paladin.Build()
	if not built or Locked() then
		return false
	end
	SetMode(mode == "test" and "live" or "test")
	ns.db.locked = true
	return mode == "test"
end
Paladin.Show = Paladin.Test

-- True while the preview is up.
function Paladin.Testing()
	return mode == "test"
end

-- Unlocked (true): every piece shows with its name so you can drag it. Locked (false): live.
function Paladin.SetUnlocked(unlocked)
	Paladin.Build()
	if not built or Locked() then
		return
	end
	ns.db.locked = not unlocked
	SetMode(unlocked and "unlocked" or "live")
end

-- Every piece back to its default spot.
function Paladin.ResetSpots()
	for key in pairs(SPOTS) do
		DB(key).point = nil
	end
	ns.db.health.point = nil
	ns.db.mana.point = nil
	Paladin.Place()
end

-- The overall size.
function Paladin.SetScale(scale)
	ns.db.scale = scale
	Paladin.Place()
end

-- For tests: what is showing.
function Paladin.State()
	return { mode = mode, up = up, cd = cd, popups = popups, strip = strip, rescue = rescue, readOK = readOK }
end

-- ------------------------------------------------------------------- events

ns.OnPaladinReady(function()
	if ns.db.locked == false then
		ns.db.locked = true -- (a reload while unlocked: start locked)
	end
	Paladin.Build()
end)

ns.OnPaladin("PLAYER_LOGIN", function()
	Paladin.Build()
	Paladin.Apply() -- (the spellbook is ready now)
end)

ns.OnPaladin("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
	if unit == "player" then
		OnCast(spellID)
		Paladin.Refresh()
	end
end)

-- A fight starts: the preview ends, the between-fights popups go, and the seal's click button
-- is put in place for the whole fight (the last moment an addon may do that).
ns.OnPaladin("PLAYER_REGEN_DISABLED", function()
	if not built then
		return
	end
	if mode ~= "live" then
		SetMode("live")
		ns.db.locked = true
	end
	for _, kind in ipairs({ "aura", "blessing" }) do
		popups[kind].icon:HideNow()
		popups[kind].spell = nil
		popups[kind]:Sync()
	end
	local want = ns.db.enabled and DB("seal").enabled and Want("seal")
	popups.seal:Sync(want or nil)
end)

ns.OnPaladin("PLAYER_REGEN_ENABLED", function()
	Paladin.Refresh()
end)

ns.OnPaladin("PLAYER_ENTERING_WORLD", function()
	graceUntil = Now() + GRACE
	Paladin.Refresh()
end)

-- Dying takes your seal, aura and blessing.
ns.OnPaladin("PLAYER_DEAD", function()
	up = {}
	Paladin.Refresh()
end)

ns.OnPaladin("PLAYER_TARGET_CHANGED", function()
	Paladin.Refresh()
end)

ns.OnPaladin("SPELLS_CHANGED", function()
	if built and not Locked() then
		LayoutStrip()
		Paladin.Refresh()
	end
end)
