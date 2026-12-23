-- PanicProtocol: herb range ring (2026-12-23). A circle on the minimap as far out as Find Herbs
-- shows herbs, while Find Herbs is on. The game gives addons no way to read that range, so it is
-- a setting (about 183 yards, measured in game).

local _, ns = ...

local HerbRing = {}
ns.HerbRing = HerbRing

-- media/ring.tga is a circle whose line runs through this share of the texture's half width.
local RING_AT = 0.94
local COLOR = { 0.35, 1, 0.35, 0.85 }
local FIT_EVERY = 0.2 -- seconds between looks at the minimap's zoom (indoors and out differ too)
local READ_EVERY = 1 -- seconds between looks at the tracking and the setting

local ring -- the frame with the circle, made the first time it is needed
local tracking = false -- Find Herbs is on, as last read

-- The ring's radius on screen for a minimap `width` wide that shows `view` yards from its middle
-- to its edge. nil when the ring would not fit: then everything on the minimap is in range.
function HerbRing.Radius(range, view, width)
	if not (range and view and width) or view <= 0 or range >= view then
		return nil
	end
	return range / view * width / 2
end

-- A number the game gave, or nil when it failed or is hidden.
local function Read(fn, ...)
	local ok, value = ns.Try(fn, ...)
	return ok and ns.Num(value) or nil
end

-- Sizes the ring to the minimap as it is now.
local function Fit()
	local CM = _G.C_Minimap
	local radius = HerbRing.Radius(ns.db.tracking.herbYards, Read(CM and CM.GetViewRadius),
		Read(Minimap.GetWidth, Minimap))
	if radius then
		local size = radius * 2 / RING_AT
		ring:SetSize(size, size)
	end
	ring.line:SetShown(radius ~= nil)
end

local function Build()
	ring = CreateFrame("Frame", nil, Minimap)
	ring:SetPoint("CENTER", Minimap, "CENTER")
	ring:EnableMouse(false)
	ring.line = ring:CreateTexture(nil, "ARTWORK")
	ring.line:SetAllPoints()
	ring.line:SetTexture("Interface\\AddOns\\" .. ns.ADDON .. "\\media\\ring.tga")
	ring.line:SetVertexColor(unpack(COLOR))
	HerbRing.frame = ring -- for tests
end

-- Shows or hides the ring per the setting and the tracking. An unreadable tracking keeps the
-- last answer.
function HerbRing.Refresh()
	if not (ns.db and ns.TrackingCue) then
		return
	end
	local want = false
	if ns.db.enabled and ns.db.tracking.herbRing then
		local entry = ns.TrackingCue.Known().herbs
		local active = entry and entry.active
		if not entry then
			tracking = false
		elseif not ns.IsSecret(active) and type(active) == "boolean" then
			tracking = active
		end
		want = tracking
	end
	if want and not ring then
		Build()
	end
	if ring then
		ring:SetShown(want)
		if want then
			Fit()
		end
	end
end

ns.On("PLAYER_LOGIN", function()
	local sinceFit, sinceRead = 0, READ_EVERY
	local ticker = CreateFrame("Frame")
	ticker:SetScript("OnUpdate", function(_, dt)
		sinceFit, sinceRead = sinceFit + dt, sinceRead + dt
		if sinceRead >= READ_EVERY then
			sinceFit, sinceRead = 0, 0
			local ok, err = pcall(HerbRing.Refresh)
			if not ok then
				ns.Log("Error in herb range ring: " .. tostring(err))
			end
		elseif sinceFit >= FIT_EVERY then
			sinceFit = 0
			if ring and ring:IsShown() then
				Fit()
			end
		end
	end)
end)
ns.On("MINIMAP_UPDATE_TRACKING", HerbRing.Refresh)
