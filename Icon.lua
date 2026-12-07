-- A polished alert icon: the game's real spell texture inside the game's action button frame,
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

local Icon = {}
Icon.__index = Icon

-- True when the client has an atlas by this name.
local function HasAtlas(name)
	local T = C_Texture
	if type(T) == "table" and type(T.GetAtlasInfo) == "function" then
		local ok, info = pcall(T.GetAtlasInfo, name)
		return ok and type(info) == "table"
	end
	return false
end

-- Sets an atlas when the client has it. Returns true when it did.
local function TryAtlas(texture, name)
	if HasAtlas(name) then
		texture:SetAtlas(name)
		return true
	end
	return false
end

-- The frame ring around the icon: the modern action button frame, else the classic one.
local function AddFrameRing(self, size)
	local f = self.frame
	local ring = f:CreateTexture(nil, "OVERLAY", nil, 1)
	if TryAtlas(ring, "UI-HUD-ActionBar-IconFrame") then
		ring:SetPoint("TOPLEFT", -size * 0.02, size * 0.02)
		ring:SetPoint("BOTTOMRIGHT", size * 0.06, -size * 0.06)
		local mask = f:CreateMaskTexture()
		if TryAtlas(mask, "UI-HUD-ActionBar-IconFrame-Mask") then
			mask:SetAllPoints(self.icon)
			self.icon:AddMaskTexture(mask)
		end
	else
		ring:SetTexture("Interface\\Buttons\\UI-Quickslot2")
		ring:SetPoint("CENTER")
		ring:SetSize(size * 1.83, size * 1.83)
	end
	self.ring = ring
end

-- The looping proc glow: Blizzard's flipbook ants where available, plus a soft outer bloom.
local function AddGlow(self, size)
	local f = self.frame
	local glowFrame = CreateFrame("Frame", nil, f)
	glowFrame:SetAllPoints()
	glowFrame:SetFrameLevel(f:GetFrameLevel() + 5)
	glowFrame:Hide()
	self.glowFrame = glowFrame

	local bloom = glowFrame:CreateTexture(nil, "BACKGROUND")
	bloom:SetTexture("Interface\\SpellActivationOverlay\\IconAlert")
	bloom:SetTexCoord(0.00781250, 0.50781250, 0.27734375, 0.52734375)
	bloom:SetPoint("CENTER")
	bloom:SetSize(size * 1.45, size * 1.45)
	bloom:SetBlendMode("ADD")

	local ants = glowFrame:CreateTexture(nil, "OVERLAY")
	ants:SetPoint("CENTER")
	local loop = glowFrame:CreateAnimationGroup()
	loop:SetLooping("REPEAT")
	local flip = loop:CreateAnimation("FlipBook")
	if TryAtlas(ants, "UI-HUD-ActionBar-Proc-Loop-Flipbook") then
		ants:SetSize(size * 1.42, size * 1.42)
		flip:SetFlipBookRows(6)
		flip:SetFlipBookColumns(5)
		flip:SetFlipBookFrames(30)
		flip:SetDuration(1)
	else
		ants:SetTexture("Interface\\SpellActivationOverlay\\IconAlertAnts")
		ants:SetSize(size * 1.25, size * 1.25)
		flip:SetFlipBookRows(5)
		flip:SetFlipBookColumns(5)
		flip:SetFlipBookFrames(22)
		flip:SetFlipBookFrameWidth(48)
		flip:SetFlipBookFrameHeight(48)
		flip:SetDuration(0.75)
	end
	ants:SetBlendMode("ADD")
	flip:SetTarget(ants)

	-- The bloom breathes slowly so it reads as alive without flashing.
	local breathe = loop:CreateAnimation("Alpha")
	breathe:SetTarget(bloom)
	breathe:SetFromAlpha(0.15)
	breathe:SetToAlpha(0.55)
	breathe:SetDuration(0.5)
	breathe:SetSmoothing("IN_OUT")
	local back = loop:CreateAnimation("Alpha")
	back:SetTarget(bloom)
	back:SetFromAlpha(0.55)
	back:SetToAlpha(0.15)
	back:SetDuration(0.5)
	back:SetStartDelay(0.5)
	back:SetSmoothing("IN_OUT")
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
	icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	self.icon = icon
	AddFrameRing(self, size)

	local cd = CreateFrame("Cooldown", name and (name .. "Cooldown") or nil, f, "CooldownFrameTemplate")
	cd:SetAllPoints(icon)
	cd:SetDrawEdge(true)
	cd:SetReverse(true) -- the bright part shrinks as the effect runs out
	cd:SetSwipeColor(0, 0, 0, 0.55)
	cd:SetHideCountdownNumbers(false)
	self.cooldown = cd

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
function Icon:SetMovable(movable, onMoved)
	local f = self.frame
	f:SetMovable(true)
	f:EnableMouse(movable)
	if movable then
		f:RegisterForDrag("LeftButton")
		f:SetScript("OnDragStart", f.StartMoving)
		f:SetScript("OnDragStop", function(frame)
			frame:StopMovingOrSizing()
			if onMoved then
				onMoved(frame)
			end
		end)
	else
		f:SetScript("OnDragStart", nil)
		f:SetScript("OnDragStop", nil)
	end
end
