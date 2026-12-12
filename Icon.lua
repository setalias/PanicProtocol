-- A polished alert icon: the game's real spell texture, unframed,
-- a soft shadow, a cooldown sweep, a proc glow and a short pop-in. Used for the shield popup
-- and the Stormstrike cue.
--
--   local icon = ns.NewIcon("PanicProtocolShield", 72)
--   icon:SetIcon(texture)  icon:SetLabel("Shield!")  icon:SetCount(2)
--   icon:SetTimer(start, duration) / icon:SetDuration(durationObject) / icon:ClearTimer()
--   icon:Glow(true)  icon:Appear()  icon:Vanish()

local _, ns = ...

local MEDIA = "Interface\\AddOns\\" .. ns.ADDON .. "\\media\\"
local FONT = "Fonts\\FRIZQT__.TTF"

ns.ICON_CROP = 4 / 64

local Icon = {}
Icon.__index = Icon

-- The glow: a soft golden halo that hugs the icon's edge (media/glow.tga, a smooth radial falloff
-- with a clear center) and breathes slowly. No marching ants, no hard bloom box.
ns.icons = {} -- every icon built, for the global cooldown sweep

-- Starts the faint global cooldown sweep on every showing icon that is a button you press and
-- is not on its own cooldown, timed by the game's own global cooldown where readable, else 1.5 s.
-- Called on your casts.
local GCD_SPELL, GCD_LENGTH = 61304, 1.5
local gcdAt = -10 -- when the last sweep started
local gcdSource -- what timed the last sweep: read, learned or object
-- The global cooldown a spell triggers, in seconds, learned where it reads (out of combat) into
-- db.gcdLengths by spell name: totems and hasted casts are shorter than 1.5 s (sandy 2026-12-12).
local function SpellName(spellID)
	if spellID == nil or ns.IsSecret(spellID) or not (C_Spell and C_Spell.GetSpellName) then
		return nil
	end
	local ok, name = pcall(C_Spell.GetSpellName, spellID)
	if ok and type(name) == "string" and not ns.IsSecret(name) then
		return name
	end
	return nil
end

-- Spells that share one global cooldown length: every totem, else every other spell.
local function GCDGroup(name)
	local eng = ns.Eng and ns.Eng(name) or name
	if (ns.Matchup and ns.Matchup.TOTEM_ELEMENT and ns.Matchup.TOTEM_ELEMENT[eng])
		or eng:find("Totem", 1, true) then
		return "(any totem)"
	end
	return "(any spell)"
end

function ns.SweepGCD(spellID)
	if not ns.db or ns.db.hud.gcd == false then
		return
	end
	local now = ns.Now()
	if now - gcdAt < 0.4 then
		return -- already sweeping (a cast's start and its success both land here)
	end
	-- Only when the game says the global cooldown really started: procs and passive effects
	-- also report as your casts, and they must not sweep anything.
	local start, length = now, GCD_LENGTH
	local info
	if C_Spell and type(C_Spell.GetSpellCooldown) == "function" then
		local ok, i = pcall(C_Spell.GetSpellCooldown, GCD_SPELL)
		info = ok and type(i) == "table" and i or nil
	end
	if not info then
		return
	end
	local s, d, active = info.startTime, info.duration, info.isActive
	if not ns.IsSecret(s) and not ns.IsSecret(d) and type(s) == "number" and type(d) == "number" then
		if d <= 0 or s <= 0 or s + d <= now then
			return
		end
		start, length = s, d
		local name = SpellName(spellID)
		if name and d <= 1.5 then
			ns.db.gcdLengths = ns.db.gcdLengths or {}
			local rounded = math.floor(d * 100 + 0.5) / 100 -- the probe report lists them
			ns.db.gcdLengths[name] = rounded
			ns.db.gcdLengths[GCDGroup(name)] = rounded -- one totem teaches them all
		end
		gcdSource = "read"
	elseif ns.IsSecret(active) or active ~= true then
		return
	else
		-- In a fight the numbers are hidden: what this spell's global cooldown was last time.
		local name = SpellName(spellID)
		local known = ns.db.gcdLengths
		local learned = name and known and (known[name] or known[GCDGroup(name)])
		if learned then
			length = learned
			gcdSource = "learned"
		else
			gcdSource = "object"
		end
	end
	-- The game's own timer for it (a duration object, readable in a fight): totems and hasted
	-- casts have a shorter global cooldown than 1.5 s (sandy 2026-12-12: the sweep ran ~25% slow).
	local dur
	if C_Spell and type(C_Spell.GetSpellCooldownDuration) == "function" then
		local ok, object = pcall(C_Spell.GetSpellCooldownDuration, GCD_SPELL)
		dur = ok and object or nil
	end
	gcdAt = now
	for _, icon in ipairs(ns.icons) do
		if not icon.noGCD and icon.frame:IsShown() then
			if icon.busy then
				icon.gcd:Clear()
			elseif gcdSource ~= "object" or not (dur ~= nil and type(icon.gcd.SetCooldownFromDurationObject) == "function"
				and pcall(icon.gcd.SetCooldownFromDurationObject, icon.gcd, dur)) then
				icon.gcd:SetCooldown(start, length)
			end
		end
	end
end

local function AddGlow(self, size)
	local f = self.frame
	local glowFrame = CreateFrame("Frame", nil, f)
	glowFrame:SetAllPoints()
	glowFrame:SetFrameLevel(f:GetFrameLevel() + 5)
	glowFrame:Hide()
	self.glowFrame = glowFrame

	local halo = glowFrame:CreateTexture(nil, "BACKGROUND")
	halo:SetTexture(MEDIA .. "glow.tga")
	halo:SetPoint("CENTER")
	halo:SetSize(size * 1.7, size * 1.7)
	halo:SetVertexColor(1, 0.82, 0.43)
	halo:SetBlendMode("BLEND") -- same warm gold on any background (ADD went green on grass)
	halo:SetAlpha(0.35)
	self.halo = halo

	local loop = glowFrame:CreateAnimationGroup()
	loop:SetLooping("BOUNCE")
	local breathe = loop:CreateAnimation("Alpha")
	breathe:SetTarget(halo)
	breathe:SetFromAlpha(0.3)
	breathe:SetToAlpha(0.6)
	breathe:SetDuration(1.3)
	breathe:SetSmoothing("IN_OUT")
	self.glowLoop = loop
end

-- The pop-in (fade up while shrinking from a little larger) and the fade-out.
local function AddAnimations(self)
	local f = self.frame
	local pop = f:CreateAnimationGroup()
	local fade = pop:CreateAnimation("Alpha")
	fade:SetFromAlpha(0)
	fade:SetToAlpha(1)
	fade:SetDuration(0.16)
	local grow = pop:CreateAnimation("Scale")
	grow:SetScaleFrom(1.35, 1.35)
	grow:SetScaleTo(1, 1)
	grow:SetDuration(0.22)
	grow:SetSmoothing("OUT")
	self.pop = pop

	local out = f:CreateAnimationGroup()
	local fadeOut = out:CreateAnimation("Alpha")
	fadeOut:SetFromAlpha(1)
	fadeOut:SetToAlpha(0)
	fadeOut:SetDuration(0.25)
	out:SetScript("OnFinished", function()
		self:Glow(false)
		f:Hide()
		f:SetAlpha(1)
	end)
	self.out = out
end

-- Builds a new icon. name is a global frame name (for /fstack), size in pixels.
function ns.NewIcon(name, size)
	local self = setmetatable({}, Icon)
	local f = CreateFrame("Frame", name, UIParent)
	f:SetSize(size, size)
	f:SetFrameStrata("HIGH")
	f:SetClampedToScreen(true)
	f:Hide()
	self.frame = f
	self.size = size

	local shadow = f:CreateTexture(nil, "BACKGROUND", nil, -2)
	shadow:SetTexture(MEDIA .. "shadow.tga")
	shadow:SetPoint("CENTER", 0, -size * 0.04)
	shadow:SetSize(size * 1.9, size * 1.9)
	self.shadow = shadow

	local icon = f:CreateTexture(nil, "ARTWORK")
	icon:SetAllPoints()
	-- Trim only the 4 px border baked into the 64 px icon art, no mask and no frame on top:
	-- the art is drawn as cleanly as the game file allows.
	icon:SetTexCoord(ns.ICON_CROP, 1 - ns.ICON_CROP, ns.ICON_CROP, 1 - ns.ICON_CROP)
	self.icon = icon

	local cd = CreateFrame("Cooldown", name and (name .. "Cooldown") or nil, f, "CooldownFrameTemplate")
	cd:SetAllPoints(icon)
	cd:SetDrawEdge(true)
	cd:SetReverse(true) -- the bright part shrinks as the effect runs out
	cd:SetSwipeColor(0, 0, 0, 0.55)
	cd:SetHideCountdownNumbers(false)
	self.cooldown = cd
	-- The global cooldown: a faint quick sweep, no edge, no numbers (ns.SweepGCD starts it).
	local gcd = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
	gcd:SetAllPoints(icon)
	gcd:SetFrameLevel(cd:GetFrameLevel())
	gcd:SetDrawEdge(false)
	gcd:SetDrawBling(false)
	gcd:SetReverse(false)
	gcd:SetSwipeColor(0, 0, 0, 0.4)
	gcd:SetHideCountdownNumbers(true)
	self.gcd = gcd
	ns.icons[#ns.icons + 1] = self

	local text = CreateFrame("Frame", nil, f)
	text:SetAllPoints()
	text:SetFrameLevel(cd:GetFrameLevel() + 2)

	local count = text:CreateFontString(nil, "OVERLAY")
	count:SetFont(FONT, math.floor(size * 0.34), "THICKOUTLINE")
	count:SetPoint("CENTER", f, "BOTTOMRIGHT", -size * 0.02, size * 0.06) -- clear of the countdown
	count:SetTextColor(1, 0.86, 0.35)
	self.count = count

	local plate = text:CreateTexture(nil, "BACKGROUND")
	plate:SetTexture(MEDIA .. "plate.tga")
	plate:SetSize(size * 2.6, size * 0.62)
	plate:SetPoint("TOP", f, "BOTTOM", 0, -size * 0.02)
	plate:Hide()
	self.plate = plate

	local label = text:CreateFontString(nil, "OVERLAY")
	label:SetFont(FONT, math.max(12, math.floor(size * 0.24)), "OUTLINE")
	label:SetPoint("CENTER", plate, "CENTER", 0, 0)
	label:SetTextColor(1, 0.92, 0.7)
	label:SetShadowColor(0, 0, 0, 0.9)
	label:SetShadowOffset(1, -1)
	self.label = label

	AddGlow(self, size)
	AddAnimations(self)
	return self
end

-- Shows a texture (file path or file ID).
function Icon:SetIcon(texture)
	self.icon:SetTexture(texture)
end

-- Text under the icon on a soft dark plate. nil or "" hides it.
function Icon:SetLabel(text)
	if text and text ~= "" then
		self.label:SetText(text)
		self.plate:Show()
	else
		self.label:SetText("")
		self.plate:Hide()
	end
end

-- A big number in the corner (charges). nil or 0 hides it. Secret values are shown as they are.
function Icon:SetCount(n)
	if n == nil or (type(n) == "number" and not ns.IsSecret(n) and n <= 0) then
		self.count:SetText("")
	else
		self.count:SetText(n)
	end
end

-- A sweep for an effect that started at start (GetTime) and lasts duration seconds.
function Icon:SetTimer(start, duration)
	if type(start) == "number" and type(duration) == "number" and duration > 0 then
		self.cooldown:SetCooldown(start, duration)
	else
		self.cooldown:Clear()
	end
end

-- A sweep from a duration object (works even when the game keeps the numbers secret).
function Icon:SetDuration(durationObject)
	local cd = self.cooldown
	if durationObject ~= nil and type(cd.SetCooldownFromDurationObject) == "function" then
		local ok = pcall(cd.SetCooldownFromDurationObject, cd, durationObject)
		if ok then
			return true
		end
	end
	cd:Clear()
	return false
end

-- No sweep.
function Icon:ClearTimer()
	self.cooldown:Clear()
end

-- Turns the proc glow on or off.
function Icon:Glow(on)
	if on then
		if not self.glowFrame:IsShown() then
			self.glowFrame:Show()
			self.glowLoop:Play()
		end
	else
		self.glowLoop:Stop()
		self.glowFrame:Hide()
	end
end

-- Dims the icon a little to say "probably, from your own casts" rather than "the game says so".
function Icon:SetEstimated(estimated)
	self.icon:SetDesaturated(false)
	self.icon:SetVertexColor(1, 1, 1)
	self.frame:SetAlpha(1)
	if estimated then
		self.icon:SetVertexColor(0.85, 0.85, 0.85)
	end
end

-- Shows the icon with the pop-in (once; showing again while shown does nothing).
function Icon:Appear()
	local f = self.frame
	if self.out:IsPlaying() then
		self.out:Stop()
		f:SetAlpha(1)
	end
	if f:IsShown() then
		return
	end
	f:Show()
	self.pop:Play()
end

-- Shows the icon only while a secret yes/no is false: hiddenWhen true -> invisible. The game
-- applies the secret value itself, so this works where we may not read it.
function Icon:ShowUnless(hiddenWhen)
	local f = self.frame
	self.pop:Stop()
	self.out:Stop()
	if not f:IsShown() then
		f:Show()
	end
	self:Glow(true)
	f:SetAlphaFromBoolean(hiddenWhen, 0, 1)
	self.flagMode = true
end

-- Leaves ShowUnless mode (alpha back to normal).
function Icon:EndFlagMode()
	if self.flagMode then
		self.flagMode = nil
		self.frame:SetAlpha(1)
		self:HideNow()
	end
end

-- Fades the icon out and hides it.
function Icon:Vanish()
	local f = self.frame
	if not f:IsShown() or self.out:IsPlaying() then
		return
	end
	self.pop:Stop()
	self.out:Play()
end

-- Hides at once (no fade).
function Icon:HideNow()
	self.pop:Stop()
	self.out:Stop()
	self:Glow(false)
	self.frame:SetAlpha(1)
	self.frame:Hide()
end

-- True while visible.
function Icon:IsShown()
	return self.frame:IsShown()
end

-- Lets the player drag the icon when unlocked; onMoved(frame) saves the spot.
-- Lets the mouse hover the icon (for its tooltip) while clicks still pass through to the world.
local function HoverOnly(f)
	pcall(f.EnableMouseMotion, f, true)
	pcall(f.SetMouseClickEnabled, f, false)
end

-- Gives the icon a tooltip: what() returns one of our spell names, or nil and an equipped slot.
function Icon:SetTip(what)
	local f = self.frame
	self.tip = what
	HoverOnly(f)
	f:SetScript("OnEnter", function(frame)
		ns.ShowTip(frame, what())
	end)
	f:SetScript("OnLeave", ns.HideTip)
end

function Icon:SetMovable(movable, onMoved)
	local f = self.frame
	f:SetMovable(true)
	f:EnableMouse(movable)
	if not movable and self.tip then
		HoverOnly(f)
	end
	if movable then
		f:RegisterForDrag("LeftButton")
		f:SetScript("OnDragStart", f.StartMoving)
		f:SetScript("OnDragStop", function(frame)
			frame:StopMovingOrSizing()
			ns.Snap(frame)
			if onMoved then
				onMoved(frame)
			end
		end)
	else
		f:SetScript("OnDragStart", nil)
		f:SetScript("OnDragStop", nil)
	end
end
