-- The Stormstrike cue drawn by the game itself: a Blizzard aura container on your target with one
-- slot for your Stormstrike debuff. The game shows the slot while the debuff is up and fills in
-- the icon, the time sweep and the charges; the addon never reads the aura, so this works in
-- combat where Forever hides aura data.
--
-- Slot buttons can only be dressed inside initializeFrame and become off-limits afterwards, so a
-- change (new spell IDs, new label) builds a new container, out of combat only.
-- Animations inside a frame whose visibility is secret cannot restart, so the glow breathes from
-- an always-shown frame outside the container (animator).

local _, ns = ...
local Spells = ns.Spells

local StormAura = {}
ns.StormAura = StormAura

local MEDIA = "Interface\\AddOns\\" .. ns.ADDON .. "\\media\\"
local FONT = "Fonts\\FRIZQT__.TTF"
local DEFAULT_IDS = { 17364, 32175, 32176 } -- Stormstrike (debuff uses the spell's ID in classic rules)

local holder -- always-shown frame at the Stormstrike cue's spot
local container
local animator
local breathing = {}
local pending = false

-- Loads Blizzard's aura container addon when needed. True when it is ready.
local function Available()
	local A = C_AddOns
	if type(A) ~= "table" then
		return false
	end
	if not A.IsAddOnLoaded("Blizzard_AuraContainer") then
		pcall(A.LoadAddOn, "Blizzard_AuraContainer")
	end
	return A.IsAddOnLoaded("Blizzard_AuraContainer") == true
end

-- The set of debuff spell IDs the slot accepts: defaults, your known Stormstrike, learned ones.
local function IDSet()
	local set = {}
	for _, id in ipairs(DEFAULT_IDS) do
		set[id] = true
	end
	local known = Spells.ID("stormstrike")
	if known then
		set[known] = true
	end
	for id in pairs(ns.db.storm.ids or {}) do
		set[tonumber(id) or id] = true
	end
	return set
end

-- A breathing alpha loop for a texture, run by the animator so it keeps going while hidden.
local function Breathe(texture)
	local group = animator:CreateAnimationGroup()
	group:SetLooping("BOUNCE")
	local a = group:CreateAnimation("Alpha")
	a:SetTarget(texture)
	a:SetFromAlpha(0.2)
	a:SetToAlpha(0.6)
	a:SetDuration(0.6)
	a:SetSmoothing("IN_OUT")
	group:Play()
	breathing[#breathing + 1] = group
end

-- Dresses the slot button: shadow, icon, frame ring, glow, sweep, charges and the label.
local function Dress(button)
	local size = ns.db.storm.size
	button:ClearAllPoints()
	button:SetAllPoints(holder)
	pcall(button.SetMouseClickEnabled, button, false)
	pcall(button.EnableMouseMotion, button, false)

	local shadow = button:CreateTexture(nil, "BACKGROUND", nil, -2)
	shadow:SetTexture(MEDIA .. "shadow.tga")
	shadow:SetPoint("CENTER", 0, -size * 0.04)
	shadow:SetSize(size * 1.9, size * 1.9)

	local bloom = button:CreateTexture(nil, "BACKGROUND", nil, -1)
	bloom:SetTexture("Interface\\SpellActivationOverlay\\IconAlert")
	bloom:SetTexCoord(0.00781250, 0.50781250, 0.27734375, 0.52734375)
	bloom:SetPoint("CENTER")
	bloom:SetSize(size * 1.45, size * 1.45)
	bloom:SetBlendMode("ADD")
	bloom:SetAlpha(0.4)
	Breathe(bloom)

	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetAllPoints(button)
	icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	icon:SetTexture(Spells.Icon("stormstrike"))
	pcall(button.SetIcon, button, icon)
	icon:SetTexture(Spells.Icon("stormstrike")) -- our art wins if SetIcon set the aura's own

	local ring = button:CreateTexture(nil, "OVERLAY", nil, 1)
	local T = C_Texture
	local okAtlas = type(T) == "table" and T.GetAtlasInfo and T.GetAtlasInfo("UI-HUD-ActionBar-IconFrame")
	if okAtlas then
		ring:SetAtlas("UI-HUD-ActionBar-IconFrame")
		ring:SetPoint("TOPLEFT", -size * 0.02, size * 0.02)
		ring:SetPoint("BOTTOMRIGHT", size * 0.06, -size * 0.06)
	else
		ring:SetTexture("Interface\\Buttons\\UI-Quickslot2")
		ring:SetPoint("CENTER")
		ring:SetSize(size * 1.83, size * 1.83)
	end

	local cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
	cd:SetAllPoints(icon)
	cd:SetDrawEdge(true)
	cd:SetDrawBling(false)
	cd:SetReverse(true)
	cd:SetSwipeColor(0, 0, 0, 0.55)
	pcall(button.SetDurationCooldown, button, cd)

	local texts = CreateFrame("Frame", nil, button)
	texts:SetAllPoints(button)
	texts:SetFrameLevel(cd:GetFrameLevel() + 2)

	local count = texts:CreateFontString(nil, "OVERLAY")
	count:SetFont(FONT, math.floor(size * 0.34), "THICKOUTLINE")
	count:SetPoint("CENTER", button, "BOTTOMRIGHT", -size * 0.02, size * 0.06)
	count:SetTextColor(1, 0.86, 0.35)
	pcall(button.SetApplicationCount, button, count)

	local label = ns.db.storm.label
	if label and label ~= "" then
		local plate = texts:CreateTexture(nil, "BACKGROUND")
		plate:SetTexture(MEDIA .. "plate.tga")
		plate:SetSize(size * 2.6, size * 0.62)
		plate:SetPoint("TOP", button, "BOTTOM", 0, -size * 0.02)
		local text = texts:CreateFontString(nil, "OVERLAY")
		text:SetFont(FONT, math.max(12, math.floor(size * 0.24)), "OUTLINE")
		text:SetPoint("CENTER", plate, "CENTER")
		text:SetTextColor(1, 0.92, 0.7)
		text:SetShadowColor(0, 0, 0, 0.9)
		text:SetShadowOffset(1, -1)
		text:SetText(label)
	end
end

-- Builds (or rebuilds) the container. Out of combat only; in combat it waits for the end.
function StormAura.Build()
	if not ns.db or not ns.db.storm.enabled or not ns.db.storm.gameDrawn then
		if container then
			container:Hide()
			container = nil
		end
		return false
	end
	if ns.InCombat() then
		pending = true
		return false
	end
	pending = false
	if not Available() then
		ns.Log("Aura container not available; Stormstrike cue falls back to your casts.")
		return false
	end
	if not holder then
		holder = CreateFrame("Frame", "PanicProtocolStormHolder", UIParent)
		holder:SetFrameStrata("HIGH")
		animator = CreateFrame("Frame", nil, UIParent)
		animator:SetSize(1, 1)
		animator:SetPoint("TOPLEFT")
	end
	StormAura.Place()
	if container then
		container:Hide()
		container = nil
	end
	for _, group in ipairs(breathing) do
		group:Stop()
	end
	breathing = {}

	local ok, c = pcall(CreateFrame, "AuraContainer", nil, holder, "CustomAuraContainerTemplate")
	if not ok or type(c) ~= "table" or type(c.AddAuraSlot) ~= "function" then
		ns.Log("Creating the aura container failed: " .. tostring(c))
		return false
	end
	c:SetPoint("TOPLEFT", holder, "TOPLEFT")
	c:SetFrameLevel(holder:GetFrameLevel() + 2)
	c:SetUnit("target")
	local slotOk, err = pcall(c.AddAuraSlot, c, "storm", "HARMFUL|PLAYER", {
		candidateFilters = { includeSpellIDs = IDSet() },
		initializeFrame = Dress,
	})
	if not slotOk then
		ns.Log("Stormstrike aura slot failed: " .. tostring(err))
		return false
	end
	container = c
	return true
end

-- True while the game-drawn cue is in use (the cast-based cue then stays quiet).
function StormAura.Active()
	return container ~= nil
end

-- Puts the holder on the Stormstrike cue's spot, at the cue's size and scale.
function StormAura.Place()
	if not holder then
		return
	end
	local size = ns.db.storm.size
	holder:SetScale(ns.db.scale or 1)
	holder:SetSize(size, size)
	holder:ClearAllPoints()
	local anchor = _G.PanicProtocolStorm
	if anchor then
		holder:SetPoint("CENTER", anchor, "CENTER")
	else
		holder:SetPoint("CENTER", UIParent, "CENTER", 0, -170)
	end
end

-- Hides the game-drawn cue while the player moves or previews the cues.
function StormAura.SetSuppressed(suppressed)
	if holder then
		holder:SetShown(not suppressed)
	end
end

-- Out of combat the target's debuffs are readable: learn the real Stormstrike debuff ID once.
local function Learn()
	if ns.InCombat() or not ns.db then
		return
	end
	local U = C_UnitAuras
	if type(U) ~= "table" or type(U.GetAuraDataBySpellName) ~= "function" then
		return
	end
	local ok, aura = pcall(U.GetAuraDataBySpellName, "target", Spells.Name("stormstrike"), "HARMFUL|PLAYER")
	if not ok or type(aura) ~= "table" then
		return
	end
	local id = ns.Num(aura.spellId)
	if not id or IDSet()[id] then
		return
	end
	ns.db.storm.ids = ns.db.storm.ids or {}
	ns.db.storm.ids[id] = true
	ns.Log("Learned Stormstrike debuff ID " .. id .. "; rebuilding the cue.")
	StormAura.Build()
end

ns.On("PLAYER_LOGIN", function()
	if C_Timer then
		C_Timer.After(1, StormAura.Build)
	end
end)

ns.On("PLAYER_TARGET_CHANGED", function()
	if container then
		pcall(container.UpdateAllAuras, container)
	end
end)

ns.On("UNIT_AURA", function(_, unit)
	if unit == "target" then
		Learn()
	end
end)

ns.On("PLAYER_REGEN_ENABLED", function()
	if pending then
		StormAura.Build()
	end
	Learn()
end)
